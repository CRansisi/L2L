import 'dart:typed_data';

import 'package:bhasha_bridge/core/constants/app_languages.dart';
import 'package:bhasha_bridge/core/constants/app_strings.dart';
import 'package:bhasha_bridge/core/router/route_names.dart';
import 'package:bhasha_bridge/core/theme/app_theme.dart';
import 'package:bhasha_bridge/core/utils/notification_feedback_service.dart';
import 'package:bhasha_bridge/data/l2l_repository.dart';
import 'package:bhasha_bridge/features/chat/chat_app_bar.dart';
import 'package:bhasha_bridge/features/chat/chat_screen.dart';
import 'package:bhasha_bridge/features/chat/message_bubble.dart';
import 'package:bhasha_bridge/features/contacts/contact_tile.dart';
import 'package:bhasha_bridge/features/home/chat_list_tile.dart';
import 'package:bhasha_bridge/features/home/filter_chips.dart';
import 'package:bhasha_bridge/features/home/home_screen.dart';
import 'package:bhasha_bridge/features/settings/camera_capture_screen.dart';
import 'package:bhasha_bridge/features/settings/change_number_confirm_screen.dart';
import 'package:bhasha_bridge/features/settings/change_number_input_screen.dart';
import 'package:bhasha_bridge/features/settings/change_number_intro_screen.dart';
import 'package:bhasha_bridge/features/settings/chat_history_screen.dart';
import 'package:bhasha_bridge/features/settings/chat_storage_detail_screen.dart';
import 'package:bhasha_bridge/features/settings/edit_profile_screen.dart';
import 'package:bhasha_bridge/features/settings/notifications_screen.dart';
import 'package:bhasha_bridge/features/settings/profile_image_crop_screen.dart';
import 'package:bhasha_bridge/features/settings/profile_photo_picker.dart';
import 'package:bhasha_bridge/features/settings/settings_screen.dart';
import 'package:bhasha_bridge/features/settings/storage_screen.dart';
import 'package:bhasha_bridge/models/app_settings.dart';
import 'package:bhasha_bridge/models/chat.dart';
import 'package:bhasha_bridge/models/chat_storage_info.dart';
import 'package:bhasha_bridge/models/contact.dart';
import 'package:bhasha_bridge/models/message.dart';
import 'package:bhasha_bridge/models/user_profile.dart';
import 'package:bhasha_bridge/providers/backend_providers.dart';
import 'package:bhasha_bridge/providers/chats_provider.dart';
import 'package:bhasha_bridge/providers/contacts_provider.dart';
import 'package:bhasha_bridge/providers/filter_provider.dart';
import 'package:bhasha_bridge/providers/profile_provider.dart';
import 'package:bhasha_bridge/providers/settings_provider.dart';
import 'package:bhasha_bridge/providers/storage_provider.dart';
import 'package:bhasha_bridge/shared/widgets/app_avatar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeMessagesNotifier extends MessagesNotifier {
  _FakeMessagesNotifier(this.initial);
  final List<Message> initial;

  @override
  List<Message> build(String arg) => initial;

  @override
  Future<void> reload() async {}
}

class _FakeChatsNotifier extends ChatsNotifier {
  _FakeChatsNotifier(this.initial);
  final List<Chat> initial;

  @override
  List<Chat> build() => initial;
}

class _FakeContactsNotifier extends ContactsNotifier {
  _FakeContactsNotifier(this.initial);
  final List<Contact> initial;

  @override
  List<Contact> build() => initial;
}

class _FakeProfileNotifier extends ProfileNotifier {
  _FakeProfileNotifier(this.initial);
  final UserProfile initial;

  @override
  UserProfile? build() => initial;
}

class _FakeStorageNotifier extends StorageNotifier {
  _FakeStorageNotifier(this.initial);
  final StorageState initial;

  @override
  StorageState build() => initial;

  @override
  Future<void> deleteCategories(
    String chatId,
    Set<StorageCategory> categories,
  ) async {
    state = state.copyWith(
      chats: [
        for (final info in state.chats)
          if (info.chatId == chatId)
            info.clearingCategories(categories)
          else
            info,
      ],
    );
  }

  @override
  Future<void> deleteItems(
    String chatId,
    Set<String> itemIds,
  ) async {
    state = state.copyWith(
      chats: [
        for (final info in state.chats)
          if (info.chatId == chatId) info.removingItemIds(itemIds) else info,
      ],
    );
  }

