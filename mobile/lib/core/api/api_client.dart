import 'dart:convert';
import 'dart:typed_data';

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
  /// answer to an old request cannot sign out a newer session, and with what
  /// the API said.
  final void Function(String? sentToken, ApiError error)? onUnauthorized;

  final Dio _dio;

  /// A list in [query] is sent once for each value, under a key that ends
  /// in `[]` (`times[]`), as Rails reads it.
  Future<Map<String, dynamic>> get(String path, {Map<String, Object>? query}) =>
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

  /// A [body] keeps what it carries out of the address, which servers log
  /// (the phone's push token).
  Future<Map<String, dynamic>> delete(
    String path, {
    Map<String, dynamic>? body,
  }) => _send('DELETE', path, body: body);

  /// A file, such as the income statement's PDF.
  Future<Uint8List> download(String path, {Map<String, String>? query}) async {
    final token = await tokens.read();
    try {
      final response = await _dio.request<List<int>>(
        path,
        queryParameters: query,
        options: Options(
          method: 'GET',
          responseType: ResponseType.bytes,
          headers: {if (token != null) 'Authorization': 'Bearer $token'},
        ),
      );
      return Uint8List.fromList(response.data ?? const []);
    } on DioException catch (e) {
      throw _failed(e, token);
    }
  }

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, Object>? query,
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
      throw _failed(e, token);
    }
  }

  ApiError _failed(DioException e, String? token) {
    final error = _toApiError(e);
    if (error.status == 401 && !_signInFailures.contains(error.code)) {
      onUnauthorized?.call(token, error);
    }
    return error;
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
    var data = response.data;
    // The answer to a download arrives as bytes, an error too.
    if (data is List<int>) {
      try {
        data = jsonDecode(utf8.decode(data));
      } on FormatException {
        data = null;
      }
    }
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
      // 5xx: the server broke, or is being restarted. It may have finished what it was asked, so this
      // never says that nothing happened.
      status >= 500
          ? 'Something went wrong at HiCoach. Try again in a minute.'
          : 'The server sent something the app does not understand.',
      status,
    );
  }
}
