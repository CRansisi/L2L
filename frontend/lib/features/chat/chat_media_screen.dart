import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/file_download_service.dart';
import '../../data/l2l_repository.dart';
import '../../models/chat.dart';
import '../../models/chat_storage_info.dart';
import '../../providers/backend_providers.dart';
import '../../providers/chats_provider.dart';
import '../../shared/widgets/app_avatar.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/highlight_tab_bar.dart';

enum _MediaTab { photos, links, voice }

/// Media browser for a chat with top tabs for Photos, Links, and Voice.
class ChatMediaScreen extends ConsumerStatefulWidget {
  const ChatMediaScreen({required this.chatId, super.key});

  final String chatId;

  @override
  ConsumerState<ChatMediaScreen> createState() => _ChatMediaScreenState();
}

class _ChatMediaScreenState extends ConsumerState<ChatMediaScreen> {
  _MediaTab _selectedTab = _MediaTab.photos;
  List<ChatStorageItem> _photos = const [];
  List<ChatStorageItem> _voiceItems = const [];
  List<ChatLinkItem> _links = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = ref.read(repositoryProvider);
    final chats = ref.read(chatsProvider);
    final chat = chats.where((c) => c.id == widget.chatId).firstOrNull;
    if (repo == null || !repo.isSignedIn) {
      if (mounted) {
        setState(() => _loading = false);
      }
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final cleanup = ref.read(chatCleanupProvider);
      final storageFuture = repo.fetchChatStorage(
        chat ?? Chat(id: widget.chatId, name: ''),
        clearedUpToSequence: cleanup.cutoffFor(widget.chatId),
        clearedCategories: cleanup.categoriesFor(widget.chatId),
        clearedItemIds: cleanup.itemsFor(widget.chatId),
      );
      final linksFuture = repo.fetchChatLinks(
        widget.chatId,
        clearedUpToSequence: cleanup.cutoffFor(widget.chatId),
        hideMessages:
            cleanup.categoriesFor(widget.chatId).contains(StorageCategory.messages),
      );

      final results = await Future.wait([storageFuture, linksFuture]);
      final storage = results[0] as ChatStorageInfo;
      final links = results[1] as List<ChatLinkItem>;

      if (!mounted) {
        return;
      }
      setState(() {
        _photos = storage.imageItems;
        _voiceItems = storage.voiceItems;
        _links = links;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = AppStrings.actionFailed;
        });
      }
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

