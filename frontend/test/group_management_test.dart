import 'package:bhasha_bridge/core/constants/app_strings.dart';
import 'package:bhasha_bridge/core/router/route_names.dart';
import 'package:bhasha_bridge/core/theme/app_theme.dart';
import 'package:bhasha_bridge/data/l2l_repository.dart';
import 'package:bhasha_bridge/features/chat/chat_screen.dart';
import 'package:bhasha_bridge/features/chat/group_info_screen.dart';
import 'package:bhasha_bridge/features/chat/message_composer.dart';
import 'package:bhasha_bridge/models/chat.dart';
import 'package:bhasha_bridge/models/contact.dart';
import 'package:bhasha_bridge/models/message.dart';
import 'package:bhasha_bridge/providers/backend_providers.dart';
import 'package:bhasha_bridge/providers/chats_provider.dart';
import 'package:bhasha_bridge/providers/contacts_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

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
  }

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
      expect(find.text('Amaya (${AppStrings.you})'), findsOneWidget);
      expect(find.text('Owner'), findsOneWidget);
      expect(find.text('Admin'), findsOneWidget);
      expect(find.text('Member'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, AppStrings.searchMembers),
        'kavi',
      );
      await tester.pumpAndSettle();

      expect(find.text('Kavishan'), findsOneWidget);
      expect(find.text('Nethmi'), findsNothing);

      await tester.tap(find.text('Kavishan'));
      await tester.pumpAndSettle();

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
      expect(find.byIcon(Icons.edit_outlined), findsNothing);
      expect(find.text(AppStrings.addMembers), findsNothing);
      expect(find.byType(PopupMenuButton<String>), findsNothing);
      await tester.scrollUntilVisible(
        find.text(AppStrings.exitGroup),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(AppStrings.clearChat), findsOneWidget);
      expect(find.text(AppStrings.exitGroup), findsOneWidget);
    },
  );
}
