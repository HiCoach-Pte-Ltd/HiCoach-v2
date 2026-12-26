import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/api/api_error.dart' show unreadableAnswer;
import 'package:hi_coach/core/auth/token_store.dart';
import 'package:hi_coach/core/push/push_phone.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/fake_push.dart';
import '../../support/parse_example.dart';
import '../../support/slow_answer.dart';
import '../../support/slow_sheet.dart';
import '../lesson/lesson_support.dart' show deepCopy;
import 'settings_screen_test.dart' show settingsWith;

// The coach's Reviews screen (slice 11, piece 6b), on the API's example
// answer (docs/api/examples/coach_reviews.json): the rating and the reviews,
// Report with its sheet, "Older reviews", the row in Settings and a new
// review's notice. Every word is the API's; there is no reply anywhere.

const _path = '/api/v1/coach/reviews';
const _lisa = '3f9e2a7c-1b4d-4e6f-8a0b-5c7d9e1f2a36';
const _thanks = 'Thanks. HiCoach will look at this review.';
const _reported = 'You reported this review. HiCoach will look at it.';

Map<String, dynamic> _example() =>
    deepCopy(readExample('coach_reviews')) as Map<String, dynamic>;

Map<String, dynamic> _review(int n) => {
  'id': 'r$n',
  'author': 'Ana$n T.',
  'stars': 4,
  'stars_spoken': '4 out of 5 stars',
  'words': null,
  'changed': 'Sat 12 Dec',
  'report': null,
};

/// A signed-in coach. [reviews] answers the list (by page) and [report] the
/// report; by default the example and the server's answer.
TestApp _app({
  FutureOr<ResponseBody> Function(String? page)? reviews,
  FutureOr<ResponseBody> Function()? report,
  FakePushPhone? phone,
}) => TestApp(
  token: 'tok',
  fullScreenAsked: InMemoryTokenStore()..write('asked'),
  overrides: [
    pushPhoneProvider.overrideWithValue(phone ?? FakePushPhone(asked: true)),
  ],
  reply: (o) => switch ((o.method, o.path)) {
    ('GET', '/api/v1/me') => jsonReply(200, {'user': userJson()}),
    ('POST', '/api/v1/devices') => jsonReply(200, {'device': {}}),
    ('GET', '/api/v1/coach/home') => jsonReply(200, readExample('coach_home')),
    ('GET', '/api/v1/coach/requests') => jsonReply(200, {
      'requests': <Object?>[],
    }),
    ('GET', '/api/v1/coach/settings') => jsonReply(200, {
      ...settingsWith(),
      'rating_line': '4.5 (2 reviews)',
    }),
    ('GET', _path) =>
      reviews?.call(o.queryParameters['page'] as String?) ??
          jsonReply(200, _example()),
    ('POST', '$_path/$_lisa/report') =>
      report?.call() ??
          jsonReply(200, {
            'id': 'rep1',
            'line': _thanks,
            'report': {'line': _reported},
          }),
    _ => errorReply(404, 'not_found'),
  },
);

