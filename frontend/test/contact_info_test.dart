import 'dart:convert';

import 'package:bhasha_bridge/core/constants/app_strings.dart';
import 'package:bhasha_bridge/core/router/route_names.dart';
import 'package:bhasha_bridge/core/theme/app_theme.dart';
import 'package:bhasha_bridge/core/utils/document_service.dart';
import 'package:bhasha_bridge/core/utils/local_preferences.dart';
import 'package:bhasha_bridge/data/l2l_repository.dart';
import 'package:bhasha_bridge/features/chat/chat_app_bar.dart';
import 'package:bhasha_bridge/features/chat/chat_media_screen.dart';
import 'package:bhasha_bridge/features/chat/chat_screen.dart';
import 'package:bhasha_bridge/features/chat/contact_info_screen.dart';
import 'package:bhasha_bridge/features/chat/mention_text.dart';
import 'package:bhasha_bridge/features/chat/message_bubble.dart';
import 'package:bhasha_bridge/features/chat/message_composer.dart';
import 'package:bhasha_bridge/features/chat/photo_send_preview_screen.dart';
import 'package:bhasha_bridge/features/chat/photo_viewer_screen.dart';
import 'package:bhasha_bridge/features/home/chat_list_tile.dart';
import 'package:bhasha_bridge/models/chat.dart';
import 'package:bhasha_bridge/models/chat_storage_info.dart';
import 'package:bhasha_bridge/models/contact.dart';
import 'package:bhasha_bridge/models/message.dart';
import 'package:bhasha_bridge/models/user_profile.dart';
import 'package:bhasha_bridge/providers/backend_providers.dart';
import 'package:bhasha_bridge/providers/chats_provider.dart';
import 'package:bhasha_bridge/providers/contacts_provider.dart';
import 'package:bhasha_bridge/providers/profile_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  final List<({String contactUserId, String? avatarUrl})> savedAvatarEdits = [];
  final Map<String, ChatPinState> remotePinnedStates = {};
  final List<String> clearedChatIds = [];
  final List<String> blockedTargets = [];
  final List<String> unblockedTargets = [];
  final Map<String, String?> chatLanguages = {};
  final List<({String fileName, String mimeType, int byteLength})> sentDocs = [];
  final Map<String, ({String name, String phone})> savedOverrides = {};
  String createdDirectChatId = 'direct-u2';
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
    savedOverrides[contactUserId] = (name: name, phone: phone);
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
  Future<void> saveContactAvatarOverride({
    required String contactUserId,
    required String? avatarUrl,
  }) async {
    savedAvatarEdits.add((contactUserId: contactUserId, avatarUrl: avatarUrl));
    final normalized = (avatarUrl ?? '').trim();
    contactInfo = DirectContactInfo(
      conversationId: contactInfo.conversationId,
      userId: contactInfo.userId,
      name: contactInfo.name,
      profileName: contactInfo.profileName,
      phone: contactInfo.phone,
      profilePhone: contactInfo.profilePhone,
      avatarUrl: normalized.isEmpty ? null : normalized,
      preferredLanguage: contactInfo.preferredLanguage,
      customName: contactInfo.customName,
      customPhone: contactInfo.customPhone,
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
  Future<List<Message>> fetchMessages(
    String conversationId, {
    int limit = 60,
    int? beforeSequence,
    String? otherAvatarPath,
  }) async =>
      const [];

  @override
  Future<void> markDelivered(String conversationId) async {}

  @override
  Future<void> markRead(String conversationId, int upToSequence) async {}

  @override
  Future<({String name, String phone})?> getSavedContactOverride(
    String contactUserId,
  ) async =>
      savedOverrides[contactUserId];

  @override
  Future<String> createDirect(String otherUserId) async => createdDirectChatId;

  @override
  Future<void> sendDocumentAttachment({
    required String conversationId,
    required String clientMessageId,
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    String caption = '',
    String? replyToId,
  }) async {
    sentDocs.add((
      fileName: fileName,
      mimeType: mimeType,
      byteLength: bytes.length,
    ));
  }

  @override
  Future<List<Chat>> listConversations() async => [
        Chat(
          id: contactInfo.conversationId,
          name: contactInfo.name,
          photoPath: contactInfo.avatarUrl,
        ),
      ];

  @override
  Future<Map<String, ChatPinState>> fetchPinnedMessageStates({
    String? conversationId,
  }) async {
    if (conversationId != null) {
      final state = remotePinnedStates[conversationId];
      return state == null ? const {} : {conversationId: state};
    }
    return Map<String, ChatPinState>.from(remotePinnedStates);
  }

  @override
  Future<void> savePinnedMessageState({
    required String conversationId,
    required String? messageId,
    DateTime? pinnedAt,
    String? pinnedByName,
  }) async {
    final prev = remotePinnedStates[conversationId];
    final nextEvents = List<ChatPinEvent>.from(prev?.events ?? const []);
    final cleanId =
        (messageId == null || messageId.trim().isEmpty) ? null : messageId.trim();
    final effectiveAt = (pinnedAt ?? DateTime.now().toUtc()).toUtc();
    if (cleanId != null) {
      nextEvents.add((
        messageId: cleanId,
        pinnedAt: effectiveAt,
        pinnedById: currentUserId,
        pinnedByName: pinnedByName,
      ));
    }
    remotePinnedStates[conversationId] = (
      activeMessageId: cleanId,
      activePinnedAt: cleanId == null ? null : effectiveAt,
      activePinnedById: cleanId == null ? null : currentUserId,
      activePinnedByName: cleanId == null ? null : pinnedByName,
      events: nextEvents,
    );
  }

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
  List<Message>? initialMessages,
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
        () => _TestMessagesNotifier(
          initialMessages ??
              const [
                Message(
                  id: 'm1',
                  text: 'வணக்கம்',
                  originalText: 'Vanakkam',
                  sourceLanguage: 'Tanglish',
                  isOutgoing: false,
                  sequence: 1,
                ),
              ],
        ),
      ),
    ],
    child: MaterialApp.router(
      theme: AppTheme.light,
      routerConfig: router,
    ),
  );
}

