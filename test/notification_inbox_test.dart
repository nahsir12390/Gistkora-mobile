import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gistkora/core/network.dart';
import 'package:gistkora/features/auth/session.dart';
import 'package:gistkora/features/notifications/android_push.dart';
import 'package:gistkora/features/notifications/notification_inbox.dart';
import 'package:gistkora/features/messaging/chat_realtime.dart';

class _NoticesRepository extends AuthRepository {
  _NoticesRepository() : super(ApiClient(Dio()), const FlutterSecureStorage());

  final requests = <String>[];
  bool read = false;
  int count = 1;
  int incoming = 0;
  bool empty = false;
  bool grouped = false;
  Completer<Map<String, dynamic>>? pendingTap;
  final row = <String, dynamic>{
    'id': 6,
    'category': 'connection_request',
    'path': '/api/v1/me/connections?status=pending',
    'created_at': '2026-12-02 10:00:00',
  };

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
    requests.add('$method $path');
    if (path.endsWith('unread-count')) return {'count': read ? 0 : count};
    if (path.endsWith('/6/read') || path.endsWith('/read-all')) {
      read = true;
      if (pendingTap != null) return pendingTap!.future;
      return row;
    }
    if (path == 'me/network-summary') return {'incoming_requests': incoming};
    if (path == 'conversations/4') {
      return {'id': 4, 'peer_id': 12, 'peer_display_name': 'Ada'};
    }
    if (path == 'conversations/4/games') {
      return {
        'game': {
          'id': 7,
          'kind': 'guess-my-answer',
          'status': 'pending',
          'revision': 0,
          'round': 1,
          'rounds': 3,
          'invited_by_you': false,
        },
      };
    }
    if (path == 'me/notifications') {
      if (grouped) {
        return {
          'items': [
            if (query?['filter'] == 'all')
              {
                'id': 8,
                'category': 'private_message',
                'activity_kind': 'private_message',
                'path': '/api/v1/conversations/4/messages',
                'actor_name': 'Ada',
                'created_at': DateTime.now().toUtc().toIso8601String(),
                'activity_count': 4,
                'unread_count': 3,
              },
            if (query?['filter'] == 'games')
              {
                'id': 9,
                'category': 'private_message',
                'activity_kind': 'game_invitation',
                'path': '/api/v1/conversations/4/messages',
                'actor_name': 'Ben',
                'activity_count': 1,
                'unread_count': 1,
              },
          ],
        };
      }
      return {
        'items': [if (!empty) row],
      };
    }
    return {'items': []};
  }
}

