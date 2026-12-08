import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/chat/chat_media_screen.dart';
import '../../features/chat/chat_screen.dart';
import '../../features/chat/contact_info_screen.dart';
import '../../features/chat/group_info_screen.dart';
import '../../features/chat/join_group_screen.dart';
import '../../features/contacts/contacts_screen.dart';
import '../../features/contacts/create_group_screen.dart';
import '../../features/home/home_screen.dart';
import '../../features/onboarding/contacts_permission_screen.dart';
import '../../features/onboarding/create_account_screen.dart';
import '../../features/onboarding/otp_screen.dart';
import '../../features/onboarding/splash_screen.dart';
import '../../features/onboarding/terms_acceptance_screen.dart';
import '../../features/settings/change_number_confirm_screen.dart';
import '../../features/settings/change_number_input_screen.dart';
import '../../features/settings/change_number_intro_screen.dart';
import '../../features/settings/chat_history_screen.dart';
import '../../features/settings/chat_storage_detail_screen.dart';
import '../../features/settings/edit_profile_screen.dart';
import '../../features/settings/notifications_screen.dart';
import '../../features/settings/settings_screen.dart';
import '../../features/settings/storage_screen.dart';
import '../../providers/backend_providers.dart';
import '../../providers/onboarding_provider.dart';
import '../constants/app_strings.dart';
import 'route_names.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    initialLocation: RouteNames.splash,
    redirect: (context, state) {
      final onboardingComplete = ref.read(onboardingProvider);
      final path = state.matchedLocation;
      final isOnboardingRoute = path == RouteNames.splash ||
          path == RouteNames.createAccount ||
          path == RouteNames.otp ||
          path == RouteNames.termsAcceptance ||
          path == RouteNames.contactsPermission;
      if (!onboardingComplete && !isOnboardingRoute) {
        if (path.startsWith('/join/')) {
          final rawToken = state.pathParameters['token'] ??
              path.substring('/join/'.length);
          final cleanRaw = rawToken.split('/').first;
          final decoded = Uri.decodeComponent(cleanRaw).trim();
          if (decoded.isNotEmpty &&
              ref.read(pendingInviteTokenProvider) != decoded) {
            Future.microtask(
              () => ref.read(pendingInviteTokenProvider.notifier).state =
                  decoded,
            );
          }
        }
        return RouteNames.splash;
      }
      if (onboardingComplete &&
          (isOnboardingRoute || path == RouteNames.home)) {
        final pendingToken = ref.read(pendingInviteTokenProvider);
        if (pendingToken != null && pendingToken.isNotEmpty) {
          return RouteNames.joinGroup.replaceFirst(
            ':token',
            Uri.encodeComponent(pendingToken),
          );
        }
        if (isOnboardingRoute) {
          return RouteNames.home;
        }
      }
      return null;
    },
    routes: [
      GoRoute(
        path: RouteNames.splash,
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: RouteNames.createAccount,
        builder: (context, state) => const CreateAccountScreen(),
      ),
      GoRoute(
        path: RouteNames.otp,
        builder: (context, state) => const OtpScreen(),
      ),
      GoRoute(
        path: RouteNames.termsAcceptance,
        builder: (context, state) => const TermsAcceptanceScreen(),
      ),
      GoRoute(
        path: RouteNames.contactsPermission,
        builder: (context, state) => const ContactsPermissionScreen(),
      ),
      GoRoute(
        path: RouteNames.home,
        builder: (context, state) => const HomeScreen(),
      ),
      GoRoute(
        path: RouteNames.contacts,
        builder: (context, state) => const ContactsScreen(),
      ),
      GoRoute(
        path: RouteNames.chat,
        builder: (context, state) =>
            ChatScreen(chatId: state.pathParameters['id'] ?? ''),
      ),
      GoRoute(
        path: RouteNames.createGroup,
        builder: (context, state) => const CreateGroupScreen(),
      ),
      GoRoute(
        path: RouteNames.groupInfo,
        builder: (context, state) =>
            GroupInfoScreen(chatId: state.pathParameters['id'] ?? ''),
      ),
      GoRoute(
        path: RouteNames.contactInfo,
        builder: (context, state) => ContactInfoScreen(
          chatId: Uri.decodeComponent(state.pathParameters['id'] ?? ''),
          showMessageButton: state.uri.queryParameters['fromGroup'] == '1',
        ),
      ),
      GoRoute(
        path: RouteNames.chatMedia,
        builder: (context, state) => ChatMediaScreen(
          chatId: Uri.decodeComponent(state.pathParameters['id'] ?? ''),
          ),
        ),
      GoRoute(
        path: RouteNames.joinGroup,
        builder: (context, state) => JoinGroupScreen(
          token: Uri.decodeComponent(state.pathParameters['token'] ?? ''),
        ),
      ),
      GoRoute(
        path: RouteNames.settings,
        builder: (context, state) => const SettingsScreen(),
      ),
      GoRoute(
        path: RouteNames.editProfile,
        builder: (context, state) => const EditProfileScreen(),
      ),
      GoRoute(
        path: RouteNames.account,
        builder: (context, state) => const EditProfileScreen(),
      ),
      GoRoute(
        path: RouteNames.changeNumber,
        builder: (context, state) => const ChangeNumberIntroScreen(),
      ),
      GoRoute(
        path: RouteNames.changeNumberInput,
        builder: (context, state) => const ChangeNumberInputScreen(),
      ),
      GoRoute(
        path: RouteNames.changeNumberConfirm,
        builder: (context, state) => ChangeNumberConfirmScreen(
          newPhoneE164: (state.extra as String?) ?? '',
        ),
      ),
      GoRoute(
        path: RouteNames.chatHistory,
        builder: (context, state) => const ChatHistoryScreen(),
      ),
      GoRoute(
        path: RouteNames.notifications,
        builder: (context, state) => const NotificationsScreen(),
      ),
      GoRoute(
        path: RouteNames.storage,
        builder: (context, state) => const StorageScreen(),
      ),
      GoRoute(
        path: RouteNames.storageDetail,
        builder: (context, state) => ChatStorageDetailScreen(
          chatId: Uri.decodeComponent(state.pathParameters['id'] ?? ''),
        ),
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(AppStrings.errorTitle),
            Text(state.error?.toString() ?? ''),
          ],
        ),
      ),
    ),
  );
  ref.listen(onboardingProvider, (_, _) => router.refresh());
  ref.onDispose(router.dispose);
  return router;
});
