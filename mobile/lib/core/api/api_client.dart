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
    this.onAnswerLost,
    this.app,
    this.onRefusedPage,
    Dio? dio,
  }) : _dio = (dio ?? Dio())..options.baseUrl = baseUrl;

  final TokenStore tokens;

  /// Called when the API says the token is no longer valid (401), with the
  /// token the failed request was sent with (null if it sent none), so a late
  /// answer to an old request cannot sign out a newer session, and with what
  /// the API said.
  final void Function(String? sentToken, ApiError error)? onUnauthorized;

  /// Called when the answer to a change was lost, or can't be read: the server
  /// may have done it all the same.
  final void Function()? onAnswerLost;

  /// Which app asks, "ios 2.0.0 (41)": with it the server can refuse one call
  /// for one broken version, in words the person can act on. Null in a
  /// browser, which always has the newest app.
  final String? app;

  Map<String, String> _headers(String? token) => {
    'Authorization': ?(token == null ? null : 'Bearer $token'),
    'X-HiCoach-App': ?app,
  };

  /// Called with the API's sentence when it refuses to load a page and marks
  /// the sentence as meant for people (`"on_top": true`), as when a part of
  /// HiCoach is switched off. Most screens say only that they couldn't load.
  final void Function(String words)? onRefusedPage;

  final Dio _dio;

  /// A list in [query] is sent once for each value, under a key that ends
  /// in `[]` (`times[]`), as Rails reads it.
  Future<Map<String, dynamic>> get(String path, {Map<String, Object>? query}) =>
      _send('GET', path, query: query);

  /// [asks]: it changes nothing a screen shows (a search whose words stay out
  /// of the address, a chat marked as read), or a step of signing up, which has
  /// nowhere to check, so asking again is always right.
  Future<Map<String, dynamic>> post(
    String path, {
    Map<String, dynamic>? body,
    bool asks = false,
  }) => _send('POST', path, body: body, asks: asks);

  Future<Map<String, dynamic>> patch(
    String path, {
    Map<String, dynamic>? body,
    bool asks = false,
  }) => _send('PATCH', path, body: body, asks: asks);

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
          headers: _headers(token),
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
    bool asks = false,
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
          headers: _headers(token),
        ),
      );
      final data = response.data;
      if (data == null || data == '') return <String, dynamic>{};
      if (data is Map<String, dynamic>) return data;
      if (method != 'GET' && !asks) onAnswerLost?.call();
      throw ApiError(
        'unexpected_response',
        unreadableAnswer,
        response.statusCode ?? 0,
      );
    } on DioException catch (e) {
      throw _failed(e, token, changes: method != 'GET' && !asks);
    }
  }

  ApiError _failed(DioException e, String? token, {bool changes = false}) {
    final error = _toApiError(e, changes: changes);
    if (error.status == 401 && !_signInFailures.contains(error.code)) {
      onUnauthorized?.call(token, error);
    }
    // Not when it never left the phone, or for a refusal in the server's words.
    if (changes &&
        answerLost(error) &&
        const {'no_answer', 'unexpected_response'}.contains(error.code)) {
      onAnswerLost?.call();
    }
    if (!changes && error.details['on_top'] == true) {
      onRefusedPage?.call(error.message);
    }
    return error;
  }

  /// Whether the request may have arrived, with only its answer lost: no
  /// answer in time, or the connection cut after it was made. A phone says when
  /// it couldn't connect at all; a browser never says which of the two it was.
  /// Dio tells these apart only in its words, and dart:io isn't in a browser.
  static bool _mayHaveArrived(DioException e) => switch (e.type) {
    DioExceptionType.receiveTimeout => true,
    DioExceptionType.unknown => !'${e.error}'.startsWith('HandshakeException'),
    DioExceptionType.connectionError =>
      '${e.message}'.contains('Connection closed before full header') ||
          '${e.message}'.contains('XMLHttpRequest'),
    _ => false,
  };

  ApiError _toApiError(DioException e, {required bool changes}) {
    final response = e.response;
    if (response == null) {
      if (changes && _mayHaveArrived(e)) {
        return const ApiError(
          'no_answer',
          "HiCoach's answer didn't arrive. This may have gone through, so "
              'check before you try again.',
          0,
        );
      }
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
          : unreadableAnswer,
      status,
    );
  }
}
