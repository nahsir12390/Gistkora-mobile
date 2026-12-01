import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gistkora/core/network.dart';
import 'package:gistkora/features/auth/session.dart';

class FakeGoogle implements GoogleIdentityProvider {
  FakeGoogle(this.token);
  final String? token;
  @override
  Future<String?> authenticate() async => token;
  @override
  Future<void> signOut() async {}
}

void main() {
  const storage = FlutterSecureStorage();
  late Dio dio;
  late AuthRepository repository;
  late List<RequestOptions> requests;
  late Map<String, Object?> Function(String) payload;
  late int? failure;
  late bool offline;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    requests = [];
    failure = null;
    offline = false;
    payload = (_) => {};
    dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1/'));
    addTearDown(dio.close);
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          requests.add(request);
          if (offline) {
            handler.reject(
              DioException(
                requestOptions: request,
                type: DioExceptionType.connectionError,
              ),
            );
          } else if (failure != null) {
            handler.reject(
              DioException.badResponse(
                statusCode: failure!,
                requestOptions: request,
                response: Response(
                  requestOptions: request,
                  statusCode: failure,
                  data: {
                    'error': {
                      'code': request.path == 'auth/google'
                          ? 'invalid_google_token'
                          : 'unauthenticated',
                    },
                  },
                ),
              ),
            );
          } else {
            handler.resolve(
              Response(
                requestOptions: request,
                data: {'data': payload(request.path)},
              ),
            );
          }
        },
      ),
    );
    repository = AuthRepository(ApiClient(dio), storage);
  });

  test(
    'Google exchange stores only the Sanctum token and supports another login',
    () async {
      payload = (path) => path == 'auth/google'
          ? {
              'access_token': 'session-${requests.length}',
              'token_type': 'Bearer',
            }
          : {};
      expect(await repository.signIn(FakeGoogle('google-first')), isTrue);
      expect(requests.single.data, {'id_token': 'google-first'});
      expect(await storage.read(key: AuthRepository.key), 'session-1');
      await repository.logout();
      expect(requests.last.headers['Authorization'], 'Bearer session-1');
      expect(await storage.read(key: AuthRepository.key), isNull);
      expect(await repository.signIn(FakeGoogle('google-second')), isTrue);
      expect(await storage.read(key: AuthRepository.key), 'session-3');
    },
  );

  test('cancellation and missing ID token make no backend request', () async {
    expect(await repository.signIn(FakeGoogle(null)), isFalse);
    await expectLater(
      repository.signIn(FakeGoogle('')),
      throwsA(isA<ApiFailure>()),
    );
    expect(requests, isEmpty);
  });

  test(
    'invalid Google token rejection never creates a local session',
    () async {
      failure = 401;
      await expectLater(
        repository.signIn(FakeGoogle('invalid')),
        throwsA(
          isA<ApiFailure>().having(
            (error) => error.code,
            'code',
            'invalid_google_token',
          ),
        ),
      );
      expect(await storage.read(key: AuthRepository.key), isNull);
    },
  );

  for (final temporaryFailure in [false, true]) {
    test('restoration handles temporary failure = $temporaryFailure', () async {
      await storage.write(key: AuthRepository.key, value: 'persisted');
      if (temporaryFailure) {
        offline = true;
      } else {
        failure = 401;
      }
      final container = ProviderContainer(
        overrides: [authRepositoryProvider.overrideWithValue(repository)],
      );
      addTearDown(container.dispose);
      final restore = container.read(sessionProvider.future);
      if (temporaryFailure) {
        await expectLater(restore, throwsA(isA<ApiFailure>()));
      } else {
        expect(await restore, isNull);
      }
      expect(
        await storage.read(key: AuthRepository.key),
        temporaryFailure ? 'persisted' : null,
      );
    });
  }

  test('offline logout clears local token', () async {
    await storage.write(key: AuthRepository.key, value: 'persisted');
    offline = true;
    await expectLater(repository.logout(), throwsA(isA<ApiFailure>()));
    expect(await storage.read(key: AuthRepository.key), isNull);
  });

  test('declaration forwards the boolean and current policy, then reads server review', () async {
    await storage.write(key: AuthRepository.key, value: 'persisted');
    payload = (path) => switch (path) {
      'me/safety/status' => {'account_status': 'active'},
      'me/status' => {'onboarding_status': 'complete'},
      'me/eligibility' => {
        'status': 'review_required',
        'age_declaration': 'self_declared_adult',
        'current_policy_version': 'v1',
        'accepted_policy_version': 'v1',
        'capabilities': {'complete_profile': true},
      },
      _ => {},
    };
    await repository.declareAge(true, 'v1');
    expect(requests.single.data, {
      'is_at_least_18': true,
      'policy_version': 'v1',
    });
    expect((await repository.restore('persisted')).destination, '/home');
  });

  test('suspended state only reads the safety endpoint', () async {
    payload = (_) => {'account_status': 'suspended'};
    expect((await repository.restore('token')).destination, '/account-status');
    expect(requests.single.path, 'me/safety/status');
  });

  test('onboarding navigation is driven by server states', () {
    const newAccount = AccountSession(false, false, 'pending', {});
    expect(newAccount.destination, '/declare-age');
    const rejected = AccountSession(false, false, 'rejected', {});
    expect(rejected.destination, '/account-status');
    const allowed = AccountSession(
      false,
      false,
      'review_required',
      {},
      ageDeclaration: 'self_declared_adult',
      policyVersion: 'v1',
      acceptedPolicy: 'v1',
    );
    expect(allowed.destination, '/setup');
    const verified = AccountSession(
      false,
      true,
      'verified',
      {},
      ageDeclaration: 'self_declared_adult',
      policyVersion: 'v1',
      acceptedPolicy: 'v1',
    );
    expect(verified.destination, '/home');
  });

  for (final status in [200, 401]) {
    test('old account response $status cannot affect new session', () async {
      await storage.write(key: AuthRepository.key, value: 'old');
      final entered = Completer<void>();
      final release = Completer<void>();
      var unauthorized = 0;
      dio.interceptors.clear();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) async {
            entered.complete();
            await release.future;
            final response = Response(
              requestOptions: request,
              statusCode: status,
              data: {
                'data': {'private': 'old account'},
              },
            );
            if (status == 401) {
              handler.reject(
                DioException.badResponse(
                  statusCode: status,
                  requestOptions: request,
                  response: response,
                ),
              );
            } else {
              handler.resolve(response);
            }
          },
        ),
      );
      final guarded = AuthRepository(
        ApiClient(dio),
        storage,
        onUnauthorized: () => unauthorized++,
      );
      final pending = guarded.accountData('me/profile');
      final checked = expectLater(pending, throwsA(isA<ApiFailure>()));
      await entered.future;
      await storage.write(key: AuthRepository.key, value: 'new');
      release.complete();
      await checked;
      expect(unauthorized, 0);
      expect(await storage.read(key: AuthRepository.key), 'new');
    });
  }

  test('current session 401 triggers centralized refresh', () async {
    await storage.write(key: AuthRepository.key, value: 'current');
    failure = 401;
    var unauthorized = 0;
    final guarded = AuthRepository(
      ApiClient(dio),
      storage,
      onUnauthorized: () => unauthorized++,
    );
    await expectLater(
      guarded.accountData('me/profile'),
      throwsA(isA<ApiFailure>()),
    );
    expect(unauthorized, 1);
  });

  test('late logout does not delete replacement session', () async {
    await storage.write(key: AuthRepository.key, value: 'old');
    final entered = Completer<void>();
    final release = Completer<void>();
    dio.interceptors.clear();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) async {
          entered.complete();
          await release.future;
          handler.resolve(Response(requestOptions: request, statusCode: 204));
        },
      ),
    );
    final pending = repository.logout();
    await entered.future;
    await storage.write(key: AuthRepository.key, value: 'new');
    release.complete();
    await pending;
    expect(await storage.read(key: AuthRepository.key), 'new');
  });
}
