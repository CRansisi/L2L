import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../data/l2l_repository.dart';
import '../../providers/backend_providers.dart';
import '../../providers/chats_provider.dart';
import '../../shared/widgets/app_avatar.dart';

/// WhatsApp-style group invite preview and confirmation screen for `/join/:token`.
class JoinGroupScreen extends ConsumerStatefulWidget {
  const JoinGroupScreen({required this.token, super.key});

  final String token;

  @override
  ConsumerState<JoinGroupScreen> createState() => _JoinGroupScreenState();
}

class _JoinGroupScreenState extends ConsumerState<JoinGroupScreen> {
  GroupInvitePreview? _preview;
  bool _loading = true;
  bool _joining = false;
  bool _canRetry = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadPreview();
  }

  @override
  void didUpdateWidget(covariant JoinGroupScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.token != widget.token) {
      _preview = null;
      _joining = false;
      _loadPreview();
    }
  }

  void _clearPendingTokenIfMatching() {
    if (ref.read(pendingInviteTokenProvider) == widget.token) {
      ref.read(pendingInviteTokenProvider.notifier).state = null;
    }
  }

  void _exitToHome() {
    _clearPendingTokenIfMatching();
    context.go(RouteNames.home);
  }

  ({String message, bool canRetry}) _mapError(
    Object error, {
    required bool isJoinAction,
  }) {
    if (error is PostgrestException) {
      final text = '${error.code ?? ''} ${error.message}'.toLowerCase();
      if (error.code == 'PGRST202' ||
          error.code == '42883' ||
          text.contains('get_group_invite_info') ||
          text.contains('join_group_by_invite')) {
        return (message: AppStrings.migrationNeeded, canRetry: false);
      }
      if (text.contains('invite_invalid_or_revoked') ||
          text.contains('not_a_group')) {
        return (message: AppStrings.inviteInvalidOrExpired, canRetry: false);
      }
      if (text.contains('too_many_members')) {
        return (message: AppStrings.groupFullError, canRetry: false);
      }
    }
    return (
      message: isJoinAction ? AppStrings.actionFailed : AppStrings.inviteLoadFailed,
      canRetry: !isJoinAction,
    );
  }

  Future<void> _loadPreview() async {
    final cleanToken = L2LRepository.extractInviteToken(widget.token);
    if (cleanToken == null || widget.token.trim() != cleanToken) {
      if (mounted) {
        setState(() {
          _loading = false;
          _canRetry = false;
          _errorMessage = AppStrings.inviteInvalidOrExpired;
        });
      }
      return;
    }
    final repo = ref.read(repositoryProvider);
    if (repo == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _canRetry = true;
          _errorMessage = AppStrings.inviteLoadFailed;
        });
      }
      return;
    }
    setState(() {
      _loading = true;
      _canRetry = false;
      _errorMessage = null;
    });
    try {
      final info = await repo.getGroupInviteInfo(cleanToken);
      if (!mounted) {
        return;
      }
      setState(() {
        _preview = info;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      final mapped = _mapError(error, isJoinAction: false);
      setState(() {
        _loading = false;
        _canRetry = mapped.canRetry;
        _errorMessage = mapped.message;
      });
    }
  }

  Future<void> _join() async {
    final repo = ref.read(repositoryProvider);
    if (repo == null || _joining) {
      return;
    }
    setState(() => _joining = true);
    try {
      final conversationId = await repo.joinGroupByInvite(widget.token.trim());
      ref.invalidate(groupMembersProvider(conversationId));
      ref.invalidate(messagesProvider(conversationId));
      await ref.read(chatsProvider.notifier).refresh();
      if (!mounted) {
        return;
      }
      _clearPendingTokenIfMatching();
      context.go(
        RouteNames.chat.replaceFirst(':id', Uri.encodeComponent(conversationId)),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _joining = false);
      final mapped = _mapError(error, isJoinAction: true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(mapped.message)),
      );
    }
  }

  void _openExistingChat(String conversationId) {
    _clearPendingTokenIfMatching();
    context.go(
      RouteNames.chat.replaceFirst(':id', Uri.encodeComponent(conversationId)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final preview = _preview;

    return Scaffold(
      backgroundColor: AppColors.mainSurface,
      appBar: AppBar(
        title: const Text(AppStrings.groupInviteTitle),
        leading: IconButton(
          tooltip: AppStrings.goHome,
          onPressed: _exitToHome,
          icon: const Icon(Icons.close),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: _loading
                ? const CircularProgressIndicator()
                : preview == null
                    ? Card(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CircleAvatar(
                                radius: 32,
                                backgroundColor: colorScheme.errorContainer,
                                child: Icon(
                                  Icons.link_off,
                                  size: 32,
                                  color: colorScheme.onErrorContainer,
                                ),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                AppStrings.inviteUnavailableTitle,
                                style: Theme.of(context).textTheme.titleLarge,
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                _errorMessage ?? AppStrings.inviteInvalidOrExpired,
                                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 20),
                              if (_canRetry) ...[
                                Row(
                                  children: [
                                    Expanded(
                                      child: OutlinedButton(
                                        onPressed: _exitToHome,
                                        child: const Text(AppStrings.goHome),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: FilledButton(
                                        onPressed: _loadPreview,
                                        child: const Text(AppStrings.retry),
                                      ),
                                    ),
                                  ],
                                ),
                              ] else
                                FilledButton(
                                  onPressed: _exitToHome,
                                  child: const Text(AppStrings.goHome),
                                ),
                            ],
                          ),
                        ),
                      )
                    : Card(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AppAvatar(
                                name: preview.name,
                                photoPath: preview.avatarUrl,
                                radius: 44,
                                isGroup: true,
                              ),
                              const SizedBox(height: 16),
                              Text(
                                preview.name.isEmpty
                                    ? AppStrings.groupInfo
                                    : preview.name,
                                style: Theme.of(context).textTheme.headlineSmall,
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '${preview.memberCount} ${preview.memberCount == 1 ? 'member' : 'members'}',
                                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                              ),
                              if (preview.memberPreviews.isNotEmpty) ...[
                                const SizedBox(height: 12),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    for (var i = 0;
                                        i < preview.memberPreviews.length;
                                        i++)
                                      Transform.translate(
                                        offset: Offset(-8.0 * i, 0),
                                        child: Container(
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .surface,
                                              width: 2,
                                            ),
                                          ),
                                          child: AppAvatar(
                                            name: preview.memberPreviews[i].name,
                                            photoPath: preview
                                                .memberPreviews[i].avatarUrl,
                                            radius: 16,
                                          ),
                                        ),
                                      ),
                                    if (preview.memberCount >
                                        preview.memberPreviews.length)
                                      Transform.translate(
                                        offset: Offset(
                                          -8.0 * preview.memberPreviews.length,
                                          0,
                                        ),
                                        child: CircleAvatar(
                                          radius: 16,
                                          backgroundColor: colorScheme
                                              .surfaceContainerHighest,
                                          child: Text(
                                            '+${preview.memberCount - preview.memberPreviews.length}',
                                            style: Theme.of(context)
                                                .textTheme
                                                .labelSmall
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w600,
                                                ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                              if (preview.description != null &&
                                  preview.description!.trim().isNotEmpty) ...[
                                const SizedBox(height: 12),
                                Text(
                                  preview.description!.trim(),
                                  style: Theme.of(context).textTheme.bodyMedium,
                                  textAlign: TextAlign.center,
                                ),
                              ],
                              if (preview.isMember) ...[
                                const SizedBox(height: 16),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.secondarySurface,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Text(
                                    AppStrings.alreadyInGroup,
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 24),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: _joining ? null : _exitToHome,
                                      child: const Text(AppStrings.cancel),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: preview.isMember
                                        ? FilledButton(
                                            onPressed: () => _openExistingChat(
                                              preview.conversationId,
                                            ),
                                            child: const Text(AppStrings.openChat),
                                          )
                                        : FilledButton(
                                            onPressed: _joining ? null : _join,
                                            child: _joining
                                                ? const SizedBox(
                                                    width: 18,
                                                    height: 18,
                                                    child:
                                                        CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                    ),
                                                  )
                                                : const Text(AppStrings.joinGroup),
                                          ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
          ),
        ),
      ),
    );
  }
}
