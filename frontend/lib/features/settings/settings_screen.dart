import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../providers/profile_provider.dart';
import '../../shared/widgets/app_avatar.dart';
import '../../shared/widgets/settings_tile.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider);
    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.settings)),
      body: ListView(
        children: [
          Card(
            margin: const EdgeInsets.all(16),
            child: ListTile(
              minTileHeight: 80,
              leading: AppAvatar(
                name: profile?.name ?? '',
                photoPath: profile?.photoPath,
                radius: 28,
              ),
              title: Text(profile?.name ?? ''),
              subtitle: Text(profile?.phone ?? ''),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push(RouteNames.account),
            ),
          ),
          SettingsTile(
            title: AppStrings.account,
            icon: Icons.person_outline,
            onTap: () => context.push(RouteNames.account),
          ),
          SettingsTile(
            title: AppStrings.chatHistory,
            icon: Icons.history,
            onTap: () => context.push(RouteNames.chatHistory),
          ),
          SettingsTile(
            title: AppStrings.notifications,
            icon: Icons.notifications_outlined,
            onTap: () => context.push(RouteNames.notifications),
          ),
          SettingsTile(
            title: AppStrings.storage,
            icon: Icons.storage_outlined,
            onTap: () => context.push(RouteNames.storage),
          ),
          const Divider(),
          ListTile(
            minTileHeight: 64,
            leading: const Icon(Icons.translate),
            title: const Text(AppStrings.translationHistory),
            subtitle: const Text(AppStrings.comingSoon),
            enabled: false,
          ),
          ListTile(
            minTileHeight: 64,
            leading: const Icon(Icons.mic_none),
            title: const Text(AppStrings.voiceInput),
            subtitle: const Text(AppStrings.comingSoon),
            enabled: false,
          ),
          ListTile(
            minTileHeight: 64,
            leading: const Icon(Icons.share_outlined),
            title: const Text(AppStrings.shareTranslation),
            subtitle: const Text(AppStrings.comingSoon),
            enabled: false,
          ),
        ],
      ),
    );
  }
}
