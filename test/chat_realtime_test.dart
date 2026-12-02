import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gistkora/core/network.dart';
import 'package:gistkora/features/auth/session.dart';
import 'package:gistkora/features/messaging/chat_realtime.dart';

class _Repo extends AuthRepository {
  _Repo() : super(ApiClient(Dio()), const FlutterSecureStorage());

  @override
  Future<String> authorizeMessagingChannel(
    String channel,
    String socketId,
    CancelToken cancel,
  ) async {
    expect(channel, 'private-messaging.users.7');
    expect(socketId, '123.456');
    return 'public-key:signature';
  }
}

void main() {
  test(
    'receives only authorized chat signals and closes on session end',
    () async {
      const channel = 'private-messaging.users.7';
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final disconnected = Completer<void>();
      final joined = Completer<WebSocket>();
      addTearDown(() => server.close(force: true));
      String frame(String event, [String? target]) => jsonEncode({
        'event': event,
        'channel': ?target,
        'data': <String, dynamic>{},
      });
      server.listen((request) async {
        expect(
          request.headers.value('origin'),
          'http://127.0.0.1:${server.port}',
        );
        final socket = await WebSocketTransformer.upgrade(request);
        socket.add(
          jsonEncode({
            'event': 'pusher:connection_established',
            'data': jsonEncode({'socket_id': '123.456'}),
          }),
        );
        socket.listen((data) {
          final message = jsonDecode(data as String) as Map;
          if (message['event'] != 'pusher:subscribe') return;
          expect(message['data'], {
            'channel': channel,
            'auth': 'public-key:signature',
          });
          socket.add(frame('pusher_internal:subscription_succeeded', channel));
          joined.complete(socket);
        }, onDone: disconnected.complete);
      });

      var session = const AccountSession(false, true, 'verified', {
        'private_chat': true,
      }, messagingChannel: channel);
      final container = ProviderContainer(
        overrides: [
          chatSocketEndpoint.overrideWithValue(
            Uri.parse('ws://127.0.0.1:${server.port}/app/key'),
          ),
          authRepositoryProvider.overrideWithValue(_Repo()),
          sessionProvider.overrideWith((ref) async => session),
        ],
      );
      addTearDown(container.dispose);
      final revisions = <ChatSignal>[];
      final updated = Completer<void>();
      final listener = container.listen(chatChanges, (_, state) {
        if (state case AsyncData(:final value)) {
          revisions.add(value);
          if (revisions.length == 3) updated.complete();
        }
      });
      addTearDown(listener.close);
      final socket = await joined.future.timeout(const Duration(seconds: 5));
      socket.add(frame('messaging.changed', 'private-messaging.users.8'));
      socket.add(frame('messaging.changed', channel));
      socket.add(
        jsonEncode({
          'event': 'messaging.typing',
          'channel': channel,
          'data': jsonEncode({'conversation_id': 4}),
        }),
      );
      await updated.future.timeout(const Duration(seconds: 5));
      expect(revisions, [
        (revision: 1, typingConversation: null, notificationOnly: false),
        (revision: 2, typingConversation: null, notificationOnly: false),
        (revision: 3, typingConversation: 4, notificationOnly: false),
      ]);

      session = const AccountSession(true, false, 'review_required', {});
      container.invalidate(sessionProvider);
      await disconnected.future.timeout(const Duration(seconds: 5));
    },
  );
}
