import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/phone_countries.dart';
import '../../providers/profile_provider.dart';
import '../../shared/widgets/app_avatar.dart';
import '../../shared/widgets/settings_tile.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider);
    final displayName =
        (profile?.name ?? '').trim().isEmpty ? AppStrings.appName : profile!.name;
    final phoneText = PhoneCountries.formatDisplay(profile?.phone ?? '');
    final languageText = profile?.preferredLanguage?.nativeName ??
        profile?.preferredLanguage?.name ??
        '';

    return Scaffold(
      backgroundColor: AppColors.mainSurface,
      appBar: AppBar(title: const Text(AppStrings.settings)),
      body: ListView(
        children: [
          InkWell(
            onTap: () => context.push(RouteNames.editProfile),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 16, 20),
              child: Row(
                children: [
                  AppAvatar(
                    name: profile?.name ?? '',
                    photoPath: profile?.photoPath,
                    radius: 32,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayName,
                          style:
                              Theme.of(context).textTheme.titleLarge?.copyWith(
                                    color: AppColors.textPrimary,
                                    fontWeight: FontWeight.w700,
                                  ),
                        ),
                        if (phoneText.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            phoneText,
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(color: AppColors.textSecondary),
                          ),
                        ],
                        if (languageText.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.secondarySurface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Text(
                              languageText,
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall
                                  ?.copyWith(
                                    color: AppColors.primaryDeep,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right,
                    color: AppColors.textSecondary,
                  ),
                ],
              ),
            ),
          ),
          const Divider(),
          const SizedBox(height: 6),
          SettingsTile(
            title: AppStrings.chatHistory,
            subtitle: AppStrings.chatHistorySubtitle,
            icon: Icons.chat_bubble_outline,
            onTap: () => context.push(RouteNames.chatHistory),
          ),
          SettingsTile(
            title: AppStrings.notifications,
            subtitle: AppStrings.notificationsSubtitle,
            icon: Icons.notifications_outlined,
            onTap: () => context.push(RouteNames.notifications),
          ),
          SettingsTile(
            title: AppStrings.storage,
            subtitle: AppStrings.storageSubtitle,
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
            subtitle: const Text(AppStrings.voiceAvailableInChat),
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
