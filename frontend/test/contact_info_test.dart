import 'package:bhasha_bridge/core/constants/app_strings.dart';
import 'package:bhasha_bridge/core/router/route_names.dart';
import 'package:bhasha_bridge/core/theme/app_theme.dart';
import 'package:bhasha_bridge/data/l2l_repository.dart';
import 'package:bhasha_bridge/features/chat/chat_app_bar.dart';
import 'package:bhasha_bridge/features/chat/chat_media_screen.dart';
import 'package:bhasha_bridge/features/chat/chat_screen.dart';
import 'package:bhasha_bridge/features/chat/contact_info_screen.dart';
import 'package:bhasha_bridge/features/chat/message_composer.dart';
import 'package:bhasha_bridge/models/chat.dart';
import 'package:bhasha_bridge/models/chat_storage_info.dart';
import 'package:bhasha_bridge/models/contact.dart';
import 'package:bhasha_bridge/models/message.dart';
import 'package:bhasha_bridge/providers/backend_providers.dart';
import 'package:bhasha_bridge/providers/chats_provider.dart';
import 'package:bhasha_bridge/providers/contacts_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeDirectRepo implements L2LRepository {
  _FakeDirectRepo({
    required this.currentUserId,
    required this.contactInfo,
    this.commonGroups = const [],
    this.storageInfo,
  });

  final String currentUserId;
  DirectContactInfo contactInfo;
  List<CommonGroup> commonGroups;
  ChatStorageInfo? storageInfo;

  final List<({String contactUserId, String name, String phone})> savedEdits =
      [];
  final List<String> clearedChatIds = [];
  final List<String> blockedTargets = [];
  final List<String> unblockedTargets = [];
  final Map<String, String?> chatLanguages = {};
  List<ChatLinkItem> links = const [];

  @override
  String? get userId => currentUserId;

  @override
  bool get isSignedIn => true;

  @override
  Future<bool> isActiveMember(String conversationId) async => true;

  @override
  Future<ConversationDetails?> conversationDetails(
    String conversationId,
  ) async =>
      ConversationDetails(
        id: conversationId,
        isGroup: false,
        name: contactInfo.name,
        avatarUrl: contactInfo.avatarUrl,
      );

  @override
  Future<DirectContactInfo?> fetchDirectContactInfo(
    String conversationId,
  ) async =>
      contactInfo;

  @override
  Future<DirectBlockStatus> getDirectBlockStatus(
    String conversationId,
  ) async =>
      DirectBlockStatus(
        otherUserId: contactInfo.userId,
        blockedByMe: contactInfo.blockedByMe,
        blockedByOther: contactInfo.blockedByOther,
      );

  @override
  Future<List<CommonGroup>> groupsInCommon(String otherUserId) async =>
      commonGroups;

  @override
  Future<ChatStorageInfo> fetchChatStorage(
    Chat chat, {
    int clearedUpToSequence = 0,
    Set<StorageCategory> clearedCategories = const {},
    Set<String> clearedItemIds = const {},
  }) async =>
      storageInfo ??
      ChatStorageInfo(
        chatId: chat.id,
        chatName: chat.name,
        photoPath: chat.photoPath,
      );

  @override
  Future<void> saveContactOverride({
    required String contactUserId,
    required String name,
    required String phone,
  }) async {
    savedEdits.add((contactUserId: contactUserId, name: name, phone: phone));
    contactInfo = DirectContactInfo(
      conversationId: contactInfo.conversationId,
      userId: contactInfo.userId,
      name: name,
      profileName: contactInfo.profileName,
      phone: phone,
      profilePhone: contactInfo.profilePhone,
      avatarUrl: contactInfo.avatarUrl,
      preferredLanguage: contactInfo.preferredLanguage,
      customName: name,
      customPhone: phone,
      blockedByMe: contactInfo.blockedByMe,
      blockedByOther: contactInfo.blockedByOther,
    );
  }

  @override
  Future<void> blockUser(String targetUserId) async {
    blockedTargets.add(targetUserId);
    contactInfo = DirectContactInfo(
      conversationId: contactInfo.conversationId,
      userId: contactInfo.userId,
      name: contactInfo.name,
      profileName: contactInfo.profileName,
      phone: contactInfo.phone,
      profilePhone: contactInfo.profilePhone,
      avatarUrl: contactInfo.avatarUrl,
      preferredLanguage: contactInfo.preferredLanguage,
      customName: contactInfo.customName,
      customPhone: contactInfo.customPhone,
      blockedByMe: true,
      blockedByOther: contactInfo.blockedByOther,
    );
  }

  @override
  Future<void> unblockUser(String targetUserId) async {
    unblockedTargets.add(targetUserId);
    contactInfo = DirectContactInfo(
      conversationId: contactInfo.conversationId,
      userId: contactInfo.userId,
      name: contactInfo.name,
      profileName: contactInfo.profileName,
      phone: contactInfo.phone,
      profilePhone: contactInfo.profilePhone,
      avatarUrl: contactInfo.avatarUrl,
      preferredLanguage: contactInfo.preferredLanguage,
      customName: contactInfo.customName,
      customPhone: contactInfo.customPhone,
      blockedByMe: false,
      blockedByOther: contactInfo.blockedByOther,
    );
  }

  @override
  Future<void> clearConversationHistory(String conversationId) async {
    clearedChatIds.add(conversationId);
    storageInfo = ChatStorageInfo(
      chatId: conversationId,
      chatName: contactInfo.name,
    );
  }

  @override
  Future<List<ChatLinkItem>> fetchChatLinks(
    String conversationId, {
    int clearedUpToSequence = 0,
    bool hideMessages = false,
  }) async =>
      links;

  @override
  Future<String?> getConversationLanguage(String conversationId) async =>
      chatLanguages[conversationId];

  @override
  Future<void> setConversationLanguage(
    String conversationId,
    String? languageCode,
  ) async {
    chatLanguages[conversationId] = languageCode;
  }

  @override
  Future<void> ensureTranslations(String conversationId) async {}

  @override
  Future<void> kickTranslations() async {}

  @override
  Future<List<Chat>> listConversations() async => [
        Chat(
          id: contactInfo.conversationId,
          name: contactInfo.name,
          photoPath: contactInfo.avatarUrl,
        ),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestChatsNotifier extends ChatsNotifier {
  _TestChatsNotifier(this._initial);
  final List<Chat> _initial;

  @override
  List<Chat> build() => _initial;

  @override
  Future<void> refresh() async {}
}

class _TestContactsNotifier extends ContactsNotifier {
  @override
  List<Contact> build() => const [];

  @override
  Future<void> refresh() async {}
}

class _TestMessagesNotifier extends MessagesNotifier {
  _TestMessagesNotifier(this._initial);
  final List<Message> _initial;

  @override
  List<Message> build(String arg) => _initial;

  @override
  Future<void> reload() async {}
}

Widget _wrapRouter({
  required _FakeDirectRepo repo,
  required Widget home,
}) {
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(path: '/', builder: (_, _) => home),
      GoRoute(
        path: RouteNames.contactInfo,
        builder: (_, state) => ContactInfoScreen(
          chatId: Uri.decodeComponent(state.pathParameters['id'] ?? ''),
        ),
      ),
      GoRoute(
        path: RouteNames.chatMedia,
        builder: (_, state) => ChatMediaScreen(
          chatId: Uri.decodeComponent(state.pathParameters['id'] ?? ''),
        ),
      ),
      GoRoute(
        path: RouteNames.storageDetail,
        builder: (_, state) => Scaffold(
          body: Text('STORAGE_DETAIL:${state.pathParameters['id']}'),
        ),
      ),
      GoRoute(
        path: RouteNames.chat,
        builder: (_, state) => Scaffold(
          body: Text('CHAT:${state.pathParameters['id']}'),
        ),
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      repositoryProvider.overrideWithValue(repo),
      sessionUserIdProvider.overrideWith((_) => Stream.value(null)),
      chatsProvider.overrideWith(
        () => _TestChatsNotifier([
          Chat(
            id: repo.contactInfo.conversationId,
            name: repo.contactInfo.name,
          ),
        ]),
      ),
      contactsProvider.overrideWith(_TestContactsNotifier.new),
      messagesProvider.overrideWith(
        () => _TestMessagesNotifier(const [
          Message(
            id: 'm1',
            text: 'வணக்கம்',
            originalText: 'Vanakkam',
            sourceLanguage: 'Tanglish',
            isOutgoing: false,
            sequence: 1,
          ),
        ]),
      ),
    ],
    child: MaterialApp.router(
      theme: AppTheme.light,
      routerConfig: router,
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'Tapping contact name in direct ChatScreen opens ContactInfoScreen',
    (tester) async {
      final repo = _FakeDirectRepo(
        currentUserId: 'u1',
        contactInfo: const DirectContactInfo(
          conversationId: 'd1',
          userId: 'u2',
          name: 'Miruba',
          profileName: 'Miruba',
          phone: '+94771234567',
          profilePhone: '+94771234567',
          preferredLanguage: 'ta',
        ),
      );

      await tester.pumpWidget(
        _wrapRouter(repo: repo, home: const ChatScreen(chatId: 'd1')),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byType(ChatAppBar),
          matching: find.text('Miruba'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ContactInfoScreen), findsOneWidget);
      expect(find.text(AppStrings.contactInfo), findsOneWidget);
      expect(find.text('+94 77 123 4567'), findsOneWidget);
    },
  );

  testWidgets(
    'ContactInfoScreen supports edit contact, shared images, groups in common, clear chat, and block/unblock toggle',
    (tester) async {
      final repo = _FakeDirectRepo(
        currentUserId: 'u1',
        contactInfo: const DirectContactInfo(
          conversationId: 'd1',
          userId: 'u2',
          name: 'Miruba',
          profileName: 'Miruba',
          phone: '+94771234567',
          profilePhone: '+94771234567',
          preferredLanguage: 'ta',
        ),
        commonGroups: const [
          CommonGroup(
            id: 'g1',
            name: 'LingoNex',
            memberCount: 4,
            memberNames: 'Chathumee, Nisansala, Miruba',
          ),
        ],
        storageInfo: const ChatStorageInfo(
          chatId: 'd1',
          chatName: 'Miruba',
          imageCount: 1,
          imageBytes: 4096,
          items: [
            ChatStorageItem(
              id: 'img1',
              category: StorageCategory.images,
              title: 'pic.png',
              bytes: 4096,
            ),
          ],
        ),
      );

      await tester.pumpWidget(
        _wrapRouter(repo: repo, home: const ContactInfoScreen(chatId: 'd1')),
      );
      await tester.pumpAndSettle();

      // Profile, personal translation language, media/storage, and groups in common are visible.
      expect(find.text('Miruba'), findsOneWidget);
      expect(find.text('+94 77 123 4567'), findsOneWidget);
      // Edit contact button below profile card was removed (top-right pencil kept).
      expect(find.text(AppStrings.editContact), findsNothing);
      expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
      expect(find.text(AppStrings.personalTranslationLanguage), findsOneWidget);
      expect(find.text(AppStrings.mediaLinksVoice), findsOneWidget);
      expect(find.text(AppStrings.manageStorage), findsOneWidget);
      expect(find.text('pic.png'), findsOneWidget);
      expect(find.text(AppStrings.groupsInCommonSingle), findsOneWidget);
      expect(find.text('LingoNex'), findsOneWidget);

      // Personal translation language updates for this chat only.
      await tester.tap(find.text(AppStrings.personalTranslationLanguage));
      await tester.pumpAndSettle();
      await tester.tap(find.text('தமிழ்'));
      await tester.pumpAndSettle();
      expect(repo.chatLanguages['d1'], 'ta');

      // Edit contact updates name & phone.
      await tester.tap(find.byIcon(Icons.edit_outlined).first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Miruba Work');
      await tester.enterText(find.byType(TextField).last, '+94770001111');
      await tester.tap(find.text(AppStrings.save));
      await tester.pumpAndSettle();

      expect(repo.savedEdits.length, 1);
      expect(repo.savedEdits.first.name, 'Miruba Work');
      expect(repo.savedEdits.first.phone, '+94770001111');
      expect(find.text('Miruba Work'), findsOneWidget);

      // Block contact turns button into Unblock {name}.
      await tester.scrollUntilVisible(
        find.text('Block Miruba Work'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Block Miruba Work'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.block));
      await tester.pumpAndSettle();

      expect(repo.blockedTargets, ['u2']);
      expect(find.text('Unblock Miruba Work'), findsOneWidget);

      // Unblock restores Block {name}.
      await tester.tap(find.text('Unblock Miruba Work'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.unblock));
      await tester.pumpAndSettle();

      expect(repo.unblockedTargets, ['u2']);
      expect(find.text('Block Miruba Work'), findsOneWidget);

      // Clear chat clears history.
      await tester.tap(find.text(AppStrings.clearChat));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.clearChat).last);
      await tester.pumpAndSettle();

      expect(repo.clearedChatIds, ['d1']);
    },
  );

  testWidgets(
    'ChatScreen disables messaging when blocked by other user and hides unblock option',
    (tester) async {
      final repo = _FakeDirectRepo(
        currentUserId: 'u2',
        contactInfo: const DirectContactInfo(
          conversationId: 'd1',
          userId: 'u1',
          name: 'Kavishan',
          profileName: 'Kavishan',
          blockedByMe: false,
          blockedByOther: true,
        ),
      );

      await tester.pumpWidget(
        _wrapRouter(repo: repo, home: const ChatScreen(chatId: 'd1')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(MessageComposer), findsNothing);
      expect(find.text(AppStrings.blockedByOtherNotice), findsOneWidget);
      expect(find.text(AppStrings.unblock), findsNothing);
    },
  );

  testWidgets(
    'ChatMediaScreen switches between Photos, Links, and Voice tabs',
    (tester) async {
      final repo = _FakeDirectRepo(
        currentUserId: 'u1',
        contactInfo: const DirectContactInfo(
          conversationId: 'd1',
          userId: 'u2',
          name: 'Miruba',
          profileName: 'Miruba',
        ),
        storageInfo: const ChatStorageInfo(
          chatId: 'd1',
          chatName: 'Miruba',
          imageCount: 1,
          imageBytes: 2048,
          voiceCount: 1,
          voiceBytes: 1024,
          items: [
            ChatStorageItem(
              id: 'img1',
              category: StorageCategory.images,
              title: 'sunset.jpg',
              bytes: 2048,
            ),
            ChatStorageItem(
              id: 'v1',
              category: StorageCategory.voice,
              title: 'voice_01.m4a',
              bytes: 1024,
            ),
          ],
        ),
      )..links = const [
          ChatLinkItem(
            messageId: 'm2',
            url: 'https://link2lanka.app',
            messageText: 'Check https://link2lanka.app',
          ),
        ];

      await tester.pumpWidget(
        _wrapRouter(repo: repo, home: const ChatMediaScreen(chatId: 'd1')),
      );
      await tester.pumpAndSettle();

      expect(find.text('sunset.jpg'), findsOneWidget);

      await tester.tap(find.text('${AppStrings.linksTab} (1)'));
      await tester.pumpAndSettle();
      expect(find.text('https://link2lanka.app'), findsOneWidget);

      await tester.tap(find.text('${AppStrings.voiceTab} (1)'));
      await tester.pumpAndSettle();
      expect(find.text('voice_01.m4a'), findsOneWidget);
    },
  );
}
