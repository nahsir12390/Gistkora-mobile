import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gistkora/core/network.dart';
import 'package:gistkora/features/auth/session.dart';
import 'package:gistkora/features/notifications/notification_inbox.dart';
import 'package:gistkora/features/messaging/chat_realtime.dart';

class _NoticesRepository extends AuthRepository {
  _NoticesRepository() : super(ApiClient(Dio()), const FlutterSecureStorage());

  final requests = <String>[];
  bool read = false;
  int count = 1;
  int incoming = 0;
  bool empty = false;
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
      return row;
    }
    if (path == 'me/network-summary') return {'incoming_requests': incoming};
    if (path == 'me/notifications') {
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
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(repo),
        if (signals != null) chatChanges.overrideWith((_) => signals),
        sessionProvider.overrideWith(
          (_) async => AccountSession(false, true, 'verified', {
            'in_app_notifications': enabled,
            'adult_social': enabled,
          }),
        ),
      ],
      child: const MaterialApp(home: Scaffold(body: NotificationBell())),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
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
