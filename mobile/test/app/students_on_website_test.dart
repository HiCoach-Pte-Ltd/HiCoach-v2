import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/providers.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/core/sharing/sharing.dart';

import '../support/fake_api.dart';
import '../support/parse_example.dart';
import 'sides_test.dart' show pathOf, testPhone;

/// The live coach.hicoach.app after cutover (STUDENTS_ON_WEBSITE), with a
/// login that has [sides]. [left] collects where the person was sent.
TestApp liveApp(
  List<String> sides, {
  List<Uri>? left,
  bool web = true,
  bool on = true,
  String? token,
}) => TestApp(
  token: token,
  web: web,
  overrides: [
    studentsOnWebsiteBuildProvider.overrideWithValue(on),
    leaveForProvider.overrideWithValue((uri) async {
      left?.add(uri);
      return true;
    }),
  ],
  reply: (o) => switch ((o.method, o.path)) {
    ('POST', '/api/v1/sessions') => jsonReply(201, sessionJson(sides: sides)),
    ('GET', '/api/v1/me') => jsonReply(200, {'user': userJson(sides: sides)}),
    ('POST', '/api/v1/student/profile') => jsonReply(200, {
      'user': userJson(sides: [...sides, 'student']),
    }),
    ('POST', '/api/v1/coach/profile') => jsonReply(201, {
      'user': userJson(sides: ['coach', ...sides]),
    }),
    ('GET', '/api/v1/coach/setup') => jsonReply(
      200,
      readExample('coach_setup'),
    ),
    ('GET', '/api/v1/coach/home') => jsonReply(200, readExample('coach_home')),
    ('DELETE', '/api/v1/session') => jsonReply(200, {}),
    _ => errorReply(404, 'not_found'),
  },
);

final _home = Uri.parse('https://hicoach.app/home');
const _title = 'Your lessons are on hicoach.app';

void main() {
  /// Signs in now, rather than with a sign-in saved before.
  Future<void> signIn(WidgetTester t, TestApp app) async {
    await app.pump(t);
    app.container
        .read(sessionControllerProvider.notifier)
        .signInWithEmail('mei@example.sg', 'local-pass-1')
        .ignore();
    await t.pumpAndSettle();
  }

  testPhone('a student or parent who signs in is sent to hicoach.app, once', (
    t,
  ) async {
    final left = <Uri>[];
    final app = liveApp(['student'], left: left);
    await signIn(t, app);
    expect(left, [_home]);
    // No screen of the student side opens behind it.
    app.container.read(routerProvider).go(Routes.studentLessons);
    await t.pumpAndSettle();
    expect(find.text(_title), findsOneWidget);
    expect(left, [_home]);
  });

  testPhone('someone new who picks student or parent is sent there too', (
    t,
  ) async {
    final left = <Uri>[];
    final app = liveApp([], left: left);
    await signIn(t, app);
    expect(left, isEmpty);
    await t.tap(find.text("I'm a student or parent"));
    await t.pumpAndSettle();
    expect(left, [_home]);
  });

  testPhone('coming back stays, with the way there, coaching and signing out', (
    t,
  ) async {
    final left = <Uri>[];
    final app = liveApp(['student'], left: left, token: 'tok');
    await app.pump(t);
    expect(find.text(_title), findsOneWidget);
    expect(left, isEmpty);
    await t.tap(find.text('Go to hicoach.app'));
    await t.pumpAndSettle();
    expect(left, [_home]);
    await t.tap(find.text('Sign out'));
    await t.pumpAndSettle();
    expect(pathOf(app), Routes.signIn);
  });

  testPhone('a student can still start coaching', (t) async {
    final left = <Uri>[];
    final app = liveApp(['student'], left: left, token: 'tok');
    await app.pump(t);
    await t.tap(find.text('Start coaching on HiCoach'));
    await t.pumpAndSettle();
    expect(find.text('Welcome, Mei'), findsOneWidget);
    expect(left, isEmpty);
  });

  testPhone('someone who is both stays, on either side', (t) async {
    final left = <Uri>[];
    final app = liveApp(['coach', 'student'], left: left);
    await signIn(t, app);
    expect(pathOf(app), Routes.home);
    app.container
        .read(sessionControllerProvider.notifier)
        .useSide(Side.student);
    await t.pumpAndSettle();
    expect(pathOf(app), Routes.studentHome);
    expect(left, isEmpty);
  });

  for (final (what, web, on) in [
    ('the test site, built without it', true, false),
    ('a phone, even built with it', false, true),
  ]) {
    testPhone('$what shows the student side', (t) async {
      final left = <Uri>[];
      final app = liveApp(['student'], left: left, web: web, on: on);
      await signIn(t, app);
      expect(pathOf(app), Routes.studentHome);
      expect(left, isEmpty);
    });
  }

  test('it is off unless the build turns it on', () {
    final app = TestApp(reply: (_) => errorReply(404, 'not_found'), web: true);
    addTearDown(app.container.dispose);
    expect(app.container.read(studentsOnWebsiteProvider), isFalse);
  });
}
