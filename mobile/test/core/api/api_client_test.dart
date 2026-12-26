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
  void Function(String? words)? onRefusedPage,
  void Function()? onAnswerLost,
  void Function(DateTime now)? onServerTime,
  String? Function()? signedIn,
  bool isWeb = false,
}) {
  final dio = Dio()..httpClientAdapter = adapter;
  return ApiClient(
    baseUrl: 'https://api.test',
    tokens: tokens,
    dio: dio,
    onUnauthorized: onUnauthorized,
    onRefusedPage: onRefusedPage,
    onAnswerLost: onAnswerLost,
    onServerTime: onServerTime,
    signedIn: signedIn,
    isWeb: isWeb,
  );
}

void main() {
  for (final (asked, now, kept) in [
    ('u1', 'u1', true),
    // Signing in: asked by nobody yet.
    (null, 'u1', true),
    ('u1', null, false),
    ('u1', 'u2', false),
  ]) {
    test('asked by $asked and answered to $now: '
        '${kept ? 'answered' : 'left out'}', () async {
      final said = <Object?>[];
      for (final status in [200, 409]) {
        String? who = asked;
        final api = client(
          FakeAdapter((_) {
            who = now;
            return json(
              status,
              status == 200
                  ? {'ok': true}
                  : {
                      'error': {'code': 'taken', 'message': 'Taken.'},
                    },
            );
          }),
          InMemoryTokenStore(),
          signedIn: () => who,
          onAnswerLost: () => said.add('lost'),
        );
        for (final ask in [
          () => api.post('/api/v1/things'),
          () => api.download('/api/v1/thing'),
        ]) {
          who = asked;
          try {
            await ask();
            said.add('ok');
          } on ApiError catch (e) {
            said.add(e.status);
          }
        }
      }
      expect(said, kept ? ['ok', 'ok', 409, 409] : [401, 401, 401, 401]);
    });
  }

  test('nothing is sent when the sign-in changes before the token is '
      'read', () async {
    var who = 'u1';
    final adapter = FakeAdapter((_) => json(200, {'ok': true}));
    final api = client(adapter, InMemoryTokenStore(), signedIn: () => who);
    for (final ask in [
      () => api.post('/api/v1/things'),
      () => api.download('/api/v1/thing'),
    ]) {
      who = 'u1';
      final answer = ask();
      who = 'u2';
      await expectLater(answer, throwsA(isA<ApiError>()));
    }
    expect(adapter.requests, isEmpty);
  });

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
          "The app couldn't read HiCoach's answer. Check that the app is up to "
              'date, then look again.',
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

  group("a cafe's Wi-Fi that wants a sign-in", () {
    ResponseBody page(int status) => ResponseBody.fromString(
      '<html>Sign in to our Wi-Fi</html>',
      status,
      headers: {
        Headers.contentTypeHeader: ['text/html; charset=utf-8'],
      },
    );

    for (final status in [200, 302, 511]) {
      Future<ApiError> error(
        Future<Object?> Function(ApiClient api) ask, {
        List<String?>? onTop,
        void Function()? lost,
      }) async {
        final api = client(
          FakeAdapter((_) => page(status)),
          InMemoryTokenStore(),
          onRefusedPage: onTop?.add,
          onAnswerLost: lost,
        );
        try {
          await ask(api);
        } on ApiError catch (e) {
          return e;
        }
        fail('the page was taken for an answer');
      }

      test(
        'a page ($status) counts as no signal, and says why on top',
        () async {
          for (final ask in [
            (ApiClient api) => api.get('/api/v1/x'),
            (ApiClient api) => api.download('/api/v1/x.pdf'),
          ]) {
            final onTop = <String?>[];
            final e = await error(ask, onTop: onTop);
            expect((e.code, e.status), ('network_error', 0));
            expect(e.message, contains('Wi-Fi may need you to sign in'));
            expect(onTop, [e.message]);
          }
        },
      );

      test(
        'a change ($status) is looked up again, never called unsent',
        () async {
          var lost = 0;
          final e = await error(
            (api) => api.post('/api/v1/x'),
            lost: () => lost++,
          );
          expect((e.code, e.status), ('no_answer', 0));
          expect(e.message, contains('Wi-Fi may need you to sign in'));
          expect(neverSent(e), isFalse);
          expect(lost, 1);
        },
      );
    }

    test('the words on top go once HiCoach answers', () async {
      var signedIn = false;
      final onTop = <String?>[];
      final api = client(
        FakeAdapter((_) => signedIn ? json(200, {'ok': true}) : page(200)),
        InMemoryTokenStore(),
        onRefusedPage: onTop.add,
      );
      await expectLater(api.get('/api/v1/x'), throwsA(isA<ApiError>()));
      signedIn = true;
      await api.get('/api/v1/x');
      await api.get('/api/v1/x');
      expect(onTop, hasLength(2));
      expect(onTop.last, isNull);
    });

    test('a server that is down is not taken for one', () async {
      for (final status in [500, 502, 503]) {
        await expectLater(
          client(
            FakeAdapter((_) => page(status)),
            InMemoryTokenStore(),
          ).get('/api/v1/x'),
          throwsA(
            isA<ApiError>()
                .having((e) => e.status, 'status', status)
                .having((e) => e.message, 'message', contains('at HiCoach')),
          ),
        );
      }
    });
  });

  test('a browser counts a slow answer as connecting: it may have been '
      'done', () async {
    final api = client(
      FakeAdapter(
        (o) => throw DioException.connectionTimeout(
          timeout: const Duration(seconds: 15),
          requestOptions: o,
        ),
      ),
      InMemoryTokenStore(),
      isWeb: true,
    );
    await expectLater(
      api.post('/api/v1/x'),
      throwsA(isA<ApiError>().having((e) => e.code, 'code', 'no_answer')),
    );
    await expectLater(
      api.get('/api/v1/x'),
      throwsA(isA<ApiError>().having((e) => e.code, 'code', 'network_error')),
    );
  });

  test("tells the server's time, never the Wi-Fi page's", () async {
    final heard = <DateTime>[];
    ResponseBody dated(ResponseBody body) =>
        body..headers['date'] = ['Thu, 24 Dec 2026 01:02:03 GMT'];
    await client(
      FakeAdapter((_) => dated(json(200, {'ok': true}))),
      InMemoryTokenStore(),
      onServerTime: heard.add,
    ).get('/api/v1/x');
    expect(heard, [DateTime.utc(2026, 12, 24, 1, 2, 3)]);

    for (final date in ['', 'yesterday']) {
      await client(
        FakeAdapter((_) => json(200, {'ok': true})..headers['date'] = [date]),
        InMemoryTokenStore(),
        onServerTime: heard.add,
      ).get('/api/v1/x');
    }
    final wifi = ResponseBody.fromString(
      '<html>',
      200,
      headers: {
        Headers.contentTypeHeader: ['text/html'],
      },
    );
    await expectLater(
      client(
        FakeAdapter((_) => dated(wifi)),
        InMemoryTokenStore(),
        onServerTime: heard.add,
      ).get('/api/v1/x'),
      throwsA(isA<ApiError>()),
    );
    expect(heard, hasLength(1));
  });

  group('no answer', () {
    const notSent =
        'Could not reach HiCoach. Check your connection and try again.';
    const maybeSent =
        "HiCoach's answer didn't arrive. This may have gone through, so "
        'check before you try again.';

    Future<ApiError> error(
      DioException Function(RequestOptions) fault,
      Future<Object?> Function(ApiClient api) ask,
    ) async {
      final api = client(
        FakeAdapter((o) => throw fault(o)),
        InMemoryTokenStore(),
      );
      try {
        await ask(api);
      } on ApiError catch (e) {
        return e;
      }
      fail('the call should have been refused');
    }

    DioException late(RequestOptions o) => DioException.receiveTimeout(
      timeout: const Duration(seconds: 15),
      requestOptions: o,
    );

    for (final (name, fault)
        in <(String, DioException Function(RequestOptions))>[
          ('comes too late', late),
          (
            'is cut off',
            (o) => DioException.connectionError(
              requestOptions: o,
              reason: 'Connection closed before full header was received',
            ),
          ),
          (
            'breaks off half way',
            (o) => DioException(requestOptions: o, error: 'Connection reset'),
          ),
          (
            'fails in a browser, which never says how',
            (o) => DioException.connectionError(
              requestOptions: o,
              reason: 'The XMLHttpRequest onError callback was called.',
            ),
          ),
        ]) {
      test('a change whose answer $name may have been done', () async {
        for (final change in [
          (ApiClient api) => api.post('/api/v1/x'),
          (ApiClient api) => api.patch('/api/v1/x'),
          (ApiClient api) => api.put('/api/v1/x'),
          (ApiClient api) => api.delete('/api/v1/x'),
        ]) {
          final e = await error(fault, change);
          expect(e.message, maybeSent);
          expect((e.code, e.status), ('no_answer', 0));
          expect(answerLost(e), isTrue);
        }
      });
    }

    for (final (name, fault)
        in <(String, DioException Function(RequestOptions))>[
          (
            'never connected',
            (o) => DioException.connectionError(
              requestOptions: o,
              reason: 'Failed host lookup',
            ),
          ),
          (
            'took too long to connect',
            (o) => DioException.connectionTimeout(
              timeout: const Duration(seconds: 15),
              requestOptions: o,
            ),
          ),
          (
            'was never wholly sent',
            (o) => DioException.sendTimeout(
              timeout: const Duration(seconds: 15),
              requestOptions: o,
            ),
          ),
        ]) {
      test('a change that $name says so', () async {
        final e = await error(fault, (api) => api.post('/api/v1/x'));
        expect(e.message, notSent);
        expect(e.code, 'network_error');
      });
    }

    test(
      'a page, or a search, that gets no answer can be asked again',
      () async {
        for (final ask in [
          (ApiClient api) => api.get('/api/v1/x'),
          (ApiClient api) => api.post('/api/v1/x/search', asks: true),
        ]) {
          expect((await error(late, ask)).message, notSent);
        }
      },
    );
  });

  test('only a change with no answer the app can read has the screens read '
      'again', () async {
    // A page that failed would otherwise be asked for again and again.
    var lost = 0;
    for (final (answer, ask, again) in [
      (json(500, null), (ApiClient c) => c.get('/api/v1/x'), 0),
      (json(500, null), (ApiClient c) => c.post('/api/v1/x', asks: true), 0),
      (json(500, null), (ApiClient c) => c.post('/api/v1/x'), 1),
      (json(200, ['?']), (ApiClient c) => c.get('/api/v1/x'), 0),
      (json(200, ['?']), (ApiClient c) => c.post('/api/v1/x', asks: true), 0),
      (json(200, ['?']), (ApiClient c) => c.post('/api/v1/x'), 1),
    ]) {
      lost = 0;
      final c = client(
        FakeAdapter((_) => answer),
        InMemoryTokenStore(),
        onAnswerLost: () => lost++,
      );
      await expectLater(ask(c), throwsA(isA<ApiError>()));
      expect(lost, again);
    }
  });

  test('an answer the app cannot read counts as lost, a refusal does not', () {
    ApiError answered(int status) => ApiError('code', 'message', status);
    expect(answerLost(answered(200)), isTrue);
    expect(answerLost(answered(502)), isTrue);
    expect(answerLost(const FormatException()), isTrue);
    expect(answerLost(answered(422)), isFalse);
    expect(answerLost(answered(401)), isFalse);
  });
}
