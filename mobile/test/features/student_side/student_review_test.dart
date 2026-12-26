import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/app/theme/hicoach_colors.dart';
import 'package:hi_coach/features/student_side/booking_models.dart';
import 'package:hi_coach/features/student_side/review_models.dart';
import 'package:hi_coach/features/student_side/student_models.dart';
import 'package:hi_coach/features/student_side/student_review_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/slow_answer.dart';
import '../lesson/lesson_support.dart' show deepCopy;

// Rating a coach in the app (slice 11, piece 6a), on the API's example answers
// (docs/api/examples/student_review*.json): the rate screen, "Rate Daniel" on
// a taught lesson and on Home, and the reviews on the booking screen and their
// own screen. The app shows the API's words and sends what was picked; it
// works out no rule or sentence of its own.

const _review = '/api/v1/student/coaches/daniel-reyes/review';
const _reviews = '/api/v1/student/coaches/daniel-reyes/reviews';
const _booking = '/api/v1/student/coaches/daniel-reyes/booking';
const _home = '/api/v1/student/home';
const _lessonId = '00000000-0000-4000-8000-000000000001';
const _lesson = '/api/v1/student/lessons/$_lessonId';
const _notYet =
    'You can rate Daniel once a lesson with Daniel has been taught.';
const _colors = HiCoachColors.brand;

Map<String, dynamic> _example(String name) =>
    deepCopy(readExample('student_$name')) as Map<String, dynamic>;

/// The rate screen with Lisa's review of 4 stars.
Map<String, dynamic> _written({
  int stars = 4,
  String? words = 'Clear drills.',
  bool anonymous = false,
}) {
  final screen = _example('review_saved')['screen'] as Map<String, dynamic>;
  return {
    ...screen,
    'review': {
      'stars': stars,
      'words': words,
      'anonymous': anonymous,
      'written_line': 'You rated Daniel $stars stars. Last changed Sat 12 Dec.',
    },
  };
}

Map<String, dynamic> _shownReview(int n) => {
  'id': 'r$n',
  'author': 'Ana$n T.',
  'stars': 4,
  'stars_spoken': '4 out of 5 stars',
  'words': n == 1 ? 'Clear drills.' : null,
  'changed': 'Sat 12 Dec',
};

/// Chloe's lesson today once it has been taught, with the review link's
/// [label].
Map<String, dynamic> _taught(String label) => {
  ..._example('lesson'),
  'status': 'Done',
  'tone': 'done',
  'booked': false,
  'buttons': {
    'move': null,
    'cancel': null,
    'take_back': null,
    'no_moves_line': null,
  },
  'review': {'label': label, 'slug': 'daniel-reyes'},
};

/// Lisa's phone. [reply] answers first; the examples the rest.
TestApp _app({ResponseBody? Function(RequestOptions)? reply}) => TestApp(
  token: 'tok',
  reply: (o) =>
      reply?.call(o) ??
      switch ((o.method, o.path)) {
        (_, '/api/v1/me') => jsonReply(200, {
          'user': userJson(sides: ['student']),
        }),
        (_, _home) => jsonReply(200, _example('home')),
        (_, '/api/v1/student/lessons') => jsonReply(200, _example('lessons')),
        ('GET', _review) => jsonReply(200, _example('review')),
        ('PUT', _review) => jsonReply(200, _example('review_saved')),
        ('DELETE', _review) => jsonReply(200, {
          'notice': 'Your review of Daniel is deleted.',
          'screen': _example('review'),
        }),
        ('GET', _reviews) => jsonReply(200, _example('reviews')),
        ('GET', _booking) => jsonReply(200, _example('booking')),
        (_, _lesson) => jsonReply(200, _taught('Rate Daniel')),
        _ => errorReply(404, 'not_found'),
      },
);

