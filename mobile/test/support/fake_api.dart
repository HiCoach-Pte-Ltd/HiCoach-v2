import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/app.dart';
import 'package:hi_coach/app/providers.dart';
import 'package:hi_coach/core/auth/social_sign_in.dart';
import 'package:hi_coach/core/auth/token_store.dart';
import 'package:hi_coach/features/auth/welcome_video.dart';
import 'package:material_ui/material_ui.dart' show SizedBox, ValueKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Answers every request from [reply] and records what was asked. No network.
class FakeAdapter implements HttpClientAdapter {
  FakeAdapter(this.reply);

  final FutureOr<ResponseBody> Function(RequestOptions) reply;
  final requests = <RequestOptions>[];

  /// While set, every answer waits for it (a call still in flight).
  Future<void>? hold;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (hold != null) await hold;
    return reply(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody jsonReply(int status, Object? body) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

ResponseBody errorReply(int status, String code) => jsonReply(status, {
  'error': {'code': code, 'message': 'test message for $code'},
});

/// A dropped connection (no answer at all).
ResponseBody offline(RequestOptions o) =>
    throw DioException.connectionError(requestOptions: o, reason: 'offline');

/// The user object the API returns.
Map<String, dynamic> userJson({List<String> roles = const ['coach']}) => {
  'id': 'u1',
  'name': 'Mei Tan',
  'roles': roles,
};

Map<String, dynamic> sessionJson({List<String> roles = const ['coach']}) => {
  'token': 'new-token',
  'user': userJson(roles: roles),
};

class FakeSocialSignIn implements SocialSignIn {
  FakeSocialSignIn({
    this.googleConfigured = true,
    this.appleConfigured = true,
    this.googleToken = 'google-id-token',
    this.appleResult = const AppleSignInResult(
      identityToken: 'apple-identity-token',
      name: 'Mei Tan',
    ),
  });

  @override
  final bool googleConfigured;
  @override
  final bool appleConfigured;
  final String? googleToken;
  final AppleSignInResult? appleResult;

  @override
  Future<String?> googleIdToken() async => googleToken;

  @override
  Future<AppleSignInResult?> apple() async => appleResult;
}

/// Everything a screen test needs: the app, the fake network and token store.
class TestApp {
  TestApp({
    String? token,
    required FutureOr<ResponseBody> Function(RequestOptions) reply,
    SocialSignIn? social,
    TokenStore? store,
    this.now,
    this.web = false,
    this.welcomeVideo = false,
  }) : tokens = store ?? InMemoryTokenStore(),
       adapter = FakeAdapter(reply),
       social = social ?? FakeSocialSignIn() {
    if (token != null) tokens.write(token);
  }

  final TokenStore tokens;
  final FakeAdapter adapter;
  final SocialSignIn social;

  /// Pins the app clock (an instant); null uses the real time.
  final DateTime? now;

  /// Runs the app as the browser build.
  final bool web;

  /// Builds the app with the welcome clip, drawn as a plain box keyed
  /// `welcome-video-playing` or `welcome-video-still`.
  final bool welcomeVideo;
  late final ProviderContainer container = ProviderContainer(
    overrides: [
      tokenStoreProvider.overrideWithValue(tokens),
      socialSignInProvider.overrideWithValue(social),
      dioProvider.overrideWithValue(Dio()..httpClientAdapter = adapter),
      if (now != null) clockProvider.overrideWithValue(() => now!),
      isWebProvider.overrideWithValue(web),
      welcomeVideoAvailableProvider.overrideWith((_) async => welcomeVideo),
      welcomeVideoBuilderProvider.overrideWithValue(
        ({required bool still}) => SizedBox.expand(
          key: ValueKey(
            still ? 'welcome-video-still' : 'welcome-video-playing',
          ),
        ),
      ),
    ],
  );

  Future<void> pump(WidgetTester t) async {
    addTearDown(container.dispose);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const HiCoachApp(),
      ),
    );
    await t.pumpAndSettle();
  }

  Iterable<RequestOptions> requestsTo(String method, String path) =>
      adapter.requests.where((r) => r.method == method && r.path == path);
}

/// A token store that counts clears, and can fail on read.
class RecordingTokenStore extends InMemoryTokenStore {
  RecordingTokenStore({this.failReads = false});

  final bool failReads;
  int clears = 0;

  @override
  Future<String?> read() =>
      failReads ? Future.error(StateError('unreadable')) : super.read();

  @override
  Future<void> clear() {
    clears++;
    return super.clear();
  }
}
