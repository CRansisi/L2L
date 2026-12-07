import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/external_share_service.dart';
import '../../core/utils/file_download_service.dart';
import '../../core/utils/local_preferences.dart';
import '../../models/chat_storage_info.dart';
import '../../providers/chats_provider.dart';
import '../../providers/storage_provider.dart';
import '../../shared/widgets/app_avatar.dart';
import 'forward_target_sheet.dart';
import 'photo_send_preview_screen.dart';
import 'photo_translation_sheet.dart';

enum _ViewerMenuAction {
  edit,
  share,
  star,
  showInChat,
  rotate,
  delete,
}

/// Metadata for a single photo displayed in [PhotoViewerScreen].
class PhotoViewerItem {
  const PhotoViewerItem({
    required this.imageUrl,
    required this.fileName,
    this.senderName = '',
    this.sentAt,
    this.chatId,
    this.messageId,
    this.attachmentId,
    this.onShowInChat,
    this.onQuickReply,
  });

  final String imageUrl;
  final String fileName;
  final String senderName;
  final DateTime? sentAt;
  final String? chatId;
  final String? messageId;
  final String? attachmentId;
  final VoidCallback? onShowInChat;
  final ValueChanged<String>? onQuickReply;
}

/// Opens [PhotoViewerScreen] starting at [selected] within [photos] so users
/// can swipe left/right between all photos in Media, Contact Info, or Storage.
Future<bool?> openStoragePhotoViewer({
  required BuildContext context,
  required String chatId,
  required String senderName,
  required List<ChatStorageItem> photos,
  required ChatStorageItem selected,
}) {
  final valid = photos
      .where((p) => (p.resolvedUrl ?? '').trim().isNotEmpty)
      .toList();
  if (valid.isEmpty) {
    return Future<bool?>.value(false);
  }
  final idx = valid.indexWhere((p) => p.id == selected.id);
  final viewerItems = [
    for (final p in valid)
      PhotoViewerItem(
        imageUrl: p.resolvedUrl!,
        fileName: p.title,
        senderName: senderName,
        sentAt: p.createdAt,
        chatId: chatId,
        attachmentId: p.id,
      ),
  ];
  return Navigator.of(context).push<bool>(
    MaterialPageRoute<bool>(
      builder: (_) => PhotoViewerScreen(
        items: viewerItems,
        initialIndex: idx < 0 ? 0 : idx,
      ),
    ),
  );
}

class _ViewerScrollBehavior extends MaterialScrollBehavior {
  const _ViewerScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const <PointerDeviceKind>{
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
      };
}

/// Full-screen swipeable photo viewer:
/// - AppBar: back, sender name + timestamp (+ index when multiple), Download, Forward, 3-dots
/// - 3-dots: Edit, Share, Star/Unstar, Show in chat, Rotate, Delete (Delete for me / Cancel)
/// - Swipe left/right (touch/mouse), arrow keys, or tap thumbnails to navigate shared photos
class PhotoViewerScreen extends ConsumerStatefulWidget {
  const PhotoViewerScreen({
    this.items,
    this.initialIndex = 0,
    this.imageUrl = '',
    this.fileName = '',
    this.senderName = '',
    this.sentAt,
    this.chatId,
    this.messageId,
    this.attachmentId,
    this.onShowInChat,
    this.onQuickReply,
    super.key,
  });

  final List<PhotoViewerItem>? items;
  final int initialIndex;
  final String imageUrl;
  final String fileName;
  final String senderName;
  final DateTime? sentAt;
  final String? chatId;
  final String? messageId;
  final String? attachmentId;
  final VoidCallback? onShowInChat;
  final ValueChanged<String>? onQuickReply;

  @override
  ConsumerState<PhotoViewerScreen> createState() => _PhotoViewerScreenState();
}

class _PhotoViewerScreenState extends ConsumerState<PhotoViewerScreen> {
  final _replyController = TextEditingController();
  late final PageController _pageController;
  late final List<PhotoViewerItem> _items;
  final Map<int, int> _quarterTurns = <int, int>{};
  final Map<int, TransformationController> _zoomControllers =
      <int, TransformationController>{};
  Set<String> _starredIds = <String>{};
  int _currentIndex = 0;
  bool _isZoomed = false;
  bool _busy = false;
  bool _changed = false;

  PhotoViewerItem get _current => _items[_currentIndex];