void testPhone(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, (t) async {
      t.view.physicalSize = const Size(390, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await body(t);
    });

Future<void> _open(WidgetTester t, TestApp app, String path) async {
  app.container.read(routerProvider).push(path);
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Finder _star(int n) => find.bySemanticsLabel(n == 1 ? '1 star' : '$n stars');

/// The star icons on the rate screen, filled (1) or outlined (0).
List<int> _fills(WidgetTester t) => [
  for (final b in t.widgetList<StarButton>(find.byType(StarButton)))
    b.filled ? 1 : 0,
];

String _path(TestApp app) => app.container.read(routerProvider).state.uri.path;

void main() {
  test('the examples parse', () {
    final screen = ReviewScreen.fromJson(_example('review'));
    expect(screen.review, isNull);
    expect(screen.starChoices.map((s) => s.spoken).last, '5 stars');
    final saved = ReviewScreen.fromJson(
      _example('review_saved')['screen'] as Map<String, dynamic>,
    );
    expect(saved.review?.stars, 5);
    expect(ReviewsPage.fromJson(_example('reviews')).reviews, hasLength(2));
    expect(
      StudentHome.fromJson(_example('home')).coaches.single.review?.label,
      'Rate Daniel',
    );
    expect(StudentLesson.fromJson(_example('lesson')).review, isNull);
    expect(
      BookingScreen.fromJson(_example('booking')).reviews?.allLabel,
      'Show all reviews',
    );
  });

  group('The rate screen', () {
    testPhone('waits, says when it failed, and tries again', (t) async {
      var fail = true;
      final gate = Completer<void>();
      final app = _app(
        reply: (o) =>
            o.path == _review && fail ? errorReply(500, 'server_error') : null,
      );
      await app.pump(t);
      app.adapter.hold = gate.future;
      app.container
          .read(routerProvider)
          .push(Routes.studentReview('daniel-reyes'));
      await t.pump();
      await t.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      gate.complete();
      app.adapter.hold = null;
      await t.pumpAndSettle();
      expect(find.text('test message for server_error'), findsOneWidget);

      fail = false;
      await _tap(t, find.text('Try again'));
      expect(find.text('Rate Daniel'), findsOneWidget);
      expect(find.text('Your rating'), findsOneWidget);
    });

    testPhone('before a lesson is taught: the reason and Book a lesson', (
      t,
    ) async {
      final app = _app(
        reply: (o) => o.method == 'GET' && o.path == _review
            ? jsonReply(200, {
                ..._example('review'),
                'allowed': false,
                'refusal': {
                  'line': _notYet,
                  'book_label': 'Book a lesson',
                  'booking': 'daniel-reyes',
                },
              })
            : null,
      );
      await app.pump(t);
      await _open(t, app, Routes.studentReview('daniel-reyes'));
      expect(find.text(_notYet), findsOneWidget);
      expect(find.byType(StarButton), findsNothing);
      expect(find.text('Save review'), findsNothing);
      await _tap(t, find.widgetWithText(OutlinedButton, 'Book a lesson'));
      expect(_path(app), Routes.studentBook('daniel-reyes'));
    });

    testPhone('each star is a button named for its count, the one picked '
        'selected', (t) async {
      final semantics = t.ensureSemantics();
      final app = _app();
      await app.pump(t);
      await _open(t, app, Routes.studentReview('daniel-reyes'));
      for (var n = 1; n <= 5; n++) {
        expect(
          t.getSemantics(_star(n)),
          isSemantics(isButton: true, isSelected: false),
        );
        expect(t.getSize(find.byType(StarButton).at(n - 1)).height, 48);
      }
      expect(_fills(t), [0, 0, 0, 0, 0]);

      await _tap(t, _star(4));
      expect(
        t.getSemantics(_star(4)),
        isSemantics(isButton: true, isSelected: true),
      );
      expect(
        t.getSemantics(_star(5)),
        isSemantics(isButton: true, isSelected: false),
      );
      // Filled up to the one picked, outlined after.
      expect(_fills(t), [1, 1, 1, 1, 0]);
      final icon = t.widget<Icon>(
        find.descendant(
          of: find.byType(StarButton).first,
          matching: find.byType(Icon),
        ),
      );
      expect(icon.color, _colors.emerald700);
      semantics.dispose();
    });

    testWidgets('the five stars stay on one line on a small phone', (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final app = _app();
      await app.pump(t);
      await _open(t, app, Routes.studentReview('daniel-reyes'));
      final stars = find.byType(StarButton);
      expect(stars, findsNWidgets(5));
      expect(t.getTopLeft(stars.last).dy, t.getTopLeft(stars.first).dy);
      expect(t.getSize(stars.last).width, greaterThanOrEqualTo(48));
    });

    testPhone('saving sends the stars and words and shows the API\'s notice', (
      t,
    ) async {
      final app = _app();
      await app.pump(t);
      await _open(t, app, Routes.studentReview('daniel-reyes'));
      expect(find.text('Delete review'), findsNothing);
      await _tap(t, _star(5));
      await t.enterText(find.byType(TextField), 'Patient with Chloe.');
      await _tap(t, find.widgetWithText(FilledButton, 'Save review'));

      final sent = app.requestsTo('PUT', _review).single.data;
      expect(sent, {
        'stars': 5,
        'words': 'Patient with Chloe.',
        'anonymous': false,
        'changed': ['stars', 'words'],
      });
      expect(
        find.text('Thanks. Your review of Daniel is saved.'),
        findsOneWidget,
      );
      expect(
        find.text('You rated Daniel 5 stars. Last changed Sat 12 Dec.'),
        findsOneWidget,
      );
      expect(find.text('Delete review'), findsOneWidget);
    });

    testPhone('a refused save shows the server\'s words and keeps what was '
        'typed', (t) async {
      final app = _app(
        reply: (o) => o.method == 'PUT'
            ? jsonReply(422, {
                'error': {
                  'code': 'review_stars',
                  'message': 'Pick 1 to 5 stars.',
                },
              })
            : null,
      );
      await app.pump(t);
      await _open(t, app, Routes.studentReview('daniel-reyes'));
      await t.enterText(find.byType(TextField), 'No stars picked.');
      await _tap(t, find.widgetWithText(FilledButton, 'Save review'));
      expect(app.requestsTo('PUT', _review).single.data, {
        'stars': null,
        'words': 'No stars picked.',
        'anonymous': false,
        'changed': ['words'],
      });
      expect(find.text('Pick 1 to 5 stars.'), findsOneWidget);
      expect(find.text('No stars picked.'), findsOneWidget);
    });

    testPhone('Post anonymously: sent with the review, shown ticked on an '
        'anonymous one, and cleared to show the name again', (t) async {
      final semantics = t.ensureSemantics();
      final app = _app(
        reply: (o) => o.method == 'PUT'
            ? jsonReply(200, {
                'notice': 'Your review is changed.',
                'screen': _written(
                  anonymous:
                      (o.data as Map<String, dynamic>)['anonymous'] as bool,
                ),
              })
            : null,
      );
      await app.pump(t);
      await _open(t, app, Routes.studentReview('daniel-reyes'));
      final box = find.bySemanticsLabel(RegExp('^Post anonymously'));
      expect(
        t.getSemantics(box),
        isSemantics(
          hasCheckedState: true,
          isChecked: false,
          label:
              'Post anonymously\nDaniel and everyone else see "A student" in '
              'place of your name. HiCoach staff can still see who wrote it.',
        ),
      );
      expect(t.getSize(find.byType(CheckboxListTile)).height, greaterThan(47));

      await _tap(t, find.text('Post anonymously'));
      await _tap(t, _star(4));
      await _tap(t, find.widgetWithText(FilledButton, 'Save review'));
      expect(t.getSemantics(box), isSemantics(isChecked: true));
      await _tap(t, find.text('Post anonymously'));
      await _tap(t, find.widgetWithText(FilledButton, 'Save review'));
      expect(t.getSemantics(box), isSemantics(isChecked: false));
      expect(
        [
          for (final r in app.requestsTo('PUT', _review))
            (r.data as Map<String, dynamic>)['anonymous'],
        ],
        [true, false],
      );
      semantics.dispose();
    });

    testPhone('an existing review: shown as written, changed, then deleted '
        'once asked', (t) async {
      var deleted = false;
      final app = _app(
        reply: (o) {
          // The examples answer the DELETE itself.
          if (o.method == 'DELETE') deleted = true;
          return switch ((o.method, o.path)) {
            ('GET', _review) => jsonReply(
              200,
              deleted ? _example('review') : _written(),
            ),
            ('PUT', _review) => jsonReply(200, {
              'notice': 'Your review is changed.',
              'screen': _written(stars: 2),
            }),
            _ => null,
          };
        },
      );
      await app.pump(t);
      await _open(t, app, Routes.studentReview('daniel-reyes'));
      expect(
        find.text('You rated Daniel 4 stars. Last changed Sat 12 Dec.'),
        findsOneWidget,
      );
      expect(_fills(t), [1, 1, 1, 1, 0]);
      expect(find.text('Clear drills.'), findsOneWidget);

      await _tap(t, _star(2));
      await _tap(t, find.widgetWithText(FilledButton, 'Save review'));
      expect(app.requestsTo('PUT', _review).single.data, {
        'stars': 2,
        'words': 'Clear drills.',
        'anonymous': false,
        // Not the name: it may have been hidden on another phone since.
        'changed': ['stars'],
      });
      expect(find.text('Your review is changed.'), findsOneWidget);
      expect(
        find.text('You rated Daniel 2 stars. Last changed Sat 12 Dec.'),
        findsOneWidget,
      );

      await _tap(t, find.widgetWithText(OutlinedButton, 'Delete review'));
      expect(find.text('Delete your review?'), findsOneWidget);
      expect(
        find.text("Your stars and words are deleted. This can't be undone."),
        findsOneWidget,
      );
      await _tap(t, find.text('Keep it'));
      expect(app.requestsTo('DELETE', _review), isEmpty);
      expect(find.text('Clear drills.'), findsOneWidget);

      await _tap(t, find.widgetWithText(OutlinedButton, 'Delete review'));
      await _tap(t, find.widgetWithText(OutlinedButton, 'Delete review').last);
      expect(app.requestsTo('DELETE', _review), hasLength(1));
      expect(find.text('Your review of Daniel is deleted.'), findsOneWidget);
      expect(find.text('Delete review'), findsNothing);
      expect(_fills(t), [0, 0, 0, 0, 0]);
      expect(find.text('Clear drills.'), findsNothing);
    });

    testPhone('the question closed by a tap above it deletes nothing', (
      t,
    ) async {
      final app = _app(
        reply: (o) => o.method == 'GET' && o.path == _review
            ? jsonReply(200, _written())
            : null,
      );
      await app.pump(t);
      await _open(t, app, Routes.studentReview('daniel-reyes'));
      await _tap(t, find.widgetWithText(OutlinedButton, 'Delete review'));
      expect(find.text('Delete your review?'), findsOneWidget);
      await t.tapAt(const Offset(195, 20));
      await t.pumpAndSettle();
      expect(find.text('Delete your review?'), findsNothing);
      expect(app.requestsTo('DELETE', _review), isEmpty);
    });

    testPhone('deleting once the coach is switched off goes back with the '
        'notice', (t) async {
      final app = _app(
        reply: (o) => switch ((o.method, o.path)) {
          ('GET', _review) => jsonReply(200, _written()),
          ('DELETE', _review) => jsonReply(200, {
            'notice': 'Your review of Daniel is deleted.',
            'screen': null,
          }),
          _ => null,
        },
      );
      await app.pump(t);
      await _open(t, app, Routes.studentReview('daniel-reyes'));
      await _tap(t, find.widgetWithText(OutlinedButton, 'Delete review'));
      await _tap(t, find.widgetWithText(OutlinedButton, 'Delete review').last);
      expect(_path(app), Routes.studentHome);
      expect(find.text('Your review of Daniel is deleted.'), findsOneWidget);
    });

    testPhone('fits a small phone with text at twice the size', (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final app = _app(
        reply: (o) => o.method == 'GET' && o.path == _review
            ? jsonReply(200, _written())
            : null,
      );
      await app.pump(t);
      await _open(t, app, Routes.studentReview('daniel-reyes'));
      expect(t.takeException(), isNull);
      await t.scrollUntilVisible(
        find.text('Delete review'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(t.takeException(), isNull);
      await _open(t, app, Routes.studentReviews('daniel-reyes'));
      expect(t.takeException(), isNull);
    });
  });

  group('Rate Daniel', () {
    testPhone('on a taught lesson opens the rate screen, and the lesson is '
        'read again after saving', (t) async {
      var label = 'Rate Daniel';
      final app = _app(
        reply: (o) {
          if (o.method == 'PUT') label = 'Change your review';
          return o.path == _lesson ? jsonReply(200, _taught(label)) : null;
        },
      );
      await app.pump(t);
      await _open(t, app, Routes.studentLesson(_lessonId));
      await _tap(t, find.text('Rate Daniel'));
      expect(_path(app), Routes.studentReview('daniel-reyes'));
      await _tap(t, _star(5));
      await _tap(t, find.widgetWithText(FilledButton, 'Save review'));
      await _tap(t, find.byTooltip('Back'));
      expect(_path(app), Routes.studentLesson(_lessonId));
      expect(find.text('Change your review'), findsOneWidget);
      expect(find.text('Rate Daniel'), findsNothing);
    });

    testPhone('is not on a lesson whose API answer has none', (t) async {
      final app = _app(
        reply: (o) =>
            o.path == _lesson ? jsonReply(200, _example('lesson')) : null,
      );
      await app.pump(t);
      await _open(t, app, Routes.studentLesson(_lessonId));
      expect(find.text('Message'), findsOneWidget);
      expect(find.text('Rate Daniel'), findsNothing);
    });

    testPhone('on the coach\'s card on Home, which is read again after '
        'saving', (t) async {
      final home = _example('home');
      final coach = (home['coaches'] as List).single as Map;
      final app = _app(
        reply: (o) {
          if (o.method == 'PUT') {
            coach['review'] = {
              'label': 'Change your review',
              'slug': 'daniel-reyes',
            };
          }
          return o.path == _home ? jsonReply(200, home) : null;
        },
      );
      await app.pump(t);
      await _tap(t, find.text('Rate Daniel'));
      expect(_path(app), Routes.studentReview('daniel-reyes'));
      await _tap(t, _star(3));
      await _tap(t, find.widgetWithText(FilledButton, 'Save review'));
      await _tap(t, find.byTooltip('Back'));
      expect(_path(app), Routes.studentHome);
      expect(find.text('Change your review'), findsOneWidget);
      expect(find.text('Rate Daniel'), findsNothing);
    });

    testPhone('is not on Home while the API gives none', (t) async {
      final home = _example('home');
      ((home['coaches'] as List).single as Map)['review'] = null;
      final app = _app(
        reply: (o) => o.path == _home ? jsonReply(200, home) : null,
      );
      await app.pump(t);
      expect(find.text('Daniel Reyes'), findsOneWidget);
      expect(find.text('Rate Daniel'), findsNothing);
    });
  });

  group('Reviews on the booking screen', () {
    testPhone('the rating under the name, the newest reviews, and Show all '
        'reviews', (t) async {
      final semantics = t.ensureSemantics();
      final app = _app();
      await app.pump(t);
      await _open(t, app, Routes.studentBook('daniel-reyes'));
      expect(
        find.bySemanticsLabel('Rated 4.8 out of 5 from 12 reviews'),
        findsOneWidget,
      );
      expect(find.text('Reviews'), findsOneWidget);
      expect(find.text('Lisa M.'), findsOneWidget);
      expect(find.bySemanticsLabel('5 out of 5 stars'), findsOneWidget);
      expect(
        find.text('Patient with Chloe, and every lesson has a plan.'),
        findsOneWidget,
      );
      expect(find.text('Mon 14 Dec'), findsOneWidget);
      await _tap(t, find.widgetWithText(OutlinedButton, 'Show all reviews'));
      expect(_path(app), Routes.studentReviews('daniel-reyes'));
      semantics.dispose();
    });

    testPhone('with no reviews: No reviews yet, and no section', (t) async {
      final screen = {
        ..._example('booking'),
        'rating': {
          'line': 'No reviews yet',
          'spoken': 'No reviews yet',
          'average': null,
          'count': 0,
        },
        'reviews': <Object>[],
        'all_reviews_count': 0,
      };
      final app = _app(
        reply: (o) => o.path == _booking ? jsonReply(200, screen) : null,
      );
      await app.pump(t);
      await _open(t, app, Routes.studentBook('daniel-reyes'));
      expect(find.text('No reviews yet'), findsOneWidget);
      expect(find.text('Reviews'), findsNothing);
      expect(find.text('Show all reviews'), findsNothing);
    });

    testPhone('no Show all reviews while every review is shown', (t) async {
      final screen = {..._example('booking'), 'all_reviews_count': 2};
      final app = _app(
        reply: (o) => o.path == _booking ? jsonReply(200, screen) : null,
      );
      await app.pump(t);
      await _open(t, app, Routes.studentBook('daniel-reyes'));
      expect(find.text('Lisa M.'), findsOneWidget);
      expect(find.text('Show all reviews'), findsNothing);
    });
  });

  group('Reporting to HiCoach', () {
    const lisa = '00000000-0000-4000-8000-000000000501';
    const reportReview = '$_reviews/$lisa/report';
    const reportCoach = '/api/v1/student/coaches/daniel-reyes/report';
    const reviewLine = 'You reported this review. HiCoach will look at it.';
    const coachLine = 'You reported this coach. HiCoach will look at it.';
    Finder button(String label) => find.widgetWithText(TextButton, label);

    testPhone('a review: the reason is sent, the line shows, and the page of '
        'all reviews says so too', (t) async {
      final semantics = t.ensureSemantics();
      final app = _app(
        reply: (o) => switch ((o.method, o.path)) {
          ('POST', reportReview) => jsonReply(200, {
            'line': 'Thanks. HiCoach will look at this review.',
            'reported_line': reviewLine,
          }),
          (_, _reviews) => jsonReply(200, {
            ..._example('reviews'),
            'reviews': _example('booking')['reviews'],
          }),
          _ => null,
        },
      );
      await app.pump(t);
      await _open(t, app, Routes.studentBook('daniel-reyes'));
      expect(find.bySemanticsLabel('Report the review by Lisa M.'), findsOne);
      await _tap(t, button('Report').first);
      expect(find.text('Report this review'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'Rude words.');
      await _tap(t, find.text('Send report'));

      expect(app.requestsTo('POST', reportReview).single.data, {
        'reason': 'Rude words.',
      });
      expect(find.text('Thanks. HiCoach will look at this review.'), findsOne);
      expect(find.text(reviewLine), findsOneWidget);
      expect(button('Report'), findsOneWidget, reason: "Priya's is left");

      await _open(t, app, Routes.studentReviews('daniel-reyes'));
      expect(find.text(reviewLine), findsOneWidget);
      semantics.dispose();
    });

    testPhone('a coach: a refusal stays in the sheet with what was typed', (
      t,
    ) async {
      var refuse = true;
      final app = _app(
        reply: (o) => o.path != reportCoach
            ? null
            : refuse
            ? jsonReply(422, {
                'error': {
                  'code': 'invalid_report',
                  'message': 'Say what happened, in up to 500 characters.',
                },
              })
            : jsonReply(200, {
                'line': 'Thanks. HiCoach will look at this profile.',
                'reported_line': coachLine,
              }),
      );
      await app.pump(t);
      await _open(t, app, Routes.studentBook('daniel-reyes'));
      await _tap(t, button('Report this coach'));
      expect(find.text("Report Daniel's profile"), findsOneWidget);
      await t.enterText(find.byType(TextField), 'Not their photo.');
      await _tap(t, find.text('Send report'));
      expect(
        find.text('Say what happened, in up to 500 characters.'),
        findsOneWidget,
      );
      expect(find.text('Not their photo.'), findsOneWidget);

      refuse = false;
      await _tap(t, find.text('Send report'));
      expect(find.text('Thanks. HiCoach will look at this profile.'), findsOne);
      expect(find.text(coachLine), findsOneWidget);
      expect(button('Report this coach'), findsNothing);
    });

    testPhone('a double tap sends a report once', (t) async {
      final app = _app(
        reply: (o) => o.path == reportCoach
            ? jsonReply(200, {
                'line': 'Thanks. HiCoach will look at this profile.',
                'reported_line': coachLine,
              })
            : null,
      );
      await app.pump(t);
      await _open(t, app, Routes.studentBook('daniel-reyes'));
      await _tap(t, button('Report this coach'));
      await t.enterText(find.byType(TextField), 'Not their photo.');
      final answer = slow(app);
      await t.tap(find.text('Send report'));
      await t.pump();
      await t.tap(find.text('Send report'));
      await t.pump();
      answer();
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', reportCoach), hasLength(1));
      expect(find.text(coachLine), findsOneWidget);
    });

    testPhone('a coach already reported says so, with no button to report '
        'them again', (t) async {
      final screen = _example('booking');
      ((screen['report'] as Map)['profile'] as Map)['reported_line'] =
          coachLine;
      final app = _app(
        reply: (o) => o.path == _booking ? jsonReply(200, screen) : null,
      );
      await app.pump(t);
      await _open(t, app, Routes.studentBook('daniel-reyes'));
      expect(find.text(coachLine), findsOneWidget);
      expect(button('Report this coach'), findsNothing);
    });

    testPhone("no Report on one's own review or profile, nor from an older "
        'server; one already reported says so', (t) async {
      final screen = _example('booking');
      final reviews = screen['reviews'] as List;
      (reviews[0] as Map)['can_report'] = false;
      (reviews[1] as Map)
        ..['can_report'] = false
        ..['reported_line'] = reviewLine;
      (screen['report'] as Map)['profile'] = null;
      final app = _app(
        reply: (o) => o.path == _booking ? jsonReply(200, screen) : null,
      );
      await app.pump(t);
      await _open(t, app, Routes.studentBook('daniel-reyes'));
      expect(find.text(reviewLine), findsOneWidget);
      expect(button('Report'), findsNothing);
      expect(button('Report this coach'), findsNothing);

      final older = BookingScreen.fromJson(
        _example('booking')..remove('report'),
      );
      expect([older.reportReview, older.reportCoach], [null, null]);
    });
  });

  group('All reviews', () {
    testPhone('reads 20, then the next 20 on Older reviews', (t) async {
      Map<String, dynamic> page(int n) => {
        ..._example('reviews'),
        'reviews': [
          for (var i = (n - 1) * 20 + 1; i <= (n == 1 ? 20 : 21); i++)
            _shownReview(i),
        ],
        'page': n,
        'next_page': n == 1 ? 2 : null,
      };
      final app = _app(
        reply: (o) => o.path == _reviews
            ? jsonReply(200, page(int.parse('${o.queryParameters['page']}')))
            : null,
      );
      await app.pump(t);
      await _open(t, app, Routes.studentReviews('daniel-reyes'));
      expect(find.text('Reviews'), findsOneWidget);
      expect(find.text('Ana1 T.'), findsOneWidget);
      expect(find.text('Ana21 T.'), findsNothing);
      expect(app.requestsTo('GET', _reviews).single.queryParameters, {
        'page': '1',
      });

      await _tap(t, find.widgetWithText(OutlinedButton, 'Older reviews'));
      expect(app.requestsTo('GET', _reviews).last.queryParameters, {
        'page': '2',
      });
      await t.scrollUntilVisible(find.text('Ana21 T.'), 300);
      expect(find.text('Ana21 T.'), findsOneWidget);
      expect(find.text('Older reviews'), findsNothing);

      // Read again, by pulling it down: it stays as long as it was.
      await t.scrollUntilVisible(find.text('Ana1 T.'), -300);
      await t.drag(find.byType(Scrollable).first, const Offset(0, 1200));
      await t.pumpAndSettle();
      await t.drag(find.byType(Scrollable).first, const Offset(0, 500));
      await t.pumpAndSettle();
      expect(app.requestsTo('GET', _reviews).length, 4);
      await t.scrollUntilVisible(find.text('Ana21 T.'), 300);
      expect(find.text('Older reviews'), findsNothing);
    });

    testPhone('with none, the API\'s No reviews yet', (t) async {
      final app = _app(
        reply: (o) => o.path == _reviews
            ? jsonReply(200, {
                ..._example('reviews'),
                'rating': {
                  'line': 'No reviews yet',
                  'spoken': 'No reviews yet',
                  'average': null,
                  'count': 0,
                },
                'reviews': <Object>[],
                'all_reviews_count': 0,
              })
            : null,
      );
      await app.pump(t);
      await _open(t, app, Routes.studentReviews('daniel-reyes'));
      expect(find.text('No reviews yet'), findsOneWidget);
      expect(find.text('Older reviews'), findsNothing);
      await _tap(t, find.text('Book a lesson'));
      expect(_path(app), Routes.studentBook('daniel-reyes'));
    });
  });
}