Future<void> _showBell(
  WidgetTester tester,
  _NoticesRepository repo, {
  required bool enabled,
  Stream<ChatSignal>? signals,
  Stream<PushNotice>? pushes,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(repo),
        if (signals != null) chatChanges.overrideWith((_) => signals),
        if (pushes != null) androidPushNotices.overrideWith((_) => pushes),
        sessionProvider.overrideWith(
          (_) async => AccountSession(false, true, 'verified', {
            'in_app_notifications': enabled,
            'adult_social': enabled,
            'private_chat': enabled,
          }),
        ),
      ],
      child: const MaterialApp(home: Scaffold(body: NotificationBell())),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('system tap resolves and opens the specific game invitation', (
    tester,
  ) async {
    final pushes = StreamController<PushNotice>();
    addTearDown(pushes.close);
    final repo = _NoticesRepository();
    repo.row.addAll({
      'category': 'private_message',
      'path': '/api/v1/conversations/4/messages',
      'game_id': 7,
    });
    await _showBell(tester, repo, enabled: true, pushes: pushes.stream);
    pushes.add((id: 6, foreground: false));
    await tester.pumpAndSettle();
    expect(find.text('Your connection invited you to play.'), findsOneWidget);
    expect(
      repo.requests,
      containsAllInOrder([
        'PUT me/notifications/6/read',
        'GET conversations/4',
        'GET conversations/4/games',
      ]),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'foreground notification opens its authorized destination on tap',
    (tester) async {
      final pushes = StreamController<PushNotice>();
      addTearDown(pushes.close);
      final repo = _NoticesRepository();
      await _showBell(tester, repo, enabled: true, pushes: pushes.stream);
      pushes.add((id: 6, foreground: true));
      await tester.pumpAndSettle();
      expect(repo.requests, isNot(contains('PUT me/notifications/6/read')));
      expect(
        tester.getTopLeft(find.text('You have a new notification.')).dy,
        lessThan(100),
      );
      expect(find.byType(SnackBar), findsNothing);
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(repo.requests, contains('PUT me/notifications/6/read'));
      expect(find.text('Connection requests'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('a system tap response cannot navigate after account switching', (
    tester,
  ) async {
    final pushes = StreamController<PushNotice>.broadcast();
    addTearDown(pushes.close);
    final repo = _NoticesRepository()
      ..pendingTap = Completer<Map<String, dynamic>>();
    AccountSession account(String name) => AccountSession(
      false,
      true,
      'verified',
      {'in_app_notifications': true, 'adult_social': true},
      username: name,
    );
    var current = account('first');
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(repo),
        androidPushNotices.overrideWith((_) => pushes.stream),
        sessionProvider.overrideWith((_) async => current),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: NotificationBell())),
      ),
    );
    await tester.pumpAndSettle();
    pushes.add((id: 6, foreground: false));
    await tester.pumpAndSettle();
    expect(repo.requests, contains('PUT me/notifications/6/read'));
    current = account('second');
    container.invalidate(sessionProvider);
    await tester.pumpAndSettle();
    repo.pendingTap!.complete(repo.row);
    await tester.pumpAndSettle();
    expect(find.text('Connection requests'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('plays the Android tone only when unread activity increases', (
    tester,
  ) async {
    final repo = _NoticesRepository();
    final signals = StreamController<ChatSignal>();
    const platform = MethodChannel('gistkora/notifications');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var sounds = 0;
    messenger.setMockMethodCallHandler(platform, (call) async {
      expect(call.method, 'play');
      sounds++;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(platform, null));
    addTearDown(signals.close);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _showBell(tester, repo, enabled: true, signals: signals.stream);
    expect(sounds, 0);
    repo.count = 2;
    signals.add((
      revision: 1,
      typingConversation: null,
      notificationOnly: true,
    ));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Notifications, 2 unread'), findsOneWidget);
    expect(sounds, 1);
    signals.add((
      revision: 2,
      typingConversation: null,
      notificationOnly: true,
    ));
    await tester.pumpAndSettle();
    expect(sounds, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'the bell shows pending requests even without a notification row',
    (tester) async {
      final repo = _NoticesRepository()
        ..empty = true
        ..incoming = 2;
      await _showBell(tester, repo, enabled: true);
      await tester.tap(find.byTooltip('Notifications, 1 unread'));
      await tester.pumpAndSettle();
      expect(find.text('2 requests waiting for you'), findsOneWidget);
      await tester.tap(find.text('2 requests waiting for you'));
      await tester.pumpAndSettle();
      expect(find.text('Connection requests'), findsOneWidget);
      expect(repo.requests, contains('GET me/connections?status=pending'));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('disabled notifications make no requests', (tester) async {
    final repo = _NoticesRepository();
    await _showBell(tester, repo, enabled: false);
    expect(find.byType(IconButton), findsNothing);
    expect(repo.requests, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'an unread connection notice opens requests and clears its badge',
    (tester) async {
      final repo = _NoticesRepository();
      await _showBell(tester, repo, enabled: true);
      await tester.tap(find.byTooltip('Notifications, 1 unread'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New connection request'));
      await tester.pumpAndSettle();
      expect(find.text('Received'), findsNothing);
      expect(find.text('No connection requests'), findsOneWidget);
      expect(repo.requests, contains('PUT me/notifications/6/read'));
      expect(repo.requests, contains('GET me/connections?status=pending'));
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Mark all as read'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Notifications'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Activity shows grouped unread counts and switches server filters',
    (tester) async {
      final repo = _NoticesRepository()..grouped = true;
      await _showBell(tester, repo, enabled: true);
      await tester.tap(find.byTooltip('Notifications, 1 unread'));
      await tester.pumpAndSettle();
      expect(find.text('Activity'), findsOneWidget);
      expect(find.text('Ada'), findsOneWidget);
      expect(find.text('Sent you 3 new messages'), findsOneWidget);
      expect(find.text('Just now'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(find.textContaining(' ? '), findsNothing);
      await tester.tap(find.text('Games'));
      await tester.pumpAndSettle();
      expect(find.text('Ada'), findsNothing);
      expect(find.text('Ben'), findsOneWidget);
      expect(find.text('Invited you to play'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('mark all as read uses the server and updates unread state', (
    tester,
  ) async {
    final repo = _NoticesRepository();
    await _showBell(tester, repo, enabled: true);
    await tester.tap(find.byTooltip('Notifications, 1 unread'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mark all as read'));
    await tester.pumpAndSettle();
    expect(repo.requests, contains('PUT me/notifications/read-all'));
    expect(find.byTooltip('Mark all as read'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
