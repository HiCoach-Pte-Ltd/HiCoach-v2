import 'package:dio/dio.dart';

import '../auth/token_store.dart';
import 'api_error.dart';

/// Sign-in failures are 401s too, but they are not an expired session, so they
/// do not trigger [ApiClient.onUnauthorized].
const _signInFailures = {'invalid_login', 'invalid_token'};

/// Talks to the HiCoach backend. Sends the saved token as a Bearer header and
/// turns every error answer into an [ApiError].
class ApiClient {
  ApiClient({
    required String baseUrl,
    required this.tokens,
    this.onUnauthorized,
    Dio? dio,
  }) : _dio = (dio ?? Dio())..options.baseUrl = baseUrl;

  final TokenStore tokens;

  /// Called when the API says the token is no longer valid (401), with the
  /// token the failed request was sent with (null if it sent none), so a late
  /// answer to an old request cannot sign out a newer session.
  final void Function(String? sentToken)? onUnauthorized;

  final Dio _dio;

  Future<Map<String, dynamic>> get(String path, {Map<String, String>? query}) =>
      _send('GET', path, query: query);

  Future<Map<String, dynamic>> post(
    String path, {
    Map<String, dynamic>? body,
  }) => _send('POST', path, body: body);

  Future<Map<String, dynamic>> patch(
    String path, {
    Map<String, dynamic>? body,
  }) => _send('PATCH', path, body: body);

  Future<Map<String, dynamic>> put(String path, {Map<String, dynamic>? body}) =>
      _send('PUT', path, body: body);

  Future<Map<String, dynamic>> delete(String path) => _send('DELETE', path);

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, dynamic>? body,
  }) async {
    final token = await tokens.read();
    try {
      final response = await _dio.request<Object?>(
        path,
        data: body,
        queryParameters: query,
        options: Options(
          method: method,
          responseType: ResponseType.json,
          headers: {if (token != null) 'Authorization': 'Bearer $token'},
        ),
      );
      final data = response.data;
      if (data == null || data == '') return <String, dynamic>{};
      if (data is Map<String, dynamic>) return data;
      throw ApiError(
        'unexpected_response',
        'The server sent something the app does not understand.',
        response.statusCode ?? 0,
      );
    } on DioException catch (e) {
      final error = _toApiError(e);
      if (error.status == 401 && !_signInFailures.contains(error.code)) {
        onUnauthorized?.call(token);
      }
      throw error;
    }
  }

  ApiError _toApiError(DioException e) {
    final response = e.response;
    if (response == null) {
      return const ApiError(
        'network_error',
        'Could not reach HiCoach. Check your connection and try again.',
        0,
      );
    }
    final status = response.statusCode ?? 0;
    final data = response.data;
    if (data is Map<String, dynamic>) {
      final error = data['error'];
      if (error is Map<String, dynamic> &&
          error['code'] is String &&
          error['message'] is String) {
        return ApiError(
          error['code'] as String,
          error['message'] as String,
          status,
          details: error,
        );
      }
    }
    return ApiError(
      'unexpected_response',
      'The server sent something the app does not understand.',
      status,
    );
  }
}
