import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gistkora/core/network.dart';
import 'package:gistkora/features/auth/session.dart';

void main() {
  for (final mayCompleteProfile in [false, true]) {
    test('session respects complete_profile = $mayCompleteProfile', () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1/'));
      addTearDown(dio.close);
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            final data = switch (request.path) {
              'me/safety/status' => {
                'account_status': 'active',
                'adult_eligibility_status': 'pending',
              },
              'me/status' => {'onboarding_status': 'complete'},
              'me/eligibility' => {
                'status': 'pending',
                'capabilities': {
                  'complete_profile': mayCompleteProfile,
                  'dating_discovery': false,
                },
              },
              _ => throw StateError('Unexpected request'),
            };
            handler.resolve(
              Response(requestOptions: request, data: {'data': data}),
            );
          },
        ),
      );
      final session = await AuthRepository(
        ApiClient(dio),
        const FlutterSecureStorage(),
      ).restore('test-token');

      expect(session.restricted, !mayCompleteProfile);
      expect(session.onboarded, mayCompleteProfile);
      expect(session.capabilities['dating_discovery'], isNot(true));
    });
  }
}
