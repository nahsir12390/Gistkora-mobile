import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gistkora/core/network.dart';
import 'package:gistkora/features/auth/session.dart';
import 'package:gistkora/features/notifications/android_push.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Platform implements AndroidPushPlatform {
  _Platform(this.allowed);
  final bool allowed;
  bool prompted = false;

  @override
  Future<bool> permission({required bool request}) async {
    prompted = request;
    return allowed;
  }

  @override
  Future<String> token() async => 'synthetic-device-registration';

  @override
  Stream<String> get tokenChanges => const Stream.empty();
}

class _Repo extends AuthRepository {
  _Repo() : super(ApiClient(Dio()), const FlutterSecureStorage());
  final changes = <String>[];
  bool enabled = false;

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
    if (method == 'POST') {
      final data = body as Map;
      expect(data['platform'], 'android');
      expect(data['device_id'], matches(RegExp(r'^[a-f0-9-]{36}$')));
      expect(data['registration_token'], 'synthetic-device-registration');
      changes.add('$method $path');
    }
    if (method == 'PUT') {
      enabled = (body as Map)['push'] as bool;
      changes.add('$method $path');
    }
    return {'push': enabled};
  }
}

void main() {
  testWidgets('first phone-alert prompt remembers a decline', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final repo = _Repo();
    final platform = _Platform(true);
    Widget app() => ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(repo),
        androidPushPlatform.overrideWithValue(platform),
        sessionProvider.overrideWith(
          (_) async => const AccountSession(false, true, 'verified', {
            'background_push': true,
          }),
        ),
      ],
      child: const MaterialApp(
        home: Scaffold(body: FirstPushPrompt(active: true)),
      ),
    );
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('Enable phone alerts?'), findsOneWidget);
    expect(platform.prompted, isFalse);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('Enable phone alerts?'), findsNothing);
    expect(repo.changes, isEmpty);
  });

  for (final allowed in [true, false]) {
    testWidgets('push opt-in respects Android permission ($allowed)', (
      tester,
    ) async {
      FlutterSecureStorage.setMockInitialValues({});
      final repo = _Repo();
      final platform = _Platform(allowed);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(repo),
            androidPushPlatform.overrideWithValue(platform),
            sessionProvider.overrideWith(
              (_) async => const AccountSession(false, true, 'verified', {
                'background_push': true,
              }),
            ),
          ],
          child: const MaterialApp(home: Scaffold(body: PushSettingsButton())),
        ),
      );
      await tester.pumpAndSettle();
      expect(platform.prompted, false);
      await tester.tap(find.byTooltip('Phone alerts'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enable on this phone'));
      await tester.pumpAndSettle();
      expect(platform.prompted, true);
      expect(
        repo.changes,
        allowed
            ? ['POST me/devices', 'PUT me/notification-preferences']
            : <String>[],
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
