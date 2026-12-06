import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gistkora/core/network.dart';
import 'package:gistkora/features/auth/session.dart';
import 'package:gistkora/features/messaging/chat_realtime.dart';
import 'package:gistkora/features/messaging/chats.dart';

class _ChatsRepository extends AuthRepository {
  _ChatsRepository() : super(ApiClient(Dio()), const FlutterSecureStorage());

  bool revoked = false;
  int? accountId;
  final replyTargets = <Object?>[];
  final sentIds = <Object?>[];
  int reads = 0;
  int historyReads = 0;
  final searches = <String>[];
  bool pendingInvitation = false;
  final gameActions = <Object?>[];
  bool emptyInbox = false;
  bool archived = false;
  bool cleared = false;
  bool muted = false;
  bool voiceEnabled = false;
  int unread = 0;
  Completer<Map<String, dynamic>>? pendingSend;
  bool paginate = false;
  bool olderUnavailable = false;
  bool previewEnabled = false;
  String previewText = 'Catch up later?';
  Completer<Map<String, dynamic>>? pendingHistory;

  @override
  Future<Map<String, dynamic>> accountData(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? query,
    Object? body,
    CancelToken? cancel,
    ProgressCallback? progress,
    bool list = false,
  }) async {
    if (path == 'me') return {if (accountId != null) 'id': accountId};
    if (path == 'me/conversations') {
      reads++;
      final search = query?['search'] as String?;
      if (search != null) searches.add(search);
      return {
        'items': [
          if (!emptyInbox &&
              !cleared &&
              (query?['archived'] == 1) == archived &&
              (search == null || 'ada'.contains(search.toLowerCase())))
            {
              'id': 4,
              'peer_display_name': 'Ada',
              'unread_count': unread,
              'last_message_id': 1,
              if (previewEnabled)
                'preview': {'text': previewText, 'outgoing': true},
            },
        ],
      };
    }
    if (revoked) throw const ApiFailure('Unavailable', status: 404);
    if (path == 'me/connections/9/profile') return {'visibility': 'private'};
    if (path == 'conversations/4' && method == 'DELETE') {
      expect(body, {'through_message_id': 1});
      cleared = true;
      return {};
    }
    if (path == 'conversations/4') {
      return {
        'peer_id': 9,
        'peer_display_name': 'Ada',
        'archived': archived,
        'muted': muted,
        if (voiceEnabled) 'voice': {'max_seconds': 120, 'max_bytes': 5242880},
      };
    }
    if (path == 'conversations/4/archive') {
      expect(method, 'PUT');
      archived = (body as Map)['archived'] as bool;
      return {'archived': archived};
    }
    if (path == 'conversations/4/mute') {
      expect(method, 'PUT');
      muted = (body as Map)['muted'] as bool;
      return {'muted': muted};
    }
    if (path == 'conversations/4/messages' && method == 'POST') {
      final data = body as Map;
      expect(data['body'], 'Hello');
      replyTargets.add(data['reply_to_message_id']);
      sentIds.add(data['client_message_id']);
      if (sentIds.length == 1) {
        throw const ApiFailure('Temporary connection error');
      }
      if (pendingSend case final pending?) return pending.future;
      return {
        'message': {'id': 3, 'sender_id': 7, 'body': 'Hello'},
      };
    }
    if (path == 'conversations/4/games') {
      final choseTruth = gameActions.any(
        (action) => (action as Map)['action'] == 'truth',
      );
      return {
        'game': {
          'id': 7,
          'kind': 'truth-or-dare',
          'status': 'active',
          'revision': choseTruth ? 2 : 1,
          'round': 1,
          'rounds': 3,
          'your_turn': true,
          if (choseTruth) ...{
            'choice': 'truth',
            'prompt': 'What always makes you laugh?',
          },
        },
      };
    }
    if (path == 'conversations/4/games/7/actions' && method == 'POST') {
      gameActions.add(body);
      pendingInvitation = false;
      return {};
    }
    if (path == 'conversations/4/messages') {
      historyReads++;
      if (pendingHistory case final pending?) return pending.future;
      if (paginate && query?['cursor'] == 'older-1') {
        if (olderUnavailable) throw const ApiFailure('Could not load history');
        return {
          'items': [
            {'id': 1, 'sender_id': 9, 'body': 'Older message'},
          ],
        };
      }
      return {
        if (paginate) 'next_cursor': 'older-1',
        'items': [
          {
            'id': paginate ? 2 : 1,
            'sender_id': 9,
            'body': pendingInvitation
                ? 'Game invitation: Truth or Dare'
                : 'Private message',
            if (pendingInvitation) ...{
              'activity': 'game',
              'game_invitation': {
                'id': 7,
                'revision': 0,
                'round': 1,
                'invited_by_you': false,
              },
            },
            'created_at': '2026-11-30 12:00:00',
          },
        ],
      };
    }
    return {};
  }
}

