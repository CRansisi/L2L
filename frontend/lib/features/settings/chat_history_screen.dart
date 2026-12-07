import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_colors.dart';
import '../../models/app_settings.dart';
import '../../providers/chats_provider.dart';
import '../../providers/settings_provider.dart';
import '../../shared/widgets/switch_tile.dart';

class ChatHistoryScreen extends ConsumerWidget {
  const ChatHistoryScreen({super.key});

  Future<void> _confirmClearAll(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text(AppStrings.clearAllChats),
            content: const Text(AppStrings.clearAllChatsWarning),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text(AppStrings.cancel),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.error,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(88, 42),
                ),
                onPressed: () => Navigator.pop(context, true),
                child: const Text(AppStrings.clear),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) {
      return;
    }
    await ref.read(chatsProvider.notifier).clearAll();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(AppStrings.chatsCleared)),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final chats = ref.watch(chatsProvider);
    final notifier = ref.read(settingsProvider.notifier);

    return Scaffold(
      backgroundColor: AppColors.mainSurface,
      appBar: AppBar(title: const Text(AppStrings.chatHistory)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _SectionCard(
            title: AppStrings.fontSize,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth >= 360) {
                      return Row(
                        children: [
                          for (var i = 0;
                              i < MessageFontSize.values.length;
                              i++) ...[
                            if (i > 0) const SizedBox(width: 8),
                            Expanded(
                              child: _FontSizeButton(
                                option: MessageFontSize.values[i],
                                selected: settings.fontSize ==
                                    MessageFontSize.values[i],
                                onTap: () => notifier.update(
                                  settings.copyWith(
                                    fontSize: MessageFontSize.values[i],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      );
                    }
                    return Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: MessageFontSize.values.map((size) {
                        return _FontSizeButton(
                          option: size,
                          selected: settings.fontSize == size,
                          onTap: () =>
                              notifier.update(settings.copyWith(fontSize: size)),
                        );
                      }).toList(),
                    );
                  },
                ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.chatBackground,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.incomingLight,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Text(
                            'Ayubowan! How are you today?',
                            style: TextStyle(
                              fontSize: settings.fontSize.fontSize,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.outgoingLight,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          'Doing great, thank you!',
                          style: TextStyle(
                            fontSize: settings.fontSize.fontSize,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _SectionCard(
            title: AppStrings.showOriginalText,
            child: SwitchTile(
              title: AppStrings.showOriginalText,
              subtitle: AppStrings.showOriginalTextSubtitle,
              value: settings.showOriginalByDefault,
              onChanged: (value) => notifier.update(
                settings.copyWith(showOriginalByDefault: value),
              ),
            ),
          ),
          const SizedBox(height: 14),
          _SectionCard(
            title: 'Privacy & Encryption',
            child: SwitchTile(
              title: 'End-to-End Encrypted Mode',
              subtitle:
                  'Encrypt outgoing messages on-device (X25519 + AES-256-GCM) so Supabase only stores ciphertext, and translate via zero-retention endpoint after local decryption.',
              value: settings.e2eeEnabled,
              onChanged: (value) => notifier.update(
                settings.copyWith(e2eeEnabled: value),
              ),
            ),
          ),
          const SizedBox(height: 14),
          _SectionCard(
            title: AppStrings.chatDisplayPreferences,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SwitchTile(
                  title: AppStrings.showTimestamps,
                  subtitle: AppStrings.showTimestampsSubtitle,
                  value: settings.showTimestamps,
                  onChanged: (value) => notifier.update(
                    settings.copyWith(showTimestamps: value),
                  ),
                ),
                const Divider(),
                SwitchTile(
                  title: AppStrings.compactLayout,
                  subtitle: AppStrings.compactLayoutSubtitle,
                  value: settings.compactMode,
                  onChanged: (value) => notifier.update(
                    settings.copyWith(compactMode: value),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _SectionCard(
            title: AppStrings.clearChatHistory,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  AppStrings.clearAllChatsWarning,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: chats.isEmpty
                      ? null
                      : () => _confirmClearAll(context, ref),
                  icon: const Icon(Icons.delete_sweep_outlined),
                  label: const Text(AppStrings.clearAllChats),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.error,
                    side: const BorderSide(color: AppColors.error),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}

class _FontSizeButton extends StatelessWidget {
  const _FontSizeButton({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final MessageFontSize option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.primary : AppColors.secondarySurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected ? AppColors.primary : AppColors.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Text(
            option.label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: selected ? Colors.white : AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
          ),
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.child,
  });

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.mainSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: AppColors.primaryDeep,
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 10),
            child,
          ],
        ),
      ),
    );
  }
}
