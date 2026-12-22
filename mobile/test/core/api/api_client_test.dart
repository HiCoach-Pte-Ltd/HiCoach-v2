import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/api/api_client.dart';
import 'package:hi_coach/core/api/api_error.dart';
import 'package:hi_coach/core/auth/token_store.dart';

/// Answers every request from [reply]; records what was asked. No network.
class FakeAdapter implements HttpClientAdapter {
  FakeAdapter(this.reply);
  final ResponseBody Function(RequestOptions) reply;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return reply(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody json(int status, Object? body) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

ApiClient client(
  FakeAdapter adapter,
  TokenStore tokens, {
  void Function(String? sentToken, ApiError error)? onUnauthorized,
}) {
  final dio = Dio()..httpClientAdapter = adapter;
  return ApiClient(
    baseUrl: 'https://api.test',
    tokens: tokens,
    dio: dio,
    onUnauthorized: onUnauthorized,
  );
}

void main() {
  test(
    'get sends the bearer token and the query, returns the JSON map',
    () async {
      final tokens = InMemoryTokenStore();
      await tokens.write('tok123');
      final adapter = FakeAdapter((_) => json(200, {'ok': true}));
      final result = await client(
        adapter,
        tokens,
      ).get('/api/v1/coach/schedule', query: {'from': '2026-12-07'});
      expect(result, {'ok': true});
      final r = adapter.requests.single;
      expect(r.method, 'GET');
      expect(
        r.uri.toString(),
        'https://api.test/api/v1/coach/schedule?from=2026-12-07',
      );
      expect(r.headers['Authorization'], 'Bearer tok123');
    },
  );

  test('no token means no Authorization header', () async {
    final adapter = FakeAdapter((_) => json(200, {}));
    await client(adapter, InMemoryTokenStore()).get('/api/v1/me');
    expect(
      adapter.requests.single.headers.containsKey('Authorization'),
      isFalse,
    );
  });

  test('post sends a JSON body', () async {
    final adapter = FakeAdapter((_) => json(201, {'token': 't'}));
    final result = await client(
      adapter,
      InMemoryTokenStore(),
    ).post('/api/v1/sessions', body: {'email': 'a@b.c', 'password': 'x'});
    expect(result, {'token': 't'});
    final r = adapter.requests.single;
    expect(r.method, 'POST');
    expect(r.data, {'email': 'a@b.c', 'password': 'x'});
  });

  test('delete can send a JSON body, keeping it out of the address', () async {
    final adapter = FakeAdapter((_) => ResponseBody.fromString('', 204));
    await client(
      adapter,
      InMemoryTokenStore(),
    ).delete('/api/v1/devices', body: {'token': 'push-token'});
    final r = adapter.requests.single;
    expect(r.method, 'DELETE');
    expect(r.data, {'token': 'push-token'});
    expect(r.uri.toString(), isNot(contains('push-token')));
  });

  test('an empty 204 answer is an empty map', () async {
    final adapter = FakeAdapter((_) => ResponseBody.fromString('', 204));
    expect(
      await client(adapter, InMemoryTokenStore()).post('/api/v1/x'),
      isEmpty,
    );
  });

  test('error bodies become ApiError(code, message, status)', () async {
    final adapter = FakeAdapter(
      (_) => json(422, {
        'error': {
          'code': 'range_too_long',
          'message': 'Pick 42 days or fewer.',
        },
      }),
    );
    await expectLater(
      client(adapter, InMemoryTokenStore()).get('/api/v1/coach/schedule'),
      throwsA(
        isA<ApiError>()
            .having((e) => e.code, 'code', 'range_too_long')
            .having((e) => e.message, 'message', 'Pick 42 days or fewer.')
            .having((e) => e.status, 'status', 422),
      ),
    );
  });

  test('a 401 calls onUnauthorized and still throws', () async {
    var called = 0;
    final adapter = FakeAdapter(
      (_) => json(401, {
        'error': {'code': 'unauthorized', 'message': 'Sign in again.'},
      }),
    );
    final c = client(
      adapter,
      InMemoryTokenStore(),
      onUnauthorized: (_, _) => called++,
    );
    await expectLater(
      c.get('/api/v1/me'),
      throwsA(isA<ApiError>().having((e) => e.code, 'code', 'unauthorized')),
    );
    expect(called, 1);
  });

  test(
    'a failed sign-in (invalid_login, invalid_token) is not a session expiry',
    () async {
      var called = 0;
      final adapter = FakeAdapter(
        (_) => json(401, {
          'error': {
            'code': 'invalid_login',
            'message': 'Email or password is not right.',
          },
        }),
      );
      final c = client(
        adapter,
        InMemoryTokenStore(),
        onUnauthorized: (_, _) => called++,
      );
      await expectLater(
        c.post('/api/v1/sessions', body: {}),
        throwsA(isA<ApiError>().having((e) => e.code, 'code', 'invalid_login')),
      );
      expect(called, 0);
    },
  );

  test('a body that is not the error shape still gives an ApiError', () async {
    final adapter = FakeAdapter((_) => ResponseBody.fromString('<html>', 502));
    await expectLater(
      client(adapter, InMemoryTokenStore()).get('/api/v1/me'),
      throwsA(
        isA<ApiError>()
            .having((e) => e.code, 'code', 'unexpected_response')
            .having((e) => e.status, 'status', 502)
            .having(
              (e) => e.message,
              'message',
              'Something went wrong at HiCoach. Try again in a minute.',
            ),
      ),
    );
  });

  test("a refusal the app can't read isn't blamed on the server", () async {
    final adapter = FakeAdapter((_) => ResponseBody.fromString('<html>', 404));
    await expectLater(
      client(adapter, InMemoryTokenStore()).get('/api/v1/me'),
      throwsA(
        isA<ApiError>().having(
          (e) => e.message,
          'message',
          'The server sent something the app does not understand.',
        ),
      ),
    );
  });

  test('no connection gives ApiError network_error with status 0', () async {
    final adapter = FakeAdapter(
      (o) => throw DioException.connectionError(
        requestOptions: o,
        reason: 'offline',
      ),
    );
    await expectLater(
      client(adapter, InMemoryTokenStore()).get('/api/v1/me'),
      throwsA(
        isA<ApiError>()
            .having((e) => e.code, 'code', 'network_error')
            .having((e) => e.status, 'status', 0),
      ),
    );
  });

  for (final make in <String, DioException Function(RequestOptions)>{
    'connect': (o) => DioException.connectionTimeout(
      timeout: const Duration(seconds: 15),
      requestOptions: o,
    ),
    'receive': (o) => DioException.receiveTimeout(
      timeout: const Duration(seconds: 15),
      requestOptions: o,
    ),
    'send': (o) => DioException.sendTimeout(
      timeout: const Duration(seconds: 15),
      requestOptions: o,
    ),
  }.entries) {
    test('a ${make.key} timeout gives ApiError network_error', () async {
      final adapter = FakeAdapter((o) => throw make.value(o));
      await expectLater(
        client(adapter, InMemoryTokenStore()).get('/api/v1/me'),
        throwsA(
          isA<ApiError>()
              .having((e) => e.code, 'code', 'network_error')
              .having((e) => e.status, 'status', 0),
        ),
      );
    });
  }
}
