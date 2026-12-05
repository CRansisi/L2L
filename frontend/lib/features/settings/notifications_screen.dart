import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/notification_feedback_service.dart';
import '../../models/app_settings.dart';
import '../../providers/settings_provider.dart';
import '../../shared/widgets/switch_tile.dart';

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  Future<void> _showVibrateDialog(
    BuildContext context,
    WidgetRef ref,
    AppSettings settings,
  ) async {
    var temp = settings.vibrateMode;
    final selected = await showDialog<VibrateMode>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setLocalState) => AlertDialog(
          title: const Text(AppStrings.vibrate),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Controls how your device vibrates when a message arrives.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                ...VibrateMode.values.map((mode) {
                  final isSelected = temp == mode;
                  return Semantics(
                    inMutuallyExclusiveGroup: true,
                    checked: isSelected,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () {
                        setLocalState(() => temp = mode);
                        NotificationFeedbackService.instance
                            .previewVibration(mode);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 8,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Icon(
                                isSelected
                                    ? Icons.radio_button_checked
                                    : Icons.radio_button_off,
                                color: isSelected
                                    ? AppColors.primary
                                    : AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    mode.label,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyLarge
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    mode.description,
                                    style:
                                        Theme.of(context).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text(AppStrings.cancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size(84, 42),
              ),
              onPressed: () => Navigator.pop(dialogContext, temp),
              child: const Text(AppStrings.ok),
            ),
          ],
        ),
      ),
    );
    if (selected != null) {
      ref
          .read(settingsProvider.notifier)
          .update(settings.copyWith(vibrateMode: selected));
      NotificationFeedbackService.instance.previewVibration(selected);
    }
  }

  Future<void> _showLightDialog(
    BuildContext context,
    WidgetRef ref,
    AppSettings settings,
  ) async {
    var temp = settings.notificationLight;
    final selected = await showDialog<NotificationLight>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setLocalState) => AlertDialog(
          title: Row(
            children: [
              const Expanded(child: Text(AppStrings.light)),
              ValueListenableBuilder<Color?>(
                valueListenable:
                    NotificationFeedbackService.instance.activeLedBlink,
                builder: (_, blinkColor, _) {
                  final dotColor = blinkColor ?? temp.color;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: dotColor ?? Colors.transparent,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: dotColor ?? AppColors.textSecondary,
                        width: 1.5,
                      ),
                      boxShadow: blinkColor == null
                          ? const []
                          : [
                              BoxShadow(
                                color: blinkColor.withValues(alpha: 0.7),
                                blurRadius: 8,
                                spreadRadius: 2,
                              ),
                            ],
                    ),
                  );
                },
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sets the notification LED colour when a message arrives (on supported devices).',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                ...NotificationLight.values.map((option) {
                  final isSelected = temp == option;
                  return Semantics(
                    inMutuallyExclusiveGroup: true,
                    checked: isSelected,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () {
                        setLocalState(() => temp = option);
                        NotificationFeedbackService.instance
                            .previewLight(option);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 8,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Icon(
                                isSelected
                                    ? Icons.radio_button_checked
                                    : Icons.radio_button_off,
                                color: isSelected
                                    ? AppColors.primary
                                    : AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: _LightColorDot(color: option.color),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    option.label,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyLarge
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                  const SizedBox(height: 1),
                                  Text(
                                    option.description,
                                    style:
                                        Theme.of(context).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text(AppStrings.cancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size(84, 42),
              ),
              onPressed: () => Navigator.pop(dialogContext, temp),
              child: const Text(AppStrings.ok),
            ),
          ],
        ),
      ),
    );
    if (selected != null) {
      ref
          .read(settingsProvider.notifier)
          .update(settings.copyWith(notificationLight: selected));
      NotificationFeedbackService.instance.previewLight(selected);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);

    return Scaffold(
      backgroundColor: AppColors.mainSurface,
      appBar: AppBar(title: const Text(AppStrings.notifications)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Material(
            color: AppColors.mainSurface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: AppColors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Column(
                children: [
                  SwitchTile(
                    title: AppStrings.conversationTones,
                    subtitle: AppStrings.conversationTonesSubtitle,
                    value: settings.conversationTones,
                    onChanged: (value) => notifier.update(
                      settings.copyWith(conversationTones: value),
                    ),
                  ),
                  const Divider(),
                  SwitchTile(
                    title: AppStrings.messageNotifications,
                    value: settings.messageNotifications,
                    onChanged: (value) => notifier.update(
                      settings.copyWith(messageNotifications: value),
                    ),
                  ),
                  const Divider(),
                  SwitchTile(
                    title: AppStrings.notificationSound,
                    value: settings.notificationSound,
                    onChanged: (value) => notifier.update(
                      settings.copyWith(notificationSound: value),
                    ),
                  ),
                  const Divider(),
                  SwitchTile(
                    title: AppStrings.translatedPreview,
                    value: settings.translatedPreview,
                    onChanged: (value) => notifier.update(
                      settings.copyWith(translatedPreview: value),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Material(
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
                  Row(
                    children: [
                      const Icon(
                        Icons.music_note_outlined,
                        color: AppColors.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          AppStrings.notificationTone,
                          style:
                              Theme.of(context).textTheme.titleMedium?.copyWith(
                                    color: AppColors.primaryDeep,
                                    fontWeight: FontWeight.w700,
                                  ),
                        ),
                      ),
                      Text(
                        settings.notificationTone.label,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                              color: AppColors.primary,
                            ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  for (var i = 0; i < NotificationTone.values.length; i++) ...[
                    if (i > 0) const Divider(),
                    _ToneRow(
                      tone: NotificationTone.values[i],
                      selected: settings.notificationTone ==
                          NotificationTone.values[i],
                      onSelect: () {
                        final tone = NotificationTone.values[i];
                        notifier.update(
                          settings.copyWith(notificationTone: tone),
                        );
                        NotificationFeedbackService.instance
                            .playTonePreview(tone);
                      },
                      onPreview: () {
                        NotificationFeedbackService.instance
                            .playTonePreview(NotificationTone.values[i]);
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Material(
            color: AppColors.mainSurface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: AppColors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  minTileHeight: 68,
                  leading: const Icon(
                    Icons.vibration,
                    color: AppColors.primary,
                  ),
                  title: const Text(AppStrings.vibrate),
                  subtitle: Text(
                    '${settings.vibrateMode.label} — ${settings.vibrateMode.description}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  trailing: const Icon(
                    Icons.chevron_right,
                    color: AppColors.textSecondary,
                  ),
                  onTap: () => _showVibrateDialog(context, ref, settings),
                ),
                const Divider(indent: 56),
                ListTile(
                  minTileHeight: 68,
                  leading: const Icon(
                    Icons.light_mode_outlined,
                    color: AppColors.primary,
                  ),
                  title: const Text(AppStrings.light),
                  subtitle: Row(
                    children: [
                      _LightColorDot(color: settings.notificationLight.color),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${settings.notificationLight.label} — ${settings.notificationLight.description}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                  trailing: const Icon(
                    Icons.chevron_right,
                    color: AppColors.textSecondary,
                  ),
                  onTap: () => _showLightDialog(context, ref, settings),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              AppStrings.lightDeviceNote,
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ),
        ],
      ),
    );
  }
}

class _ToneRow extends StatelessWidget {
  const _ToneRow({
    required this.tone,
    required this.selected,
    required this.onSelect,
    required this.onPreview,
  });

  final NotificationTone tone;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback onPreview;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_off,
        color: selected ? AppColors.primary : AppColors.textSecondary,
      ),
      title: Text(
        tone.label,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: selected ? AppColors.primaryDeep : AppColors.textPrimary,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
      ),
      trailing: IconButton(
        tooltip: 'Preview ${tone.label}',
        onPressed: onPreview,
        icon: const Icon(
          Icons.play_circle_outline,
          color: AppColors.primary,
        ),
      ),
      onTap: onSelect,
    );
  }
}

class _LightColorDot extends StatelessWidget {
  const _LightColorDot({required this.color});

  final Color? color;

  @override
  Widget build(BuildContext context) {
    if (color == null) {
      return Container(
        width: 14,
        height: 14,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.textSecondary, width: 1.5),
        ),
      );
    }
    return Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.border, width: 1.2),
      ),
    );
  }
}