Future<void> _launch(
  WidgetTester tester,
  _ChatsRepository repo, {
  required bool enabled,
  Stream<ChatSignal>? signals,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(repo),
        if (signals != null) chatChanges.overrideWith((_) => signals),
        sessionProvider.overrideWith(
          (ref) async => AccountSession(false, true, 'verified', {
            'private_chat': enabled,
          }),
        ),
      ],
      child: const MaterialApp(home: ChatsPage()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('inbox shows message context and Chat tools are one tap away', (
    tester,
  ) async {
    final repo = _ChatsRepository()..previewEnabled = true;
    await _launch(tester, repo, enabled: true);
    expect(find.text('You: Catch up later?'), findsOneWidget);
    await tester.tap(find.text('Ada'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Chat tools'));
    await tester.pumpAndSettle();
    expect(find.text('Give Us a Topic'), findsOneWidget);
    expect(find.text('Share a Gist'), findsOneWidget);
    expect(find.text('Shared Collection'), findsOneWidget);
    expect(find.text('Games'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('an incoming notification hint refreshes the inbox preview', (
    tester,
  ) async {
    final signals = StreamController<ChatSignal>();
    addTearDown(signals.close);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final repo = _ChatsRepository()..previewEnabled = true;
    await _launch(tester, repo, enabled: true, signals: signals.stream);
    expect(find.text('You: Catch up later?'), findsOneWidget);
    repo.previewText = 'Latest message';
    signals.add((
      revision: 1,
      typingConversation: null,
      notificationOnly: true,
    ));
    await tester.pumpAndSettle();
    expect(find.text('You: Latest message'), findsOneWidget);
    expect(find.text('You: Catch up later?'), findsNothing);
    final reads = repo.reads;
    signals.add((revision: 2, typingConversation: 4, notificationOnly: false));
    await tester.pumpAndSettle();
    expect(repo.reads, reads);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('chat search waits for typing to stop and uses server results', (
    tester,
  ) async {
    final repo = _ChatsRepository();
    await _launch(tester, repo, enabled: true);
    final search = find.widgetWithText(TextField, 'Search chats');
    await tester.enterText(search, 'Z');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(search, 'Zed');
    await tester.pump(const Duration(milliseconds: 299));
    expect(repo.searches, isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    expect(repo.searches, ['Zed']);
    expect(find.text('No matching chats'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear chat search'));
    await tester.pumpAndSettle();
    expect(find.text('Ada'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('accepting and playing Truth or Dare stays inside the chat', (
    tester,
  ) async {
    final repo = _ChatsRepository()..pendingInvitation = true;
    await _launch(tester, repo, enabled: true);
    await tester.tap(find.text('Ada'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Accept'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Chat tools'), findsOneWidget);
    expect(find.text('Chat games'), findsOneWidget);
    expect(find.text('Private message'), findsOneWidget);
    await tester.ensureVisible(find.text('Truth'));
    await tester.tap(find.text('Truth'));
    await tester.pumpAndSettle();
    expect(find.text('What always makes you laugh?'), findsOneWidget);
    await tester.tap(find.text('Back to chat'));
    await tester.pumpAndSettle();
    expect(find.text('Chat games'), findsNothing);
    expect(find.byTooltip('Chat tools'), findsOneWidget);
    expect(find.text('Private message'), findsOneWidget);
    expect(find.text('Write a message'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a game invitation can be declined from its chat bubble', (
    tester,
  ) async {
    final repo = _ChatsRepository()..pendingInvitation = true;
    await _launch(tester, repo, enabled: true);
    await tester.tap(find.text('Ada'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Decline'));
    await tester.pumpAndSettle();
    expect(repo.gameActions, [containsPair('action', 'decline')]);
    expect(repo.gameActions.single, containsPair('revision', 0));
    expect(find.text('Decline'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'chat header opens the permitted profile and deletion asks first',
    (tester) async {
      final repo = _ChatsRepository();
      await _launch(tester, repo, enabled: true);
      await tester.tap(find.text('Ada'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ada'));
      await tester.pumpAndSettle();
      expect(
        find.text('This member keeps their profile details private.'),
        findsOneWidget,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Ada'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Delete chat'));
      await tester.pumpAndSettle();
      expect(repo.cleared, isFalse);
      await tester.tap(find.text('Delete for me'));
      await tester.pumpAndSettle();
      expect(repo.cleared, isTrue);
      expect(find.text('Ada'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('long press enables chat actions from the inbox and archive', (
    tester,
  ) async {
    final repo = _ChatsRepository();
    await _launch(tester, repo, enabled: true);
    await tester.longPress(find.text('Ada'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    await tester.tap(find.byTooltip('Mute chat'));
    await tester.pumpAndSettle();
    expect(repo.muted, isTrue);
    await tester.longPress(find.text('Ada'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Archive chat'));
    await tester.pumpAndSettle();
    expect(find.text('Ada'), findsNothing);
    await tester.tap(find.text('Archived'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Ada'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Move to inbox'));
    await tester.pumpAndSettle();
    expect(repo.archived, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('swiping a message reveals Reply and opens the reply composer', (
    tester,
  ) async {
    final repo = _ChatsRepository();
    await _launch(tester, repo, enabled: true);
    await tester.tap(find.text('Ada'));
    await tester.pumpAndSettle();
    final swipe = await tester.startGesture(
      tester.getCenter(find.text('Private message')),
    );
    await swipe.moveBy(const Offset(25, 0));
    await swipe.moveBy(const Offset(72, 0));
    await tester.pump();
    expect(find.byIcon(Icons.reply_rounded), findsOneWidget);
    await swipe.up();
    await tester.pumpAndSettle();
    expect(find.byTooltip('Cancel reply'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('reply selection and retry preserve the message target', (
    tester,
  ) async {
    final repo = _ChatsRepository();
    await _launch(tester, repo, enabled: true);
    await tester.tap(find.text('Ada'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Private message'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Cancel reply'), findsOneWidget);
    await tester.tap(find.byTooltip('Cancel reply'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Cancel reply'), findsNothing);
    await tester.longPress(find.text('Private message'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Hello');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Retry message'));
    await tester.pumpAndSettle();
    expect(repo.replyTargets, [1, 1]);
    expect(repo.sentIds.toSet(), hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'typing shows for the active chat and expires without reloading',
    (tester) async {
      final repo = _ChatsRepository();
      final signals = StreamController<ChatSignal>();
      addTearDown(signals.close);
      await _launch(tester, repo, enabled: true, signals: signals.stream);
      await tester.tap(find.text('Ada'));
      await tester.pumpAndSettle();
      final requests = repo.historyReads;
      signals.add((
        revision: 1,
        typingConversation: 7,
        notificationOnly: false,
      ));
      await tester.pump();
      expect(find.text('Typing...'), findsNothing);
      signals.add((
        revision: 2,
        typingConversation: 4,
        notificationOnly: false,
      ));
      await tester.pump();
      expect(find.text('Typing...'), findsOneWidget);
      expect(find.text('Private message'), findsOneWidget);
      expect(repo.historyReads, requests);
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('Typing...'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('inbox identifies unread messages with a count', (tester) async {
    final repo = _ChatsRepository()..unread = 3;
    await _launch(tester, repo, enabled: true);
    expect(find.text('Ada'), findsOneWidget);
    expect(find.text('3 unread messages'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('microphone is available only when Laravel enables voice notes', (
    tester,
  ) async {
    final repo = _ChatsRepository();
    await _launch(tester, repo, enabled: true);
    await tester.tap(find.text('Ada'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Record voice note'), findsNothing);
    repo.voiceEnabled = true;
    await tester.tap(find.byTooltip('Chat options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Refresh messages'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Record voice note'), findsOneWidget);
  });

  testWidgets('mute and archive follow the server and can be reversed', (
    tester,
  ) async {
    final repo = _ChatsRepository();
    await _launch(tester, repo, enabled: true);

    Future<void> openChat() async {
      await tester.tap(find.text('Ada'));
      await tester.pumpAndSettle();
    }

    Future<void> choose(String action) async {
      await tester.tap(find.byTooltip('Chat options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
    }

    await openChat();
    await choose('Mute chat');
    expect(repo.muted, isTrue);
    await choose('Unmute chat');
    expect(repo.muted, isFalse);
    await choose('Archive chat');
    expect(repo.archived, isTrue);
    expect(find.text('No chats yet'), findsOneWidget);
    await tester.tap(find.text('Archived'));
    await tester.pumpAndSettle();
    await openChat();
    await choose('Move to inbox');
    expect(repo.archived, isFalse);
    expect(find.text('No archived chats'), findsOneWidget);
    await tester.tap(find.text('Inbox'));
    await tester.pumpAndSettle();
    expect(find.text('Ada'), findsOneWidget);
  });

  testWidgets('empty inbox opens accepted connections', (tester) async {
    final repo = _ChatsRepository()..emptyInbox = true;
    var opened = false;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(repo),
          sessionProvider.overrideWith(
            (_) async => const AccountSession(false, true, 'verified', {
              'private_chat': true,
            }),
          ),
        ],
        child: MaterialApp(
          home: ChatsPage(onOpenConnections: () => opened = true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('View connections'));
    expect(opened, isTrue);
  });

  testWidgets('disabled messaging never fetches the inbox', (tester) async {
    final repo = _ChatsRepository();
    await _launch(tester, repo, enabled: false);
    expect(find.text('Private chats are unavailable'), findsOneWidget);
    expect(repo.reads, 0);
  });

  testWidgets('account switching removes current chat and its draft', (
    tester,
  ) async {
    final repo = _ChatsRepository();
    var active = const AccountSession(false, true, 'verified', {
      'private_chat': true,
    }, username: 'first');
    final scope = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(repo),
        sessionProvider.overrideWith((ref) async => active),
      ],
    );
    addTearDown(scope.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
        child: const MaterialApp(home: ChatsPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ada'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Private draft');
    active = const AccountSession(false, true, 'verified', {
      'private_chat': true,
    }, username: 'second');
    scope.invalidate(sessionProvider);
    await tester.pumpAndSettle();
    expect(find.text('Private message'), findsNothing);
    expect(find.text('Private draft'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('older history appends without replacing the latest messages', (
    tester,
  ) async {
    final repo = _ChatsRepository()
      ..paginate = true
      ..olderUnavailable = true;
    await _launch(tester, repo, enabled: true);
    await tester.tap(find.text('Ada'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Older messages'));
    await tester.pumpAndSettle();
    expect(find.text('Private message'), findsOneWidget);
    expect(find.text('Retry older messages'), findsOneWidget);
    repo.olderUnavailable = false;
    await tester.tap(find.text('Retry older messages'));
    await tester.pumpAndSettle();
    expect(find.text('Older message'), findsOneWidget);
    expect(find.text('Private message'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Still composing');
    expect(find.text('Still composing'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('restores drafts and safely retries after restart', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final repo = _ChatsRepository()..accountId = 7;
    Future<void> open() async {
      await _launch(tester, repo, enabled: true);
      await tester.tap(find.text('Ada'));
      await tester.pumpAndSettle();
    }

    await open();
    await tester.enterText(find.byType(TextField), 'Hello');
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    await open();
    expect(find.text('Hello'), findsOneWidget);
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Retry message'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());

    repo.accountId = 8;
    await open();
    expect(find.text('Hello'), findsNothing);
    expect(find.byTooltip('Retry message'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());

    repo.accountId = 7;
    await open();
    await tester.tap(find.byTooltip('Retry message'));
    await tester.pumpAndSettle();
    expect(repo.sentIds, hasLength(2));
    expect(repo.sentIds.toSet(), hasLength(1));
    expect(find.byTooltip('Retry message'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'send keeps the thread and Android keyboard visible through acknowledgement',
    (tester) async {
      tester.view.physicalSize = const Size(360, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      final repo = _ChatsRepository();
      await _launch(tester, repo, enabled: true);
      await tester.tap(find.text('Ada'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Hello');
      tester.view.viewInsets = const FakeViewPadding(bottom: 420);
      await tester.pump();
      await tester.tap(find.byTooltip('Send message'));
      await tester.pumpAndSettle();
      final historyReads = repo.historyReads;
      repo.pendingSend = Completer<Map<String, dynamic>>();
      await tester.tap(find.byTooltip('Retry message'));
      await tester.pump();
      expect(find.text('Sending...'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      expect(find.text('Private message'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.takeException(), isNull);
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.enterText(find.byType(TextField), 'Next draft');
      repo.pendingSend!.complete({
        'message': {'id': 3, 'sender_id': 7, 'body': 'Hello'},
      });
      await tester.pumpAndSettle();
      expect(find.text('Sent'), findsOneWidget);
      expect(find.text('Hello'), findsOneWidget);
      expect(find.text('Next draft'), findsOneWidget);
      expect(find.text('Private message'), findsOneWidget);
      expect(repo.historyReads, historyReads);
      expect(tester.testTextInput.isVisible, isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('refresh preserves the focused composer and visible history', (
    tester,
  ) async {
    final repo = _ChatsRepository();
    await _launch(tester, repo, enabled: true);
    await tester.tap(find.text('Ada'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Keep typing');
    expect(tester.testTextInput.isVisible, isTrue);
    repo.pendingHistory = Completer<Map<String, dynamic>>();
    await tester.tap(find.byTooltip('Chat options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Refresh messages'));
    await tester.pump();
    expect(find.text('Private message'), findsOneWidget);
    expect(find.text('Keep typing'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isTrue);
    expect(
      tester
          .widget<IconButton>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is IconButton && widget.tooltip == 'Send message',
            ),
          )
          .onPressed,
      isNotNull,
    );
    repo.pendingHistory!.complete({'items': []});
    await tester.pumpAndSettle();
    expect(find.text('Keep typing'), findsOneWidget);
    expect(find.text('No messages yet'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'send retries reuse the same UUID and revoked history disappears',
    (tester) async {
      final repo = _ChatsRepository();
      await _launch(tester, repo, enabled: true);
      await tester.tap(find.text('Ada'));
      await tester.pumpAndSettle();
      expect(find.text('Private message'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.tap(find.byTooltip('Send message'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Temporary connection error'), findsOneWidget);
      expect(find.text('Not sent'), findsOneWidget);
      await tester.tap(find.byTooltip('Retry message'));
      await tester.pumpAndSettle();
      expect(repo.sentIds, hasLength(2));
      expect(repo.sentIds.last, repo.sentIds.first);
      expect(repo.sentIds.first, isA<String>());
      repo.revoked = true;
      await tester.tap(find.byTooltip('Chat options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Refresh messages'));
      await tester.pumpAndSettle();
      expect(find.text('Private message'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Chat unavailable'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
