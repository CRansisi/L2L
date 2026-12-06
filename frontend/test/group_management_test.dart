import 'package:bhasha_bridge/core/constants/app_strings.dart';
import 'package:bhasha_bridge/core/router/app_router.dart';
import 'package:bhasha_bridge/core/router/route_names.dart';
import 'package:bhasha_bridge/core/theme/app_theme.dart';
import 'package:bhasha_bridge/data/l2l_repository.dart';
import 'package:bhasha_bridge/features/chat/chat_screen.dart';
import 'package:bhasha_bridge/features/chat/group_info_screen.dart';
import 'package:bhasha_bridge/features/chat/join_group_screen.dart';
import 'package:bhasha_bridge/features/chat/message_composer.dart';
import 'package:bhasha_bridge/features/chat/system_event_bubble.dart';
import 'package:bhasha_bridge/models/chat.dart';
import 'package:bhasha_bridge/models/contact.dart';
import 'package:bhasha_bridge/models/message.dart';
import 'package:bhasha_bridge/providers/backend_providers.dart';
import 'package:bhasha_bridge/providers/chats_provider.dart';
import 'package:bhasha_bridge/providers/contacts_provider.dart';
import 'package:bhasha_bridge/providers/onboarding_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeRepo implements L2LRepository {
  _FakeRepo({
    required this.currentUserId,
    required this.members,
    required this.details,
    this.activeMember = true,
  });

  final String currentUserId;
  List<GroupMember> members;
  ConversationDetails details;
  bool activeMember;

  final List<List<String>> addedBatches = [];
  final List<String> removedUserIds = [];
  final List<(String userId, String role)> roleChanges = [];
  final List<String> clearedChatIds = [];
  final List<String> transferredTo = [];
  final List<String> joinedInviteTokens = [];
  String? activeInviteToken = 'tok_initial_1';
  int _inviteCounter = 1;
  bool inviteRevoked = false;
  Map<String, GroupInvitePreview> invitePreviews = {};
  Object? previewErrorOnce;

  @override
  Future<GroupInviteLink> getOrCreateGroupInvite(
    String conversationId, {
    bool reset = false,
  }) async {
    if (reset || activeInviteToken == null || inviteRevoked) {
      _inviteCounter += 1;
      activeInviteToken = 'tok_reset_$_inviteCounter';
      inviteRevoked = false;
    }
    return GroupInviteLink(token: activeInviteToken!);
  }

  @override
  Future<void> revokeGroupInvite(String conversationId) async {
    inviteRevoked = true;
    activeInviteToken = null;
  }

  @override
  Future<GroupInvitePreview> getGroupInviteInfo(String token) async {
    final err = previewErrorOnce;
    if (err != null) {
      previewErrorOnce = null;
      throw err;
    }
    final preview = invitePreviews[token];
    if (preview == null) {
      throw const PostgrestException(message: 'invite_invalid_or_revoked');
    }
    return preview;
  }

  @override
  Future<String> joinGroupByInvite(String token) async {
    final preview = invitePreviews[token];
    if (preview == null) {
      throw const PostgrestException(message: 'invite_invalid_or_revoked');
    }
    joinedInviteTokens.add(token);
    return preview.conversationId;
  }

  @override
  String? get userId => currentUserId;

  @override
  bool get isSignedIn => true;

  @override
  Future<List<GroupMember>> groupMembers(String conversationId) async =>
      List<GroupMember>.from(members);

  @override
  Future<ConversationDetails?> conversationDetails(String conversationId) async =>
      details;

  @override
  Future<bool> isActiveMember(String conversationId) async => activeMember;

  @override
  Future<void> groupAdd(String conversationId, List<String> userIds) async {
    addedBatches.add(userIds);
    for (final id in userIds) {
      if (!members.any((m) => m.userId == id)) {
        members.add(GroupMember(userId: id, name: 'Added $id', role: 'member'));
      }
    }
  }

  @override
  Future<void> groupRemove(String conversationId, String targetUserId) async {
    removedUserIds.add(targetUserId);
    members = members.where((m) => m.userId != targetUserId).toList();
    if (targetUserId == currentUserId) {
      activeMember = false;
    }
  }

  @override
  Future<void> groupSetRole(
    String conversationId,
    String targetUserId,
    String role,
  ) async {
    roleChanges.add((targetUserId, role));
    members = [
      for (final m in members)
        if (m.userId == targetUserId)
          GroupMember(
            userId: m.userId,
            name: m.name,
            role: role,
            avatarUrl: m.avatarUrl,
            preferredLanguage: m.preferredLanguage,
          )
        else
          m,
    ];
  }

  @override
  Future<void> transferGroupOwnership(
    String conversationId,
    String newOwnerId,
  ) async {
    transferredTo.add(newOwnerId);
    members = [
      for (final m in members)
        if (m.userId == newOwnerId)
          GroupMember(userId: m.userId, name: m.name, role: 'owner')
        else if (m.userId == currentUserId)
          GroupMember(userId: m.userId, name: m.name, role: 'admin')
        else
          m,
    ];
  }

  @override
  Future<void> clearConversationHistory(String conversationId) async {
    clearedChatIds.add(conversationId);
    serverMessages = const [];
  }

  List<Message> serverMessages = const [];
  List<Message> serverEvents = const [];
  List<({DateTime joinedAt, DateTime? leftAt})> membershipIntervals = const [];
  int deliveredCalls = 0;
  int ensureTranslationCalls = 0;
  void Function()? _onChatChange;

  void emitChatChange() => _onChatChange?.call();

  bool _visibleInIntervals(DateTime? createdAt) {
    if (membershipIntervals.isEmpty || createdAt == null) {
      return true;
    }
    return membershipIntervals.any(
      (interval) =>
          !createdAt.isBefore(interval.joinedAt) &&
          (interval.leftAt == null || !createdAt.isAfter(interval.leftAt!)),
    );
  }

  @override
  Future<List<Message>> fetchMessages(
    String conversationId, {
    int? beforeSequence,
    int limit = L2LRepository.pageSize,
  }) async {
    final visible = [
      ...serverMessages.where((m) => _visibleInIntervals(m.createdAt)),
      ...serverEvents.where((e) => _visibleInIntervals(e.createdAt)),
    ].where((m) => beforeSequence == null || m.sequence < beforeSequence).toList()
      ..sort(L2LRepository.compareTimelineItems);
    return visible;
  }

  @override
  RealtimeChannel subscribeInbox(void Function() onChange) => _FakeChannel();

  @override
  RealtimeChannel subscribeChat(
    String conversationId,
    void Function() onChange, {
    void Function()? onMembershipChange,
  }) {
    _onChatChange = onChange;
    return _FakeChannel();
  }

  @override
  Future<void> removeChannel(RealtimeChannel channel) async {
    _onChatChange = null;
  }

  @override
  Future<void> markDelivered(String conversationId) async {
    deliveredCalls += 1;
  }

  @override
  Future<void> markRead(String conversationId, int sequence) async {}

  @override
  Future<void> ensureTranslations(String conversationId) async {
    ensureTranslationCalls += 1;
  }

  @override
  Future<void> kickTranslations() async {}

  @override
  Future<DirectBlockStatus> getDirectBlockStatus(String conversationId) async =>
      const DirectBlockStatus();

  @override
  Future<String?> getConversationLanguage(String conversationId) async => null;

  @override
  Future<List<Chat>> listConversations() async => [
        Chat(
          id: details.id,
          name: details.name,
          isGroup: details.isGroup,
          lastMessage: serverMessages.isEmpty ? null : serverMessages.last.text,
        ),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeChannel extends Fake implements RealtimeChannel {}

class _TestChatsNotifier extends ChatsNotifier {
  _TestChatsNotifier(this._initial);
  final List<Chat> _initial;

  @override
  List<Chat> build() => _initial;

  @override
  Future<void> refresh() async {}
}

class _TestContactsNotifier extends ContactsNotifier {
  _TestContactsNotifier(this._initial);
  final List<Contact> _initial;

  @override
  List<Contact> build() => _initial;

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

Widget _wrapWithRouter({
  required _FakeRepo repo,
  required List<Contact> contacts,
  required List<Chat> chats,
  required Widget home,
}) {
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(path: '/', builder: (_, _) => home),
      GoRoute(
        path: RouteNames.home,
        builder: (_, _) => const Scaffold(body: Text('HOME_ROUTE')),
      ),
      GoRoute(
        path: RouteNames.chat,
        builder: (_, state) =>
            Scaffold(body: Text('CHAT:${state.pathParameters['id']}')),
      ),
      GoRoute(
        path: RouteNames.joinGroup,
        builder: (_, state) => JoinGroupScreen(
          token: Uri.decodeComponent(state.pathParameters['token'] ?? ''),
        ),
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      repositoryProvider.overrideWithValue(repo),
      sessionUserIdProvider.overrideWith((_) => Stream.value(null)),
      chatsProvider.overrideWith(() => _TestChatsNotifier(chats)),
      contactsProvider.overrideWith(() => _TestContactsNotifier(contacts)),
      messagesProvider.overrideWith(
        () => _TestMessagesNotifier(const [
          Message(id: 'm1', text: 'Ayubowan', isOutgoing: false, sequence: 1),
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
  testWidgets(
    'GroupInfoScreen displays members, live search filters, and shows profile sheet',
    (tester) async {
      final repo = _FakeRepo(
        currentUserId: 'u1',
        details: const ConversationDetails(
          id: 'g1',
          isGroup: true,
          name: 'L2L Team',
          description: 'Core builders',
        ),
        members: [
          const GroupMember(
            userId: 'u1',
            name: 'Amaya',
            role: 'owner',
            preferredLanguage: 'si',
          ),
          const GroupMember(
            userId: 'u2',
            name: 'Kavishan',
            role: 'admin',
            phone: '+94771234567',
            preferredLanguage: 'ta',
          ),
          const GroupMember(
            userId: 'u3',
            name: 'Nethmi',
            role: 'member',
            preferredLanguage: 'en',
          ),
        ],
      );

      await tester.pumpWidget(
        _wrapWithRouter(
          repo: repo,
          contacts: const [],
          chats: const [Chat(id: 'g1', name: 'L2L Team', isGroup: true)],
          home: const GroupInfoScreen(chatId: 'g1'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('L2L Team'), findsOneWidget);
      expect(find.text('Core builders'), findsOneWidget);
      expect(find.text('3 members'), findsOneWidget);
      expect(find.byIcon(Icons.camera_alt), findsOneWidget);
      expect(find.text('Amaya (${AppStrings.you})'), findsOneWidget);
      expect(find.text('Owner'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Nethmi'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Admin'), findsOneWidget);
      expect(find.text('Member'), findsNothing);

      await tester.scrollUntilVisible(
        find.widgetWithText(TextField, AppStrings.searchMembers),
        -150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(
        find.widgetWithText(TextField, AppStrings.searchMembers),
        'kavi',
      );
      await tester.pumpAndSettle();

      expect(find.text('Kavishan'), findsOneWidget);
      expect(find.text('+94 771234567'), findsOneWidget);
      expect(find.text('Nethmi'), findsNothing);

      await tester.tap(find.text('Kavishan'));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('+94 771234567'),
        ),
        findsOneWidget,
      );
      expect(find.text(AppStrings.messageMember), findsOneWidget);
      expect(find.text(AppStrings.removeAdmin), findsOneWidget);
      expect(find.text(AppStrings.removeMember), findsOneWidget);

      await tester.tap(find.text(AppStrings.removeMember));
      await tester.pumpAndSettle();
      expect(
        find.text(
          AppStrings.removeMemberConfirm.replaceFirst('{name}', 'Kavishan'),
        ),
        findsOneWidget,
      );
      await tester.tap(
        find.widgetWithText(FilledButton, AppStrings.removeMember),
      );
      await tester.pumpAndSettle();
      expect(repo.removedUserIds, ['u2']);
    },
  );

  testWidgets(
    'Add members dialog searches contacts, excludes existing members, and previews selection',
    (tester) async {
      final repo = _FakeRepo(
        currentUserId: 'u1',
        details: const ConversationDetails(
          id: 'g1',
          isGroup: true,
          name: 'L2L Team',
        ),
        members: [
          const GroupMember(userId: 'u1', name: 'Amaya', role: 'owner'),
        ],
      );
      const contacts = [
        Contact(id: 'u1', name: 'Amaya'),
        Contact(id: 'u2', name: 'Dinithi'),
        Contact(id: 'u3', name: 'Sahan'),
      ];

      await tester.pumpWidget(
        _wrapWithRouter(
          repo: repo,
          contacts: contacts,
          chats: const [Chat(id: 'g1', name: 'L2L Team', isGroup: true)],
          home: const GroupInfoScreen(chatId: 'g1'),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(AppStrings.addMembers));
      await tester.pumpAndSettle();

      // Existing member Amaya should not appear in Add Members list.
      expect(find.text('Dinithi'), findsOneWidget);
      expect(find.text('Sahan'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Amaya'),
        ),
        findsNothing,
      );

      // Search filters contacts.
      await tester.enterText(
        find.widgetWithText(TextField, AppStrings.searchContacts),
        'sah',
      );
      await tester.pumpAndSettle();
      expect(find.text('Sahan'), findsOneWidget);
      expect(find.text('Dinithi'), findsNothing);

      // Select Sahan and verify selected chip preview before confirming.
      await tester.tap(find.text('Sahan'));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      expect(find.byType(InputChip), findsOneWidget);

      await tester.tap(find.text('${AppStrings.confirm} (1)'));
      await tester.pumpAndSettle();

      expect(repo.addedBatches, [
        ['u3'],
      ]);
    },
  );

  testWidgets(
    'Clear chat confirms and persists per-user clear without deleting group',
    (tester) async {
      final repo = _FakeRepo(
        currentUserId: 'u1',
        details: const ConversationDetails(
          id: 'g1',
          isGroup: true,
          name: 'L2L Team',
        ),
        members: [
          const GroupMember(userId: 'u1', name: 'Amaya', role: 'member'),
        ],
      );

      await tester.pumpWidget(
        _wrapWithRouter(
          repo: repo,
          contacts: const [],
          chats: const [Chat(id: 'g1', name: 'L2L Team', isGroup: true)],
          home: const GroupInfoScreen(chatId: 'g1'),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text(AppStrings.clearChat),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text(AppStrings.clearChat));
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.clearChatConfirm), findsOneWidget);
      await tester.tap(
        find.widgetWithText(FilledButton, AppStrings.clearChat),
      );
      await tester.pumpAndSettle();

      expect(repo.clearedChatIds, ['g1']);
      expect(repo.removedUserIds, isEmpty);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(AppStrings.exitGroup));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.exitGroup));
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.exitGroupConfirm), findsOneWidget);
      await tester.tap(
        find.widgetWithText(FilledButton, AppStrings.exitGroup),
      );
      await tester.pumpAndSettle();

      expect(repo.removedUserIds, ['u1']);
      expect(find.text('HOME_ROUTE'), findsOneWidget);
    },
  );

  testWidgets(
    'Owner exit requires ownership transfer when other members exist',
    (tester) async {
      final repo = _FakeRepo(
        currentUserId: 'u1',
        details: const ConversationDetails(
          id: 'g1',
          isGroup: true,
          name: 'L2L Team',
        ),
        members: [
          const GroupMember(userId: 'u1', name: 'Amaya', role: 'owner'),
          const GroupMember(userId: 'u2', name: 'Kavishan', role: 'member'),
        ],
      );

      await tester.pumpWidget(
        _wrapWithRouter(
          repo: repo,
          contacts: const [],
          chats: const [Chat(id: 'g1', name: 'L2L Team', isGroup: true)],
          home: const GroupInfoScreen(chatId: 'g1'),
        ),
      );
      await tester.pumpAndSettle();

      await tester.drag(find.byType(ListView), const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.exitGroup));
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.ownerExitTitle), findsOneWidget);
      await tester.tap(find.text(AppStrings.transferAndExit));
      await tester.pumpAndSettle();

      expect(repo.transferredTo, ['u2']);
      expect(repo.removedUserIds, ['u1']);
      expect(find.text('HOME_ROUTE'), findsOneWidget);
    },
  );

  testWidgets(
    'ChatScreen disables sending after user leaves group and stays enabled for active direct/group chats',
    (tester) async {
      final leftRepo = _FakeRepo(
        currentUserId: 'u1',
        activeMember: false,
        details: const ConversationDetails(
          id: 'g1',
          isGroup: true,
          name: 'L2L Team',
        ),
        members: const [],
      );

      await tester.pumpWidget(
        _wrapWithRouter(
          repo: leftRepo,
          contacts: const [],
          chats: const [],
          home: const ChatScreen(chatId: 'g1'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(MessageComposer), findsNothing);
      expect(find.text(AppStrings.leftGroupNotice), findsOneWidget);

      final directRepo = _FakeRepo(
        currentUserId: 'u1',
        activeMember: true,
        details: const ConversationDetails(
          id: 'd1',
          isGroup: false,
          name: 'Kavishan',
        ),
        members: const [],
      );

      await tester.pumpWidget(
        _wrapWithRouter(
          repo: directRepo,
          contacts: const [],
          chats: const [Chat(id: 'd1', name: 'Kavishan', isGroup: false)],
          home: const ChatScreen(chatId: 'd1'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(MessageComposer), findsOneWidget);
      expect(find.text(AppStrings.leftGroupNotice), findsNothing);
    },
  );

  testWidgets(
    'Owner can promote Member to Admin while plain members cannot see admin-only controls',
    (tester) async {
      final ownerRepo = _FakeRepo(
        currentUserId: 'u1',
        details: const ConversationDetails(
          id: 'g1',
          isGroup: true,
          name: 'L2L Team',
        ),
        members: [
          const GroupMember(userId: 'u1', name: 'Amaya', role: 'owner'),
          const GroupMember(userId: 'u2', name: 'Nethmi', role: 'member'),
        ],
      );

      await tester.pumpWidget(
        _wrapWithRouter(
          repo: ownerRepo,
          contacts: const [],
          chats: const [Chat(id: 'g1', name: 'L2L Team', isGroup: true)],
          home: const GroupInfoScreen(chatId: 'g1'),
        ),
      );
      await tester.pumpAndSettle();

      // Owner sees Edit, Add members, and all members.
      expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
      expect(find.text(AppStrings.addMembers), findsOneWidget);
      expect(find.text('Nethmi'), findsOneWidget);

      await tester.tap(find.text('Nethmi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.makeAdmin));
      await tester.pumpAndSettle();
      expect(ownerRepo.roleChanges, [('u2', 'admin')]);

      // Ordinary member sees members, Clear chat, Exit group, but no admin-only controls.
      final memberRepo = _FakeRepo(
        currentUserId: 'u2',
        details: const ConversationDetails(
          id: 'g1',
          isGroup: true,
          name: 'L2L Team',
        ),
        members: [
          const GroupMember(userId: 'u1', name: 'Amaya', role: 'owner'),
          const GroupMember(userId: 'u2', name: 'Nethmi', role: 'member'),
        ],
      );

      await tester.pumpWidget(
        _wrapWithRouter(
          repo: memberRepo,
          contacts: const [],
          chats: const [Chat(id: 'g1', name: 'L2L Team', isGroup: true)],
          home: const GroupInfoScreen(chatId: 'g1'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Amaya'), findsOneWidget);
      expect(find.text('Nethmi (${AppStrings.you})'), findsOneWidget);
      // "Name (You)" appears first above Owner/Admin and other members.
      expect(
        tester.getTopLeft(find.text('Nethmi (${AppStrings.you})')).dy,
        lessThan(tester.getTopLeft(find.text('Amaya')).dy),
      );
      // Clicking You does not open any sheet.
      await tester.tap(find.text('Nethmi (${AppStrings.you})'));
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.messageMember), findsNothing);
      // Group profile picture camera badge is available like personal profile.
      expect(find.byIcon(Icons.camera_alt), findsOneWidget);
      expect(find.byIcon(Icons.edit_outlined), findsNothing);
      expect(find.text(AppStrings.addMembers), findsNothing);
      expect(find.byType(PopupMenuButton<String>), findsNothing);

      // Ordinary member profile sheet shows Message but not Remove from group.
      await tester.tap(find.text('Amaya'));
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.messageMember), findsOneWidget);
      expect(find.text(AppStrings.removeMember), findsNothing);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text(AppStrings.exitGroup),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(AppStrings.clearChat), findsOneWidget);
      expect(find.text(AppStrings.exitGroup), findsOneWidget);
      expect(find.text(AppStrings.inviteViaLink), findsNothing);
    },
  );

  testWidgets(
    'Invite via link sheet displays, copies, resets, revokes, and regenerates group links',
    (tester) async {
      String? copiedText;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            final args = (call.arguments as Map).cast<String, dynamic>();
            copiedText = args['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      final repo = _FakeRepo(
        currentUserId: 'u1',
        details: const ConversationDetails(
          id: 'g1',
          isGroup: true,
          name: 'L2L Team',
        ),
        members: const [
          GroupMember(userId: 'u1', name: 'Amaya', role: 'owner'),
          GroupMember(userId: 'u2', name: 'Kasun', role: 'member'),
        ],
      );

      await tester.pumpWidget(
        _wrapWithRouter(
          repo: repo,
          contacts: const [],
          chats: const [Chat(id: 'g1', name: 'L2L Team', isGroup: true)],
          home: const GroupInfoScreen(chatId: 'g1'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.inviteViaLink), findsOneWidget);
      await tester.tap(find.text(AppStrings.inviteViaLink));
      await tester.pumpAndSettle();

      expect(find.textContaining('tok_initial_1'), findsOneWidget);

      await tester.tap(find.text(AppStrings.copyLink));
      await tester.pump();
      expect(copiedText, contains('tok_initial_1'));
      expect(find.text(AppStrings.inviteLinkCopied), findsAtLeastNWidgets(1));

      // Reset link creates a new token.
      await tester.tap(find.text(AppStrings.resetLink));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, AppStrings.resetLink));
      await tester.pumpAndSettle();
      expect(find.textContaining('tok_reset_2'), findsOneWidget);

      // Revoke link marks it inactive, and Generate new link restores a token.
      await tester.tap(find.text(AppStrings.revokeLink));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, AppStrings.revokeLink));
      await tester.pumpAndSettle();
      expect(repo.inviteRevoked, isTrue);
      expect(find.text(AppStrings.inviteLinkInactive), findsOneWidget);

      await tester.tap(find.text(AppStrings.generateNewLink));
      await tester.pumpAndSettle();
      expect(repo.inviteRevoked, isFalse);
      expect(find.textContaining('tok_reset_3'), findsOneWidget);
    },
  );

  test('L2LRepository.extractInviteToken parses URLs, hash routes, and raw tokens', () {
    expect(
      L2LRepository.extractInviteToken('https://link2lanka.app/#/join/abc_123-XYZ'),
      'abc_123-XYZ',
    );
    expect(
      L2LRepository.extractInviteToken('http://localhost:8080/#/join/tok99?src=copy'),
      'tok99',
    );
    expect(L2LRepository.extractInviteToken('/join/myToken'), 'myToken');
    expect(L2LRepository.extractInviteToken('https://link2lanka.app/JOIN/caseTok'), 'caseTok');
    expect(L2LRepository.extractInviteToken('link2lanka://join/scheme_tok'), 'scheme_tok');
    expect(L2LRepository.extractInviteToken('join/rel_tok'), 'rel_tok');
    expect(L2LRepository.extractInviteToken('  raw_token_42  '), 'raw_token_42');
    expect(L2LRepository.extractInviteToken(''), isNull);
    expect(L2LRepository.extractInviteToken('not a valid link'), isNull);
    expect(L2LRepository.extractInviteToken('https://example.com/about'), isNull);
    expect(L2LRepository.extractInviteToken('invalid!@#\$token'), isNull);
  });

  testWidgets(
    'JoinGroupScreen previews valid invite, joins group, and handles already-member and revoked links',
    (tester) async {
      final repo = _FakeRepo(
        currentUserId: 'u2',
        details: const ConversationDetails(
          id: 'g1',
          isGroup: true,
          name: 'Kandy Friends',
        ),
        members: const [
          GroupMember(userId: 'u1', name: 'Amaya', role: 'owner'),
        ],
      )..invitePreviews = {
          'valid_tok': const GroupInvitePreview(
            conversationId: 'g1',
            name: 'Kandy Friends',
            description: 'Weekend trip planning',
            memberCount: 5,
            isMember: false,
          ),
          'member_tok': const GroupInvitePreview(
            conversationId: 'g1',
            name: 'Kandy Friends',
            memberCount: 5,
            isMember: true,
          ),
        };

      // Valid invite -> shows preview -> Join group navigates to chat.
      await tester.pumpWidget(
        _wrapWithRouter(
          repo: repo,
          contacts: const [],
          chats: const [],
          home: const JoinGroupScreen(token: 'valid_tok'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Kandy Friends'), findsOneWidget);
      expect(find.text('5 members'), findsOneWidget);
      expect(find.text('Weekend trip planning'), findsOneWidget);

      await tester.tap(find.text(AppStrings.joinGroup));
      await tester.pumpAndSettle();
      expect(repo.joinedInviteTokens, ['valid_tok']);
      expect(find.text('CHAT:g1'), findsOneWidget);

      // Already a member -> shows Open chat instead of Join group.
      await tester.pumpWidget(
        _wrapWithRouter(
          repo: repo,
          contacts: const [],
          chats: const [],
          home: const JoinGroupScreen(token: 'member_tok'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.alreadyInGroup), findsOneWidget);
      expect(find.text(AppStrings.openChat), findsOneWidget);
      expect(find.text(AppStrings.joinGroup), findsNothing);

      // Revoked / unknown token -> shows error state.
      await tester.pumpWidget(
        _wrapWithRouter(
          repo: repo,
          contacts: const [],
          chats: const [],
          home: const JoinGroupScreen(token: 'revoked_tok'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.inviteUnavailableTitle), findsOneWidget);
      expect(find.text(AppStrings.inviteInvalidOrExpired), findsOneWidget);
    },
  );

  test(
    'clearChatHistory immediately clears cached MessagesNotifier state without full refresh',
    () async {
      final repo = _FakeRepo(
        currentUserId: 'u1',
        details: const ConversationDetails(
          id: 'g1',
          isGroup: true,
          name: 'L2L Team',
        ),
        members: const [
          GroupMember(userId: 'u1', name: 'Amaya', role: 'owner'),
        ],
      )..serverMessages = const [
          Message(
            id: 'm1',
            text: 'Before clear',
            isOutgoing: true,
            sequence: 1,
          ),
        ];

      final container = ProviderContainer(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          sessionUserIdProvider.overrideWith((_) => Stream.value('u1')),
        ],
      );
      addTearDown(container.dispose);

      // Keep both providers listened to, matching ChatScreen -> GroupInfoScreen navigation.
      final chatsSub = container.listen(chatsProvider, (_, _) {});
      final msgsSub = container.listen(messagesProvider('g1'), (_, _) {});
      addTearDown(chatsSub.close);
      addTearDown(msgsSub.close);

      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(messagesProvider('g1')), hasLength(1));
      expect(container.read(chatsProvider).first.lastMessage, 'Before clear');

      await container.read(chatsProvider.notifier).clearChatHistory('g1');
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(repo.clearedChatIds, ['g1']);
      expect(container.read(messagesProvider('g1')), isEmpty);
      expect(container.read(chatsProvider).first.lastMessage, isNull);
    },
  );

  testWidgets(
    'JoinGroupScreen distinguishes network/migration errors from invalid invites and supports retry',
    (tester) async {
      final repo = _FakeRepo(
        currentUserId: 'u2',
        details: const ConversationDetails(
          id: 'g1',
          isGroup: true,
          name: 'Kandy Friends',
        ),
        members: const [],
      )..invitePreviews = {
          'valid_tok': const GroupInvitePreview(
            conversationId: 'g1',
            name: 'Kandy Friends',
            memberCount: 3,
            isMember: false,
          ),
        };

      // Transient network error -> shows inviteLoadFailed + Retry (not inviteInvalidOrExpired), then recovers.
      repo.previewErrorOnce = Exception('SocketException: offline');
      await tester.pumpWidget(
        _wrapWithRouter(
          repo: repo,
          contacts: const [],
          chats: const [],
          home: const JoinGroupScreen(token: 'valid_tok'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.inviteLoadFailed), findsOneWidget);
      expect(find.text(AppStrings.inviteInvalidOrExpired), findsNothing);
      expect(find.text(AppStrings.retry), findsOneWidget);

      await tester.tap(find.text(AppStrings.retry));
      await tester.pumpAndSettle();
      expect(find.text('Kandy Friends'), findsOneWidget);

      // Missing RPC migration error -> shows migrationNeeded without Retry.
      repo.previewErrorOnce = const PostgrestException(
        code: 'PGRST202',
        message: 'Could not find the function public.get_group_invite_info',
      );
      await tester.pumpWidget(
        _wrapWithRouter(
          repo: repo,
          contacts: const [],
          chats: const [],
          home: const JoinGroupScreen(token: 'valid_tok'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.migrationNeeded), findsOneWidget);
      expect(find.text(AppStrings.retry), findsNothing);
    },
  );

  testWidgets(
    'appRouterProvider preserves invite token across unauthenticated onboarding and home redirect',
    (tester) async {
      final repo = _FakeRepo(
        currentUserId: 'u2',
        details: const ConversationDetails(
          id: 'g1',
          isGroup: true,
          name: 'Colombo Dev Group',
        ),
        members: const [],
      )..invitePreviews = {
          'pending_tok': const GroupInvitePreview(
            conversationId: 'g1',
            name: 'Colombo Dev Group',
            memberCount: 8,
            isMember: false,
          ),
        };

      final container = ProviderContainer(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          sessionUserIdProvider.overrideWith((_) => Stream.value('u2')),
          chatsProvider.overrideWith(() => _TestChatsNotifier(const [])),
          contactsProvider.overrideWith(() => _TestContactsNotifier(const [])),
        ],
      );
      addTearDown(container.dispose);

      final router = container.read(appRouterProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: AppTheme.light,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Unauthenticated user navigates to /join/pending_tok -> redirected to onboarding.
      router.go('/join/pending_tok');
      await tester.pumpAndSettle();
      expect(container.read(pendingInviteTokenProvider), 'pending_tok');

      // Completing onboarding + calling router.go(RouteNames.home) still routes to /join/pending_tok.
      container.read(onboardingProvider.notifier).complete();
      router.go(RouteNames.home);
      await tester.pumpAndSettle();

      expect(
        router.routerDelegate.currentConfiguration.uri.toString(),
        '/join/pending_tok',
      );
      expect(find.text('Colombo Dev Group'), findsOneWidget);
      expect(find.text(AppStrings.joinGroup), findsOneWidget);

      // Tapping Cancel clears the pending invite token and navigates to /home.
      await tester.tap(find.text(AppStrings.cancel));
      await tester.pumpAndSettle();
      expect(container.read(pendingInviteTokenProvider), isNull);
      expect(router.routerDelegate.currentConfiguration.uri.toString(), '/home');
    },
  );

  test(
    'Message.formatSystemEvent formats all 9 group activity events and handles missing profiles',
    () {
      const me = 'u_me';
      final events = [
        const Message(
          id: 'e1',
          text: '',
          isOutgoing: false,
          type: MessageType.system,
          eventType: 'group_created',
          eventActorId: 'u_nimal',
          eventActorName: 'Nimal',
        ),
        const Message(
          id: 'e2',
          text: '',
          isOutgoing: false,
          type: MessageType.system,
          eventType: 'member_added',
          eventActorId: 'u_nimal',
          eventActorName: 'Nimal',
          eventTargetUserId: 'u_kamal',
          eventTargetName: 'Kamal',
        ),
        const Message(
          id: 'e3',
          text: '',
          isOutgoing: false,
          type: MessageType.system,
          eventType: 'member_joined_invite',
          eventActorId: 'u_kamal',
          eventActorName: 'Kamal',
          eventTargetUserId: 'u_kamal',
          eventTargetName: 'Kamal',
        ),
        const Message(
          id: 'e4',
          text: '',
          isOutgoing: false,
          type: MessageType.system,
          eventType: 'member_left',
          eventActorId: 'u_nimal',
          eventActorName: 'Nimal',
          eventTargetUserId: 'u_nimal',
          eventTargetName: 'Nimal',
        ),
        const Message(
          id: 'e5',
          text: '',
          isOutgoing: false,
          type: MessageType.system,
          eventType: 'member_removed',
          eventActorId: 'u_nimal',
          eventActorName: 'Nimal',
          eventTargetUserId: 'u_kamal',
          eventTargetName: 'Kamal',
        ),
        const Message(
          id: 'e6',
          text: '',
          isOutgoing: false,
          type: MessageType.system,
          eventType: 'member_promoted',
          eventActorId: 'u_nimal',
          eventActorName: 'Nimal',
          eventTargetUserId: 'u_kamal',
          eventTargetName: 'Kamal',
        ),
        const Message(
          id: 'e7',
          text: '',
          isOutgoing: false,
          type: MessageType.system,
          eventType: 'member_demoted',
          eventActorId: 'u_nimal',
          eventActorName: 'Nimal',
          eventTargetUserId: 'u_kamal',
          eventTargetName: 'Kamal',
        ),
        const Message(
          id: 'e8',
          text: '',
          isOutgoing: false,
          type: MessageType.system,
          eventType: 'group_name_changed',
          eventActorId: 'u_nimal',
          eventActorName: 'Nimal',
          eventMetadata: {'old_name': 'Old', 'new_name': 'L2L Builders'},
        ),
        const Message(
          id: 'e9',
          text: '',
          isOutgoing: false,
          type: MessageType.system,
          eventType: 'group_description_changed',
          eventActorId: me,
          eventActorName: 'Amaya',
        ),
        // Missing/deleted profile fallback uses metadata or generic label safely.
        const Message(
          id: 'e10',
          text: '',
          isOutgoing: false,
          type: MessageType.system,
          eventType: 'member_removed',
        ),
      ];

      expect(events[0].formatSystemEvent(currentUserId: me), 'Nimal created the group');
      expect(events[1].formatSystemEvent(currentUserId: me), 'Nimal added Kamal');
      expect(
        events[2].formatSystemEvent(currentUserId: me),
        'Kamal joined using a group invite link',
      );
      expect(events[3].formatSystemEvent(currentUserId: me), 'Nimal left');
      expect(events[4].formatSystemEvent(currentUserId: me), 'Nimal removed Kamal');
      expect(events[5].formatSystemEvent(currentUserId: me), 'Nimal made Kamal an admin');
      expect(
        events[6].formatSystemEvent(currentUserId: me),
        'Nimal removed Kamal as admin',
      );
      expect(
        events[7].formatSystemEvent(currentUserId: me),
        'Nimal changed the group name to "L2L Builders"',
      );
      expect(
        events[8].formatSystemEvent(currentUserId: me),
        'You updated the group description',
      );
      expect(events[9].formatSystemEvent(currentUserId: me), 'Someone removed a member');
    },
  );

  testWidgets(
    'ChatScreen displays group events chronologically, persists across reopen, respects absence intervals, and updates via realtime',
    (tester) async {
      final t1 = DateTime.utc(2026, 12, 5, 10, 0);
      final tLeave = DateTime.utc(2026, 12, 5, 10, 5);
      final tDuringAbsence = DateTime.utc(2026, 12, 5, 10, 10);
      final tRejoin = DateTime.utc(2026, 12, 5, 10, 15);
      final tAfterRejoin = DateTime.utc(2026, 12, 5, 10, 20);

      final repo = _FakeRepo(
        currentUserId: 'u_me',
        details: const ConversationDetails(
          id: 'g1',
          isGroup: true,
          name: 'L2L Team',
        ),
        members: const [
          GroupMember(userId: 'u_nimal', name: 'Nimal', role: 'owner'),
          GroupMember(userId: 'u_me', name: 'Amaya', role: 'member'),
        ],
      )
        ..membershipIntervals = [
          (joinedAt: t1, leftAt: tLeave),
          (joinedAt: tRejoin, leftAt: null),
        ]
        ..serverMessages = [
          Message(
            id: 'm1',
            text: 'Welcome team',
            isOutgoing: false,
            senderId: 'u_nimal',
            senderName: 'Nimal',
            sequence: 1,
            createdAt: DateTime.utc(2026, 12, 5, 10, 2),
          ),
          Message(
            id: 'm2',
            text: 'Back in the group',
            isOutgoing: false,
            senderId: 'u_nimal',
            senderName: 'Nimal',
            sequence: 3,
            createdAt: tAfterRejoin,
          ),
        ]
        ..serverEvents = [
          Message(
            id: 'ev_create',
            text: '',
            isOutgoing: false,
            type: MessageType.system,
            sequence: 0,
            createdAt: t1,
            eventType: 'group_created',
            eventActorId: 'u_nimal',
            eventActorName: 'Nimal',
          ),
          Message(
            id: 'ev_add',
            text: '',
            isOutgoing: false,
            type: MessageType.system,
            sequence: 1,
            createdAt: DateTime.utc(2026, 12, 5, 10, 3),
            eventType: 'member_added',
            eventActorId: 'u_nimal',
            eventActorName: 'Nimal',
            eventTargetUserId: 'u_kamal',
            eventTargetName: 'Kamal',
          ),
          Message(
            id: 'ev_left',
            text: '',
            isOutgoing: false,
            type: MessageType.system,
            sequence: 1,
            createdAt: tLeave,
            eventType: 'member_left',
            eventActorId: 'u_me',
            eventActorName: 'Amaya',
            eventTargetUserId: 'u_me',
            eventTargetName: 'Amaya',
          ),
          // Event while absent: must NOT be visible after rejoining.
          Message(
            id: 'ev_absent_secret',
            text: '',
            isOutgoing: false,
            type: MessageType.system,
            sequence: 2,
            createdAt: tDuringAbsence,
            eventType: 'group_name_changed',
            eventActorId: 'u_nimal',
            eventActorName: 'Nimal',
            eventMetadata: const {'new_name': 'Secret Interim Name'},
          ),
          Message(
            id: 'ev_rejoin',
            text: '',
            isOutgoing: false,
            type: MessageType.system,
            sequence: 2,
            createdAt: tRejoin,
            eventType: 'member_joined_invite',
            eventActorId: 'u_me',
            eventActorName: 'Amaya',
            eventTargetUserId: 'u_me',
            eventTargetName: 'Amaya',
          ),
        ];

      Widget buildChat() => ProviderScope(
            overrides: [
              repositoryProvider.overrideWithValue(repo),
              sessionUserIdProvider.overrideWith((_) => Stream.value('u_me')),
              groupMembersProvider('g1').overrideWith(
                (_) async => repo.members,
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: const ChatScreen(chatId: 'g1'),
            ),
          );

      await tester.pumpWidget(buildChat());
      await tester.pumpAndSettle();

      // Visible events & messages; absent-period event is excluded.
      expect(find.byType(SystemEventBubble), findsNWidgets(4));
      expect(find.text('Nimal created the group'), findsOneWidget);
      expect(find.text('Nimal added Kamal'), findsOneWidget);
      expect(find.text('You left'), findsOneWidget);
      expect(find.text('You joined using a group invite link'), findsOneWidget);
      expect(find.textContaining('Secret Interim Name'), findsNothing);

      // Chronological vertical order check.
      final yCreate = tester.getTopLeft(find.text('Nimal created the group')).dy;
      final yMsg1 = tester.getTopLeft(find.text('Welcome team')).dy;
      final yAdd = tester.getTopLeft(find.text('Nimal added Kamal')).dy;
      final yLeft = tester.getTopLeft(find.text('You left')).dy;
      final yRejoin =
          tester.getTopLeft(find.text('You joined using a group invite link')).dy;
      final yMsg2 = tester.getTopLeft(find.text('Back in the group')).dy;
      expect(yCreate, lessThan(yMsg1));
      expect(yMsg1, lessThan(yAdd));
      expect(yAdd, lessThan(yLeft));
      expect(yLeft, lessThan(yRejoin));
      expect(yRejoin, lessThan(yMsg2));

      // Leave and reopen ChatScreen (new ProviderScope) -> events remain visible.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.pumpWidget(buildChat());
      await tester.pumpAndSettle();
      expect(find.text('Nimal created the group'), findsOneWidget);
      expect(find.text('You joined using a group invite link'), findsOneWidget);

      // Realtime event arrives (admin promotes Kamal) -> appears automatically.
      final deliveredBefore = repo.deliveredCalls;
      final ensureBefore = repo.ensureTranslationCalls;
      repo.serverEvents = [
        ...repo.serverEvents,
        Message(
          id: 'ev_promote',
          text: '',
          isOutgoing: false,
          type: MessageType.system,
          sequence: 3,
          createdAt: DateTime.utc(2026, 12, 5, 10, 21),
          eventType: 'member_promoted',
          eventActorId: 'u_nimal',
          eventActorName: 'Nimal',
          eventTargetUserId: 'u_kamal',
          eventTargetName: 'Kamal',
        ),
      ];
      repo.emitChatChange();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.text('Nimal made Kamal an admin'), findsOneWidget);
      // System event alone must not trigger delivery receipts or translation calls.
      expect(repo.deliveredCalls, deliveredBefore);
      expect(repo.ensureTranslationCalls, ensureBefore);
    },
  );
}
