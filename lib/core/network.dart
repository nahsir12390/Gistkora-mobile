import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const previewEnabled = kDebugMode && bool.fromEnvironment('GISTKORA_PREVIEW');

class ApiFailure implements Exception {
  const ApiFailure(this.message, {this.status, this.code});
  final String message;
  final int? status;
  final String? code;
}

final apiProvider = Provider<ApiClient>((ref) {
  const supplied = String.fromEnvironment('API_BASE_URL');
  final uri = Uri.tryParse(
    supplied.isEmpty && kDebugMode ? 'http://10.0.2.2:8000/api/v1' : supplied,
  );
  final ip = uri?.host.split('.').map(int.tryParse).toList() ?? [];
  final local =
      ['localhost', '127.0.0.1', '10.0.2.2'].contains(uri?.host) ||
      (ip.length == 4 &&
          ip.every((n) => n != null && n >= 0 && n <= 255) &&
          (ip[0] == 10 ||
              (ip[0] == 192 && ip[1] == 168) ||
              (ip[0] == 172 && ip[1]! >= 16 && ip[1]! <= 31)));
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      !['/api/v1', '/api/v1/'].contains(uri.path) ||
      !(uri.scheme == 'https' ||
          (kDebugMode && local && uri.scheme == 'http'))) {
    throw const ApiFailure('Configure a valid GistKora API address.');
  }
  final dio = Dio(
    BaseOptions(
      baseUrl: '${uri.origin}/api/v1/',
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 12),
      sendTimeout: const Duration(seconds: 15),
      followRedirects: false,
      headers: {'Accept': 'application/json'},
    ),
  );
  ref.onDispose(() => dio.close(force: true));
  return ApiClient(dio);
});

class ApiClient {
  const ApiClient(this._dio);
  final Dio _dio;

  Future<Map<String, dynamic>> data(
    String path, {
    String? token,
    CancelToken? cancel,
    Map<String, dynamic>? query,
    String method = 'GET',
    Object? body,
    ProgressCallback? progress,
    bool list = false,
    bool rawObject = false,
  }) async {
    if (Uri.parse(path).hasScheme ||
        path.startsWith('/') ||
        Uri.parse(path).pathSegments.contains('..')) {
      throw ArgumentError.value(path);
    }
    for (var attempt = 0; ; attempt++) {
      try {
        final response = await _dio.request<dynamic>(
          path,
          queryParameters: query,
          data: body,
          onSendProgress: progress,
          cancelToken: cancel,
          options: Options(
            method: method,
            headers: {if (token != null) 'Authorization': 'Bearer $token'},
          ),
        );
        if (response.statusCode == 204) return {};
        final payload = response.data;
        if (rawObject && payload is Map<String, dynamic>) return payload;
        final result = payload is Map ? payload['data'] : null;
        if (result is Map<String, dynamic>) return result;
        if (list && result is List) return {'items': result};
        throw const ApiFailure('Unexpected API response.');
      } on DioException catch (error) {
        final status = error.response?.statusCode;
        if (method == 'GET' &&
            attempt == 0 &&
            (error.type == DioExceptionType.connectionTimeout ||
                [502, 503, 504].contains(status))) {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          continue;
        }
        final payload = error.response?.data;
        final details = payload is Map ? payload['error'] : null;
        final code = details is Map ? details['code'] : null;
        final fields = details is Map
            ? details['fields'] ?? details['errors']
            : null;
        final validation = fields is Map
            ? fields.values
                  .expand((value) => value is List ? value : [value])
                  .whereType<String>()
                  .join('\n')
            : '';
        final retrySeconds = int.tryParse(
          error.response?.headers.value('retry-after') ?? '',
        );
        final wait = retrySeconds == null || retrySeconds <= 0
            ? 'a little while'
            : retrySeconds >= 3600
            ? '${(retrySeconds / 3600).ceil()} hour(s)'
            : retrySeconds >= 60
            ? '${(retrySeconds / 60).ceil()} minute(s)'
            : '$retrySeconds seconds';
        throw ApiFailure(
          switch (status) {
            401 => 'Your session has expired.',
            403 => 'This action is unavailable for your account.',
            404 => 'This content is unavailable.',
            409 => 'This action conflicts with the current state. Refresh and try again.',
            422 =>
              validation.isNotEmpty
                  ? validation
                  : 'Check the submitted information and try again.',
            429 =>
              code == 'connection_request_cooldown'
                  ? 'You can send another connection request to this person in $wait.'
                  : 'Too many requests. Try again in $wait.',
            500 || 502 || 503 || 504 =>
              'GistKora is having a server problem. Please try again shortly.',
            413 => 'The upload is too large. Choose a smaller file.',
            _ => 'Could not reach GistKora. Please try again.',
          },
          status: status,
          code: code is String ? code : null,
        );
      }
    }
  }

  Future<Uint8List> protectedImage(
    String path,
    String token,
    CancelToken cancel,
  ) async {
    final allowed = RegExp(
      r'^/api/v1/(me/profile/photo|me/dating/photo|me/dating/(?:likes|matches)/[0-9]+/photo|dating/discover/[0-9]+/photo|profiles/[A-Za-z0-9_]{3,24}/photo|posts/[0-9]+/media/[0-9]+)$',
    );
    final versioned = RegExp(
      r'^/api/v1/(?:me/dating/(?:likes|matches)/[0-9]+/photo|dating/discover/[0-9]+/photo)\?source=[0-9a-f-]{36}$',
    );
    final ownerPreview = RegExp(
      r'^/api/v1/me/profile/photo\?r=(?:initial|[0-9a-f-]{36})$',
    );
    if (!allowed.hasMatch(path) &&
        !versioned.hasMatch(path) &&
        !ownerPreview.hasMatch(path)) {
      throw const ApiFailure('Invalid image location.');
    }
    return _protectedBytes(path, token, cancel);
  }

  Future<Uint8List> protectedAudio(
    String path,
    String token,
    CancelToken cancel,
  ) {
    if (!RegExp(r'^/api/v1/conversations/[0-9]+/messages/[0-9]+/audio$')
        .hasMatch(path)) {
      throw const ApiFailure('Invalid audio location.');
    }
    return _protectedBytes(path, token, cancel);
  }

  Future<Uint8List> _protectedBytes(
    String path,
    String token,
    CancelToken cancel,
  ) async {
    final response = await _dio.get<List<int>>(
      path.substring('/api/v1/'.length),
      cancelToken: cancel,
      options: Options(
        responseType: ResponseType.bytes,
        headers: {'Authorization': 'Bearer $token'},
      ),
    );
    return Uint8List.fromList(response.data ?? []);
  }

  Future<Map<String, dynamic>> upload(
    String path,
    FormData form, {
    required String token,
    CancelToken? cancel,
  }) => data(path, method: 'POST', token: token, body: form, cancel: cancel);
}

class CursorPage<T> {
  CursorPage.fromJson(Map<String, dynamic> json, T Function(Object?) decode)
    : items = (json['items'] as List<Object?>)
          .map(decode)
          .toList(growable: false),
      nextCursor = json['next_cursor'] as String?;
  final List<T> items;
  final String? nextCursor;
}

final healthProvider = FutureProvider.autoDispose<bool>((ref) async {
  final cancel = CancelToken();
  ref.onDispose(cancel.cancel);
  return (await ref
          .watch(apiProvider)
          .data('health', cancel: cancel))['status'] ==
      'ok';
});
