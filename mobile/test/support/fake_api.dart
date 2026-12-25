import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/app.dart';
import 'package:hi_coach/app/app_line.dart';
import 'package:hi_coach/app/install_referrer.dart';
import 'package:hi_coach/app/providers.dart';
import 'package:hi_coach/app/update_required.dart';
import 'package:hi_coach/core/auth/social_sign_in.dart';
import 'package:hi_coach/core/auth/token_store.dart';
import 'package:hi_coach/core/push/push_devices.dart'
    show fullScreenAskedProvider;
import 'package:hi_coach/features/auth/court_rally.dart';
import 'package:hi_coach/features/chat/chat_live.dart';
import 'package:material_ui/material_ui.dart'
    show Text, TextButton, ValueChanged, Widget;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import 'parse_example.dart' show readExample;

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

const priceAdvicePath = '/api/v1/coach/price_advice';

/// What the API says under an S$80 hourly rate
/// (docs/api/examples/coach_price_advice.json). Screen tests answer every
/// rate with it.
final priceAdviceJson =
    readExample('coach_price_advice')! as Map<String, dynamic>;

/// A dropped connection (no answer at all).
ResponseBody offline(RequestOptions o) =>
    throw DioException.connectionError(requestOptions: o, reason: 'offline');

/// The request arrived, and its answer never does.
ResponseBody noAnswer(RequestOptions o) => throw DioException.receiveTimeout(
  timeout: const Duration(seconds: 15),
  requestOptions: o,
);

/// A page of HTML in place of the API's answer: a cafe's Wi-Fi asking to sign
/// in (200), or a server that is down (500, 502, 503).
ResponseBody htmlReply(int status) => ResponseBody.fromString(
  '<html><head><title>Welcome</title></head></html>',
  status,
  headers: {
    Headers.contentTypeHeader: ['text/html; charset=utf-8'],
  },
);

const wifiWords =
    'The Wi-Fi may need you to sign in first. Open any website to check, then '
    'come back and look again.';

const serverDownWords =
    'Something went wrong at HiCoach. Try again in a minute.';

/// The user object the API returns.
Map<String, dynamic> userJson({
  List<String> sides = const ['coach'],
  String? whatsappNumber = '+6591234567',
  bool nameNeeded = false,
  Map<String, dynamic>? parentQuestion,
  bool hasPassword = false,
}) => {
  'id': 'u1',
  'name': 'Mei Tan',
  'roles': sides,
  'sides': sides,
  'whatsapp_number': whatsappNumber,
  'name_needed': nameNeeded,
  'parent_question': parentQuestion,
  'has_password': hasPassword,
};

Map<String, dynamic> sessionJson({List<String> sides = const ['coach']}) => {
  'token': 'new-token',
  'user': userJson(sides: sides),
};

class FakeSocialSignIn implements SocialSignIn {
  FakeSocialSignIn({
    this.googleConfigured = true,
    this.appleConfigured = true,
    this.googleToken = 'google-id-token',
    this.appleResult = const AppleSignInResult(
      identityToken: 'apple-identity-token',
      name: 'Mei Tan',
      authorizationCode: 'apple-code',
    ),
    this.appleFails,
  });

  /// What [apple] throws, when set.
  final Object? appleFails;

  @override
  final bool googleConfigured;
  @override
  final bool appleConfigured;
  final String? googleToken;
  final AppleSignInResult? appleResult;

  @override
  Future<String?> googleIdToken() async => googleToken;

  @override
  Future<AppleSignInResult?> apple() async =>
      appleFails == null ? appleResult : throw appleFails!;

  @override
  void prepareBrowser() {}

  /// Stands in for Google's own button: a press answers with [googleToken].
  @override
  Widget googleBrowserButton({
    required double width,
    required ValueChanged<String?> onAnswer,
  }) => TextButton(
    onPressed: () => onAnswer(googleToken),
    child: const Text("Google's button"),
  );
}

/// The live connection, faked: nothing arrives until a test calls [signal].
class FakeChatLive implements ChatLive {
  final _open = <String, StreamController<void>>{};

  /// How many connections have been opened.
  int opened = 0;

  /// The chats listened to now.
  Set<String> get listening => _open.keys.toSet();

  @override
  Stream<void> changes(String conversationId) {
    opened++;
    final out = StreamController<void>(
      onCancel: () => _open.remove(conversationId),
    );
    _open[conversationId] = out;
    return out.stream;
  }

  /// The server says the chat with [conversationId] changed.
  void signal(String conversationId) => _open[conversationId]?.add(null);
}

/// Everything a screen test needs: the app, the fake network and token store.
class TestApp {
  TestApp({
    String? token,
    required FutureOr<ResponseBody> Function(RequestOptions) reply,
    SocialSignIn? social,
    TokenStore? store,
    TokenStore? lastSide,
    TokenStore? lastArea,
    this.now,
    this.clock,
    this.web = false,
    this.alarm = false,
    this.welcomeMotion = false,
    this.android = false,
    this.appVersion,
    InstallReferrer? referrer,
    TokenStore? referrerRead,
    TokenStore? fullScreenAsked,
    this.overrides = const [],
  }) : tokens = store ?? InMemoryTokenStore(),
       fullScreenAsked = fullScreenAsked ?? InMemoryTokenStore(),
       lastSide = lastSide ?? InMemoryTokenStore(),
       lastArea = lastArea ?? InMemoryTokenStore(),
       adapter = FakeAdapter(reply),
       social = social ?? FakeSocialSignIn(),
       referrer = referrer ?? FakeInstallReferrer(null),
       referrerRead = referrerRead ?? InMemoryTokenStore() {
    if (token != null) tokens.write(token);
  }

  final TokenStore tokens;

