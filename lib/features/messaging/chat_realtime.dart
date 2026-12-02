import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../auth/session.dart';

final chatSocketEndpoint = Provider<Uri?>((ref) {
  const address = String.fromEnvironment('REVERB_WS_URL');
  const key = String.fromEnvironment('REVERB_APP_KEY');
  final origin = Uri.tryParse(address);
  if (kIsWeb ||
      origin == null ||
      origin.host.isEmpty ||
      origin.userInfo.isNotEmpty ||
      origin.hasQuery ||
      origin.hasFragment ||
      (origin.path.isNotEmpty && origin.path != '/') ||
      !RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(key)) {
    return null;
  }
  final loopback = const {
    'localhost',
    '127.0.0.1',
    '10.0.2.2',
    '::1',
  }.contains(origin.host);
  if (origin.scheme != 'wss' &&
      !(kDebugMode && loopback && origin.scheme == 'ws')) {
    return null;
  }
  return origin.replace(
    pathSegments: ['app', key],
    queryParameters: {'protocol': '7', 'client': 'gistkora', 'version': '1.0'},
  );
});

typedef ChatSignal = ({
  int revision,
  int? typingConversation,
  bool notificationOnly,
});

final chatChanges = StreamProvider.autoDispose<ChatSignal>((ref) {
  final endpoint = ref.watch(chatSocketEndpoint);
  final session = ref.watch(sessionProvider);
  final channel = session.value?.messagingChannel;
  if (endpoint == null ||
      session.isLoading ||
      session.hasError ||
      session.value?.restricted != false ||
      session.value?.capabilities['private_chat'] != true ||
      channel == null ||
      !RegExp(r'^private-messaging\.users\.[1-9][0-9]{0,17}$')
          .hasMatch(channel)) {
    return const Stream.empty();
  }

  final repo = ref.watch(authRepositoryProvider);
  final cancel = CancelToken();
  final socket = _ChatSocket(
    endpoint,
    channel,
    (id) => repo.authorizeMessagingChannel(channel, id, cancel),
  );
  ref.onDispose(() {
    cancel.cancel();
    socket.dispose();
  });
  return socket.changes;
});

class _ChatSocket {
  _ChatSocket(this.endpoint, this.channel, this.authorize);

  final Uri endpoint;
  final String channel;
  final Future<String> Function(String) authorize;
  final _stop = Completer<void>();
  WebSocketChannel? _connection;

  Future<void> _close(WebSocketChannel? socket) async {
    try {
      await socket?.sink.close().timeout(const Duration(seconds: 2));
    } catch (_) {
      // A lost transport can already be closed.
    }
  }

  void dispose() {
    _stop.complete();
    unawaited(_close(_connection));
  }

  Stream<ChatSignal> get changes async* {
    var revision = 0;
    var failures = 0;
    while (!_stop.isCompleted) {
      WebSocketChannel? connection;
      try {
        connection = _connection = IOWebSocketChannel.connect(
          endpoint,
          headers: {
            'Origin': endpoint
                .replace(scheme: endpoint.scheme == 'wss' ? 'https' : 'http')
                .origin,
          },
          connectTimeout: const Duration(seconds: 8),
        );
        await connection.ready.timeout(const Duration(seconds: 8));
        var subscribed = false;
        var joining = false;
        await for (final frame in connection.stream.timeout(
          const Duration(seconds: 100),
        )) {
          if (_stop.isCompleted) return;
          final message = _object(frame);
          if (message == null) continue;
          final event = message['event'];
          if (event == 'pusher:ping') {
            connection.sink.add(
              jsonEncode({'event': 'pusher:pong', 'data': {}}),
            );
          } else if (event == 'pusher:error') {
            break;
          } else if (event == 'pusher:connection_established' && !joining) {
            final id = _object(message['data'])?['socket_id'];
            if (id is! String ||
                !RegExp(r'^\d{1,20}\.\d{1,20}$').hasMatch(id)) {
              break;
            }
            joining = true;
            final auth = await authorize(id)
                .timeout(const Duration(seconds: 15));
            if (_stop.isCompleted) return;
            connection.sink.add(
              jsonEncode({
                'event': 'pusher:subscribe',
                'data': {'channel': channel, 'auth': auth},
              }),
            );
          } else if (message['channel'] == channel) {
            if (event == 'pusher_internal:subscription_succeeded' && joining) {
              subscribed = true;
              failures = 0;
              yield (
                revision: ++revision,
                typingConversation: null,
                notificationOnly: false,
              );
            } else if (event == 'messaging.changed' && subscribed) {
              yield (
                revision: ++revision,
                typingConversation: null,
                notificationOnly: false,
              );
            } else if (event == 'notifications.changed' && subscribed) {
              yield (
                revision: ++revision,
                typingConversation: null,
                notificationOnly: true,
              );
            } else if (event == 'messaging.typing' && subscribed) {
              final id = _object(message['data'])?['conversation_id'];
              if (id is int && id > 0) {
                yield (
                  revision: ++revision,
                  typingConversation: id,
                  notificationOnly: false,
                );
              }
            }
          }
        }
      } catch (_) {
        // HTTP polling stays active during a failed connection or subscription.
      } finally {
        await _close(connection);
        _connection = null;
      }
      if (!_stop.isCompleted) {
        final seconds = min(30, 2 << min(failures++, 4));
        await Future.any([
          _stop.future,
          Future<void>.delayed(Duration(seconds: seconds)),
        ]);
      }
    }
  }

  Map<String, dynamic>? _object(Object? value) {
    if (value is Map<String, dynamic>) return value;
    if (value is! String) return null;
    try {
      final decoded = jsonDecode(value);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }
}
