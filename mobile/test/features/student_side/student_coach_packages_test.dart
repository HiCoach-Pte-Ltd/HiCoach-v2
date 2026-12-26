import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/features/student_side/booking_models.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/slow_answer.dart';
import '../home/large_text_test.dart' show testAt;
import '../links/links_test.dart' show FakeSharing;
import '../students/students_screen_test.dart' show loadAppFonts;

// Buying a package from a coach's booking screen (Joshua, 21 Dec 2026), on
// the API's example answers (docs/api/examples/student_coach_packages.json,
// student_booking.json and student_package_link.json): Daniel offers Lisa 5
// hours at 15% off and 10 hours. The app says only the API's words, and
// buying stays on the package link's screen.

const _slug = 'daniel-reyes';
const _booking = '/api/v1/student/coaches/$_slug/booking';
const _list = '/api/v1/student/coaches/$_slug/packages';
const _ten = '00000000-0000-4000-8000-000000000501';
const _pickTen = '$_list/$_ten/pick';
const _code = 'K7QM4-XP2RD';
const _link = '/api/v1/student/package_links/$_code';
const _line =
    'Choose a package to see it in full. Nothing is bought until you confirm '
    'on the next page.';
const _gone = "That package isn't on offer any more.";
const _stopped =
    "Your account can't book right now. Message HiCoach on WhatsApp at +65 9737 5966.";
const _none = 'Daniel has no packages on offer right now.';
const _buyButton = 'Buy a package';

Map<String, dynamic> _example(String name) =>
    readExample('student_$name')! as Map<String, dynamic>;

/// The booking screen as the API has it while Daniel has a package on offer.
Map<String, dynamic> get _bookingWithPackages => {
  ..._example('booking'),
  'packages': {'label': _buyButton, 'api_path': _list},
};

/// The list with nothing to pick: [state] `none` or `stopped`.
Map<String, dynamic> _empty(String state, String line, {String? book}) => {
  ..._example('coach_packages'),
  'state': state,
  'line': line,
  'packages': <Object>[],
  'book_button': book,
};

ResponseBody _refusal(int status, String code, String message) =>
    jsonReply(status, {
      'error': {'code': code, 'message': message},
    });

/// Lisa's phone, signed in. [reply] answers first; the examples the rest.
TestApp _app({
  FutureOr<ResponseBody?> Function(RequestOptions)? reply,
  Map<String, dynamic>? booking,
  Sharing? sharing,
}) => TestApp(
  token: 'tok',
  overrides: [if (sharing != null) sharingProvider.overrideWithValue(sharing)],
  reply: (o) async =>
      await reply?.call(o) ??
      switch ((o.method, o.path)) {
        ('GET', '/api/v1/me') => jsonReply(200, {
          'user': userJson(sides: ['student']),
        }),
        ('GET', '/api/v1/student/home') => jsonReply(200, _example('home')),
        ('GET', _booking) => jsonReply(200, booking ?? _bookingWithPackages),
        ('GET', _list) => jsonReply(200, _example('coach_packages')),
        ('POST', _pickTen) => jsonReply(200, {'code': _code}),
        ('GET', _link) => jsonReply(200, _example('package_link')),
        _ => errorReply(404, 'not_found'),
      },
);

