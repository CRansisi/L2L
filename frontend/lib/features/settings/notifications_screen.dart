import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../providers/settings_provider.dart';
import '../../shared/widgets/switch_tile.dart';

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.notifications)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          SwitchTile(
            title: AppStrings.messageNotifications,
            value: settings.messageNotifications,
            onChanged: (value) => notifier.update(
              settings.copyWith(messageNotifications: value),
            ),
          ),
          SwitchTile(
            title: AppStrings.notificationSound,
            value: settings.notificationSound,
            onChanged: (value) => notifier.update(
              settings.copyWith(notificationSound: value),
            ),
          ),
          SwitchTile(
            title: AppStrings.translatedPreview,
            value: settings.translatedPreview,
            onChanged: (value) => notifier.update(
              settings.copyWith(translatedPreview: value),
            ),
          ),
        ],
      ),
    );
  }
}