void main() {
  const permChannel = MethodChannel('flutter.baseflow.com/permissions/methods');
  const contactsChannel =
      MethodChannel('com.bhashabridge.bhasha_bridge/device_contacts');

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(permChannel, (call) async {
      if (call.method == 'requestPermissions') {
        return <int, int>{2: 1}; // Permission.contacts: granted
      }
      return 1;
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      contactsChannel,
      (call) async => 'updated',
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(permChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(contactsChannel, null);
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
      expect(find.text('+94 771234567'), findsOneWidget);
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
      expect(find.text('+94 771234567'), findsOneWidget);
      // Edit contact button below profile card was removed (top-right pencil kept).
      expect(find.text(AppStrings.editContact), findsNothing);
      expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
      expect(find.text(AppStrings.personalTranslationLanguage), findsOneWidget);
      expect(find.text(AppStrings.mediaLinksVoice), findsOneWidget);
      expect(find.text(AppStrings.manageStorage), findsOneWidget);
      expect(find.text('pic.png'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text(AppStrings.groupsInCommonSingle),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(AppStrings.groupsInCommonSingle), findsOneWidget);
      expect(find.text('LingoNex'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text(AppStrings.personalTranslationLanguage),
        -150,
        scrollable: find.byType(Scrollable).first,
      );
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
      await tester.scrollUntilVisible(
        find.text('Miruba Work'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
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

  testWidgets(
    'ChatListTile shows last message and sent time below name, and ChatScreen shows date pills and updated composer',
    (tester) async {
      final now = DateTime.now();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ChatListTile(
              chat: Chat(
                id: 'd1',
                name: 'Miruba',
                lastMessage: 'Peace be upon you',
                lastMessageAt: now,
              ),
              onTap: () {},
            ),
          ),
        ),
      );

      expect(find.text('Miruba'), findsOneWidget);
      expect(find.text('Peace be upon you'), findsOneWidget);
      final hh = now.hour.toString().padLeft(2, '0');
      final mm = now.minute.toString().padLeft(2, '0');
      expect(find.text('$hh:$mm'), findsOneWidget);

      final repo = _FakeDirectRepo(
        currentUserId: 'u1',
        contactInfo: const DirectContactInfo(
          conversationId: 'd1',
          userId: 'u2',
          name: 'Miruba',
          profileName: 'Miruba',
        ),
      );
      await tester.pumpWidget(
        _wrapRouter(repo: repo, home: const ChatScreen(chatId: 'd1')),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.emoji_emotions_outlined), findsOneWidget);
      expect(find.byIcon(Icons.attach_file), findsOneWidget);
      expect(find.byIcon(Icons.mic_none), findsOneWidget);

      await tester.tap(find.byIcon(Icons.attach_file));
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.photosTab), findsOneWidget);
      expect(find.text(AppStrings.camera), findsOneWidget);
      expect(find.text('Share contact'), findsOneWidget);
    },
  );

  testWidgets(
    'PhotoSendPreviewScreen shows confirmation caption bar, caps at 5 photos, rotates, and returns selected photos',
    (tester) async {
      final pngBytes = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
      );
      final initial = List.generate(
        6,
        (i) => PendingPhotoItem(
          bytes: pngBytes,
          fileName: 'photo_$i.png',
          mimeType: 'image/png',
        ),
      );
      List<PendingPhotoItem>? result;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  result = await Navigator.push<List<PendingPhotoItem>>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => PhotoSendPreviewScreen(
                        initialPhotos: initial,
                        recipientName: 'Miruba',
                      ),
                    ),
                  );
                },
                child: const Text('Open preview'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open preview'));
      await tester.pumpAndSettle();

      // Capped to 5 photos and displays Cancel, Download, Rotate, Sticker, Pencil.
      expect(find.text('1/5'), findsOneWidget);
      expect(find.text('Miruba'), findsOneWidget);
      expect(find.text('Add a caption...'), findsOneWidget);
      expect(find.byTooltip(AppStrings.cancel), findsOneWidget);
      expect(find.byTooltip(AppStrings.download), findsOneWidget);
      expect(find.byTooltip('Rotate'), findsOneWidget);
      expect(find.byTooltip('Sticker'), findsOneWidget);
      expect(find.byTooltip('Pencil'), findsOneWidget);

      await tester.tap(find.byTooltip('Sticker'));
      await tester.pumpAndSettle();
      expect(find.text('🙏 Ayubowan!'), findsOneWidget);
      await tester.tap(find.text('🙏 Ayubowan!'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Undo'), findsOneWidget);

      await tester.tap(find.byTooltip('Pencil'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(InteractiveViewer), const Offset(40, 40));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Rotate'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'See this photo');
      await tester.tap(find.byIcon(Icons.send));
      await tester.pump();
      for (var i = 0; i < 30; i++) {
        if (result != null) {
          break;
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.length, 5);
      expect(result!.first.caption, 'See this photo');
      expect(result!.first.stickers, isNotEmpty);
      expect(result!.first.strokes, isNotEmpty);
    },
  );

  testWidgets(
    'PhotoViewerScreen shows 3 top actions, 3-dots menu items, and Delete for me confirmation',
    (tester) async {
      const dataUrl =
          'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';
      final repo = _FakeDirectRepo(
        currentUserId: 'u1',
        contactInfo: const DirectContactInfo(
          conversationId: 'd1',
          userId: 'u2',
          name: 'Miruba',
          profileName: 'Miruba',
        ),
      );

      await tester.pumpWidget(
        _wrapRouter(
          repo: repo,
          home: PhotoViewerScreen(
            imageUrl: dataUrl,
            fileName: 'schedule.png',
            senderName: 'You',
            sentAt: DateTime(2026, 12, 2, 19, 27),
            chatId: 'd1',
            messageId: 'm1',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('You'), findsOneWidget);
      expect(find.text('2 December, 19:27'), findsOneWidget);
      expect(find.byIcon(Icons.download_outlined), findsOneWidget);
      expect(find.byIcon(Icons.shortcut), findsOneWidget);
      expect(find.byTooltip('More options'), findsOneWidget);

      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();

      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Share'), findsOneWidget);
      expect(find.text('Star'), findsOneWidget);
      expect(find.text('Show in chat'), findsOneWidget);
      expect(find.text('Rotate'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);

      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(find.text('Delete for me'), findsOneWidget);
      expect(find.text(AppStrings.cancel), findsOneWidget);
    },
  );

  testWidgets(
    'PhotoViewerScreen navigates across multiple shared photos via swipe and next button',
    (tester) async {
      const dataUrl =
          'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';
      final repo = _FakeDirectRepo(
        currentUserId: 'u1',
        contactInfo: const DirectContactInfo(
          conversationId: 'd1',
          userId: 'u2',
          name: 'Miruba',
          profileName: 'Miruba',
        ),
      );

      await tester.pumpWidget(
        _wrapRouter(
          repo: repo,
          home: PhotoViewerScreen(
            items: [
              PhotoViewerItem(
                imageUrl: dataUrl,
                fileName: 'first.png',
                senderName: 'You',
                sentAt: DateTime(2026, 12, 2, 19, 27),
                chatId: 'd1',
                messageId: 'm1',
              ),
              PhotoViewerItem(
                imageUrl: dataUrl,
                fileName: 'second.png',
                senderName: 'Miruba',
                sentAt: DateTime(2026, 12, 2, 19, 30),
                chatId: 'd1',
                messageId: 'm2',
              ),
            ],
            initialIndex: 0,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('You'), findsOneWidget);
      expect(find.textContaining('1 / 2'), findsOneWidget);

      await tester.tap(find.byTooltip('Next photo'));
      await tester.pumpAndSettle();

      expect(find.text('Miruba'), findsOneWidget);
      expect(find.textContaining('2 / 2'), findsOneWidget);
    },
  );

  testWidgets(
    'ChatScreen long-press shows selection bar with back, count, reply, star, delete, forward, and 3-dots (Info, Copy, Pin)',
    (tester) async {
      final repo = _FakeDirectRepo(
        currentUserId: 'u1',
        contactInfo: const DirectContactInfo(
          conversationId: 'd1',
          userId: 'u2',
          name: 'Miruba',
          profileName: 'Miruba',
        ),
      );

      await tester.pumpWidget(
        _wrapRouter(
          repo: repo,
          home: const ChatScreen(chatId: 'd1'),
          initialMessages: [
            const Message(
              id: 'm1',
              text: 'Hello first',
              isOutgoing: false,
              sequence: 1,
            ),
            Message(
              id: 'm2',
              text: 'Hello second',
              isOutgoing: true,
              sequence: 2,
              status: DeliveryStatus.read,
              deliveredAt: DateTime(2026, 12, 6, 5, 10),
              readAt: DateTime(2026, 12, 6, 5, 11),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.longPress(find.text('Hello first'));
      await tester.pumpAndSettle();

      expect(find.byTooltip(AppStrings.clearSelection), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.byTooltip(AppStrings.reply), findsOneWidget);
      expect(find.byTooltip('Star'), findsOneWidget);
      expect(find.byTooltip(AppStrings.delete), findsOneWidget);
      expect(find.byTooltip('Forward'), findsOneWidget);
      expect(find.byTooltip('More options'), findsOneWidget);

      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();

      expect(find.text('Info'), findsOneWidget);
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Pin'), findsOneWidget);

      await tester.tap(find.text('Pin'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.push_pin), findsAtLeastNWidgets(1));
      expect(find.text('You pinned a message.'), findsOneWidget);

      await tester.tap(find.text('You pinned a message.'));
      await tester.pumpAndSettle();

      // Unpinning removes active banner, but "You pinned a message." remains in chat.
      await tester.tap(find.byTooltip('Unpin'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Unpin'), findsNothing);
      expect(find.text('You pinned a message.'), findsOneWidget);

      // Message Info displays the message + Read & Delivered times only.
      await tester.longPress(find.text('Hello second'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Info'));
      await tester.pumpAndSettle();

      expect(find.text('Message info'), findsOneWidget);
      expect(find.text('Hello second'), findsAtLeastNWidgets(2));
      expect(find.text('Read'), findsOneWidget);
      expect(find.text('Delivered'), findsOneWidget);
      expect(find.textContaining('05:11'), findsOneWidget);
      expect(find.textContaining('05:10'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      // Multi-select increments count cleanly.
      await tester.longPress(find.text('Hello first'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hello second'));
      await tester.pumpAndSettle();
      expect(find.text('2'), findsOneWidget);
    },
  );

  testWidgets(
    'MessageComposer attachment sheet shows Document button and invokes onPickDocument',
    (tester) async {
      var documentTapped = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: MessageComposer(
              onSend: (_) {},
              onPickPhoto: () {},
              onOpenCamera: () {},
              onPickDocument: () => documentTapped = true,
              onShareContact: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Attachments'));
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.photosTab), findsOneWidget);
      expect(find.text(AppStrings.camera), findsOneWidget);
      expect(find.text('Document'), findsOneWidget);
      expect(find.text('Share contact'), findsOneWidget);

      await tester.tap(find.text('Document'));
      await tester.pumpAndSettle();
      expect(documentTapped, isTrue);
    },
  );

  testWidgets(
    'Document attachment bubble renders file badge cleanly and triggers open handler on tap',
    (tester) async {
      var opened = false;
      final docMessage = Message(
        id: 'doc-1',
        text: '📄 contract.pdf',
        originalText: '📄 contract.pdf',
        isOutgoing: true,
        sequence: 10,
        status: DeliveryStatus.sent,
        createdAt: DateTime(2026, 12, 6, 10, 15),
        attachmentUrl: 'https://example.com/contract.pdf',
        attachmentMimeType: 'application/pdf',
        attachmentFileName: 'contract.pdf',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: MessageBubble(
              message: docMessage,
              isGroup: false,
              showOriginalByDefault: false,
              onOpenDocument: () => opened = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('contract.pdf'), findsOneWidget);
      expect(find.text('PDF • Tap to open'), findsOneWidget);
      expect(find.text('📄 contract.pdf'), findsNothing);

      await tester.tap(find.text('contract.pdf'));
      await tester.pumpAndSettle();
      expect(opened, isTrue);
    },
  );

  test('MessagesNotifier.sendDocument uploads document bytes via repository', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = _FakeDirectRepo(
      currentUserId: 'u1',
      contactInfo: const DirectContactInfo(
        conversationId: 'd1',
        userId: 'u2',
        name: 'Miruba',
        profileName: 'Miruba',
        phone: '+94771234567',
        profilePhone: '+94771234567',
      ),
    );
    final container = ProviderContainer(
      overrides: [repositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);

    final sub = container.listen(messagesProvider('d1'), (_, _) {});
    addTearDown(sub.close);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    await container
        .read(messagesProvider('d1').notifier)
        .sendDocument(
          bytes: Uint8List.fromList([1, 2, 3, 4]),
          fileName: 'syllabus.pdf',
          mimeType: 'application/pdf',
        );

    expect(repo.sentDocs, hasLength(1));
    expect(repo.sentDocs.first.fileName, 'syllabus.pdf');
    expect(repo.sentDocs.first.mimeType, 'application/pdf');
    expect(repo.sentDocs.first.byteLength, 4);
  });

  testWidgets(
    'ChatListTile prefixes group last messages with sender name and media icons',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Column(
              children: [
                ChatListTile(
                  chat: const Chat(
                    id: 'g1',
                    name: 'LingoNex',
                    isGroup: true,
                    lastMessageSenderName: 'Nirman-Pugoda',
                    lastMessage: 'personal profile?',
                  ),
                  onTap: () {},
                ),
                ChatListTile(
                  chat: const Chat(
                    id: 'g2',
                    name: 'Lanka hotel food delivery',
                    isGroup: true,
                    lastMessageSenderName: 'LANKA',
                    lastMessage: '📷 Photo',
                    lastMessageAttachmentMimeType: 'image/jpeg',
                  ),
                  onTap: () {},
                ),
                ChatListTile(
                  chat: const Chat(
                    id: 'g3',
                    name: 'Devs',
                    isGroup: true,
                    lastMessageSenderName: 'Nirman-Pugoda',
                    lastMessage: '📄 app-release.apk',
                    lastMessageAttachmentMimeType: 'application/vnd.android.package-archive',
                    lastMessageAttachmentFileName: 'app-release.apk',
                  ),
                  onTap: () {},
                ),
                ChatListTile(
                  chat: const Chat(
                    id: 'd1',
                    name: 'Sachini',
                    isGroup: false,
                    lastMessageSenderName: 'Sachini',
                    lastMessage: 'Nidida',
                  ),
                  onTap: () {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Nirman-Pugoda: personal profile?'), findsOneWidget);
      expect(find.text('LANKA: '), findsOneWidget);
      expect(find.text('Photo'), findsOneWidget);
      expect(find.byIcon(Icons.photo_outlined), findsOneWidget);
      expect(find.text('Nirman-Pugoda: '), findsOneWidget);
      expect(find.text('app-release.apk'), findsOneWidget);
      expect(find.byIcon(Icons.insert_drive_file_outlined), findsOneWidget);
      // Direct chats do not prefix sender name.
      expect(find.text('Nidida'), findsOneWidget);
      expect(find.text('Sachini: Nidida'), findsNothing);
    },
  );

  test('Message phone-change marker encodes and parses round-trip cleanly', () {
    final encoded = Message.encodePhoneChangeMarker(
      actorName: 'Sandagomi UOJ',
      oldPhone: '+94771112222',
      newPhone: '+94779998888',
      actorId: 'u-sandagomi',
    );
    final decoded = Message.parsePhoneChangeMarker(encoded);
    expect(decoded, isNotNull);
    expect(decoded!.actorName, 'Sandagomi UOJ');
    expect(decoded.oldPhone, '+94771112222');
    expect(decoded.newPhone, '+94779998888');
    expect(decoded.actorId, 'u-sandagomi');
  });

  testWidgets(
    'ChatScreen displays tappable phone-number-changed banner and opens Message new number dialog',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final repo = _FakeDirectRepo(
        currentUserId: 'u1',
        contactInfo: const DirectContactInfo(
          conversationId: 'g1',
          userId: 'u2',
          name: 'Sandagomi UOJ CS',
          profileName: 'Sandagomi UOJ CS',
          phone: '+94779998888',
          profilePhone: '+94779998888',
        ),
      );
      // Pre-mark user u2 as an already saved contact matching Image 2.
      repo.savedOverrides['u2'] = (
        name: 'Sandagomi UOJ CS',
        phone: '+94779998888',
      );
      repo.createdDirectChatId = 'd-new-u2';

      await tester.pumpWidget(
        _wrapRouter(
          repo: repo,
          home: const ChatScreen(chatId: 'g1'),
          initialMessages: const [
            Message(
              id: 'ev-phone-1',
              text: '',
              isOutgoing: false,
              type: MessageType.system,
              sequence: 1,
              eventType: 'phone_number_changed',
              eventActorId: 'u2',
              eventActorName: 'Sandagomi-Rathnapura UOJ(CS)',
              eventMetadata: {
                'actor_name': 'Sandagomi-Rathnapura UOJ(CS)',
                'old_phone': '+94771112222',
                'new_phone': '+94779998888',
              },
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Sandagomi-Rathnapura UOJ(CS) changed their phone number to a new number.',
        ),
        findsOneWidget,
      );
      expect(find.text('Message or add the new number'), findsOneWidget);

      await tester.tap(find.text('Message or add the new number'));
      await tester.pumpAndSettle();

      expect(find.text('Sandagomi UOJ CS is already added'), findsOneWidget);
      expect(find.text('Got it'), findsOneWidget);
      expect(find.text('Message new number'), findsOneWidget);

      await tester.tap(find.text('Message new number'));
      await tester.pumpAndSettle();

      expect(find.text('CHAT:d-new-u2'), findsOneWidget);
    },
  );

  testWidgets(
    'ChatScreen hides phone-number-changed banner when event actor is current user',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final repo = _FakeDirectRepo(
        currentUserId: 'u1',
        contactInfo: const DirectContactInfo(
          conversationId: 'g1',
          userId: 'u2',
          name: 'Miruba',
          profileName: 'Miruba',
          phone: '+94771234567',
          profilePhone: '+94771234567',
        ),
      );

      await tester.pumpWidget(
        _wrapRouter(
          repo: repo,
          home: const ChatScreen(chatId: 'g1'),
          initialMessages: const [
            Message(
              id: 'ev-self-phone',
              text: '',
              isOutgoing: false,
              type: MessageType.system,
              sequence: 1,
              eventType: 'phone_number_changed',
              eventActorId: 'u1',
              eventActorName: 'Me',
              eventMetadata: {
                'actor_name': 'Me',
                'old_phone': '+94771111111',
                'new_phone': '+94772222222',
              },
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('changed your phone number'), findsNothing);
      expect(find.textContaining('changed their phone number'), findsNothing);
    },
  );

  testWidgets(
    'Tapping phone-number-changed banner for unsaved contact offers Add to contacts then shows already added',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final repo = _FakeDirectRepo(
        currentUserId: 'u1',
        contactInfo: const DirectContactInfo(
          conversationId: 'g1',
          userId: 'u2',
          name: 'Sandagomi UOJ CS',
          profileName: 'Sandagomi UOJ CS',
          phone: '+94779998888',
          profilePhone: '+94779998888',
        ),
      );

      await tester.pumpWidget(
        _wrapRouter(
          repo: repo,
          home: const ChatScreen(chatId: 'g1'),
          initialMessages: const [
            Message(
              id: 'ev-unsaved-phone',
              text: '',
              isOutgoing: false,
              type: MessageType.system,
              sequence: 1,
              eventType: 'phone_number_changed',
              eventActorId: 'u2',
              eventActorName: 'Sandagomi-Rathnapura UOJ(CS)',
              eventMetadata: {
                'actor_name': 'Sandagomi-Rathnapura UOJ(CS)',
                'old_phone': '+94771112222',
                'new_phone': '+94779998888',
              },
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Message or add the new number'));
      await tester.pumpAndSettle();

      expect(find.text('Got it'), findsOneWidget);
      expect(find.text('Add to contacts'), findsOneWidget);
      expect(find.text('Message new number'), findsOneWidget);

      await tester.tap(find.text('Add to contacts'));
      await tester.pumpAndSettle();

      expect(find.text('Add contact'), findsOneWidget);
      await tester.tap(find.text(AppStrings.save));
      await tester.pumpAndSettle();

      expect(repo.savedOverrides['u2']?.phone, '+94779998888');

      // Re-opening the alert now shows the already-added state cleanly.
      await tester.tap(find.text('Message or add the new number'));
      await tester.pumpAndSettle();
      expect(
        find.text('Sandagomi-Rathnapura UOJ(CS) is already added'),
        findsOneWidget,
      );
      expect(find.text('Add to contacts'), findsNothing);
    },
  );

  testWidgets(
    'MessageComposer @ mention picker filters group members and inserts selected mention',
    (tester) async {
      String? sentText;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: MessageComposer(
                onSend: (v) => sentText = v,
                mentionCandidates: const [
                  MentionCandidate(
                    id: '__all__',
                    name: 'all',
                    subtitle: 'Mention all members in this chat',
                    isAll: true,
                  ),
                  MentionCandidate(
                    id: 'u2',
                    name: 'Miruba UOJ',
                    subtitle: 'தமிழ்',
                  ),
                  MentionCandidate(
                    id: 'u3',
                    name: 'Nisansala UOJ (CS)',
                    subtitle: 'සිංහල',
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      // Email-like text with '@' does not trigger mention picker.
      await tester.enterText(find.byType(TextField), 'user@domain');
      await tester.pumpAndSettle();
      expect(find.text('Mention all members in this chat'), findsNothing);

      // Typing '@' at start opens all + group members.
      await tester.enterText(find.byType(TextField), '@');
      await tester.pumpAndSettle();
      expect(find.text('all'), findsOneWidget);
      expect(find.text('Mention all members in this chat'), findsOneWidget);
      expect(find.text('Miruba UOJ'), findsOneWidget);
      expect(find.text('Nisansala UOJ (CS)'), findsOneWidget);

      // Filtering narrows down candidates cleanly.
      await tester.enterText(find.byType(TextField), '@Mir');
      await tester.pumpAndSettle();
      expect(find.text('Miruba UOJ'), findsOneWidget);
      expect(find.text('Nisansala UOJ (CS)'), findsNothing);

      await tester.tap(find.text('Miruba UOJ'));
      await tester.pumpAndSettle();

      // Popup closes and text inserts '@Miruba UOJ '.
      expect(find.text('Mention all members in this chat'), findsNothing);
      await tester.tap(find.byTooltip(AppStrings.send));
      await tester.pumpAndSettle();
      expect(sentText, '@Miruba UOJ');
    },
  );

  testWidgets(
    'Group MessageBubble highlights member mentions and pills self/all mentions',
    (tester) async {
      final msg = Message(
        id: 'm-mention-1',
        text: '@Chathumee Ransisi @Nisansala UOJ (CS) please check',
        originalText: '@Chathumee Ransisi @Nisansala UOJ (CS) please check',
        isOutgoing: false,
        senderId: 'u3',
        senderName: 'Nirman-Pugoda UOJ',
        sourceLanguage: '',
        createdAt: DateTime(2026, 12, 6, 9, 48),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: MessageBubble(
              message: msg,
              isGroup: true,
              showOriginalByDefault: false,
              currentUserName: 'Chathumee Ransisi',
              mentionNames: const [
                'Chathumee Ransisi',
                'Nisansala UOJ (CS)',
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Self mention renders inside a pill WidgetSpan Text widget.
      expect(find.text('@Chathumee Ransisi'), findsOneWidget);
      // Full message text spans are rendered cleanly.
      expect(
        find.textContaining('Nisansala UOJ (CS)', findRichText: true),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Short MessageBubble footer scales cleanly without RenderFlex overflow',
    (tester) async {
      final msg = Message(
        id: 'm-short-1',
        text: 'Hi',
        isOutgoing: true,
        status: DeliveryStatus.read,
        createdAt: DateTime(2026, 12, 6, 22, 0),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Align(
              alignment: Alignment.topRight,
              child: SizedBox(
                width: 72,
                child: MessageBubble(
                  message: msg,
                  isGroup: false,
                  showOriginalByDefault: false,
                  isPinned: true,
                  isStarred: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Hi'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ContactInfoScreen avatar shows camera badge and opens photo options sheet (View photo, Camera, Gallery, Delete Photo)',
    (tester) async {
      const dataUrl =
          'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';
      final repo = _FakeDirectRepo(
        currentUserId: 'u1',
        contactInfo: const DirectContactInfo(
          conversationId: 'd1',
          userId: 'u2',
          name: 'Susaritha',
          profileName: 'Susaritha',
          phone: '+94776085722',
          profilePhone: '+94776085722',
          avatarUrl: dataUrl,
        ),
      );

      await tester.pumpWidget(
        _wrapRouter(repo: repo, home: const ContactInfoScreen(chatId: 'd1')),
      );
      await tester.pumpAndSettle();

      // Group-info style camera badge is visible on the contact avatar.
      expect(find.byIcon(Icons.camera_alt), findsOneWidget);

      // Tapping the profile avatar opens the photo options sheet.
      await tester.tap(find.byIcon(Icons.camera_alt));
      await tester.pumpAndSettle();

      expect(find.text('View photo'), findsOneWidget);
      expect(find.text(AppStrings.camera), findsOneWidget);
      expect(find.text(AppStrings.gallery), findsOneWidget);
      expect(find.text(AppStrings.deletePhoto), findsOneWidget);

      // View photo opens the full-screen photo viewer.
      await tester.tap(find.text('View photo'));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Re-open sheet and delete photo.
      await tester.tap(find.byIcon(Icons.camera_alt));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.deletePhoto));
      await tester.pumpAndSettle();

      expect(repo.savedAvatarEdits.length, 1);
      expect(repo.savedAvatarEdits.first.contactUserId, 'u2');
      expect(repo.savedAvatarEdits.first.avatarUrl, isNull);

      // After deletion, View photo is hidden while Camera/Gallery/Delete remain.
      await tester.tap(find.byIcon(Icons.camera_alt));
      await tester.pumpAndSettle();
      expect(find.text('View photo'), findsNothing);
      expect(find.text(AppStrings.camera), findsOneWidget);
      expect(find.text(AppStrings.gallery), findsOneWidget);
      expect(find.text(AppStrings.deletePhoto), findsOneWidget);
    },
  );

  testWidgets(
    'Pinning a message displays "{name} pinned a message" in chat front preview and reverts when unpinned',
    (tester) async {
      final msgTime = DateTime.utc(2026, 12, 7, 3, 38);
      final pinTime = DateTime.utc(2026, 12, 7, 3, 45);
      final repo = _FakeDirectRepo(
        currentUserId: 'u1',
        contactInfo: const DirectContactInfo(
          conversationId: 'd1',
          userId: 'u2',
          name: 'Susaritha',
          profileName: 'Susaritha',
        ),
      );

      final container = ProviderContainer(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          sessionUserIdProvider.overrideWith((_) => Stream.value(null)),
          chatsProvider.overrideWith(_RealRefreshChatsNotifier.new),
          profileProvider.overrideWith(
            () => _FixedProfileNotifier(
              const UserProfile(name: 'Miruba', phone: '+94771234567'),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Save a pinned message after the last message time.
      await LocalPreferences.savePinnedMessage(
        'd1',
        'm1',
        pinnedAt: pinTime,
        pinnedByName: 'Miruba',
        userId: 'u1',
      );
      await container.read(chatsProvider.notifier).refresh();

      var chats = container.read(chatsProvider);
      expect(chats.length, 1);
      expect(chats.first.lastMessage, 'Miruba pinned a message');
      expect(chats.first.lastMessageAt, pinTime);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ChatListTile(chat: chats.first, onTap: () {}),
          ),
        ),
      );
      expect(find.text('Susaritha'), findsOneWidget);
      expect(find.text('Miruba pinned a message'), findsOneWidget);

      // Unpinning restores the normal conversation preview.
      await LocalPreferences.savePinnedMessage('d1', null, userId: 'u1');
      await container.read(chatsProvider.notifier).refresh();
      chats = container.read(chatsProvider);
      expect(chats.first.lastMessage, isNull);

      // Pinning locally updates state immediately without waiting for network.
      container.read(chatsProvider.notifier).setPinnedMessagePreviewLocally(
            'd1',
            pinnedByName: 'Miruba',
            pinnedAt: msgTime,
          );
      expect(
        container.read(chatsProvider).first.lastMessage,
        'Miruba pinned a message',
      );
    },
  );

  testWidgets(
    'Pinned messages persist permanently via backend across logout and relogin with cleared local storage',
    (tester) async {
      final pinTime = DateTime.utc(2026, 12, 7, 4, 15);
      final repo = _FakeDirectRepo(
        currentUserId: 'u1',
        contactInfo: const DirectContactInfo(
          conversationId: 'd1',
          userId: 'u2',
          name: 'Susaritha',
          profileName: 'Susaritha',
        ),
      );

      // Persist a pin on the backend (as done when user pins a message).
      await repo.savePinnedMessageState(
        conversationId: 'd1',
        messageId: 'm1',
        pinnedAt: pinTime,
        pinnedByName: 'Miruba',
      );

      // Simulate logout + relogin with completely empty local storage.
      SharedPreferences.setMockInitialValues({});

      // 1) Chat list restores "{name} pinned a message" from backend.
      final container = ProviderContainer(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          sessionUserIdProvider.overrideWith((_) => Stream.value(null)),
          chatsProvider.overrideWith(_RealRefreshChatsNotifier.new),
          profileProvider.overrideWith(
            () => _FixedProfileNotifier(
              const UserProfile(name: 'Miruba', phone: '+94771234567'),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(chatsProvider.notifier).refresh();
      final chats = container.read(chatsProvider);
      expect(chats.length, 1);
      expect(chats.first.lastMessage, 'Miruba pinned a message');
      expect(chats.first.lastMessageAt, pinTime);

      // 2) Opening ChatScreen restores pinned banner and timeline pill from backend.
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        _wrapRouter(
          repo: repo,
          home: const ChatScreen(chatId: 'd1'),
          initialMessages: [
            Message(
              id: 'm1',
              text: 'Important meeting at 5 PM',
              isOutgoing: false,
              sequence: 1,
              createdAt: DateTime.utc(2026, 12, 7, 4, 10),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Pinned banner shows the pinned message text and Unpin button.
      expect(find.byTooltip('Unpin'), findsOneWidget);
      expect(find.text('You pinned a message.'), findsOneWidget);
    },
  );

  testWidgets(
    'ChatScreen shows auto-language note and Privacy reminder row only when chat is empty and hides both when chat has messages',
    (tester) async {
      final repo = _FakeDirectRepo(
        currentUserId: 'u1',
        contactInfo: const DirectContactInfo(
          conversationId: 'd1',
          userId: 'u2',
          name: 'Susaritha',
          profileName: 'Susaritha',
        ),
      );

      // 1) Empty direct chat: both notices are shown together above composer.
      await tester.pumpWidget(
        _wrapRouter(
          repo: repo,
          home: const ChatScreen(chatId: 'd1'),
          initialMessages: const [],
        ),
      );
      await tester.pumpAndSettle();

      final rowFinder = find.text(AppStrings.chatPrivacyReminderTitle);
      expect(rowFinder, findsOneWidget);
      expect(find.byIcon(Icons.shield_outlined), findsOneWidget);
      expect(find.textContaining('Messages are shown in'), findsOneWidget);
      expect(find.text(AppStrings.chatPrivacyReminder), findsNothing);

      final rowBottom = tester.getBottomLeft(rowFinder).dy;
      final composerTop = tester.getTopLeft(find.byType(MessageComposer)).dy;
      expect(rowBottom, lessThanOrEqualTo(composerTop));

      // Tapping "Privacy reminder" opens the full notice in a bottom sheet.
      await tester.tap(rowFinder);
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.chatPrivacyReminder), findsOneWidget);
      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.chatPrivacyReminder), findsNothing);

      // 2) Brand-new group chat with only a system event still shows both notices.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        _wrapRouter(
          repo: repo,
          home: const ChatScreen(chatId: 'd1'),
          initialMessages: const [
            Message(
              id: 'sys1',
              text: 'You created the group',
              isOutgoing: false,
              type: MessageType.system,
              eventType: 'group_created',
              sequence: 1,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.chatPrivacyReminderTitle), findsOneWidget);
      expect(find.textContaining('Messages are shown in'), findsOneWidget);

      // 3) Chat with a real message hides both notices.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        _wrapRouter(
          repo: repo,
          home: const ChatScreen(chatId: 'd1'),
          initialMessages: const [
            Message(
              id: 'm1',
              text: 'Hello!',
              isOutgoing: true,
              sequence: 1,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.chatPrivacyReminderTitle), findsNothing);
      expect(find.byIcon(Icons.shield_outlined), findsNothing);
      expect(find.textContaining('Messages are shown in'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Android document picker attaches and sends picked document via MethodChannel without web-only message',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      const channel = MethodChannel('com.bhashabridge.bhasha_bridge/documents');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      String? lastMethod;
      var pickResponse = <String, dynamic>{
        'bytes': Uint8List.fromList(utf8.encode('Sample PDF bytes')),
        'fileName': 'notes.pdf',
        'mimeType': 'application/pdf',
      };
      messenger.setMockMethodCallHandler(channel, (call) async {
        lastMethod = call.method;
        if (call.method == 'pickDocument') {
          return pickResponse;
        }
        return null;
      });

      try {
        final picked = await pickDocumentFile();
        expect(lastMethod, 'pickDocument');
        expect(picked, isNotNull);
        expect(picked!.fileName, 'notes.pdf');
        expect(picked.mimeType, 'application/pdf');
        expect(picked.bytes, utf8.encode('Sample PDF bytes'));

        // Cancelling returns null cleanly without throwing or showing web-only message.
        messenger.setMockMethodCallHandler(channel, (call) async => null);
        final cancelled = await pickDocumentFile();
        expect(cancelled, isNull);

        // Files larger than 10 MB throw DocumentTooLargeException.
        messenger.setMockMethodCallHandler(channel, (call) async {
          return <String, dynamic>{'tooLarge': true, 'fileName': 'big.pdf'};
        });
        await expectLater(
          pickDocumentFile(),
          throwsA(isA<DocumentTooLargeException>()),
        );
      } finally {
        messenger.setMockMethodCallHandler(channel, null);
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'Pinned photo banner displays pin icon, Photo label, and right thumbnail',
    (tester) async {
      final repo = _FakeDirectRepo(
        currentUserId: 'u1',
        contactInfo: const DirectContactInfo(
          conversationId: 'd1',
          userId: 'u2',
          name: 'Miruba',
          profileName: 'Miruba',
        ),
      );
      await repo.savePinnedMessageState(
        conversationId: 'd1',
        messageId: 'm-photo',
        pinnedAt: DateTime(2026, 12, 7, 9, 23),
        pinnedByName: 'You',
      );

      await tester.pumpWidget(
        _wrapRouter(
          repo: repo,
          home: const ChatScreen(chatId: 'd1'),
          initialMessages: [
            Message(
              id: 'm-photo',
              text: '📷 Photo',
              isOutgoing: true,
              sequence: 1,
              attachmentUrl:
                  'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
              attachmentMimeType: 'image/png',
              attachmentFileName: 'photo.png',
              createdAt: DateTime(2026, 12, 7, 9, 23),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.push_pin_outlined), findsOneWidget);
      expect(find.byIcon(Icons.photo_outlined), findsOneWidget);
      expect(find.text('Photo'), findsOneWidget);
      expect(find.byTooltip('Unpin'), findsOneWidget);
      expect(find.byType(Image), findsAtLeastNWidgets(1));
      expect(tester.takeException(), isNull);
    },
  );
}

class _RealRefreshChatsNotifier extends ChatsNotifier {
  @override
  List<Chat> build() => const [];
}

class _FixedProfileNotifier extends ProfileNotifier {
  _FixedProfileNotifier(this._profile);
  final UserProfile _profile;

  @override
  UserProfile? build() => _profile;
}