  String _starKeyFor(PhotoViewerItem item) =>
      item.messageId ?? item.attachmentId ?? item.imageUrl;

  bool get _isCurrentStarred => _starredIds.contains(_starKeyFor(_current));

  int get _currentQuarterTurns => _quarterTurns[_currentIndex] ?? 0;

  @override
  void initState() {
    super.initState();
    final provided = widget.items;
    if (provided != null && provided.isNotEmpty) {
      _items = List<PhotoViewerItem>.from(provided);
      _currentIndex = widget.initialIndex.clamp(0, _items.length - 1);
    } else if (widget.imageUrl.isNotEmpty) {
      _items = <PhotoViewerItem>[
        PhotoViewerItem(
          imageUrl: widget.imageUrl,
          fileName: widget.fileName,
          senderName: widget.senderName,
          sentAt: widget.sentAt,
          chatId: widget.chatId,
          messageId: widget.messageId,
          attachmentId: widget.attachmentId,
          onShowInChat: widget.onShowInChat,
          onQuickReply: widget.onQuickReply,
        ),
      ];
      _currentIndex = 0;
    } else {
      _items = <PhotoViewerItem>[];
      _currentIndex = 0;
    }
    _pageController = PageController(initialPage: _currentIndex);
    _loadStarStates();
  }

