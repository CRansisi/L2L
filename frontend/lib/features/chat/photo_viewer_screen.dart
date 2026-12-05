import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;

import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/external_share_service.dart';
import '../../core/utils/file_download_service.dart';
import '../../core/utils/local_preferences.dart';
import '../../providers/backend_providers.dart';
import '../../providers/chats_provider.dart';
import '../../providers/contacts_provider.dart';
import '../../providers/storage_provider.dart';
import '../../shared/widgets/app_avatar.dart';
import 'photo_send_preview_screen.dart';

enum _ViewerMenuAction {
  edit,
  share,
  star,
  showInChat,
  rotate,
  delete,
}

/// Full-screen photo viewer (matching Images 3 & 4):
/// - AppBar: back, sender name + timestamp, Download, Forward (in-app), 3-dots
/// - 3-dots: Edit, Share (OS/browser sharing apps), Star, Show in chat, Rotate, Delete
class PhotoViewerScreen extends ConsumerStatefulWidget {
  const PhotoViewerScreen({
    required this.imageUrl,
    required this.fileName,
    this.senderName = '',
    this.sentAt,
    this.chatId,
    this.messageId,
    this.attachmentId,
    this.onShowInChat,
    this.onQuickReply,
    super.key,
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

  @override
  ConsumerState<PhotoViewerScreen> createState() => _PhotoViewerScreenState();
}

class _PhotoViewerScreenState extends ConsumerState<PhotoViewerScreen> {
  final _replyController = TextEditingController();
  int _quarterTurns = 0;
  bool _isStarred = false;
  bool _busy = false;

  String get _starKey =>
      widget.messageId ?? widget.attachmentId ?? widget.imageUrl;

  @override
  void initState() {
    super.initState();
    _loadStarState();
  }

  @override
  void dispose() {
    _replyController.dispose();
    super.dispose();
  }

  Future<void> _loadStarState() async {
    final ids = await LocalPreferences.loadStarredIds();
    if (mounted) {
      setState(() => _isStarred = ids.contains(_starKey));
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

  Future<Uint8List?> _loadImageBytes() async {
    final trimmed = widget.imageUrl.trim();
    if (trimmed.startsWith('data:')) {
      final comma = trimmed.indexOf(',');
      if (comma == -1) {
        return null;
      }
      return base64Decode(trimmed.substring(comma + 1));
    }
    try {
      final res = await http.get(Uri.parse(trimmed));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return res.bodyBytes;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _download() async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    final ok = await downloadMediaFile(
      url: widget.imageUrl,
      fileName: widget.fileName.isEmpty ? 'photo.jpg' : widget.fileName,
    );
    if (mounted) {
      setState(() => _busy = false);
      _showSnack(
        ok ? AppStrings.downloadStarted : AppStrings.downloadUnavailable,
      );
    }
  }

  Future<String?> _pickTargetChat({required String title}) async {
    final chats = ref.read(chatsProvider);
    final contacts = ref.read(contactsProvider);
    return showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
              child: Text(
                title,
                style: Theme.of(sheetContext).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
            if (chats.isEmpty && contacts.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text(AppStrings.noChats),
              )
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final chat in chats)
                      ListTile(
                        leading: AppAvatar(
                          name: chat.name,
                          photoPath: chat.photoPath,
                          radius: 20,
                          isGroup: chat.isGroup,
                        ),
                        title: Text(chat.name),
                        subtitle: Text(
                          chat.isGroup
                              ? AppStrings.groupChatSubtitle
                              : AppStrings.directChatSubtitle,
                        ),
                        onTap: () => Navigator.pop(sheetContext, chat.id),
                      ),
                    for (final contact in contacts)
                      if (!chats.any((c) => c.otherUserId == contact.id))
                        ListTile(
                          leading: AppAvatar(
                            name: contact.name,
                            photoPath: contact.photoPath,
                            radius: 20,
                          ),
                          title: Text(contact.name),
                          onTap: () async {
                            final repo = ref.read(repositoryProvider);
                            if (repo == null) {
                              return;
                            }
                            final id = await repo.createDirect(contact.id);
                            if (sheetContext.mounted) {
                              Navigator.pop(sheetContext, id);
                            }
                          },
                        ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _forwardInApp({
    Uint8List? overrideBytes,
    String? overrideCaption,
  }) async {
    final targetChatId = await _pickTargetChat(title: 'Forward to');
    if (targetChatId == null || !mounted) {
      return;
    }

    setState(() => _busy = true);
    try {
      final bytes = overrideBytes ?? await _loadImageBytes();
      if (bytes == null || bytes.isEmpty) {
        _showSnack(AppStrings.actionFailed);
        return;
      }
      final lower = widget.fileName.toLowerCase();
      final mime = lower.endsWith('.png') ? 'image/png' : 'image/jpeg';
      await ref.read(messagesProvider(targetChatId).notifier).sendImage(
            bytes: bytes,
            fileName: widget.fileName.isEmpty ? 'photo.jpg' : widget.fileName,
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
    setState(() => _busy = true);
    final bytes = await _loadImageBytes();
    if (!mounted) {
      return;
    }
    setState(() => _busy = false);
    if (bytes == null) {
      _showSnack(AppStrings.actionFailed);
      return;
    }

    final lower = widget.fileName.toLowerCase();
    final mime = lower.endsWith('.png') ? 'image/png' : 'image/jpeg';
    final edited = await Navigator.of(context).push<List<PendingPhotoItem>>(
      MaterialPageRoute<List<PendingPhotoItem>>(
        builder: (_) => PhotoSendPreviewScreen(
          initialPhotos: [
            PendingPhotoItem(
              bytes: bytes,
              fileName: widget.fileName.isEmpty ? 'photo.jpg' : widget.fileName,
              mimeType: mime,
              quarterTurns: _quarterTurns,
            ),
          ],
          recipientName: widget.senderName.isEmpty ? 'Forward' : widget.senderName,
        ),
      ),
    );
    if (edited == null || edited.isEmpty || !mounted) {
      return;
    }

    if (widget.chatId != null && widget.chatId!.isNotEmpty) {
      setState(() => _busy = true);
      try {
        for (final item in edited) {
          await ref.read(messagesProvider(widget.chatId!).notifier).sendImage(
                bytes: item.bytes,
                fileName: item.fileName,
                mimeType: item.mimeType,
                caption: item.caption,
              );
        }
        ref.invalidate(storageProvider);
        if (mounted) {
          Navigator.pop(context);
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
    setState(() => _busy = true);
    final ok = await shareImageExternally(
      url: widget.imageUrl,
      fileName: widget.fileName.isEmpty ? 'photo.jpg' : widget.fileName,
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
    final ids = await LocalPreferences.loadStarredIds();
    final next = !_isStarred;
    if (next) {
      ids.add(_starKey);
    } else {
      ids.remove(_starKey);
    }
    await LocalPreferences.saveStarredIds(ids);
    if (mounted) {
      setState(() => _isStarred = next);
      _showSnack(next ? 'Added to starred.' : 'Removed from starred.');
    }
  }

  void _showInChat() {
    if (widget.onShowInChat != null) {
      Navigator.pop(context);
      widget.onShowInChat!.call();
      return;
    }
    final chatId = widget.chatId;
    if (chatId != null && chatId.isNotEmpty) {
      Navigator.pop(context);
      context.push(
        RouteNames.chat.replaceFirst(':id', Uri.encodeComponent(chatId)),
      );
      return;
    }
    Navigator.pop(context);
  }

  Future<void> _confirmDeleteForMe() async {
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

    final chatId = widget.chatId;
    if (chatId != null && chatId.isNotEmpty) {
      await ref.read(chatCleanupProvider.notifier).hideMessageForMe(
            chatId,
            messageId: widget.messageId,
            attachmentId: widget.attachmentId,
          );
      ref.invalidate(storageProvider);
    }
    if (mounted) {
      Navigator.pop(context, true);
    }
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
    final provider = AppAvatar.imageProviderFor(widget.imageUrl);
    final timeLabel = _formatDateTime(widget.sentAt);
    final titleText = widget.senderName.trim().isNotEmpty
        ? widget.senderName.trim()
        : (widget.fileName.isNotEmpty ? widget.fileName : 'Photo');

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black87,
        foregroundColor: Colors.white,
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
            if (timeLabel.isNotEmpty)
              Text(
                timeLabel,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                ),
              ),
          ],
        ),
        actions: [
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
                  setState(() => _quarterTurns = (_quarterTurns + 1) % 4);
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
                    _isStarred ? Icons.star : Icons.star_border,
                    color: _isStarred ? AppColors.star : null,
                  ),
                  title: Text(_isStarred ? 'Unstar' : 'Star'),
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
                child: provider == null
                    ? const Center(
                        child: Icon(
                          Icons.broken_image_outlined,
                          color: Colors.white54,
                          size: 56,
                        ),
                      )
                    : InteractiveViewer(
                        child: Center(
                          child: RotatedBox(
                            quarterTurns: _quarterTurns,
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
                      ),
              ),
              if (widget.onQuickReply != null)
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
                                Navigator.pop(context);
                                widget.onQuickReply!.call(clean);
                              },
                            ),
                          ),
                          for (final reaction in const ['❤️', '🙏', '👍'])
                            IconButton(
                              onPressed: () {
                                Navigator.pop(context);
                                widget.onQuickReply!.call(reaction);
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
    );
  }
}