  void _previewPhoto(ChatStorageItem item) {
    final provider = AppAvatar.imageProviderFor(item.resolvedUrl);
    if (provider == null) {
      return;
    }
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(
          children: [
            InteractiveViewer(
              child: Center(
                child: Image(
                  image: provider,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Icon(
                    Icons.broken_image_outlined,
                    color: Colors.white70,
                    size: 48,
                  ),
                ),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (item.resolvedUrl != null)
                    IconButton(
                      tooltip: AppStrings.download,
                      onPressed: () async {
                        final ok = await downloadMediaFile(
                          url: item.resolvedUrl!,
                          fileName: item.title,
                        );
                        _showSnack(
                          ok
                              ? AppStrings.downloadStarted
                              : AppStrings.downloadUnavailable,
                        );
                      },
                      icon: const Icon(Icons.download_outlined,
                          color: Colors.white),
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black54,
                      ),
                    ),
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: AppStrings.cancel,
                    onPressed: () => Navigator.pop(dialogContext),
                    icon: const Icon(Icons.close, color: Colors.white),
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.black54,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime? dt) {
    if (dt == null) {
      return '';
    }
    final local = dt.toLocal();
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '${local.year}-$m-$d';
  }

  @override
  Widget build(BuildContext context) {
    final chats = ref.watch(chatsProvider);
    final chatName =
        chats.where((c) => c.id == widget.chatId).firstOrNull?.name ?? '';

    return Scaffold(
      backgroundColor: AppColors.mainSurface,
      appBar: AppBar(
        title: Text(
          chatName.isEmpty ? AppStrings.mediaLinksVoice : chatName,
        ),
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: const BoxDecoration(
              color: AppColors.secondarySurface,
              border: Border(bottom: BorderSide(color: AppColors.border)),
            ),
            child: HighlightTabBar<_MediaTab>(
              options: [
                HighlightTabOption<_MediaTab>(
                  value: _MediaTab.photos,
                  icon: Icons.photo_outlined,
                  label: '${AppStrings.photosTab} (${_photos.length})',
                ),
                HighlightTabOption<_MediaTab>(
                  value: _MediaTab.links,
                  icon: Icons.link_outlined,
                  label: '${AppStrings.linksTab} (${_links.length})',
                ),
                HighlightTabOption<_MediaTab>(
                  value: _MediaTab.voice,
                  icon: Icons.mic_none_outlined,
                  label: '${AppStrings.voiceTab} (${_voiceItems.length})',
                ),
              ],
              selected: _selectedTab,
              onChanged: (tab) => setState(() => _selectedTab = tab),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            EmptyState(
                              message: _error!,
                              icon: Icons.error_outline,
                            ),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: _load,
                              child: const Text(AppStrings.retry),
                            ),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: switch (_selectedTab) {
                          _MediaTab.photos => _buildPhotos(),
                          _MediaTab.links => _buildLinks(),
                          _MediaTab.voice => _buildVoice(),
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhotos() {
    if (_photos.isEmpty) {
      return ListView(
        children: const [
          SizedBox(
            height: 280,
            child: EmptyState(
              message: AppStrings.noSharedImages,
              icon: Icons.photo_library_outlined,
            ),
          ),
        ],
      );
    }

    return GridView.builder(
      padding: const EdgeInsets.all(16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
      ),
      itemCount: _photos.length,
      itemBuilder: (context, index) {
        final item = _photos[index];
        final provider = AppAvatar.imageProviderFor(item.resolvedUrl);
        return InkWell(
          onTap: provider != null ? () => _previewPhoto(item) : null,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.secondarySurface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: provider != null
                ? Image(
                    image: provider,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const Icon(
                      Icons.image_outlined,
                      color: AppColors.primaryDeep,
                    ),
                  )
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.image_outlined,
                        color: AppColors.primaryDeep,
                      ),
                      const SizedBox(height: 4),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                    ],
                  ),
          ),
        );
      },
    );
  }

  Widget _buildLinks() {
    if (_links.isEmpty) {
      return ListView(
        children: const [
          SizedBox(
            height: 280,
            child: EmptyState(
              message: AppStrings.noLinksShared,
              icon: Icons.link_off_outlined,
            ),
          ),
        ],
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: _links.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final link = _links[index];
        final dateText = _formatDate(link.createdAt);
        return Material(
          color: AppColors.mainSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: AppColors.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            leading: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: AppColors.secondarySurface,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.link, color: AppColors.primary),
            ),
            title: Text(
              link.url,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.primaryDeep,
                fontWeight: FontWeight.w600,
                decoration: TextDecoration.underline,
              ),
            ),
            subtitle: Text(
              dateText.isEmpty
                  ? link.messageText
                  : '$dateText • ${link.messageText}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: IconButton(
              tooltip: 'Copy link',
              icon: const Icon(Icons.copy_outlined, size: 20),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: link.url));
                _showSnack(AppStrings.linkCopied);
              },
            ),
            onTap: () async {
              await Clipboard.setData(ClipboardData(text: link.url));
              _showSnack(AppStrings.linkCopied);
            },
          ),
        );
      },
    );
  }

  Widget _buildVoice() {
    if (_voiceItems.isEmpty) {
      return ListView(
        children: const [
          SizedBox(
            height: 280,
            child: EmptyState(
              message: AppStrings.noVoiceMessages,
              icon: Icons.mic_none_outlined,
            ),
          ),
        ],
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: _voiceItems.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final item = _voiceItems[index];
        final dateText = _formatDate(item.createdAt);
        final sizeText = ChatStorageInfo.formatBytes(item.bytes);
        return Material(
          color: AppColors.mainSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: AppColors.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            leading: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: AppColors.secondarySurface,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.graphic_eq, color: AppColors.primary),
            ),
            title: Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              dateText.isEmpty ? sizeText : '$sizeText • $dateText',
            ),
            trailing: item.resolvedUrl == null
                ? null
                : IconButton(
                    tooltip: AppStrings.download,
                    icon: const Icon(Icons.download_outlined),
                    onPressed: () async {
                      final ok = await downloadMediaFile(
                        url: item.resolvedUrl!,
                        fileName: item.title,
                      );
                      _showSnack(
                        ok
                            ? AppStrings.downloadStarted
                            : AppStrings.downloadUnavailable,
                      );
                    },
                  ),
          ),
        );
      },
    );
  }
}