  @override
  Future<void> clearChat(String chatId) async {
    state = state.copyWith(
      chats: [
        for (final info in state.chats)
          if (info.chatId == chatId)
            ChatStorageInfo(
              chatId: info.chatId,
              chatName: info.chatName,
              photoPath: info.photoPath,
              isGroup: info.isGroup,
            )
          else
            info,
      ],
    );
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    NotificationFeedbackService.instance.clearActiveLed();
  });

  group('Dynamic unread category counts', () {
    test('counts unread chats, not message totals, and excludes read items', () {
      const chats = [
        Chat(id: '1', name: 'Amaya', unreadCount: 5, isFavourite: true),
        Chat(id: '2', name: 'Nimal', unreadCount: 0, isFavourite: true),
        Chat(id: '3', name: 'Family Group', unreadCount: 3, isGroup: true),
        Chat(id: '4', name: 'Work Group', unreadCount: 0, isGroup: true),
        Chat(id: '5', name: 'Kavi', unreadCount: 2),
      ];

      expect(categoryUnreadCount(chats, ChatFilter.all), 0);
      expect(categoryUnreadCount(chats, ChatFilter.unread), 3);
      expect(categoryUnreadCount(chats, ChatFilter.favourites), 1);
      expect(categoryUnreadCount(chats, ChatFilter.groups), 1);
    });

    testWidgets('FilterChips displays All, Unread, Favourites, Groups & counts',
        (tester) async {
      const chats = [
        Chat(id: '1', name: 'Amaya', unreadCount: 5, isFavourite: true),
        Chat(id: '2', name: 'Nimal', unreadCount: 0, isFavourite: true),
        Chat(id: '3', name: 'Family Group', unreadCount: 3, isGroup: true),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            chatsProvider.overrideWith(() => _FakeChatsNotifier(chats)),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(body: FilterChips()),
          ),
        ),
      );

      expect(find.text(AppStrings.all), findsOneWidget);
      expect(find.text(AppStrings.unread), findsOneWidget);
      expect(find.text(AppStrings.favourites), findsOneWidget);
      expect(find.text(AppStrings.groups), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('1'), findsNWidgets(2));
    });

    testWidgets(
        'FilterChips stays on one single row without wrapping when counts appear on 320px screens',
        (tester) async {
      const chats = [
        Chat(id: '1', name: 'Amaya', unreadCount: 5, isFavourite: true),
        Chat(id: '2', name: 'Family Group', unreadCount: 3, isGroup: true),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            chatsProvider.overrideWith(() => _FakeChatsNotifier(chats)),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(width: 320, child: FilterChips()),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      double? rowCenterY;
      for (final label in [
        AppStrings.all,
        AppStrings.unread,
        AppStrings.favourites,
        AppStrings.groups,
      ]) {
        final rect = tester.getRect(find.text(label));
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(320));
        rowCenterY ??= rect.center.dy;
        expect((rect.center.dy - rowCenterY).abs(), lessThan(1.0));
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('HomeScreen uses rounded-square add-chat FAB icon and 64px header',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            chatsProvider.overrideWith(() => _FakeChatsNotifier(const [])),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const HomeScreen(),
          ),
        ),
      );

      expect(find.byIcon(Icons.add_comment_outlined), findsOneWidget);
      final appBarBox = tester.getSize(find.byType(AppBar));
      expect(appBarBox.height, 64);
    });

    testWidgets(
        'HomeScreen shows custom illustrated empty states for Unread, Favourites, and Groups',
        (tester) async {
      final container = ProviderContainer(
        overrides: [
          chatsProvider.overrideWith(() => _FakeChatsNotifier(const [
                Chat(id: 'c1', name: 'Nimal', unreadCount: 0),
              ])),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const HomeScreen(),
          ),
        ),
      );

      container.read(filterProvider.notifier).select(ChatFilter.unread);
      await tester.pump();
      expect(find.text(AppStrings.noUnreadChatsTitle), findsOneWidget);
      expect(find.text(AppStrings.noUnreadChatsSubtitle), findsOneWidget);
      await tester.tap(find.text(AppStrings.viewAllChats));
      await tester.pump();
      expect(container.read(filterProvider), ChatFilter.all);
      expect(find.text('Nimal'), findsOneWidget);

      container.read(filterProvider.notifier).select(ChatFilter.favourites);
      await tester.pump();
      expect(find.text(AppStrings.addToFavouritesSubtitle), findsOneWidget);
      expect(find.text(AppStrings.viewAllChats), findsNothing);
      expect(find.textContaining('WhatsApp'), findsNothing);

      final addFavBtn =
          find.widgetWithText(TextButton, AppStrings.addToFavourites);
      expect(addFavBtn, findsOneWidget);
      await tester.tap(addFavBtn);
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.recentChats), findsOneWidget);
      await tester.tap(find.text('Nimal').last);
      await tester.pump();
      await tester.tap(find.text(AppStrings.done));
      await tester.pumpAndSettle();

      expect(container.read(chatsProvider).first.isFavourite, isTrue);
      expect(find.text('Nimal'), findsOneWidget);

      container.read(filterProvider.notifier).select(ChatFilter.groups);
      await tester.pump();
      expect(find.text(AppStrings.noGroupsTitle), findsOneWidget);
      expect(find.text(AppStrings.noGroupsSubtitle), findsOneWidget);
      expect(find.text(AppStrings.viewAllChats), findsNothing);
      expect(find.text(AppStrings.createGroup), findsOneWidget);
    });
  });

  group('Settings, Edit Profile, and Change Number flow', () {
    testWidgets('Settings shows profile & 3 options without Account row',
        (tester) async {
      const profile = UserProfile(
        name: 'Kasun Perera',
        phone: '771234567',
        preferredLanguage: AppLanguages.sinhala,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            profileProvider.overrideWith(() => _FakeProfileNotifier(profile)),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const SettingsScreen(),
          ),
        ),
      );

      expect(find.text('Kasun Perera'), findsOneWidget);
      expect(find.text('+94 771234567'), findsOneWidget);
      expect(find.text(AppLanguages.sinhala.nativeName), findsOneWidget);
      expect(find.text(AppStrings.chatHistory), findsOneWidget);
      expect(find.text(AppStrings.notifications), findsOneWidget);
      expect(find.text(AppStrings.storage), findsOneWidget);
      expect(find.text('Account'), findsNothing);
    });

    testWidgets(
        'EditProfile has field icons, camera-only trigger, Save Changes logic & logout',
        (tester) async {
      const profile = UserProfile(
        name: 'Kasun Perera',
        phone: '771234567',
        preferredLanguage: AppLanguages.english,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            profileProvider.overrideWith(() => _FakeProfileNotifier(profile)),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const EditProfileScreen(),
          ),
        ),
      );

      expect(find.text(AppStrings.saveChanges), findsNothing);
      expect(find.byIcon(Icons.person_outline), findsOneWidget);
      expect(find.byIcon(Icons.language), findsOneWidget);
      expect(find.byIcon(Icons.phone_outlined), findsOneWidget);
      expect(find.text('+94 771234567'), findsOneWidget);
      expect(find.text(AppStrings.logOut), findsOneWidget);

      // Camera icon opens sheet with Camera, Gallery, Delete Photo;
      // selecting Camera opens CameraCaptureScreen directly.
      await tester.tap(find.byIcon(Icons.camera_alt));
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.camera), findsOneWidget);
      expect(find.text(AppStrings.gallery), findsOneWidget);
      expect(find.text(AppStrings.deletePhoto), findsOneWidget);

      await tester.tap(find.text(AppStrings.camera));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(CameraCaptureScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Editing name shows Save Changes and reverting hides it.
      await tester.enterText(
        find.widgetWithText(TextFormField, AppStrings.name),
        'Kasun Silva',
      );
      await tester.pump();
      expect(find.text(AppStrings.saveChanges), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, AppStrings.name),
        'Kasun Perera',
      );
      await tester.pump();
      expect(find.text(AppStrings.saveChanges), findsNothing);

      await tester.tap(find.text(AppStrings.logOut));
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.logOutConfirm), findsOneWidget);
    });

    testWidgets(
        'ProfileImageCropScreen shows square cropper controls and returns cropped URI on Done',
        (tester) async {
      String? result;
      // 1x1 valid transparent PNG bytes.
      final pngBytes = Uint8List.fromList([
        137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0,
        1, 0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 13, 73, 68, 65,
        84, 120, 156, 99, 248, 255, 255, 63, 0, 5, 254, 2, 254, 167, 53, 129,
        132, 0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130,
      ]);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  result = await Navigator.of(context).push<String>(
                    MaterialPageRoute<String>(
                      builder: (_) =>
                          ProfileImageCropScreen(imageBytes: pngBytes),
                    ),
                  );
                },
                child: const Text('Crop'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Crop'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 120));
      });
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.cancel), findsOneWidget);
      expect(find.text(AppStrings.done), findsOneWidget);
      expect(find.byIcon(Icons.rotate_90_degrees_cw_outlined), findsOneWidget);

      await tester.tap(find.byIcon(Icons.rotate_90_degrees_cw_outlined));
      await tester.pump();

      await tester.tap(find.text(AppStrings.done));
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 120));
      });
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result, startsWith('data:image/png;base64,'));
    });

    testWidgets('Full 3-screen Change Number flow validates and updates profile',
        (tester) async {
      const profile = UserProfile(
        name: 'Kasun Perera',
        phone: '771234567',
        preferredLanguage: AppLanguages.english,
      );

      final container = ProviderContainer(
        overrides: [
          profileProvider.overrideWith(() => _FakeProfileNotifier(profile)),
        ],
      );
      addTearDown(container.dispose);

      final router = GoRouter(
        initialLocation: RouteNames.editProfile,
        routes: [
          GoRoute(
            path: RouteNames.home,
            builder: (_, _) => const HomeScreen(),
          ),
          GoRoute(
            path: RouteNames.editProfile,
            builder: (_, _) => const EditProfileScreen(),
          ),
          GoRoute(
            path: RouteNames.changeNumber,
            builder: (_, _) => const ChangeNumberIntroScreen(),
          ),
          GoRoute(
            path: RouteNames.changeNumberInput,
            builder: (_, _) => const ChangeNumberInputScreen(),
          ),
          GoRoute(
            path: RouteNames.changeNumberConfirm,
            builder: (_, state) => ChangeNumberConfirmScreen(
              newPhoneE164: (state.extra as String?) ?? '',
            ),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: AppTheme.light,
            routerConfig: router,
          ),
        ),
      );

      // Click phone number in Edit Profile -> navigates to Screen 1.
      await tester.tap(find.text('+94 771234567'));
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.changeNumber), findsOneWidget);
      expect(find.text(AppStrings.changeNumberNote1), findsOneWidget);

      // Screen 1 -> Next -> Screen 2.
      await tester.tap(find.text(AppStrings.next));
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.currentPhoneNumber), findsOneWidget);
      expect(find.text(AppStrings.newPhoneNumber), findsOneWidget);

      // Wrong current number must not proceed.
      await tester.enterText(
        find.widgetWithText(TextFormField, AppStrings.currentPhoneNumber),
        '770000000',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, AppStrings.newPhoneNumber),
        '779876543',
      );
      await tester.tap(find.text(AppStrings.next));
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.currentPhoneMismatch), findsOneWidget);
      expect(find.text(AppStrings.shareNewNumber), findsNothing);

      // Matching current number + valid new number -> Screen 3.
      await tester.enterText(
        find.widgetWithText(TextFormField, AppStrings.currentPhoneNumber),
        '771234567',
      );
      await tester.tap(find.text(AppStrings.next));
      await tester.pumpAndSettle();
      expect(
        find.text("You're about to change your number to +94 779876543"),
        findsOneWidget,
      );
      expect(find.text(AppStrings.shareNewNumber), findsOneWidget);

      // Done -> updates profile, shows success message, and returns to front page.
      await tester.tap(find.text(AppStrings.done));
      await tester.pumpAndSettle();
      expect(container.read(profileProvider)?.phone, '+94779876543');
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.text('Phone number changed successfully.'), findsOneWidget);
    });
  });

  group('Notifications settings', () {
    testWidgets(
        'Conversation Tones, Notification Tone, Vibrate & Light dialogs persist choices',
        (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const NotificationsScreen(),
          ),
        ),
      );

      expect(find.text(AppStrings.conversationTones), findsOneWidget);
      expect(find.text(AppStrings.notificationTone), findsOneWidget);
      expect(find.text('Tone 1'), findsNWidgets(2));
      expect(find.text('Tone 2'), findsOneWidget);
      expect(find.text('Tone 3'), findsOneWidget);

      // Toggle Conversation Tones OFF.
      await tester.tap(find.text(AppStrings.conversationTones));
      await tester.pump();
      expect(container.read(settingsProvider).conversationTones, isFalse);

      // Select Tone 2.
      await tester.tap(find.text('Tone 2'));
      await tester.pump();
      expect(
        container.read(settingsProvider).notificationTone,
        NotificationTone.tone2,
      );

      // Vibrate dialog: Cancel discards, OK saves.
      await tester.scrollUntilVisible(
        find.text(AppStrings.vibrate),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text(AppStrings.vibrate));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Long'));
      await tester.tap(find.text('Long'));
      await tester.pump();
      await tester.tap(find.text(AppStrings.cancel));
      await tester.pumpAndSettle();
      expect(
        container.read(settingsProvider).vibrateMode,
        VibrateMode.defaultMode,
      );

      await tester.tap(find.text(AppStrings.vibrate));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Short'));
      await tester.tap(find.text('Short'));
      await tester.pump();
      await tester.tap(find.text(AppStrings.ok));
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).vibrateMode, VibrateMode.short);

      // Light dialog: Cancel discards, OK saves.
      await tester.scrollUntilVisible(
        find.text(AppStrings.light),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text(AppStrings.light));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Cyan'));
      await tester.tap(find.text('Cyan'));
      await tester.pump();
      await tester.tap(find.text(AppStrings.cancel));
      await tester.pumpAndSettle();
      expect(
        container.read(settingsProvider).notificationLight,
        NotificationLight.none,
      );

      await tester.tap(find.text(AppStrings.light));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Blue'));
      await tester.tap(find.text('Blue'));
      await tester.pump();
      await tester.tap(find.text(AppStrings.ok));
      await tester.pumpAndSettle();
      expect(
        container.read(settingsProvider).notificationLight,
        NotificationLight.blue,
      );
      await tester.pump(const Duration(seconds: 2));
    });
  });

  group('Chat History settings and MessageBubble', () {
    testWidgets(
        'MessageBubble hides original by default and toggles Show/Hide original',
        (tester) async {
      const msg = Message(
        id: 'm1',
        text: 'Hello friend',
        originalText: 'ආයුබෝවන් යාලුවා',
        sourceLanguage: 'Sinhala',
        isOutgoing: false,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: MessageBubble(
              message: msg,
              isGroup: false,
              showOriginalByDefault: false,
              fontSize: 17.5,
            ),
          ),
        ),
      );

      expect(find.text('Hello friend'), findsOneWidget);
      expect(find.text('Translated from Sinhala'), findsNothing);
      expect(find.text('- Sinhala'), findsNothing);
      expect(find.text(AppStrings.showOriginal), findsOneWidget);
      expect(find.text('ආයුබෝවන් යාලුවා'), findsNothing);

      final textWidget = tester.widget<SelectableText>(
        find.byWidgetPredicate(
          (w) => w is SelectableText && w.data == 'Hello friend',
        ),
      );
      expect(textWidget.style?.fontSize, 17.5);

      await tester.tap(find.text(AppStrings.showOriginal));
      await tester.pump();
      expect(find.text('ආයුබෝවන් යාලුවා'), findsOneWidget);
      expect(find.text('- Sinhala'), findsOneWidget);
      expect(find.text(AppStrings.hideOriginal), findsOneWidget);

      await tester.tap(find.text(AppStrings.hideOriginal));
      await tester.pump();
      expect(find.text('ආයුබෝවන් යාලුවා'), findsNothing);
      expect(find.text('- Sinhala'), findsNothing);
      expect(find.text(AppStrings.showOriginal), findsOneWidget);
    });

    testWidgets(
        'MessageBubble shrink-wraps short messages and shows sender name + whole reply text',
        (tester) async {
      final shortMsg = Message(
        id: 'm_short',
        text: 'hi',
        isOutgoing: true,
        createdAt: DateTime(2026, 1, 1, 9, 27),
      );
      final replyMsg = Message(
        id: 'm_reply',
        text: 'Sounds good!',
        isOutgoing: true,
        replyToId: 'm_orig',
        replyToSenderName: 'Nirman-Pugoda UOJ',
        replyPreview:
            'Innki meeting cancel aagiruchu. Meeting vandhu Tuesday morning poddanm nu potrukaanga. Ellaarum check pannunga.',
        createdAt: DateTime(2026, 1, 1, 9, 28),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SizedBox(
              width: 390,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  MessageBubble(
                    message: shortMsg,
                    isGroup: false,
                    showOriginalByDefault: false,
                  ),
                  MessageBubble(
                    message: replyMsg,
                    isGroup: true,
                    showOriginalByDefault: false,
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      final shortDecoratedFinder = find.descendant(
        of: find.byType(MessageBubble).first,
        matching: find.byType(DecoratedBox),
      );
      expect(shortDecoratedFinder, findsWidgets);
      final shortBubbleSize = tester.getSize(shortDecoratedFinder.last);
      expect(shortBubbleSize.width, lessThan(200));

      expect(find.text('Nirman-Pugoda UOJ'), findsOneWidget);
      final replyText = tester.widget<Text>(
        find.text(replyMsg.replyPreview!),
      );
      expect(replyText.maxLines, isNull);
    });

    testWidgets(
        'ChatScreen shows chevron back arrow and group sender avatar only on first consecutive message',
        (tester) async {
      const groupChat = Chat(
        id: 'g1',
        name: 'Class Friends',
        isGroup: true,
      );
      const msgs = [
        Message(
          id: 'm1',
          text: 'First from Priya',
          isOutgoing: false,
          senderId: 'u_priya',
          senderName: 'Priya',
          sequence: 1,
        ),
        Message(
          id: 'm2',
          text: 'Second from Priya',
          isOutgoing: false,
          senderId: 'u_priya',
          senderName: 'Priya',
          sequence: 2,
        ),
        Message(
          id: 'm3',
          text: 'Reply from Nimal',
          isOutgoing: false,
          senderId: 'u_nimal',
          senderName: 'Nimal',
          sequence: 3,
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            chatsProvider.overrideWith(() => _FakeChatsNotifier([groupChat])),
            messagesProvider.overrideWith(() => _FakeMessagesNotifier(msgs)),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const ChatScreen(chatId: 'g1'),
          ),
        ),
      );
      await tester.pump();

      expect(
        find.descendant(
          of: find.byType(ChatAppBar),
          matching: find.byIcon(Icons.chevron_left),
        ),
        findsOneWidget,
      );
      // Priya sent 2 consecutive messages -> only 1 avatar ('P') and 1 name ('Priya').
      expect(find.text('P'), findsOneWidget);
      expect(find.text('Priya'), findsOneWidget);
      // Nimal sent 1 message after Priya -> 1 avatar ('N') and 1 name ('Nimal').
      expect(find.text('N'), findsOneWidget);
      expect(find.text('Nimal'), findsOneWidget);
    });

    testWidgets(
        'Group ChatAppBar displays member names for small groups and single-line ellipsis for many members',
        (tester) async {
      const smallGroup = Chat(id: 'g_small', name: 'LingoNex', isGroup: true);
      const largeGroup =
          Chat(id: 'g_large', name: 'WIE SL SAC x UOJ', isGroup: true);

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('small_group'),
          overrides: [
            chatsProvider.overrideWith(
              () => _FakeChatsNotifier([smallGroup, largeGroup]),
            ),
            messagesProvider.overrideWith(() => _FakeMessagesNotifier(const [])),
            sessionUserIdProvider.overrideWith((ref) => Stream.value('u_me')),
            groupMembersProvider('g_small').overrideWith(
              (ref) async => const [
                GroupMember(userId: 'u_me', name: 'Kavinda', role: 'member'),
                GroupMember(userId: 'u_1', name: 'Miruba', role: 'admin'),
                GroupMember(
                    userId: 'u_2', name: 'Nirman-Pugoda', role: 'member'),
                GroupMember(userId: 'u_3', name: 'Nisansala', role: 'member'),
              ],
            ),
            groupMembersProvider('g_large').overrideWith(
              (ref) async => [
                for (var i = 1; i <= 15; i++)
                  GroupMember(
                    userId: 'u_$i',
                    name: 'Member ${i.toString().padLeft(2, '0')} LongName',
                    role: 'member',
                  ),
                const GroupMember(userId: 'u_me', name: 'Kavinda', role: 'member'),
              ],
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const ChatScreen(chatId: 'g_small'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Miruba, Nirman-Pugoda, Nisansala, You'),
        findsOneWidget,
      );

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('large_group'),
          overrides: [
            chatsProvider.overrideWith(
              () => _FakeChatsNotifier([smallGroup, largeGroup]),
            ),
            messagesProvider.overrideWith(() => _FakeMessagesNotifier(const [])),
            sessionUserIdProvider.overrideWith((ref) => Stream.value('u_me')),
            groupMembersProvider('g_large').overrideWith(
              (ref) async => [
                for (var i = 1; i <= 15; i++)
                  GroupMember(
                    userId: 'u_$i',
                    name: 'Member ${i.toString().padLeft(2, '0')} LongName',
                    role: 'member',
                  ),
                const GroupMember(userId: 'u_me', name: 'Kavinda', role: 'member'),
              ],
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const ChatScreen(chatId: 'g_large'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final subtitleFinder = find.descendant(
        of: find.byType(ChatAppBar),
        matching: find.byWidgetPredicate(
          (w) => w is Text && (w.data?.contains('Member 01 LongName') ?? false),
        ),
      );
      expect(subtitleFinder, findsOneWidget);
      final subtitleWidget = tester.widget<Text>(subtitleFinder);
      expect(subtitleWidget.maxLines, 1);
      expect(subtitleWidget.overflow, TextOverflow.ellipsis);
    });

    testWidgets(
        'Group chat aligns consecutive messages with avatar gutter, keeps outgoing right-aligned, and hides sender headers in direct chats',
        (tester) async {
      const groupChat = Chat(id: 'g1', name: 'Class Friends', isGroup: true);
      const groupMsgs = [
        Message(
          id: 'm1',
          text: 'First from Priya',
          isOutgoing: false,
          senderId: 'u_priya',
          senderName: 'Priya',
          sequence: 1,
        ),
        Message(
          id: 'm2',
          text: 'Second from Priya',
          isOutgoing: false,
          senderId: 'u_priya',
          senderName: 'Priya',
          sequence: 2,
        ),
        Message(
          id: 'm3',
          text: 'My outgoing reply',
          isOutgoing: true,
          sequence: 3,
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            chatsProvider.overrideWith(() => _FakeChatsNotifier([groupChat])),
            messagesProvider
                .overrideWith(() => _FakeMessagesNotifier(groupMsgs)),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const ChatScreen(chatId: 'g1'),
          ),
        ),
      );
      await tester.pump();

      final firstLeft = tester.getTopLeft(find.text('First from Priya')).dx;
      final secondLeft = tester.getTopLeft(find.text('Second from Priya')).dx;
      expect(secondLeft, equals(firstLeft));

      final outgoingCenter =
          tester.getCenter(find.text('My outgoing reply')).dx;
      expect(outgoingCenter, greaterThan(400));

      // Direct chat must not show sender name or avatar inside message bubbles.
      const directChat = Chat(id: 'd1', name: 'Priya', isGroup: false);
      const directMsgs = [
        Message(
          id: 'dm1',
          text: 'Hello directly',
          isOutgoing: false,
          senderId: 'u_priya',
          senderName: 'Priya',
          sequence: 1,
        ),
      ];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            chatsProvider.overrideWith(() => _FakeChatsNotifier([directChat])),
            messagesProvider
                .overrideWith(() => _FakeMessagesNotifier(directMsgs)),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const ChatScreen(chatId: 'd1'),
          ),
        ),
      );
      await tester.pump();

      expect(
        find.descendant(
          of: find.byType(MessageBubble),
          matching: find.text('Priya'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byType(MessageBubble),
          matching: find.byType(AppAvatar),
        ),
        findsNothing,
      );
    });

    testWidgets(
        'ChatHistoryScreen arranges font size buttons cleanly with live preview',
        (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const ChatHistoryScreen(),
          ),
        ),
      );

      expect(find.text('Ayubowan! How are you today?'), findsOneWidget);
      expect(find.text('Doing great, thank you!'), findsOneWidget);
      expect(find.text(AppStrings.fontSizeSmall), findsOneWidget);
      expect(find.text(AppStrings.fontSizeMedium), findsOneWidget);
      expect(find.text(AppStrings.fontSizeLarge), findsOneWidget);
      expect(find.text(AppStrings.fontSizeExtraLarge), findsOneWidget);

      await tester.tap(find.text(AppStrings.fontSizeExtraLarge));
      await tester.pump();
      expect(
        container.read(settingsProvider).fontSize,
        MessageFontSize.extraLarge,
      );
      final preview = tester.widget<Text>(
        find.text('Ayubowan! How are you today?'),
      );
      expect(preview.style?.fontSize, MessageFontSize.extraLarge.fontSize);

      await tester.ensureVisible(find.text(AppStrings.showOriginalText).last);
      await tester.tap(find.text(AppStrings.showOriginalText).last);
      await tester.pump();
      expect(container.read(settingsProvider).showOriginalByDefault, isTrue);
    });
  });

  group('Storage management', () {
    testWidgets(
        'Manage Storage shows Photos and Voice tabs, sort, and deletes selected items without touching others',
        (tester) async {
      const chat1 = ChatStorageInfo(
        chatId: 'c1',
        chatName: 'Amaya',
        messageCount: 2,
        messageBytes: 1024,
        imageCount: 1,
        imageBytes: 2048,
        voiceCount: 1,
        voiceBytes: 512,
        items: [
          ChatStorageItem(
            id: 'i1',
            category: StorageCategory.images,
            title: 'photo.jpg',
            bytes: 2048,
          ),
          ChatStorageItem(
            id: 'v1',
            category: StorageCategory.voice,
            title: 'note.m4a',
            bytes: 512,
          ),
        ],
      );
      const chat2 = ChatStorageInfo(
        chatId: 'c2',
        chatName: 'Group Chat',
        isGroup: true,
        imageCount: 1,
        imageBytes: 4096,
      );

      final container = ProviderContainer(
        overrides: [
          storageProvider.overrideWith(
            () => _FakeStorageNotifier(
              const StorageState(chats: [chat1, chat2]),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const ChatStorageDetailScreen(chatId: 'c1'),
          ),
        ),
      );

      expect(find.text(AppStrings.messagesLabel), findsNothing);
      expect(find.text(AppStrings.videosLabel), findsNothing);
      expect(find.text(AppStrings.documentsLabel), findsNothing);
      expect(find.text('${AppStrings.usedSpace}: 3.5 KB'), findsOneWidget);
      expect(find.text('${AppStrings.messagesLabel}: 1.0 KB'), findsOneWidget);
      expect(find.text('${AppStrings.photosTab} (1)'), findsOneWidget);
      expect(find.text('${AppStrings.voiceTab} (1)'), findsOneWidget);
      expect(find.text('photo.jpg'), findsOneWidget);

      // Select photo.jpg -> top bar shows count, Download, and Delete.
      await tester.tap(find.text('photo.jpg'));
      await tester.pump();
      expect(find.text('1 selected'), findsNWidgets(2));
      expect(find.text(AppStrings.download), findsOneWidget);
      expect(find.text(AppStrings.delete), findsOneWidget);

      await tester.tap(find.text(AppStrings.delete));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.delete).last);
      await tester.pumpAndSettle();

      expect(container.read(storageProvider).findChat('c1')?.imageBytes, 0);
      expect(container.read(storageProvider).findChat('c1')?.messageBytes, 1024);
      expect(container.read(storageProvider).findChat('c1')?.voiceBytes, 512);
      expect(container.read(storageProvider).findChat('c2')?.imageBytes, 4096);

      // Switch to Voice tab and verify note.m4a is listed.
      await tester.tap(find.text('${AppStrings.voiceTab} (1)'));
      await tester.pump();
      expect(find.text('note.m4a'), findsOneWidget);
    });

    testWidgets('StorageScreen renders total used and chat list',
        (tester) async {
      const storageState = StorageState(
        chats: [
          ChatStorageInfo(
            chatId: 'c1',
            chatName: 'Amaya',
            messageCount: 3,
            messageBytes: 2048,
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            storageProvider.overrideWith(
              () => _FakeStorageNotifier(storageState),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const StorageScreen(),
          ),
        ),
      );

      expect(find.text(AppStrings.totalUsed), findsOneWidget);
      expect(find.text('Amaya'), findsOneWidget);
      expect(find.text('3 messages'), findsOneWidget);
      expect(find.text('2.0 KB'), findsNWidgets(2));
    });
  });

  group('Group photo view and Home chat selection', () {
    testWidgets(
        'showProfilePhotoOptionsSheet shows View photo option and opens full-screen viewer',
        (tester) async {
      const tinyPngDataUri =
          'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showProfilePhotoOptionsSheet(
                  context,
                  onViewPhoto: () => viewProfilePhoto(
                    context,
                    title: 'LingoNex',
                    photoUrl: tinyPngDataUri,
                  ),
                  onCamera: () {},
                  onGallery: () {},
                  onDelete: () {},
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('View photo'), findsOneWidget);
      expect(find.text(AppStrings.camera), findsOneWidget);
      expect(find.text(AppStrings.gallery), findsOneWidget);

      await tester.tap(find.text('View photo'));
      await tester.pumpAndSettle();
      expect(find.text('LingoNex'), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsOneWidget);
    });

    testWidgets(
        'HomeScreen long-press selection bar pins, mutes, and deletes chats',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer(
        overrides: [
          chatsProvider.overrideWith(() => _FakeChatsNotifier(const [
                Chat(id: 'c1', name: 'Amaya', lastMessage: 'Hi'),
                Chat(
                  id: 'c2',
                  name: 'LingoNex',
                  isGroup: true,
                  lastMessage: 'Hello',
                ),
              ])),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const HomeScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Long press LingoNex to enter multi-select mode.
      await tester.longPress(find.text('LingoNex'));
      await tester.pumpAndSettle();

      expect(find.text('1'), findsOneWidget);
      expect(find.byTooltip('Pin'), findsOneWidget);
      expect(find.byTooltip(AppStrings.delete), findsOneWidget);
      expect(find.byTooltip('Mute'), findsOneWidget);

      // Pin LingoNex -> moves to first in list and shows pin icon.
      await tester.tap(find.byTooltip('Pin'));
      await tester.pumpAndSettle();
      expect(container.read(chatsProvider).first.id, 'c2');
      expect(container.read(chatsProvider).first.isPinned, isTrue);
      expect(find.byIcon(Icons.push_pin), findsOneWidget);

      // Select LingoNex and Mute -> shows mute dialog and displays muted icon.
      await tester.longPress(find.text('LingoNex'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Mute'));
      await tester.pumpAndSettle();
      expect(find.text('Mute notifications?'), findsOneWidget);
      await tester.tap(find.text('Mute').last);
      await tester.pumpAndSettle();
      expect(container.read(chatsProvider).first.isMuted, isTrue);
      expect(find.byIcon(Icons.notifications_off_outlined), findsOneWidget);

      // Select Amaya (personal chat) -> shows "Delete this chat?" and red "Delete chat".
      await tester.longPress(find.text('Amaya'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(AppStrings.delete));
      await tester.pumpAndSettle();
      expect(find.text('Delete this chat?'), findsOneWidget);
      expect(find.text('Also leave group'), findsNothing);
      await tester.tap(find.widgetWithText(TextButton, 'Delete chat'));
      await tester.pumpAndSettle();
      expect(container.read(chatsProvider).map((c) => c.id), ['c2']);

      // Select LingoNex (group chat) -> shows "Delete this group?", "Also leave group", and "Delete group".
      await tester.longPress(find.text('LingoNex'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(AppStrings.delete));
      await tester.pumpAndSettle();
      expect(find.text('Delete this group?'), findsOneWidget);
      expect(find.text('Also leave group'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Delete group'));
      await tester.pumpAndSettle();
      expect(container.read(chatsProvider), isEmpty);
    });

    testWidgets(
        'HomeScreen search includes app contacts not in home chats and avoids duplicating active chat contacts',
        (tester) async {
      const chats = [
        Chat(
          id: 'c1',
          name: 'Amaya',
          otherUserId: 'u-amaya',
          lastMessage: 'Hello',
        ),
      ];
      const contacts = [
        Contact(id: 'u-amaya', name: 'Amaya'),
        Contact(id: 'u-kasun', name: 'Kasun Perera'),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            chatsProvider.overrideWith(() => _FakeChatsNotifier(chats)),
            contactsProvider.overrideWith(
              () => _FakeContactsNotifier(contacts),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const HomeScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Initially only Home chat Amaya appears (not Kasun).
      expect(find.text('Amaya'), findsOneWidget);
      expect(find.text('Kasun Perera'), findsNothing);
      expect(find.text('Contacts on Link2Lanka'), findsNothing);

      // Searching for Kasun shows him under "Contacts on Link2Lanka" instead of "No results".
      await tester.enterText(find.byType(TextField), 'Kasun');
      await tester.pumpAndSettle();
      expect(find.text('Contacts on Link2Lanka'), findsOneWidget);
      expect(find.text('Kasun Perera'), findsOneWidget);
      expect(find.text(AppStrings.noResults), findsNothing);

      // Searching for Amaya shows her existing Home chat once without duplicating her under Contacts.
      await tester.enterText(find.byType(TextField), 'Amaya');
      await tester.pumpAndSettle();
      expect(find.byType(ChatListTile), findsOneWidget);
      expect(find.byType(ContactTile), findsNothing);
      expect(find.text('Contacts on Link2Lanka'), findsNothing);
    });

    test('sortChatsWithPins keeps empty chats below chats with messages', () {
      final earlier = DateTime(2026, 12, 7, 10, 0);
      final later = DateTime(2026, 12, 7, 15, 0);
      final sorted = ChatsNotifier.sortForTest(
        [
          const Chat(id: 'empty-new', name: 'New Contact'),
          Chat(id: 'c1', name: 'Old Chat', lastMessage: 'Hi', lastMessageAt: earlier),
          Chat(id: 'c2', name: 'Recent Chat', lastMessage: 'Hey', lastMessageAt: later),
        ],
        const [],
      );
      expect(sorted.map((c) => c.id), ['c2', 'c1', 'empty-new']);
    });

    testWidgets(
        'Direct ChatAppBar displays formatted phone number instead of Language label',
        (tester) async {
      const directChat = Chat(
        id: 'd-phone',
        name: 'Nirman',
        otherUserId: 'u-nirman',
        otherUserPhone: '+94762069840',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            chatsProvider.overrideWith(() => _FakeChatsNotifier([directChat])),
            messagesProvider.overrideWith(
              () => _FakeMessagesNotifier(const []),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const ChatScreen(chatId: 'd-phone'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(ChatAppBar),
          matching: find.text('Nirman'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(ChatAppBar),
          matching: find.text('+94 762069840'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(ChatAppBar),
          matching: find.textContaining(AppStrings.languageLabel),
        ),
        findsNothing,
      );
    });

    testWidgets(
        'Group sender profile bottom sheet displays sender profile photo via AppAvatar',
        (tester) async {
      const dataUrl =
          'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';
      const groupChat = Chat(id: 'g-avatar', name: 'LingoNew', isGroup: true);
      final msgs = [
        Message(
          id: 'm1',
          text: 'Hello everyone',
          isOutgoing: false,
          senderId: 'u-sala',
          senderName: 'Sala',
          senderPhone: '+94769898757',
          senderPhotoPath: dataUrl,
          createdAt: DateTime(2026, 12, 7, 23, 20),
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            chatsProvider.overrideWith(() => _FakeChatsNotifier([groupChat])),
            messagesProvider.overrideWith(() => _FakeMessagesNotifier(msgs)),
            sessionUserIdProvider.overrideWith((ref) => Stream.value('u-me')),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const ChatScreen(chatId: 'g-avatar'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Sala').first);
      await tester.pumpAndSettle();

      final sheetAvatar = tester.widget<AppAvatar>(
        find.byWidgetPredicate(
          (w) => w is AppAvatar && w.radius == 36 && w.photoPath == dataUrl,
        ),
      );
      expect(sheetAvatar.name, 'Sala');
      expect(find.text('+94 769898757'), findsAtLeastNWidgets(1));
    });
  });
}
