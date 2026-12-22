import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/crash_reports.dart';
import 'package:sentry/sentry.dart';

/// What leaves for Sentry. A server on this machine stands in for Sentry and
/// keeps what it is sent, byte for byte.
void main() {
  late HttpServer server;
  late List<String> sent;
  late List<String> shown;
  final flutterBefore = FlutterError.onError;
  final platformBefore = PlatformDispatcher.instance.onError;

  setUp(() async {
    sent = [];
    shown = [];
    FlutterError.onError = (details) => shown.add('${details.exception}');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final bytes = await request.expand((part) => part).toList();
      final zipped = request.headers.value('content-encoding') == 'gzip';
      sent.add(utf8.decode(zipped ? gzip.decode(bytes) : bytes));
      request.response.write('{}');
      await request.response.close();
    });
  });

  tearDown(() async {
    FlutterError.onError = flutterBefore;
    PlatformDispatcher.instance.onError = platformBefore;
    await Sentry.close();
    await server.close(force: true);
  });

  void start([String api = 'https://api.example.sg']) => runWithCrashReports(
    () {},
    server: api,
    dsn: 'http://public@127.0.0.1:${server.port}/1',
  );

  Future<void> arrived(int count) async {
    for (var i = 0; i < 100 && sent.length < count; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(sent, hasLength(count));
  }

  /// The one report that arrived, checked for anything it may not hold. A new
  /// version of Sentry's library that sends more fails here.
  Future<Map<String, dynamic>> report() async {
    await arrived(1);
    for (final words in [
      'Mei Tan',
      'mei@example.sg',
      '+6591234567',
      'see you at court 3',
      'secret-token',
      Platform.localHostname,
    ]) {
      expect(sent.single, isNot(contains(words)));
    }
    final [header, item, event] = [
      for (final line in const LineSplitter().convert(sent.single))
        jsonDecode(line) as Map<String, dynamic>,
    ];
    void only(Object? map, Set<String> keys) => expect(
      (map! as Map<String, dynamic>).keys.toSet().difference(keys),
      isEmpty,
    );
    only(header, {'event_id', 'sdk', 'dsn', 'sent_at', 'trace'});
    only(header['trace'] ?? <String, dynamic>{}, {
      'trace_id',
      'public_key',
      'release',
      'environment',
      'sample_rand',
    });
    expect(item['type'], 'event');
    only(event, {
      'event_id',
      'timestamp',
      'platform',
      'level',
      'release',
      'dist',
      'environment',
      'sdk',
      'contexts',
      'exception',
      'debug_meta',
    });
    only(event['contexts'], {'os'});
    only(event['contexts']['os'], {'name', 'version', 'build'});
    for (final error in event['exception']['values'] as List<dynamic>) {
      only(error, {'type', 'stacktrace', 'mechanism'});
      only(error['mechanism'], {'type', 'handled'});
    }
    expect(event['sdk']['settings'], {'infer_ip': 'never'});
    return event;
  }

  test('without an address the app runs and nothing else changes', () {
    final flutter = FlutterError.onError;
    var ran = false;
    runWithCrashReports(() => ran = true, server: 'https://api.example.sg');

    expect(ran, isTrue);
    expect(sentryDsn, isEmpty);
    expect(FlutterError.onError, same(flutter));
    expect(PlatformDispatcher.instance.onError, same(platformBefore));
    expect(Sentry.isEnabled, isFalse);
  });

  test('an error on a screen is still shown, and reported without its words '
      'or anything about the person', () async {
    start();
    await Sentry.configureScope((scope) async {
      await scope.setUser(SentryUser(id: '41', email: 'mei@example.sg'));
      await scope.setTag('phone', '+6591234567');
      await scope.setContexts('chat', {'text': 'see you at court 3'});
      await scope.addBreadcrumb(Breadcrumb(message: 'Mei Tan'));
    });
    try {
      throw StateError('No lesson for Mei Tan, mei@example.sg');
    } on StateError catch (error, stack) {
      FlutterError.onError!(
        FlutterErrorDetails(exception: error, stack: stack),
      );
    }

    final error = (await report())['exception']['values'].single;
    expect(shown.single, contains('Mei Tan'));
    expect(error['type'], 'StateError');
    expect(error['mechanism'], {'type': 'FlutterError', 'handled': false});
    expect(
      error['stacktrace']['frames'].last['filename'],
      'crash_reports_test.dart',
    );
  });

  test('an error nobody waited for is reported and still counts as not dealt '
      'with, and a failed call keeps its address to itself', () async {
    start('https://hicoach-backend-staging-1.run.app');
    final dealtWith = PlatformDispatcher.instance.onError!(
      DioException(
        requestOptions: RequestOptions(
          path: 'https://api.example.sg/pay/secret-token?name=Mei Tan',
          data: 'see you at court 3',
        ),
        message: 'secret-token',
      ),
      StackTrace.current,
    );

    expect(dealtWith, isFalse);
    final event = await report();
    expect(event['exception']['values'].first['type'], 'DioException');
    expect(event['environment'], 'staging');
  });

  test('in the browser an error nobody waited for is reported and still '
      'reaches the console', () async {
    final console = <Object>[];
    runZonedGuarded(
      () => runWithCrashReports(
        () => Future<void>.error(StateError('mei@example.sg')),
        server: '',
        dsn: 'http://public@127.0.0.1:${server.port}/1',
        web: true,
      ),
      (error, _) => console.add(error),
    );

    final event = await report();
    expect(event['exception']['values'].single['type'], 'StateError');
    expect(console.single, isStateError);
  });

  test('an error that keeps coming back stops being sent', () async {
    start();
    for (var i = 0; i < mostReports + 5; i++) {
      FlutterError.onError!(FlutterErrorDetails(exception: StateError('$i')));
      await arrived(i < mostReports ? i + 1 : mostReports);
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));

    expect(sent, hasLength(mostReports));
    expect(shown, hasLength(mostReports + 5));
  });

  test("an address that isn't Sentry's leaves the app as it was", () async {
    var ran = false;
    runWithCrashReports(() => ran = true, server: '', dsn: 'not an address');
    FlutterError.onError!(FlutterErrorDetails(exception: StateError('x')));
    await Future<void>.delayed(const Duration(milliseconds: 200));

    expect(ran, isTrue);
    expect(shown, hasLength(1));
    expect(sent, isEmpty);
  });
}