  /// Runs the app as an Android phone, which reads Google Play's install
  /// referrer; off, it is an iPhone (or the browser build, with [web]).
  final bool android;

  /// The app's version name ("2.0.0"), which it asks the server about when
  /// it starts (the "Update required" check). Null unless a test is about
  /// it: then the app doesn't ask, and no test meets a request it didn't make.
  final String? appVersion;

  /// What Google Play says the app was installed from.
  final InstallReferrer referrer;

  /// Whether this phone has read the install referrer already.
  final TokenStore referrerRead;

  /// Whether this phone has asked a coach to allow full-screen notices.
  final TokenStore fullScreenAsked;

  /// The side used last on this phone, as the app keeps it.
  final TokenStore lastSide;

  /// The area picked last on Find a coach, as the app keeps it.
  final TokenStore lastArea;

  /// The login and the coach's Home and Schedule as last loaded, kept for no
  /// signal.
  final TokenStore lastLogin = InMemoryTokenStore();
  final TokenStore lastHome = InMemoryTokenStore();
  final TokenStore lastSchedule = InMemoryTokenStore();
  final TokenStore lastStudentHome = InMemoryTokenStore();

  /// What was written about a class not made yet, as the phone keeps it.
  final TokenStore classWords = InMemoryTokenStore();

  /// The weekly hours changed and not saved, as the phone keeps them.
  final TokenStore changedHours = InMemoryTokenStore();

  /// The page that last opened Android's photo picker, as the phone keeps it.
  final TokenStore picking = InMemoryTokenStore();

  /// The link that waits for a sign-in, as the phone keeps it.
  final TokenStore waitingLink = InMemoryTokenStore();
  final FakeAdapter adapter;
  final SocialSignIn social;

  /// What an open chat hears from the server.
  final live = FakeChatLive();

  /// Pins the app clock (an instant). Without it and [clock], the app has
  /// today's date and a clock that starts just after a quarter of an hour: the
  /// app reads its open screens again at each quarter, which a test that lets
  /// minutes pass must not meet by chance.
  final DateTime? now;

  /// The app clock, for a test that moves it.
  final DateTime Function()? clock;

  /// How far the phone's own time zone is from UTC. Singapore's, wherever the
  /// tests run.
  Duration phoneOffset = const Duration(hours: 8);

  /// Runs the app as the browser build.
  final bool web;

  /// Whether the alarm-style pop-up for waiting requests shows. Off unless a
  /// test is about it: it would cover the screen under test.
  final bool alarm;

  /// Whether the welcome screen's ball plays its rally. Off unless a test is
  /// about it, so the sign-in screen settles at once, not after the rally.
  final bool welcomeMotion;

  /// More provider overrides (fake sharing, a contacts picker).
  final List<Override> overrides;

  static DateTime Function() _afterAQuarter() {
    const quarter = Duration.microsecondsPerSecond * 15 * 60;
    final late = DateTime.now().microsecondsSinceEpoch % quarter;
    return () => DateTime.now().subtract(Duration(microseconds: late));
  }

  late final ProviderContainer container = ProviderContainer(
    observers: const [UnreadableAnswers()],
    retry: retryLoading,
    overrides: [
      tokenStoreProvider.overrideWithValue(tokens),
      lastSideStoreProvider.overrideWithValue(lastSide),
      lastAreaStoreProvider.overrideWithValue(lastArea),
      lastLoginStoreProvider.overrideWithValue(lastLogin),
      lastHomeStoreProvider.overrideWithValue(lastHome),
      lastScheduleStoreProvider.overrideWithValue(lastSchedule),
      lastStudentHomeStoreProvider.overrideWithValue(lastStudentHome),
      classWordsStoreProvider.overrideWithValue(classWords),
      changedHoursStoreProvider.overrideWithValue(changedHours),
      pickingStoreProvider.overrideWithValue(picking),
      waitingLinkStoreProvider.overrideWithValue(waitingLink),
      socialSignInProvider.overrideWithValue(social),
      dioProvider.overrideWithValue(Dio()..httpClientAdapter = adapter),
      phoneClockProvider.overrideWithValue(
        clock ?? (now == null ? _afterAQuarter() : () => now!),
      ),
      phoneOffsetProvider.overrideWithValue(() => phoneOffset),
      isWebProvider.overrideWithValue(web),
      welcomeMotionProvider.overrideWithValue(welcomeMotion),
      isAndroidProvider.overrideWithValue(android),
      appVersionNameProvider.overrideWithValue(appVersion),
      installReferrerProvider.overrideWithValue(referrer),
      installReferrerReadProvider.overrideWithValue(referrerRead),
      fullScreenAskedProvider.overrideWithValue(fullScreenAsked),
      chatLiveProvider.overrideWithValue(live),
      studentChatLiveProvider.overrideWithValue(live),
      requestsAlarmProvider.overrideWithValue(alarm),
      ...overrides,
    ],
  );

  /// [around] puts the app inside something, such as Android's own text sizes
  /// (android_text.dart).
  Future<void> pump(
    WidgetTester t, {
    Widget Function(Widget app)? around,
  }) async {
    addTearDown(container.dispose);
    const app = HiCoachApp();
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: around?.call(app) ?? app,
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

/// Google Play's install referrer, faked: [words] is what the store link
/// carried (null for none). Counts how often it is asked; [fails] makes the
/// Play Store unreachable.
class FakeInstallReferrer implements InstallReferrer {
  FakeInstallReferrer(this.words, {this.fails = false, this.until});

  final String? words;
  final bool fails;

  /// The Play Store answers once this completes (a slow answer).
  final Future<void>? until;
  int reads = 0;

  @override
  Future<String?> read() async {
    reads++;
    await until;
    if (fails) throw StateError('Play Store unreachable');
    return words;
  }
}