void testPhone(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, (t) async {
      t.view.physicalSize = const Size(390, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await body(t);
    });

String _at(TestApp app) =>
    app.container.read(routerProvider).state.uri.toString();

Future<void> _open(WidgetTester t, TestApp app) async {
  await app.pump(t);
  app.container.read(routerProvider).push(Routes.settingsReviews);
  await t.pumpAndSettle();
}

Finder get _reportLisa => find.byKey(const ValueKey('review-report-$_lisa'));
Finder get _send => find.byKey(const ValueKey('report-send'));

Future<void> _openSheet(WidgetTester t) async {
  await t.tap(_reportLisa);
  await t.pumpAndSettle();
}

ResponseBody _failed() => jsonReply(500, {
  'error': {'code': 'server_error', 'message': 'Something went wrong.'},
});

void main() {
  group('the Reviews screen', () {
    testPhone('shows the rating and each review with Report, and no reply', (
      t,
    ) async {
      await _open(t, _app());
      expect(find.text('Reviews'), findsOneWidget);
      expect(find.text('4.5 (2 reviews)'), findsOneWidget);
      expect(find.text('Lisa M.'), findsOneWidget);
      expect(find.text('Tom O.'), findsOneWidget);
      expect(find.text('Patient with Chloe.'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Report'), findsNWidgets(2));
      // The coach can't reply: nothing to type into on the screen.
      expect(find.byType(TextField), findsNothing);
      expect(find.textContaining('Reply'), findsNothing);
      expect(find.byKey(const ValueKey('reviews-older')), findsNothing);
    });

    testPhone('shows loading, then the list', (t) async {
      final answer = Completer<ResponseBody>();
      final app = _app(reviews: (_) => answer.future);
      await app.pump(t);
      app.container.read(routerProvider).push(Routes.settingsReviews);
      await t.pump();
      await t.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      answer.complete(jsonReply(200, _example()));
      await t.pumpAndSettle();
      expect(find.text('Lisa M.'), findsOneWidget);
    });

    testPhone('a failed load says so, and Try again reads it again', (t) async {
      var reads = 0;
      final app = _app(
        reviews: (_) => ++reads == 1 ? _failed() : jsonReply(200, _example()),
      );
      await _open(t, app);
      expect(find.text("Couldn't load your reviews."), findsOneWidget);
      expect(find.text('Reviews'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('reviews-retry')));
      await t.pumpAndSettle();
      expect(find.text('Lisa M.'), findsOneWidget);
      expect(app.requestsTo('GET', _path), hasLength(2));
    });

    testPhone('a refusal says the server\'s words, with no Try again', (
      t,
    ) async {
      await _open(
        t,
        _app(
          reviews: (_) => jsonReply(404, {
            'error': {
              'code': 'not_found',
              'message': 'Finish setting up your coach profile first.',
            },
          }),
        ),
      );
      expect(
        find.text('Finish setting up your coach profile first.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('reviews-retry')), findsNothing);
    });

    testPhone('with none, the server\'s empty line', (t) async {
      await _open(
        t,
        _app(
          reviews: (_) => jsonReply(200, {
            ..._example(),
            'rating': {
              'line': 'No reviews yet',
              'spoken': 'No reviews yet',
              'count': 0,
            },
            'reviews': <Object?>[],
          }),
        ),
      );
      expect(find.text('No reviews yet'), findsOneWidget);
      expect(find.text(_example()['empty_line'] as String), findsOneWidget);
    });

    testPhone('after a report, Older reviews is still there, and shows no '
        'review twice', (t) async {
      final first = _example()..['next_page'] = 2;
      final again = (first['reviews'] as List).last as Map;
      await _open(
        t,
        _app(
          reviews: (page) => jsonReply(
            200,
            page == '2'
                ? {
                    ...first,
                    'reviews': [again, _review(21)],
                    'next_page': null,
                  }
                : first,
          ),
        ),
      );
      await _openSheet(t);
      await t.tap(_send);
      await t.pumpAndSettle();
      expect(find.text(_reported), findsOneWidget);
      final older = find.byKey(const ValueKey('reviews-older'));
      expect(older, findsOneWidget);
      await t.tap(older);
      await t.pumpAndSettle();
      expect(find.text('Ana21 T.'), findsOneWidget);
      expect(find.text('${again['author']}'), findsOneWidget);
      expect(find.text(_reported), findsOneWidget);
    });

    testPhone('Older reviews adds the next page under the first', (t) async {
      final app = _app(
        reviews: (page) => page == '2'
            ? jsonReply(200, {
                ..._example(),
                'reviews': [_review(21)],
                'page': 2,
                'next_page': null,
              })
            : jsonReply(200, {
                ..._example(),
                'reviews': [for (var n = 1; n <= 20; n++) _review(n)],
                'next_page': 2,
              }),
      );
      await _open(t, app);
      expect(find.text('Ana21 T.'), findsNothing);
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('reviews-older')),
        300,
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('reviews-older')));
      await t.pumpAndSettle();
      expect(find.text('Ana21 T.'), findsOneWidget);
      expect(find.byKey(const ValueKey('reviews-older')), findsNothing);
      // The first page is still there, above the next.
      await t.scrollUntilVisible(find.text('Ana1 T.'), -300);
      expect(find.text('Ana1 T.'), findsOneWidget);
      expect(
        [for (final r in app.requestsTo('GET', _path)) r.queryParameters],
        [
          {'page': '1'},
          {'page': '2'},
        ],
      );

      // Read again, by pulling it down: it stays as long as it was.
      await t.drag(find.byType(Scrollable).first, const Offset(0, 1200));
      await t.pumpAndSettle();
      await t.drag(find.byType(Scrollable).first, const Offset(0, 500));
      await t.pumpAndSettle();
      expect(app.requestsTo('GET', _path).length, 4);
      await t.scrollUntilVisible(find.text('Ana21 T.'), 300);
      expect(find.byKey(const ValueKey('reviews-older')), findsNothing);
    });

    testPhone('a review already reported shows the line, not Report', (
      t,
    ) async {
      final json = _example();
      ((json['reviews'] as List)[1] as Map)['report'] = {'line': _reported};
      await _open(t, _app(reviews: (_) => jsonReply(200, json)));
      expect(find.text(_reported), findsOneWidget);
      expect(_reportLisa, findsNothing);
      expect(find.widgetWithText(OutlinedButton, 'Report'), findsOneWidget);
    });
  });

  group('Report', () {
    testPhone('opens the sheet with the server\'s words', (t) async {
      await _open(t, _app());
      await _openSheet(t);
      expect(find.text('Report this review'), findsOneWidget);
      expect(
        find.text('Tell HiCoach why, if you like. Up to 300 characters.'),
        findsOneWidget,
      );
      expect(find.text('Send report'), findsOneWidget);
    });

    testPhone('sending posts the reason, shows the line, and the review shows '
        'it was reported', (t) async {
      final app = _app();
      await _open(t, app);
      await _openSheet(t);
      await t.enterText(find.byType(TextField), 'We never met.');
      await t.tap(_send);
      await t.pumpAndSettle();
      expect(
        [
          for (final r in app.requestsTo('POST', '$_path/$_lisa/report'))
            r.data,
        ],
        [
          {'reason': 'We never met.'},
        ],
      );
      expect(_send, findsNothing);
      expect(find.text(_thanks), findsOneWidget);
      expect(find.text(_reported), findsOneWidget);
      expect(_reportLisa, findsNothing);
      // Without a second read.
      expect(app.requestsTo('GET', _path), hasLength(1));
    });

    testPhone('with no reason sends none', (t) async {
      final app = _app();
      await _open(t, app);
      await _openSheet(t);
      await t.tap(_send);
      await t.pumpAndSettle();
      expect(
        [
          for (final r in app.requestsTo('POST', '$_path/$_lisa/report'))
            r.data,
        ],
        [<String, Object?>{}],
      );
    });

    testPhone('a refused send keeps the sheet, the reason and says why', (
      t,
    ) async {
      final app = _app(
        report: () => jsonReply(422, {
          'error': {
            'code': 'review_reason',
            'message': 'Keep the reason to 300 characters.',
          },
        }),
      );
      await _open(t, app);
      await _openSheet(t);
      await t.enterText(find.byType(TextField), 'Rude.');
      await t.tap(_send);
      await t.pumpAndSettle();
      expect(_send, findsOneWidget);
      expect(find.text('Keep the reason to 300 characters.'), findsOneWidget);
      expect(find.text('Rude.'), findsOneWidget);
      expect(find.text(_reported), findsNothing);
    });

    testPhone(
      'an answer the app can\'t read doesn\'t blame the connection: the '
      'report may have been sent',
      (t) async {
        final app = _app(report: () => jsonReply(200, {'review': 'sent'}));
        await _open(t, app);
        await _openSheet(t);
        await t.tap(_send);
        await t.pumpAndSettle();
        expect(_send, findsOneWidget);
        expect(find.text(unreadableAnswer), findsOneWidget);
      },
    );

    testPhone('closed before the answer, the list stays and says it was sent', (
      t,
    ) async {
      final app = _app();
      await _open(t, app);
      await _openSheet(t);
      await closeSheetBeforeAnswer(t, app, _send);
      expect(find.text(_thanks), findsOneWidget);
      expect(find.text(_reported), findsOneWidget);
      expect(_at(app), Routes.settingsReviews);
    });

    testPhone('closed before a refusal, the list says why', (t) async {
      final app = _app(report: () => errorReply(422, 'review_reason'));
      await _open(t, app);
      await _openSheet(t);
      await closeSheetBeforeAnswer(t, app, _send);
      expect(find.text('test message for review_reason'), findsOneWidget);
      expect(_at(app), Routes.settingsReviews);
    });
  });

  testPhone('Settings has a Reviews row with the rating, which opens the '
      'screen', (t) async {
    final app = _app();
    await app.pump(t);
    app.container.read(routerProvider).push(Routes.settings);
    await t.pumpAndSettle();
    final row = find.byKey(const ValueKey('settings-reviews'));
    await t.scrollUntilVisible(row, 300);
    expect(
      find.descendant(of: row, matching: find.text('4.5 (2 reviews)')),
      findsOneWidget,
    );
    await t.tap(row);
    await t.pumpAndSettle();
    expect(_at(app), Routes.settingsReviews);
    expect(find.text('Lisa M.'), findsOneWidget);
  });

  testPhone('a tapped new review notice opens the Reviews screen', (t) async {
    final phone = FakePushPhone(asked: true);
    final app = _app(phone: phone);
    await app.pump(t);
    phone.tap(
      const PushNotice(
        kind: 'review_left',
        address: '/settings/reviews',
        channel: 'other',
        login: 'u1',
      ),
    );
    await t.pumpAndSettle();
    expect(_at(app), Routes.settingsReviews);
    expect(find.text('Lisa M.'), findsOneWidget);
  });

  testPhone('at twice the text size it fits, and the stars and Report are '
      'heard', (t) async {
    final semantics = t.ensureSemantics();
    t.view.physicalSize = const Size(390, 844);
    final app = _app();
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.settingsReviews);
    await t.pumpAndSettle();
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);

    expect(find.bySemanticsLabel('4 out of 5 stars'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Rated 4.5 out of 5 from 2 reviews'),
      findsOneWidget,
    );
    final report = t.getSemantics(_reportLisa).getSemanticsData();
    expect(report.label, 'Report the review by Lisa M.');
    expect(report.flagsCollection.isButton, isTrue);
    expect(t.getSize(_reportLisa).height, greaterThanOrEqualTo(48));

    // The sheet fits at that size too.
    await t.ensureVisible(_reportLisa);
    await t.pumpAndSettle();
    await t.tap(_reportLisa);
    await t.pumpAndSettle();
    expect(find.text('Send report'), findsOneWidget);
    expect(t.takeException(), isNull);
    semantics.dispose();
  });

  group('leaving before the answer', () {
    for (final refuses in [false, true]) {
      testPhone('a report ${refuses ? 'refused' : 'sent'} is told', (t) async {
        final app = _app(report: refuses ? _failed : null);
        await _open(t, app);
        await _openSheet(t);
        await answeredAfter(t, app, _send, () => startClosingSheet(t));
        expect(
          find.text(refuses ? 'Something went wrong.' : _thanks),
          findsOneWidget,
        );
        expect(_at(app), Routes.settingsReviews);
      });
    }
  });
}
