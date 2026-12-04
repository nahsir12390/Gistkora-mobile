import 'dart:async';

import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../auth/session.dart';
import '../social/social_api.dart';

abstract interface class AndroidPushPlatform {
  Future<bool> permission({required bool request});
  Future<String?> token();
  Stream<String> get tokenChanges;
}

class _FirebasePushPlatform implements AndroidPushPlatform {
  Future<FirebaseMessaging> _messaging() async {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp();
    return FirebaseMessaging.instance;
  }

  @override
  Future<bool> permission({required bool request}) async {
    final messaging = await _messaging();
    final settings = request
        ? await messaging.requestPermission()
        : await messaging.getNotificationSettings();
    return settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional;
  }

  // The Laravel FCM sender currently addresses registration tokens.
  @override
  Future<String?> token() async {
    // ignore: deprecated_member_use
    return (await _messaging()).getToken();
  }

  @override
  Stream<String> get tokenChanges {
    // ignore: deprecated_member_use
    return FirebaseMessaging.instance.onTokenRefresh;
  }
}

final androidPushPlatform = Provider<AndroidPushPlatform>(
  (_) => _FirebasePushPlatform(),
);

typedef PushNotice = ({int id, bool foreground});

final androidPushNotices = StreamProvider.autoDispose<PushNotice>((ref) {
  if (!_available(ref.watch(sessionProvider))) return const Stream.empty();
  final controller = StreamController<PushNotice>();
  StreamSubscription<RemoteMessage>? opened;
  StreamSubscription<RemoteMessage>? received;
  void emit(RemoteMessage? message, {required bool foreground}) {
    if (controller.isClosed || message?.data['action'] != 'open_notification') {
      return;
    }
    final id = recordId(message?.data['notice_id']);
    if (id != null && id > 0) controller.add((id: id, foreground: foreground));
  }

  Future<void> connect() async {
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
      if (controller.isClosed) return;
      opened = FirebaseMessaging.onMessageOpenedApp.listen(
        (message) => emit(message, foreground: false),
      );
      received = FirebaseMessaging.onMessage.listen(
        (message) => emit(message, foreground: true),
      );
      emit(
        await FirebaseMessaging.instance.getInitialMessage(),
        foreground: false,
      );
    } catch (_) {
      // The notification inbox remains available when Firebase is unavailable.
    }
  }

  ref.onDispose(() {
    unawaited(opened?.cancel());
    unawaited(received?.cancel());
    unawaited(controller.close());
  });
  unawaited(connect());
  return controller.stream;
});

bool _available(AsyncValue<AccountSession?> session) =>
    !kIsWeb &&
    defaultTargetPlatform == TargetPlatform.android &&
    !session.isLoading &&
    !session.hasError &&
    session.value?.restricted == false &&
    session.value?.capabilities['background_push'] == true;

final pushPreference = FutureProvider.autoDispose<bool>((ref) async {
  if (!_available(ref.watch(sessionProvider))) return false;
  final cancel = CancelToken();
  ref.onDispose(cancel.cancel);
  final result = await ref
      .watch(authRepositoryProvider)
      .accountData('me/notification-preferences', cancel: cancel);
  return result['push'] == true;
}, retry: (_, _) => null);

class _PushRegistration {
  _PushRegistration(this.repo, this.platform);

  final AuthRepository repo;
  final AndroidPushPlatform platform;
  final cancel = CancelToken();
  static const _deviceKey = 'gistkora_android_push_device';
  Future<String>? _deviceId;

  Future<String> _getDeviceId() => _deviceId ??= () async {
    final stored = await repo.storage.read(key: _deviceKey);
    if (stored != null) return stored;
    final id = const Uuid().v4();
    await repo.storage.write(key: _deviceKey, value: id);
    return id;
  }();

