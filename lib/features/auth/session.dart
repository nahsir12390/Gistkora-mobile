import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../core/network.dart';

class AccountSession {
  const AccountSession(
    this.restricted,
    this.onboarded,
    this.eligibility,
    this.capabilities, {
    this.ageDeclaration = 'unknown',
    this.policyVersion,
    this.acceptedPolicy,
    this.minimumAge = 18,
    this.displayName = '',
    this.username = '',
    this.messagingChannel,
  });

  final bool restricted, onboarded;
  final String eligibility, ageDeclaration, displayName, username;
  final String? policyVersion, acceptedPolicy, messagingChannel;
  final int minimumAge;
  final Map<String, bool> capabilities;

  String get destination {
    if (restricted ||
        eligibility == 'rejected' ||
        ageDeclaration == 'underage') {
      return '/account-status';
    }
    if (ageDeclaration == 'unknown' ||
        policyVersion == null ||
        policyVersion != acceptedPolicy) {
      return '/declare-age';
    }
    if (!onboarded) return '/setup';
    return eligibility == 'verified' || ageDeclaration == 'self_declared_adult'
        ? '/home'
        : '/eligibility-review';
  }
}

abstract interface class GoogleIdentityProvider {
  Future<String?> authenticate();
  Future<void> signOut();
}

class NativeGoogleIdentity implements GoogleIdentityProvider {
  static Future<void>? _initialization;

  Future<void> _initialize() async {
    const server = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');
    const ios = String.fromEnvironment('GOOGLE_IOS_CLIENT_ID');
    if (server.isEmpty ||
        kIsWeb ||
        (defaultTargetPlatform == TargetPlatform.iOS && ios.isEmpty)) {
      throw const ApiFailure('Google sign-in is unavailable on this build.');
    }
    await (_initialization ??= GoogleSignIn.instance.initialize(
      serverClientId: server,
      clientId: defaultTargetPlatform == TargetPlatform.iOS ? ios : null,
    ));
  }

  @override
  Future<String?> authenticate() async {
    try {
      await _initialize();
      if (!GoogleSignIn.instance.supportsAuthenticate()) {
        throw const ApiFailure('Google sign-in is unavailable on this device.');
      }
      final account = await GoogleSignIn.instance.authenticate();
      final token = account.authentication.idToken;
      if (token == null || token.isEmpty) {
        throw const ApiFailure(
          'Google did not return a sign-in token. Try again.',
        );
      }
      return token;
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) return null;
      throw const ApiFailure('Google sign-in could not finish. Try again.');
    }
  }

  @override
  Future<void> signOut() async {
    await _initialize();
    await GoogleSignIn.instance.signOut();
  }
}

final googleIdentityProvider = Provider<GoogleIdentityProvider>(
  (ref) => NativeGoogleIdentity(),
);
final storageProvider = Provider((ref) => const FlutterSecureStorage());
final Provider<AuthRepository> authRepositoryProvider =
    Provider<AuthRepository>(
      (ref) => AuthRepository(
        ref.watch(apiProvider),
        ref.watch(storageProvider),
        onUnauthorized: () => ref.invalidate(sessionProvider),
      ),
    );

class AuthRepository {
  const AuthRepository(this.api, this.storage, {this.onUnauthorized});
  final VoidCallback? onUnauthorized;
  static const key = 'sanctum_session';
  final ApiClient api;
  final FlutterSecureStorage storage;

  Future<bool> signIn(GoogleIdentityProvider google) async {
    final idToken = await google.authenticate();
    if (idToken == null) return false;
    if (idToken.isEmpty) {
      throw const ApiFailure(
        'Google did not return a sign-in token. Try again.',
      );
    }
    final data = await api.data(
      'auth/google',
      method: 'POST',
      body: {'id_token': idToken},
    );
    final token = data['access_token'];
    if (token is! String || token.isEmpty || data['token_type'] != 'Bearer') {
      throw const ApiFailure('The server did not return a valid session.');
    }
    try {
      await storage.write(key: key, value: token);
    } catch (_) {
      try {
        await api.data('auth/logout', method: 'POST', token: token);
      } on ApiFailure {
        // The token still expires according to the server's policy.
      }
      rethrow;
    }
    return true;
  }

  Future<AccountSession> restore(String token) async {
    final status = await api.data('me/safety/status', token: token);
    final restricted = AccountSession(
      true,
      false,
      status['adult_eligibility_status'] as String? ?? 'pending',
      const {},
    );
    if (status['account_status'] != 'active') return restricted;
    try {
      final account = await api.data('me/status', token: token);
      final eligibility = await api.data('me/eligibility', token: token);
      final capabilities = (eligibility['capabilities'] as Map? ?? {}).map(
        (key, value) => MapEntry(key.toString(), value == true),
      );
      if (capabilities['complete_profile'] != true) {
        return AccountSession(
          true,
          false,
          eligibility['status'] as String? ?? 'pending',
          capabilities,
        );
      }
      final onboarded = account['onboarding_status'] == 'complete';
      final declaration =
          eligibility['age_declaration'] as String? ?? 'unknown';
      final policy = eligibility['current_policy_version'] as String?;
      final accepted = eligibility['accepted_policy_version'] as String?;
      var displayName = '';
      var username = '';
      if (!onboarded && declaration != 'unknown' && policy == accepted) {
        final progress = await api.data('me/onboarding', token: token);
        if (progress['profile_complete'] != true) {
          final profile = await api.data('me/profile', token: token);
          displayName = profile['display_name'] as String? ?? '';
          username = profile['username'] as String? ?? '';
          if (displayName.isEmpty) {
            final identity = await api.data('me', token: token);
            displayName = identity['name'] as String? ?? '';
          }
        }
      }
      return AccountSession(
        false,
        onboarded,
        eligibility['status'] as String? ?? 'pending',
        capabilities,
        ageDeclaration: declaration,
        policyVersion: policy,
        acceptedPolicy: accepted,
        minimumAge: eligibility['minimum_age'] as int? ?? 18,
        displayName: displayName,
        username: username,
        messagingChannel: account['messaging_channel'] as String?,
      );
    } on ApiFailure catch (error) {
      if (error.status == 403) return restricted;
      rethrow;
    }
  }