  @override
  void dispose() {
    _replyController.dispose();
    _pageController.dispose();
    for (final ctrl in _zoomControllers.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  TransformationController _zoomControllerFor(int index) {
    return _zoomControllers.putIfAbsent(index, () {
      final ctrl = TransformationController();
      ctrl.addListener(() {
        if (!mounted || index != _currentIndex) {
          return;
        }
        final zoomed = ctrl.value.getMaxScaleOnAxis() > 1.05;
        if (zoomed != _isZoomed) {
          setState(() => _isZoomed = zoomed);
        }
      });
      return ctrl;
    });
  }

  Future<void> _loadStarStates() async {
    final ids = await LocalPreferences.loadStarredIds();
    if (mounted) {
      setState(() => _starredIds = ids);
    }
  }

  void _showSnack(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  void _goToPage(int index) {
    if (index < 0 || index >= _items.length || index == _currentIndex) {
      return;
    }
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _download() async {
    if (_busy || _items.isEmpty) {
      return;
    }
    final item = _current;
    setState(() => _busy = true);
    final ok = await downloadMediaFile(
      url: item.imageUrl,
      fileName: item.fileName.isEmpty ? 'photo.jpg' : item.fileName,
    );
    if (mounted) {
      setState(() => _busy = false);
      _showSnack(
        ok ? AppStrings.downloadStarted : AppStrings.downloadUnavailable,
      );
    }
  }

  Future<void> _forwardInApp({
    Uint8List? overrideBytes,
    String? overrideCaption,
  }) async {
    if (_items.isEmpty) {
      return;
    }
    final item = _current;
    final targetChatId = await pickForwardTargetChat(
      context,
      ref,
      title: 'Forward to',
    );
    if (targetChatId == null || !mounted) {
      return;
    }

    setState(() => _busy = true);
    try {
      final bytes =
          overrideBytes ?? await fetchImageBytesFromUrl(item.imageUrl);
      if (bytes == null || bytes.isEmpty) {
        _showSnack(AppStrings.actionFailed);
        return;
      }
      final lower = item.fileName.toLowerCase();
      final mime = lower.endsWith('.png') ? 'image/png' : 'image/jpeg';
      await ref.read(messagesProvider(targetChatId).notifier).sendImage(
            bytes: bytes,
            fileName: item.fileName.isEmpty ? 'photo.jpg' : item.fileName,
            mimeType: mime,
            caption: overrideCaption ?? '',
          );
      ref.invalidate(storageProvider);
      await ref.read(chatsProvider.notifier).refresh();
      _showSnack('Forwarded photo.');
    } catch (_) {
      _showSnack(AppStrings.actionFailed);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _editAndSend() async {
    if (_items.isEmpty) {
      return;
    }
    final item = _current;
    final turns = _currentQuarterTurns;
    setState(() => _busy = true);
    final bytes = await fetchImageBytesFromUrl(item.imageUrl);
    if (!mounted) {
      return;
    }
    setState(() => _busy = false);
    if (bytes == null) {
      _showSnack(AppStrings.actionFailed);
      return;
    }

    final lower = item.fileName.toLowerCase();
    final mime = lower.endsWith('.png') ? 'image/png' : 'image/jpeg';
    final edited = await Navigator.of(context).push<List<PendingPhotoItem>>(
      MaterialPageRoute<List<PendingPhotoItem>>(
        builder: (_) => PhotoSendPreviewScreen(
          initialPhotos: [
            PendingPhotoItem(
              bytes: bytes,
              fileName: item.fileName.isEmpty ? 'photo.jpg' : item.fileName,
              mimeType: mime,
              quarterTurns: turns,
            ),
          ],
          recipientName:
              item.senderName.isEmpty ? 'Forward' : item.senderName,
        ),
      ),
    );
    if (edited == null || edited.isEmpty || !mounted) {
      return;
    }

    final chatId = item.chatId ?? widget.chatId;
    if (chatId != null && chatId.isNotEmpty) {
      setState(() => _busy = true);
      try {
        for (final photo in edited) {
          await ref.read(messagesProvider(chatId).notifier).sendImage(
                bytes: photo.bytes,
                fileName: photo.fileName,
                mimeType: photo.mimeType,
                caption: photo.caption,
              );
        }
        ref.invalidate(storageProvider);
        if (mounted) {
          Navigator.pop(context, _changed);
        }
      } catch (_) {
        _showSnack(AppStrings.actionFailed);
      } finally {
        if (mounted) {
          setState(() => _busy = false);
        }
      }
    } else {
      await _forwardInApp(
        overrideBytes: edited.first.bytes,
        overrideCaption: edited.first.caption,
      );
    }
  }

  Future<void> _shareExternally() async {
    if (_items.isEmpty) {
      return;
    }
    final item = _current;
    setState(() => _busy = true);
    final ok = await shareImageExternally(
      url: item.imageUrl,
      fileName: item.fileName.isEmpty ? 'photo.jpg' : item.fileName,
    );
    if (!mounted) {
      return;
    }
    setState(() => _busy = false);
    if (!ok) {
      _showSnack(
        'External share sheet is unavailable in this browser. Use Download to save and share.',
      );
    }
  }

  Future<void> _toggleStar() async {
    if (_items.isEmpty) {
      return;
    }
    final key = _starKeyFor(_current);
    final ids = await LocalPreferences.loadStarredIds();
    final next = !ids.contains(key);
    if (next) {
      ids.add(key);
    } else {
      ids.remove(key);
    }
    await LocalPreferences.saveStarredIds(ids);
    if (mounted) {
      setState(() => _starredIds = ids);
      _showSnack(next ? 'Added to starred.' : 'Removed from starred.');
    }
  }

  void _showInChat() {
    if (_items.isEmpty) {
      Navigator.pop(context, _changed);
      return;
    }
    final item = _current;
    if (item.onShowInChat != null) {
      Navigator.pop(context, _changed);
      item.onShowInChat!.call();
      return;
    }
    final chatId = item.chatId ?? widget.chatId;
    if (chatId != null && chatId.isNotEmpty) {
      Navigator.pop(context, _changed);
      context.push(
        RouteNames.chat.replaceFirst(':id', Uri.encodeComponent(chatId)),
      );
      return;
    }
    Navigator.pop(context, _changed);
  }

  Future<void> _confirmDeleteForMe() async {
    if (_items.isEmpty) {
      return;
    }
    final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Delete photo?'),
            content: const Text(
              'This photo will be deleted from your chat history.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text(AppStrings.cancel),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.error,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(110, 40),
                ),
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Delete for me'),
              ),
            ],
          ),
        ) ??
        false;

    if (!confirmed || !mounted) {
      return;
    }

    final item = _current;
    final chatId = item.chatId ?? widget.chatId;
    if (chatId != null && chatId.isNotEmpty) {
      await ref.read(chatCleanupProvider.notifier).hideMessageForMe(
            chatId,
            messageId: item.messageId,
            attachmentId: item.attachmentId,
          );
      ref.invalidate(storageProvider);
    }

    if (!mounted) {
      return;
    }
    _changed = true;
    if (_items.length <= 1) {
      Navigator.pop(context, true);
      return;
    }

    setState(() {
      _items.removeAt(_currentIndex);
      if (_currentIndex >= _items.length) {
        _currentIndex = _items.length - 1;
      }
      _quarterTurns.clear();
      _pageController.jumpToPage(_currentIndex);
    });
  }

  String _formatDateTime(DateTime? dt) {
    if (dt == null) {
      return '';
    }
    final local = dt.toLocal();
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '${local.day} ${months[local.month - 1]}, $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) {
      return const Scaffold(backgroundColor: Colors.black);
    }

    final item = _current;
    final timeLabel = _formatDateTime(item.sentAt);
    final titleText = item.senderName.trim().isNotEmpty
        ? item.senderName.trim()
        : (item.fileName.isNotEmpty ? item.fileName : 'Photo');
    final countLabel =
        _items.length > 1 ? '${_currentIndex + 1} / ${_items.length}' : '';
    final subtitleText = [
      if (timeLabel.isNotEmpty) timeLabel,
      if (countLabel.isNotEmpty) countLabel,
    ].join('  •  ');
    final isStarred = _isCurrentStarred;
    final quickReply = item.onQuickReply ?? widget.onQuickReply;

    return PopScope(
      canPop: !_changed,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _changed && mounted) {
          Navigator.pop(context, true);
        }
      },
      child: Focus(
        autofocus: true,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent) {
            if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
              _goToPage(_currentIndex + 1);
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
              _goToPage(_currentIndex - 1);
              return KeyEventResult.handled;
            }
          }
          return KeyEventResult.ignored;
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black87,
            foregroundColor: Colors.white,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: () => Navigator.pop(context, _changed),
            ),
            titleSpacing: 0,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  titleText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (subtitleText.isNotEmpty)
                  Text(
                    subtitleText,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 12,
                    ),
                  ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Translate text in photo',
                onPressed: _busy
                    ? null
                    : () => showPhotoTranslationSheet(
                          context,
                          ref: ref,
                          imageUrl: _current.imageUrl,
                          conversationId: _current.chatId,
                          cacheKey: _current.attachmentId ??
                              _current.messageId ??
                              _current.imageUrl.hashCode.toString(),
                        ),
                icon: const Icon(Icons.translate),
              ),
              IconButton(
                tooltip: AppStrings.download,
                onPressed: _busy ? null : _download,
                icon: const Icon(Icons.download_outlined),
              ),
              IconButton(
                tooltip: 'Forward',
                onPressed: _busy ? null : () => _forwardInApp(),
                icon: const Icon(Icons.shortcut),
              ),
              PopupMenuButton<_ViewerMenuAction>(
                tooltip: 'More options',
                onSelected: (action) {
                  switch (action) {
                    case _ViewerMenuAction.edit:
                      _editAndSend();
                    case _ViewerMenuAction.share:
                      _shareExternally();
                    case _ViewerMenuAction.star:
                      _toggleStar();
                    case _ViewerMenuAction.showInChat:
                      _showInChat();
                    case _ViewerMenuAction.rotate:
                      setState(() {
                        _quarterTurns[_currentIndex] =
                            (_currentQuarterTurns + 1) % 4;
                      });
                    case _ViewerMenuAction.delete:
                      _confirmDeleteForMe();
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: _ViewerMenuAction.edit,
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.edit_outlined),
                      title: Text('Edit'),
                    ),
                  ),
                  const PopupMenuItem(
                    value: _ViewerMenuAction.share,
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.share_outlined),
                      title: Text('Share'),
                    ),
                  ),
                  PopupMenuItem(
                    value: _ViewerMenuAction.star,
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        isStarred ? Icons.star : Icons.star_border,
                        color: isStarred ? AppColors.star : null,
                      ),
                      title: Text(isStarred ? 'Unstar' : 'Star'),
                    ),
                  ),
                  const PopupMenuItem(
                    value: _ViewerMenuAction.showInChat,
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.chat_outlined),
                      title: Text('Show in chat'),
                    ),
                  ),
                  const PopupMenuItem(
                    value: _ViewerMenuAction.rotate,
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.rotate_right),
                      title: Text('Rotate'),
                    ),
                  ),
                  const PopupMenuDivider(),
                  const PopupMenuItem(
                    value: _ViewerMenuAction.delete,
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.delete_outline, color: AppColors.error),
                      title: Text(
                        'Delete',
                        style: TextStyle(color: AppColors.error),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          body: Stack(
            children: [
              Column(
                children: [
                  Expanded(
                    child: Stack(
                      children: [
                        ScrollConfiguration(
                          behavior: const _ViewerScrollBehavior(),
                          child: PageView.builder(
                            controller: _pageController,
                            physics: _isZoomed
                                ? const NeverScrollableScrollPhysics()
                                : const BouncingScrollPhysics(),
                            itemCount: _items.length,
                            onPageChanged: (index) {
                              setState(() {
                                _currentIndex = index;
                                _isZoomed = _zoomControllerFor(index)
                                        .value
                                        .getMaxScaleOnAxis() >
                                    1.05;
                              });
                            },
                            itemBuilder: (context, index) {
                              final pageItem = _items[index];
                              final provider =
                                  AppAvatar.imageProviderFor(pageItem.imageUrl);
                              if (provider == null) {
                                return const Center(
                                  child: Icon(
                                    Icons.broken_image_outlined,
                                    color: Colors.white54,
                                    size: 56,
                                  ),
                                );
                              }
                              return InteractiveViewer(
                                transformationController:
                                    _zoomControllerFor(index),
                                minScale: 1.0,
                                maxScale: 4.0,
                                child: Center(
                                  child: RotatedBox(
                                    quarterTurns: _quarterTurns[index] ?? 0,
                                    child: Image(
                                      image: provider,
                                      fit: BoxFit.contain,
                                      errorBuilder: (_, _, _) => const Icon(
                                        Icons.broken_image_outlined,
                                        color: Colors.white54,
                                        size: 56,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        if (_items.length > 1 && _currentIndex > 0)
                          Positioned(
                            left: 8,
                            top: 0,
                            bottom: 0,
                            child: Center(
                              child: IconButton(
                                tooltip: 'Previous photo',
                                onPressed: () => _goToPage(_currentIndex - 1),
                                icon: const Icon(
                                  Icons.chevron_left,
                                  color: Colors.white,
                                  size: 28,
                                ),
                                style: IconButton.styleFrom(
                                  backgroundColor: Colors.black45,
                                ),
                              ),
                            ),
                          ),
                        if (_items.length > 1 &&
                            _currentIndex < _items.length - 1)
                          Positioned(
                            right: 8,
                            top: 0,
                            bottom: 0,
                            child: Center(
                              child: IconButton(
                                tooltip: 'Next photo',
                                onPressed: () => _goToPage(_currentIndex + 1),
                                icon: const Icon(
                                  Icons.chevron_right,
                                  color: Colors.white,
                                  size: 28,
                                ),
                                style: IconButton.styleFrom(
                                  backgroundColor: Colors.black45,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (_items.length > 1)
                    SizedBox(
                      height: 62,
                      child: ListView.separated(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        scrollDirection: Axis.horizontal,
                        itemCount: _items.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 6),
                        itemBuilder: (context, index) {
                          final thumbProvider = AppAvatar.imageProviderFor(
                            _items[index].imageUrl,
                          );
                          final selected = index == _currentIndex;
                          return GestureDetector(
                            onTap: () => _goToPage(index),
                            child: Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: selected
                                      ? AppColors.accent
                                      : Colors.white24,
                                  width: selected ? 2.5 : 1,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: thumbProvider == null
                                  ? const ColoredBox(color: Colors.white12)
                                  : Image(
                                      image: thumbProvider,
                                      fit: BoxFit.cover,
                                    ),
                            ),
                          );
                        },
                      ),
                    ),
                  if (quickReply != null)
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white12,
                            borderRadius: BorderRadius.circular(24),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _replyController,
                                  style: const TextStyle(color: Colors.white),
                                  decoration: const InputDecoration(
                                    hintText: AppStrings.reply,
                                    hintStyle: TextStyle(color: Colors.white60),
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    filled: false,
                                  ),
                                  onSubmitted: (text) {
                                    final clean = text.trim();
                                    if (clean.isEmpty) {
                                      return;
                                    }
                                    Navigator.pop(context, _changed);
                                    quickReply(clean);
                                  },
                                ),
                              ),
                              for (final reaction in const ['❤️', '🙏', '👍'])
                                IconButton(
                                  onPressed: () {
                                    Navigator.pop(context, _changed);
                                    quickReply(reaction);
                                  },
                                  icon: Text(
                                    reaction,
                                    style: const TextStyle(fontSize: 18),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (_busy)
                const Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: LinearProgressIndicator(),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