  Future<void> register(String token) async {
    final id = await _getDeviceId();
    if (cancel.isCancelled) return;
    await repo.accountData(
      'me/devices',
      method: 'POST',
      body: {
        'device_id': id,
        'platform': 'android',
        'registration_token': token,
      },
      cancel: cancel,
    );
  }

  Future<void> setEnabled(bool enabled) async {
    if (enabled) {
      if (!await platform.permission(request: true)) {
        throw const _PushSettingError(
          'Allow notifications in Android Settings to continue.',
        );
      }
      if (cancel.isCancelled) return;
      final token = await platform.token();
      if (token == null || token.isEmpty) {
        throw const _PushSettingError(
          'This phone could not register for notifications.',
        );
      }
      await register(token);
    }
    if (cancel.isCancelled) return;
    await repo.accountData(
      'me/notification-preferences',
      method: 'PUT',
      body: {'push': enabled},
      cancel: cancel,
    );
  }
}

class _PushSettingError implements Exception {
  const _PushSettingError(this.message);
  final String message;
}

final _registration = Provider.autoDispose<_PushRegistration?>((ref) {
  if (!_available(ref.watch(sessionProvider))) return null;
  final registration = _PushRegistration(
    ref.watch(authRepositoryProvider),
    ref.watch(androidPushPlatform),
  );
  ref.onDispose(registration.cancel.cancel);
  return registration;
});

final keepPushRegistered = Provider.autoDispose<void>((ref) {
  final registration = ref.watch(_registration);
  if (registration == null || ref.watch(pushPreference).asData?.value != true) {
    return;
  }
  final cancel = CancelToken();
  StreamSubscription<String>? changes;
  Future<void> register(String token) async {
    if (cancel.isCancelled || token.isEmpty) return;
    try {
      await registration.register(token);
    } catch (_) {
      // The next account restoration or token update can retry.
    }
  }

  Future<void> sync() async {
    try {
      if (!await registration.platform.permission(request: false) ||
          cancel.isCancelled) {
        return;
      }
      changes = registration.platform.tokenChanges.listen(
        (token) => unawaited(register(token)),
        onError: (Object _) {},
      );
      final token = await registration.platform.token();
      if (token != null) await register(token);
    } catch (_) {
      // Firebase setup must never prevent opening the app.
    }
  }

  ref.onDispose(() {
    cancel.cancel();
    unawaited(changes?.cancel());
  });
  unawaited(sync());
});

class PushSettingsButton extends ConsumerStatefulWidget {
  const PushSettingsButton({super.key});

  @override
  ConsumerState<PushSettingsButton> createState() => _PushSettingsButtonState();
}

class _PushSettingsButtonState extends ConsumerState<PushSettingsButton> {
  bool _busy = false;

  Future<void> _set(_PushRegistration registration, bool value) async {
    setState(() => _busy = true);
    try {
      await registration.setEnabled(value);
      if (!mounted || registration.cancel.isCancelled) return;
      ref.invalidate(pushPreference);
      socialMessage(
        context,
        value
            ? 'Phone alerts enabled.'
            : 'Phone alerts disabled for this account.',
      );
    } catch (error) {
      if (mounted && !registration.cancel.isCancelled) {
        socialMessage(
          context,
          error is _PushSettingError ? error.message : socialError(error),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final registration = ref.watch(_registration);
    if (registration == null) return const SizedBox.shrink();
    final enabled = ref.watch(pushPreference).asData?.value;
    return PopupMenuButton<bool>(
      tooltip: 'Phone alerts',
      icon: Icon(
        enabled == true
            ? Icons.notifications_active_outlined
            : Icons.notifications_off_outlined,
      ),
      enabled: enabled != null && !_busy,
      onSelected: (value) => _set(registration, value),
      itemBuilder: (_) => [
        const PopupMenuItem(value: true, child: Text('Enable on this phone')),
        if (enabled == true)
          const PopupMenuItem(
            value: false,
            child: Text('Disable for this account'),
          ),
      ],
    );
  }
}