  Future<String> _requireToken() async {
    final token = await storage.read(key: key);
    if (token == null || token.isEmpty) {
      throw const ApiFailure('Sign in again.', status: 401);
    }
    return token;
  }

  Future<Map<String, dynamic>> accountData(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? query,
    Object? body,
    CancelToken? cancel,
    ProgressCallback? progress,
    bool list = false,
  }) async {
    final token = await _requireToken();
    try {
      final result = await api.data(
        path,
        method: method,
        token: token,
        query: query,
        body: body,
        cancel: cancel,
        progress: progress,
        list: list,
      );
      if (await storage.read(key: key) != token) {
        throw const ApiFailure('The account session changed.');
      }
      return result;
    } on ApiFailure catch (error) {
      if (error.status == 401 && await storage.read(key: key) == token) {
        onUnauthorized?.call();
      }
      rethrow;
    }
  }

  Future<String> authorizeMessagingChannel(
    String channel,
    String socketId,
    CancelToken cancel,
  ) async {
    final token = await _requireToken();
    try {
      final result = await api.data(
        'messaging/broadcasting/auth',
        method: 'POST',
        token: token,
        body: {'channel_name': channel, 'socket_id': socketId},
        cancel: cancel,
        rawObject: true,
      );
      final signature = result['auth'];
      if (await storage.read(key: key) != token || signature is! String) {
        throw const ApiFailure('Could not authorize the chat channel.');
      }
      return signature;
    } on ApiFailure catch (error) {
      if (error.status == 401 && await storage.read(key: key) == token) {
        onUnauthorized?.call();
      }
      rethrow;
    }
  }

  Future<Uint8List> accountImage(String path, CancelToken cancel) async =>
      _accountMedia(path, cancel, api.protectedImage);

  Future<Uint8List> accountAudio(String path, CancelToken cancel) =>
      _accountMedia(path, cancel, api.protectedAudio);

  Future<Uint8List> _accountMedia(
    String path,
    CancelToken cancel,
    Future<Uint8List> Function(String, String, CancelToken) fetch,
  ) async {
    final token = await _requireToken();
    try {
      final bytes = await fetch(path, token, cancel);
      if (await storage.read(key: key) != token) {
        throw const ApiFailure('The account session changed.');
      }
      return bytes;
    } on DioException catch (error) {
      if (error.response?.statusCode == 401 &&
          await storage.read(key: key) == token) {
        onUnauthorized?.call();
      }
      rethrow;
    }
  }

  Future<void> declareAge(bool adult, String policyVersion) async {
    await accountData(
      'me/eligibility/declaration',
      method: 'PUT',
      body: {'is_at_least_18': adult, 'policy_version': policyVersion},
    );
  }

  Future<void> saveProfile(String name, String username) async {
    await accountData(
      'me/profile',
      method: 'PATCH',
      body: {'display_name': name, 'username': username},
    );
  }

  Future<List<String>> safetyNotices() async {
    final page = await accountData(
      'me/safety/notices',
      query: {'per_page': 10},
    );
    return (page['items'] as List? ?? [])
        .whereType<Map>()
        .map(
          (item) => switch (item['type']) {
            'account_restricted' => 'Your account access was restricted.',
            'account_reinstated' => 'Your account access was reinstated.',
            _ => 'A safety update was recorded for your account.',
          },
        )
        .toList(growable: false);
  }

  Future<void> logout() async {
    final token = await storage.read(key: key);
    try {
      if (token != null) {
        await api.data('auth/logout', method: 'POST', token: token);
      }
    } on ApiFailure catch (error) {
      if (error.status != 401) {
        if (Firebase.apps.isNotEmpty && await storage.read(key: key) == token) {
          try {
            // The server uses registration-token addressing.
            // ignore: deprecated_member_use
            await FirebaseMessaging.instance.deleteToken().timeout(
              const Duration(seconds: 3),
            );
          } catch (_) {
            // Remote or Firebase session cleanup can be unavailable offline.
          }
        }
        rethrow;
      }
    } finally {
      if (await storage.read(key: key) == token) {
        await storage.delete(key: key);
      }
    }
  }
}

final FutureProvider<AccountSession?> sessionProvider =
    FutureProvider<AccountSession?>(retry: (_, _) => null, (ref) async {
      final storage = ref.watch(storageProvider);
      final token = await storage.read(key: AuthRepository.key);
      if (token == null || token.isEmpty) return null;
      try {
        return await ref.read(authRepositoryProvider).restore(token);
      } on ApiFailure catch (error) {
        if (error.status != 401) rethrow;
        if (await storage.read(key: AuthRepository.key) == token) {
          await storage.delete(key: AuthRepository.key);
        }
        return null;
      }
    });
