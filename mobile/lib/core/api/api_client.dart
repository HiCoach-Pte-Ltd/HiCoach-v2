import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:intl/intl.dart' show DateFormat;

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
    this.onServerTime,
    this.signedIn,
    this.isWeb = false,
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
  /// So does a Wi-Fi that wants a sign-in, then null once HiCoach answers.
  final void Function(String? words)? onRefusedPage;
  bool _wifiSaid = false;

  /// Called with the time on each answer of the API, for a phone whose own
  /// clock is set wrong.
  final void Function(DateTime now)? onServerTime;

  /// Who is signed in now, null for nobody. An answer that comes once someone
  /// else is, or nobody, is not for whoever has the phone by then: it is thrown
  /// as a 401, which screens say nothing about.
  final String? Function()? signedIn;

  /// In a browser, where Dio counts the wait for an answer as time spent
  /// connecting.
  final bool isWeb;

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
    final still = samePerson();
    final token = await tokens.read();
    still();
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
      still();
      if (_isWifiPage(response)) throw _wifiPage(changes: false);
      return Uint8List.fromList(response.data ?? const []);
    } on DioException catch (e) {
      still();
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
    final still = samePerson();
    final token = await tokens.read();
    still();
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
      still();
      final data = response.data;
      if (data == null || data == '') return <String, dynamic>{};
      if (data is Map<String, dynamic>) {
        _tellTime(response);
        if (_wifiSaid) onRefusedPage?.call(null);
        _wifiSaid = false;
        return data;
      }
      if (_isWifiPage(response)) {
        throw _wifiPage(changes: method != 'GET' && !asks, asks: asks);
      }
      if (method != 'GET' && !asks) onAnswerLost?.call();
      throw ApiError(
        'unexpected_response',
        unreadableAnswer,
        response.statusCode ?? 0,
      );
    } on DioException catch (e) {
      still();
      throw _failed(e, token, changes: method != 'GET' && !asks, asks: asks);
    }
  }

  /// A check that throws once somebody else, or nobody, is signed in. Each
  /// request has its own; one press that sends more than once, or waits before
  /// it sends, takes it at the press.
  void Function() samePerson() {
    final asker = signedIn?.call();
    return () {
      if (asker != null && signedIn?.call() != asker) {
        throw const ApiError('signed_out', 'You are signed out.', 401);
      }
    };
  }

  /// The sign-in page of a cafe's or a hotel's Wi-Fi, in place of the API,
  /// which never sends anyone elsewhere and never answers a page with a 2xx.
  static bool _isWifiPage(Response<Object?> response) {
    final status = response.statusCode ?? 0;
    if (status == 511 || (status >= 300 && status < 400)) return true;
    final type = response.headers.value(Headers.contentTypeHeader) ?? '';
    return status < 300 && type.startsWith('text/html');
  }

  /// As with no connection, so the copies kept on the phone show. The words
  /// fit a change as well as a page: they never say to send it again.
  ApiError _wifiPage({required bool changes, bool asks = false}) {
    const words =
        'The Wi-Fi may need you to sign in first. Open any website to check, '
        'then come back and look again.';
    if (changes) onAnswerLost?.call();
    // On top for a page, which says only that it couldn't load.
    if (!changes && !asks) {
      _wifiSaid = true;
      onRefusedPage?.call(words);
    }
    return ApiError(changes ? 'no_answer' : 'network_error', words, 0);
  }

  void _tellTime(Response<Object?> response) {
    final said = response.headers.value('date');
    final now = said == null ? null : _httpDate.tryParseUtc(said);
    if (now != null) onServerTime?.call(now);
  }

  /// "Thu, 24 Dec 2026 01:00:00 GMT"
  static final _httpDate = DateFormat('EEE, dd MMM yyyy HH:mm:ss', 'en_US');

  ApiError _failed(
    DioException e,
    String? token, {
    bool changes = false,
    bool asks = false,
  }) {
    if (e.response case final response? when _isWifiPage(response)) {
      return _wifiPage(changes: changes, asks: asks);
    }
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
      _wifiSaid = false;
      onRefusedPage?.call(error.message);
    }
    return error;
  }

  /// Whether the request may have arrived, with only its answer lost: no
  /// answer in time, or the connection cut after it was made. A phone says when
  /// it couldn't connect at all; a browser never says which of the two it was.
  /// Dio tells these apart only in its words, and dart:io isn't in a browser.
  bool _mayHaveArrived(DioException e) => switch (e.type) {
    DioExceptionType.receiveTimeout => true,
    DioExceptionType.connectionTimeout => isWeb,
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