void testPhone(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, (t) async {
      t.view.physicalSize = const Size(390, 2000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await body(t);
    });

Future<void> _tap(WidgetTester t, Finder finder) async {
  await t.ensureVisible(finder);
  await t.pumpAndSettle();
  await t.tap(finder);
  await t.pumpAndSettle();
}

/// Home, then "Book" on Daniel's card.
Future<TestApp> _book(WidgetTester t, TestApp app) async {
  await app.pump(t);
  await _tap(t, find.widgetWithText(FilledButton, 'Book'));
  return app;
}

/// Daniel's booking screen, then "Buy a package".
Future<TestApp> _open(WidgetTester t, TestApp app) async {
  await _book(t, app);
  await _tap(t, _wayIn);
  return app;
}

String _at(TestApp app) => app.container.read(routerProvider).state.uri.path;

Finder get _wayIn => find.widgetWithText(OutlinedButton, _buyButton);

/// Five hours is listed first, then ten; every button says the same.
Finder get _see => find.widgetWithText(OutlinedButton, 'See package');
Finder get _buyFive => _see.at(0);
Finder get _buyTen => _see.at(1);

void main() {
  group('The way in on the booking screen', () {
    testPhone('"Buy a package" is its own button beside booking, which stays '
        'as it was', (t) async {
      final semantics = t.ensureSemantics();
      final app = await _book(t, _app());
      expect(_wayIn, findsOneWidget);
      expect(t.getSize(_wayIn).height, greaterThanOrEqualTo(48));
      final data = t.getSemantics(_wayIn).getSemanticsData();
      expect(data.label, contains(_buyButton));
      expect(data.flagsCollection.isButton, isTrue);
      // Booking is still there: the coach, the times and Next.
      expect(find.text('Book Daniel Reyes'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Next'), findsOneWidget);
      // Nothing of the packages is asked for until the button is pressed.
      expect(app.requestsTo('GET', _list), isEmpty);
      semantics.dispose();
    });

    testPhone('no button while the API offers none, or from an older server', (
      t,
    ) async {
      await _book(t, _app(booking: _example('booking')));
      expect(find.text('Book Daniel Reyes'), findsOneWidget);
      expect(find.text(_buyButton), findsNothing);

      final old = {..._example('booking')}..remove('packages');
      expect(BookingScreen.fromJson(old).packages, isNull);
    });

    testPhone('the button comes after the video button, beside it or on the '
        'next line, and neither covers the other', (t) async {
      await _book(t, _app());
      final video = find.widgetWithText(OutlinedButton, "Watch Daniel's video");
      expect(video, findsOneWidget);
      expect(t.getRect(_wayIn).overlaps(t.getRect(video)), isFalse);
      expect(
        t.getTopLeft(_wayIn).dy,
        greaterThanOrEqualTo(t.getTopLeft(video).dy),
      );
      // Inside the screen at either place.
      expect(t.getRect(_wayIn).right, lessThanOrEqualTo(390));
    });
  });

  group("The coach's packages on offer", () {
    testPhone("lists them in the API's words and order", (t) async {
      final app = await _open(t, _app());
      expect(_at(app), Routes.studentCoachPackages(_slug));
      for (final text in [
        _buyButton,
        'Daniel Reyes',
        _line,
        '5 hours of tennis',
        '10 hours of tennis',
        'Price',
        r'S$955 · S$95.50 an hour',
        '11 Dec 2027',
      ]) {
        expect(find.text(text), findsWidgets, reason: text);
      }
      expect(find.text('Use it by'), findsNWidgets(2));
      // The discounted one shows the deal in place of its Price row.
      final was = t.widget<Text>(find.text(r'S$400'));
      expect(was.style?.decoration, TextDecoration.lineThrough);
      expect(find.text('15% off'), findsOneWidget);
      expect(find.text(r'S$340'), findsOneWidget);
      expect(find.text('Price'), findsOneWidget);
      // Fewest hours first, as the API lists them.
      expect(t.getTopLeft(_buyFive).dy, lessThan(t.getTopLeft(_buyTen).dy));
      // No "Book a lesson" while there is something to buy.
      expect(find.textContaining('Book a lesson'), findsNothing);
      // Of several, none is the main button, and each is heard with its name.
      expect(_see, findsNWidgets(2));
      expect(find.byType(FilledButton), findsNothing);
      for (final name in ['5 hours of tennis', '10 hours of tennis']) {
        expect(
          find.bySemanticsLabel('See package: $name'),
          findsOneWidget,
          reason: name,
        );
      }
      expect(t.takeException(), isNull);
    });

    testPhone('the only package has the main button', (t) async {
      final list = _example('coach_packages');
      await _open(
        t,
        _app(
          reply: (o) => o.path == _list
              ? jsonReply(200, {
                  ...list,
                  'packages': [(list['packages'] as List).first],
                })
              : null,
        ),
      );
      expect(find.widgetWithText(FilledButton, 'See package'), findsOneWidget);
    });

    testPhone('picking a package opens the package screen, where it is '
        'bought; nothing is bought by picking', (t) async {
      final app = await _open(t, _app());
      await _tap(t, _buyTen);
      expect(app.requestsTo('POST', _pickTen), hasLength(1));
      expect(_at(app), Routes.studentPackageLink(_code));
      expect(find.text('10 hours of tennis'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, r'Pay S$955'), findsOneWidget);
      expect(app.requestsTo('POST', '$_link/buy'), isEmpty);

      // Back is the list again, ready for another pick.
      app.container.read(routerProvider).pop();
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentCoachPackages(_slug));
      expect(t.widget<OutlinedButton>(_buyTen).onPressed, isNotNull);
    });

    testPhone('a second tap while the first is on its way picks once', (
      t,
    ) async {
      final answer = Completer<void>();
      final app = await _open(
        t,
        _app(
          reply: (o) async {
            if (o.method != 'POST') return null;
            await answer.future;
            return null;
          },
        ),
      );
      await t.tap(_buyTen);
      await t.pump();
      // Every button is off while it is on its way.
      expect(t.widget<OutlinedButton>(_buyTen).onPressed, isNull);
      expect(t.widget<OutlinedButton>(_buyFive).onPressed, isNull);
      // Only the one picked shows the wait.
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await t.tap(_buyTen, warnIfMissed: false);
      answer.complete();
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', _pickTen), hasLength(1));
      expect(_at(app), Routes.studentPackageLink(_code));
    });

    testPhone('a package paused meanwhile is refused in the API\'s words and '
        'the list is read again', (t) async {
      final app = await _open(
        t,
        _app(
          reply: (o) => o.method == 'POST'
              ? _refusal(409, 'package_not_offered', _gone)
              : null,
        ),
      );
      await _tap(t, _buyTen);
      expect(find.text(_gone), findsOneWidget);
      expect(_at(app), Routes.studentCoachPackages(_slug));
      expect(app.requestsTo('GET', _list), hasLength(2));
      expect(app.requestsTo('GET', _link), isEmpty);
    });

    testPhone('refused, a package can be picked again, and what was refused '
        'is not said any more', (t) async {
      var refuse = true;
      final app = await _open(
        t,
        _app(
          reply: (o) => o.method == 'POST' && refuse
              ? errorReply(429, 'slow_down')
              : null,
        ),
      );
      final said = find.text('test message for slow_down');
      await _tap(t, _buyTen);
      expect(said, findsOneWidget);
      refuse = false;
      await _tap(t, _buyTen);
      expect(app.requestsTo('POST', _pickTen), hasLength(2));
      expect(_at(app), Routes.studentPackageLink(_code));
      app.container.read(routerProvider).pop();
      await t.pumpAndSettle();
      expect(said, findsNothing);

      refuse = true;
      await _tap(t, _buyTen);
      expect(said, findsOneWidget);
      await t.drag(find.byType(Scrollable).first, const Offset(0, 400));
      await t.pumpAndSettle();
      expect(said, findsNothing);
    });

    testPhone('left before the answer, no package opens over the next page', (
      t,
    ) async {
      final app = await _open(t, _app());
      await answeredAfter(
        t,
        app,
        _buyTen,
        () => goTo(t, app, Routes.studentAccount),
      );
      expect(app.requestsTo('POST', _pickTen), hasLength(1));
      expect(_at(app), Routes.studentAccount);

      // Nor when it lands while the page still slides away after Back.
      unawaited(
        app.container
            .read(routerProvider)
            .push(Routes.studentCoachPackages(_slug)),
      );
      await t.pumpAndSettle();
      await answeredAfter(t, app, _buyTen, () async {
        await t.tap(find.byTooltip('Back'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 50));
      });
      expect(app.requestsTo('POST', _pickTen), hasLength(2));
      expect(_at(app), Routes.studentAccount);
    });

    testPhone("each package's name is a heading", (t) async {
      final semantics = t.ensureSemantics();
      await _open(t, _app());
      for (final name in ['5 hours of tennis', '10 hours of tennis']) {
        expect(
          t.getSemantics(find.text(name)),
          isSemantics(label: name, isHeader: true),
        );
      }
      semantics.dispose();
    });

    testPhone('nothing on offer: the API\'s line and the way back to booking', (
      t,
    ) async {
      final app = await _open(
        t,
        _app(
          reply: (o) => o.path == _list
              ? jsonReply(
                  200,
                  _empty('none', _none, book: 'Book a lesson with Daniel'),
                )
              : null,
        ),
      );
      expect(find.text(_none), findsOneWidget);
      expect(find.text('See package'), findsNothing);
      final book = find.widgetWithText(
        FilledButton,
        'Book a lesson with Daniel',
      );
      await _tap(t, book);
      expect(_at(app), Routes.studentBook(_slug));

      // Also from its own address, with nothing behind it.
      app.container.read(routerProvider).go(Routes.studentCoachPackages(_slug));
      await t.pumpAndSettle();
      await _tap(t, book);
      expect(_at(app), Routes.studentBook(_slug));
    });

    testPhone(
      'a login stopped from booking reads why, and can message HiCoach',
      (t) async {
        const chat = 'https://wa.me/6597375966';
        final sharing = FakeSharing();
        await _open(
          t,
          _app(
            sharing: sharing,
            reply: (o) => o.path == _list
                ? jsonReply(200, {
                    ..._empty('stopped', _stopped),
                    'help': {'label': 'Message HiCoach', 'url': chat},
                  })
                : null,
          ),
        );
        expect(find.text(_stopped), findsOneWidget);
        expect(find.byType(FilledButton), findsOneWidget);
        await _tap(t, find.widgetWithText(FilledButton, 'Message HiCoach'));
        expect(sharing.opened, [Uri.parse(chat)]);
      },
    );

    testPhone('a list that fails to load says so and tries again', (t) async {
      var fail = true;
      await _open(
        t,
        _app(
          reply: (o) =>
              o.path == _list && fail ? errorReply(500, 'server_error') : null,
        ),
      );
      expect(find.text("Couldn't load the packages."), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
      fail = false;
      await _tap(t, find.widgetWithText(OutlinedButton, 'Try again'));
      expect(find.text("Couldn't load the packages."), findsNothing);
      expect(_buyTen, findsOneWidget);
    });

    testPhone('opened by its address with nothing behind it, Back goes to '
        'the booking screen', (t) async {
      final app = _app();
      await app.pump(t);
      app.container.read(routerProvider).go(Routes.studentCoachPackages(_slug));
      await t.pumpAndSettle();
      await _tap(t, find.byTooltip('Back'));
      expect(_at(app), Routes.studentBook(_slug));
    });

    testAt(
      'everything a screen reader can tap has words and is 44 by 44',
      const Size(390, 844),
      1,
      (t) async {
        await t.runAsync(loadAppFonts);
        final app = _app();
        await app.pump(t);
        app.container
            .read(routerProvider)
            .go(Routes.studentCoachPackages(_slug));
        await t.pumpAndSettle();
        final h = t.ensureSemantics();
        await expectLater(t, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
        h.dispose();
      },
    );

    testAt(
      'at 200% text on a small phone nothing overflows',
      const Size(320, 568),
      2,
      (t) async {
        await t.runAsync(loadAppFonts);
        final app = _app();
        await app.pump(t);
        final router = app.container.read(routerProvider);
        router.go(Routes.studentBook(_slug));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(_wayIn, findsOneWidget);
        router.go(Routes.studentCoachPackages(_slug));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.text('10 hours of tennis'), findsOneWidget);
      },
    );
  });
}
