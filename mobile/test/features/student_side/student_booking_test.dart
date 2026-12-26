import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/app/theme/hicoach_colors.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/core/calendar/phone_calendar.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/core/widgets/day_strip.dart';
import 'package:hi_coach/features/student_side/student_providers.dart';
import 'package:hi_coach/features/student_side/booking_coach.dart';
import 'package:hi_coach/features/student_side/booking_models.dart';
import 'package:hi_coach/features/student_side/booking_steps.dart';
import 'package:hi_coach/features/student_side/calendar_offer_card.dart';
import 'package:hi_coach/features/student_side/card_form.dart';
import 'package:hi_coach/features/student_side/coach_video_screen.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../app/student_screens_follow_test.dart' show awayAndBack;
import '../../support/browser_history.dart';
import '../../support/fake_api.dart';
import '../../support/fake_phone_calendar.dart';
import '../../support/parse_example.dart';
import '../home/large_text_test.dart' show testAt;
import '../lesson/lesson_support.dart' show deepCopy;
import '../links/links_test.dart' show typeIn;
import '../places/place_field_test.dart' show pause, placesReply;
import '../students/students_screen_test.dart' show loadAppFonts;
import 'student_card_test.dart' show FakeCardForm;
import '../../support/find_words.dart';

// Booking a coach from Home (piece A6, the app's part), on the API's example
// answers (docs/api/examples/student_booking*.json). The app shows the API's
// words and sends what the person picked; it works out no price or sentence.

const _booking = '/api/v1/student/coaches/daniel-reyes/booking';
const _lessonId = '00000000-0000-4000-8000-000000000041';
const _taken = "Daniel isn't free 7:30 to 8:30 am.";
const _held =
    'Daniel has to accept first. S\$80 is held on your card, not taken. Free '
    'to cancel until 24 hours '
    'before.';
const _cardUrl = 'https://hicoach.app/account/card?return_to=/daniel-reyes';

Map<String, dynamic> _example(String name) =>
    deepCopy(readExample('student_$name')) as Map<String, dynamic>;

Map<String, dynamic> _start(
  String label,
  String from,
  String to, {
  bool free = true,
  bool busy = false,
  String? taken,
}) => {
  'label': label,
  'starts_at': '2026-12-13T$from:00+08:00',
  'ends_at': '2026-12-13T$to:00+08:00',
  'free': free,
  'span': 'Sun 13 Dec, $label',
  'taken_line': taken,
  'busy': busy,
};

/// The example screen at [minutes], with a morning and an evening on Sunday,
/// and a free Monday. [changes] go on top.
Map<String, dynamic> _screen({
  int minutes = 60,
  Map<String, dynamic> changes = const {},
}) {
  final screen = _example('booking');
  for (final l in screen['lengths'] as List) {
    (l as Map)['current'] = l['minutes'] == minutes;
  }
  final sunday = (screen['days'] as List).first as Map<String, dynamic>;
  sunday['parts'] = [
    {
      'name': 'Morning',
      'starts': [
        _start('7:00 am', '07:00', '08:00'),
        _start('7:30 am', '07:30', '08:30', free: false, taken: _taken),
      ],
    },
    {
      'name': 'Evening',
      'starts': [
        _start('5:00 pm', '17:00', '18:00'),
        _start('5:30 pm', '17:30', '18:30', busy: true),
        _start('6:00 pm', '18:00', '19:00'),
      ],
    },
  ];
  screen['days'] = [
    sunday,
    {
      'date': '2026-12-14',
      'name': 'Mon',
      'number': '14',
      'label': 'Mon 14 Dec',
      'free': true,
      'parts': [
        {
          'name': 'Morning',
          'starts': [
            {
              ..._start('9:00 am', '09:00', '10:00'),
              'starts_at': '2026-12-14T09:00:00+08:00',
              'ends_at': '2026-12-14T10:00:00+08:00',
              'span': 'Mon 14 Dec, 9:00 to 10:00 am',
            },
          ],
        },
      ],
    },
  ];
  return {...screen, ...changes};
}

Map<String, dynamic> _details({bool weekly = false, String? money}) => {
  ..._example('booking_details'),
  if (!weekly) 'weekly': null,
  'money_line': ?money,
};

/// What sending answers: one lesson, unless [several].
Map<String, dynamic> _sent({bool several = false, Object? approve}) => {
  ..._example('booking_sent'),
  if (several) 'lesson': null,
  'approve': approve,
};

const _custom = '$_booking/custom';
const _free = 'Daniel has nothing on then.';
const _clash = "Daniel isn't free 5:45 to 6:45 pm.";
const _soon = "Daniel needs 24 hours' notice. Pick a later time.";
const _far = 'Daniel takes bookings up to Fri 8 Jan. Pick an earlier day.';

/// The custom time as the API answers [query] (made up from the example):
/// Sat 12 Dec is too soon, Sat 9 Jan too far, 5:45 pm taken, the rest free.
/// Without a time it opens on Wed 16 Dec at 6:00 am for 1 h 15 min.
Map<String, dynamic> _customAnswer(Map<String, dynamic> query) {
  final day = '${query['day'] ?? '2026-12-16'}';
  final starts = '${query['starts'] ?? '06:00'}';
  final minutes = '${query['minutes'] ?? '75'}';
  List<Map<String, Object>> list(String picked, Map<String, String> labels) => [
    for (final e in labels.entries)
      {'value': e.key, 'label': e.value, 'current': e.key == picked},
  ];
  final answer = switch ((day, starts)) {
    ('2026-12-12', _) => ('too_soon', _soon),
    ('2027-01-09', _) => ('too_far', _far),
    (_, '17:45') => ('taken', _clash),
    _ => ('free', _free),
  };
  return {
    ..._example('booking_custom'),
    'days': list(day, {
      '2026-12-12': 'Sat 12 Dec',
      '2026-12-13': 'Sun 13 Dec',
      '2026-12-16': 'Wed 16 Dec',
      '2027-01-09': 'Sat 9 Jan',
    }),
    'starts': list(starts, {
      '06:00': '6:00 am',
      '07:00': '7:00 am',
      '17:45': '5:45 pm',
    }),
    'ends': list(minutes, {'60': 'An hour later', '75': '75 min later'}),
    'time': {'day': day, 'starts': starts, 'minutes': minutes},
    'answer': answer.$1,
    'free': answer.$1 == 'free',
    'said_line': answer.$2,
    'span': 'Span $day $starts $minutes',
  };
}

class _FakeSharing implements Sharing {
  final opened = <Uri>[];

  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// A player that never reaches the bucket: it opens at once as a 16:9 video,
/// or fails as a run-out link does.
class _FakeVideo extends VideoPlayerController {
  _FakeVideo(super.url, {this.fails = false}) : super.networkUrl();

  final bool fails;

  /// Off: play() is refused as a browser refuses one made outside a tap,
  /// which video_player turns into an error after the load.
  bool tapped = true;

  @override
  Future<void> initialize() async {
    if (fails) throw Exception('403 from the bucket');
    value = value.copyWith(
      isInitialized: true,
      duration: const Duration(seconds: 30),
      size: const Size(1280, 720),
    );
  }

  @override
  Future<void> play() async => value = tapped
      ? value.copyWith(isPlaying: true)
      : const VideoPlayerValue.erroneous(
          "NotAllowedError: The request is not allowed by the user agent.",
        );

  @override
  Future<void> pause() async => value = value.copyWith(isPlaying: false);
}

/// Lisa's phone, signed in. [reply] answers first; the examples the rest.
/// A request [wait] gives a future for answers once it completes.
TestApp _app({
  ResponseBody? Function(RequestOptions)? reply,
  Map<String, dynamic>? screen,
  Map<String, dynamic>? details,
  Sharing? sharing,
  Future<void>? Function(RequestOptions)? wait,
  PhoneCalendar? iphone,
  bool web = false,
  int placeChargeCents = 2000,
  VideoPlayerController Function(Uri)? video,
  CardForm? cardForm,
}) => TestApp(
  token: 'tok',
  web: web,
  overrides: [
    if (sharing != null) sharingProvider.overrideWithValue(sharing),
    if (video != null) coachVideoPlayerProvider.overrideWithValue(video),
    if (iphone != null) phoneCalendarProvider.overrideWithValue(iphone),
    if (cardForm != null) cardFormProvider.overrideWithValue(cardForm),
  ],
  reply: (o) async {
    await wait?.call(o);
    return reply?.call(o) ??
        placesReply(o) ??
        switch ((o.method, o.path)) {
          (_, '/api/v1/me') => jsonReply(200, {
            'user': userJson(sides: ['student']),
          }),
          (_, '/api/v1/student/home') => jsonReply(200, _example('home')),
          (_, '/api/v1/student/lessons') => jsonReply(200, _example('lessons')),
          ('GET', _booking) => jsonReply(
            200,
            screen ??
                _screen(
                  minutes: int.tryParse('${o.queryParameters['length']}') ?? 60,
                ),
          ),
          ('GET', '$_booking/details') => jsonReply(200, details ?? _details()),
          ('GET', _custom) => jsonReply(200, _customAnswer(o.queryParameters)),
          ('POST', '$_booking/place') => jsonReply(200, {
            'name': 'Kallang Tennis Centre',
            'address': '52 Stadium Rd, Singapore',
            'charge_cents': placeChargeCents,
            'charge_line': 'Daniel adds S\$20 for the trip to this place.',
            'shown': 'dropped',
          }),
          ('POST', _booking) => jsonReply(200, _sent()),
          (_, final p) when p.startsWith('/api/v1/student/lessons/') =>
            // As the server answers right after a booking.
            jsonReply(200, {
              ..._example('lesson'),
              'status': 'Waiting for Daniel',
              'tone': 'waiting',
            }),
          (_, final p) when p.startsWith('/api/v1/student/weekly_requests/') =>
            jsonReply(200, _example('weekly_request')),
          (_, '/api/v1/student/calendar') => jsonReply(
            200,
            _example('calendar_disconnected'),
          ),
          _ => errorReply(404, 'not_found'),
        };
  },
);

void testPhone(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, (t) async {
      t.view.physicalSize = const Size(390, 2000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await body(t);
    });

/// Home, then "Book" on Daniel's card.
Future<TestApp> _book(WidgetTester t, TestApp app) async {
  await app.pump(t);
  await _tap(t, find.widgetWithText(FilledButton, 'Book'));
  return app;
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> _tapText(WidgetTester t, String text) => _tap(t, find.text(text));

/// Picks [starts] on Sunday and goes on to the details.
Future<void> _toDetails(
  WidgetTester t, [
  List<String> starts = const ['7:00 am'],
]) async {
  for (final s in starts) {
    await _tapText(t, s);
  }
  await _tap(t, find.widgetWithText(FilledButton, 'Next'));
}

Future<void> _pull(WidgetTester t) async {
  await t.fling(find.byType(BookingSteps), const Offset(0, 1200), 1500);
  await t.pumpAndSettle();
}

Future<void> _ask(WidgetTester t) => _tapToSend(t, 'Book now');

/// Taps [button], which sends the booking (or asks about weekly first).
/// Lessons, under the page that opens, is read a moment later.
Future<void> _tapToSend(WidgetTester t, String button) async {
  await _tap(
    t,
    find.ancestor(
      of: find.text(button),
      matching: find.bySubtype<ButtonStyleButton>(),
    ),
  );
  await t.pump(const Duration(milliseconds: 1));
  await t.pumpAndSettle();
}

List<RequestOptions> _requests(TestApp app, String method, String path) =>
    app.requestsTo(method, path).toList();

Map<String, dynamic> _lastBody(TestApp app) =>
    _requests(app, 'POST', _booking).last.data as Map<String, dynamic>;

Future<void> _toCustom(WidgetTester t) =>
    _tap(t, find.text('Set a custom time'));

/// Opens the custom time's [row] (`day`, `starts`, `minutes`) and picks
/// [label] from its list.
Future<void> _pickCustom(WidgetTester t, String row, String label) async {
  await _tap(t, find.byKey(Key('custom-row-$row')));
  await _tap(t, find.text(label).last);
}

bool _nextOn(WidgetTester t) =>
    t
        .widget<FilledButton>(find.widgetWithText(FilledButton, 'Next'))
        .onPressed !=
    null;

/// The steps shown, each with what a screen reader says of how far it is.
List<String> _steps(WidgetTester t) => [
  for (final e
      in find
          .descendant(
            of: find.byType(BookingSteps),
            matching: find.byType(Semantics),
          )
          .evaluate())
    ?(e.widget as Semantics).properties.label,
];

String _path(TestApp app) => app.container.read(routerProvider).state.uri.path;

void main() {
  test('the examples parse', () {
    BookingScreen.fromJson(_example('booking'));
    BookingDetails.fromJson(_example('booking_details'));
    expect(BookingSent.fromJson(_example('booking_sent')).lessonId, _lessonId);
    expect(
      BookingSent.fromJson(_example('booking_sent')).calendarOffer,
      isNull,
    );
  });

  group('CalendarOffer', () {
    final first =
        _example('booking_sent_first')['calendar_offer']
            as Map<String, dynamic>;
    const google = (
      title: 'Add your lessons to Google Calendar',
      line:
          "Your lessons go into a calendar called HiCoach, and the booking "
          "page shows when you're busy.",
      buttonLabel: 'Connect Google Calendar',
    );
    final iphone = (
      title: 'Add your lessons to your calendar',
      line: google.line,
      buttonLabel: 'Choose a calendar',
    );

    test('the first booking example: Google on, both sets of words', () {
      final offer = BookingSent.fromJson(_example('booking_sent_first'))
          .calendarOffer!;
      expect(offer.google, google);
      expect(offer.iphone, iphone);
      expect(offer.wordsFor(iphone: true), iphone);
      expect(offer.wordsFor(iphone: false), google);
    });

    test("Google off: no Google words; the iPhone's, or none", () {
      final offer = CalendarOffer.fromJson({
        ...first,
        'google': false,
        'title': null,
        'line': null,
        'button_label': null,
      });
      expect(offer.google, isNull);
      expect(offer.wordsFor(iphone: true), iphone);
      expect(offer.wordsFor(iphone: false), isNull);
    });
  });

  group('The times', () {
    testPhone('two times say the price is for each', (t) async {
      await _book(t, _app());
      await _tapText(t, '7:00 am');
      expect(find.text('1 h, S\$80'), findsOneWidget);
      await _tapText(t, '5:00 pm');
      expect(find.text('Chosen'), findsNWidgets(2));
      expect(find.text('1 h, S\$80 each'), findsOneWidget);
      expect(find.text('1 h, S\$80'), findsNothing);
    });

    testPhone("open from Book on the coach's card, at the API's 1 h", (
      t,
    ) async {
      final app = await _book(t, _app());
      expect(_path(app), Routes.studentBook('daniel-reyes'));
      expect(_requests(app, 'GET', _booking).single.queryParameters, isEmpty);
      expect(find.text('Book Daniel Reyes'), findsOneWidget);
      expect(find.text('Tennis · S\$80 an hour'), findsOneWidget);
      for (final word in ['Length', '30 min', '1 h', '1 h 30 min', '2 h']) {
        expect(find.text(word), findsOneWidget, reason: word);
      }
      expect(find.text('Morning'), findsOneWidget);
      expect(find.text('Evening'), findsOneWidget);
      expect(find.text('7:00 am'), findsOneWidget);
      // Three days keep the width of three of seven, not the whole row.
      expect(t.getSize(find.byType(HcDayStrip)).width, lessThan(390 / 2));
      expect(find.text('Busy for you'), findsOneWidget);
      // The price of one lesson of the length, before anything is picked.
      expect(find.text('1 h, S\$80'), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Next'))
            .onPressed,
        isNull,
      );
      // A text link: a wide button here was taken for the one that goes on.
      expect(find.widgetWithText(TextButton, 'Set a custom time'), findsOne);
    });

    testPhone("the coach's group classes are over the times, one until "
        'the rest are asked for, and each opens in the app', (t) async {
      final row = (_screen()['classes'] as List).single as Map<String, dynamic>;
      final app = await _book(
        t,
        _app(
          screen: _screen(
            changes: {
              'classes': [
                for (var n = 1; n < 5; n++) {...row, 'title': 'Clinic $n'},
              ],
              'more_classes_label': 'Show 3 more classes',
            },
          ),
        ),
      );
      expect(find.text('Group classes'), findsOneWidget);
      expect(find.text('Clinic 2'), findsNothing);
      expect(
        t.getTopLeft(find.text('Clinic 1')).dy,
        lessThan(t.getTopLeft(find.text('Length')).dy),
      );

      await _tapText(t, 'Show 3 more classes');
      expect(find.text('Show 3 more classes'), findsNothing);
      await _tapText(t, 'Clinic 4');
      expect(_path(app), Routes.studentClassLink('K7QM4XP2RD'));
    });

    testPhone('no "Group classes" without any, or from an older server', (
      t,
    ) async {
      final old = _screen()..removeWhere((key, _) => key.contains('classes'));
      await _book(t, _app(screen: old));
      expect(find.text('7:00 am'), findsOneWidget);
      expect(find.text('Group classes'), findsNothing);
      expect(
        BookingScreen.fromJson(_screen(changes: {'classes': <Object?>[]}))
            .classes,
        isNull,
      );
    });

    testPhone('no "Set a custom time" when the coach has custom times off', (
      t,
    ) async {
      await _book(t, _app(screen: _screen(changes: {'custom_label': null})));
      expect(find.text('7:00 am'), findsOneWidget);
      expect(find.text('Set a custom time'), findsNothing);
    });

    testPhone('picking a length reads the screen again and clears the starts', (
      t,
    ) async {
      final app = await _book(t, _app());
      await _tapText(t, '7:00 am');
      expect(find.words('Sun 13 Dec, 7:00 am'), findsOneWidget);
      await _tapText(t, '1 h 30 min');
      expect(
        _requests(app, 'GET', _booking).last.queryParameters['length'],
        '90',
      );
      expect(find.words('Sun 13 Dec, 7:00 am'), findsNothing);
    });

    testPhone('a taken start is crossed out and says why when tapped', (
      t,
    ) async {
      await _book(t, _app());
      expect(find.text(_taken), findsNothing);
      await _tapText(t, '7:30 am');
      expect(find.text(_taken), findsOneWidget);
      expect(find.words('Sun 13 Dec, 7:30 am'), findsNothing);
    });

    for (final (another, words) in [
      ('start', '7:00 am'),
      ('day', '14'),
      ('length', '1 h 30 min'),
    ]) {
      testPhone('why a taken start is taken goes with another $another', (
        t,
      ) async {
        await _book(t, _app());
        await _tapText(t, '7:30 am');
        expect(find.text(_taken), findsOneWidget);
        await _tapText(t, words);
        expect(find.text(_taken), findsNothing);
      });
    }

    testPhone('starts picked out of order are listed and asked for in order', (
      t,
    ) async {
      final app = await _book(t, _app());
      await _toDetails(t, ['5:00 pm', '7:00 am']);
      expect(
        _requests(
          app,
          'GET',
          '$_booking/details',
        ).single.queryParameters['times[]'],
        ['2026-12-13T07:00:00+08:00', '2026-12-13T17:00:00+08:00'],
      );
    });

    testPhone('no more starts than the coach takes at once', (t) async {
      await _book(t, _app(screen: _screen(changes: {'max_times': 2})));
      await _tapText(t, '7:00 am');
      await _tapText(t, '5:00 pm');
      await _tapText(t, '6:00 pm');
      expect(find.words('Sun 13 Dec, 6:00 pm'), findsNothing);
      // One let go makes room for it.
      await _tapText(t, '7:00 am');
      await _tapText(t, '6:00 pm');
      expect(find.words('Sun 13 Dec, 6:00 pm'), findsOneWidget);
    });

    testPhone('a start the calendar is busy at says so, also to a screen '
        'reader; with none busy the line about it is gone', (t) async {
      const line = 'Busy times come from your calendar.';
      final screen = _screen(changes: {'busy_line': line});
      await _book(t, _app(screen: screen));
      expect(find.text(line), findsOneWidget);
      expect(
        find.bySemanticsLabel('Sun 13 Dec, 5:30 pm, Busy for you'),
        findsOneWidget,
      );
      await t.pumpWidget(const SizedBox());
      screen['days'] = [(screen['days'] as List).last];
      await _book(t, _app(screen: screen));
      expect(find.text(line), findsNothing);
    });

    testPhone('why a start is taken, and what is picked with its price, are '
        'read out as they come', (t) async {
      await _book(t, _app());
      bool readOut(Finder f) => t.getSemantics(f).flagsCollection.isLiveRegion;
      await _tapText(t, '7:30 am');
      expect(readOut(find.text(_taken)), isTrue);
      await _tapText(t, '7:00 am');
      expect(
        readOut(find.bySemanticsLabel(RegExp(r'^Sun 13 Dec, 7:00 am\n'))),
        isTrue,
      );
      await _tap(t, find.widgetWithText(FilledButton, 'Next'));
      expect(readOut(find.text(_held)), isTrue);
    });

    testPhone('pulled down, the times are read again', (t) async {
      final screen = _screen();
      await _book(t, _app(screen: screen));
      ((screen['days'] as List).first as Map)['parts'] = [
        {
          'name': 'Morning',
          'starts': [_start('8:15 am', '08:15', '09:15')],
        },
      ];
      await _pull(t);
      expect(find.text('8:15 am'), findsOneWidget);
      expect(find.text('7:00 am'), findsNothing);
    });

    testPhone('starts are picked and listed; one that overlaps can\'t be', (
      t,
    ) async {
      await _book(t, _app());
      await _tapText(t, '5:00 pm');
      await _tapText(t, '5:30 pm');
      await _tapText(t, '6:00 pm');
      expect(find.words('Sun 13 Dec, 5:00 pm'), findsOneWidget);
      expect(find.words('Sun 13 Dec, 5:30 pm'), findsNothing);
      expect(find.words('Sun 13 Dec, 6:00 pm'), findsOneWidget);
      // Tapped again, a start is let go.
      await _tapText(t, '5:00 pm');
      expect(find.words('Sun 13 Dec, 5:00 pm'), findsNothing);
    });

    testPhone('the price stays in sight whatever is picked and at large text', (
      t,
    ) async {
      final price = find.text('1 h, S\$80 each').hitTestable();
      await _book(t, _app());
      for (final start in ['7:00 am', '5:00 pm', '6:00 pm']) {
        await _tapText(t, start);
      }
      t.view.physicalSize = const Size(390, 300);
      await t.pumpAndSettle();
      expect(price, findsOneWidget);

      t.view.physicalSize = const Size(320, 700);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
      expect(price, findsOneWidget);
      final next = find.widgetWithText(FilledButton, 'Next');
      expect(next.hitTestable(), findsOneWidget);
      // The button is under the words, which have the whole width.
      expect(t.getRect(price).bottom, lessThan(t.getRect(next).top));
    });

    testPhone('opens on the first day; another day shows its starts', (
      t,
    ) async {
      await _book(t, _app());
      expect(find.text('7:00 am'), findsOneWidget);
      await _tapText(t, '14');
      expect(find.text('9:00 am'), findsOneWidget);
      expect(find.text('7:00 am'), findsNothing);
    });

    testPhone('none_line when nothing is free at the length, with the custom '
        'time as a button', (t) async {
      await _book(
        t,
        _app(
          screen: _screen(
            changes: {
              'days': <Object>[],
              'none_line': 'Daniel has no free time for 2 h.',
            },
          ),
        ),
      );
      expect(find.text('Daniel has no free time for 2 h.'), findsOneWidget);
      expect(
        find.widgetWithText(OutlinedButton, 'Set a custom time'),
        findsOneWidget,
      );
    });

    testPhone('a coach that takes no bookings: the line in place of the form', (
      t,
    ) async {
      await _book(
        t,
        _app(
          screen: _screen(
            changes: {
              'state': 'closed',
              'state_line': "Daniel isn't taking bookings yet.",
            },
          ),
        ),
      );
      expect(find.text("Daniel isn't taking bookings yet."), findsOneWidget);
      expect(find.text('Next'), findsNothing);
      expect(find.text('7:00 am'), findsNothing);
    });

    testPhone('a lesson to pay for: the button opens "Your card" in the app, '
        'and the screen is read again on the way back', (t) async {
      final sharing = _FakeSharing();
      final app = await _book(
        t,
        _app(
          sharing: sharing,
          screen: _screen(
            changes: {
              'state': 'owes',
              'state_line': "A lesson you've had isn't paid for yet.",
              'web_label': 'Your card',
              'web_url': _cardUrl,
            },
          ),
        ),
      );
      expect(
        find.text("A lesson you've had isn't paid for yet."),
        findsOneWidget,
      );
      await _tap(t, find.widgetWithText(FilledButton, 'Your card'));
      final router = app.container.read(routerProvider);
      expect(router.state.uri.path, Routes.studentCard);
      expect(sharing.opened, isEmpty);
      final reads = app.adapter.requests.where((r) => r.path == _booking);
      expect(reads, hasLength(1));
      router.pop();
      await t.pumpAndSettle();
      expect(reads, hasLength(2));
    });

    testPhone('loading, then failed with a way to try again', (t) async {
      var fail = true;
      final app = _app(
        reply: (o) =>
            o.method == 'GET' && o.path == _booking && fail ? offline(o) : null,
      );
      await app.pump(t);
      final answer = Completer<void>();
      app.adapter.hold = answer.future;
      await t.tap(find.widgetWithText(FilledButton, 'Book'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.bySemanticsLabel('Loading'), findsOneWidget);
      answer.complete();
      app.adapter.hold = null;
      await t.pumpAndSettle();
      expect(
        find.text(
          'Could not reach HiCoach. Check your connection and try again.',
        ),
        findsOneWidget,
      );
      fail = false;
      await _tapText(t, 'Try again');
      expect(find.text('7:00 am'), findsOneWidget);
    });
  });

  group('Another length', () {
    /// The 1 h 30 min screen, on which Sunday has no free start.
    TestApp noLongSunday() => _app(
      reply: (o) =>
          o.method == 'GET' &&
              o.path == _booking &&
              o.queryParameters['length'] == '90'
          ? () {
              final screen = _screen(minutes: 90);
              return jsonReply(200, {
                ...screen,
                'days': [(screen['days'] as List).last],
              });
            }()
          : null,
    );

    String? shownDay(WidgetTester t) {
      final strip = t.widget<HcDayStrip>(find.byType(HcDayStrip));
      final i = strip.selectedIndex;
      return i == null ? null : strip.days[i].label;
    }

    testPhone('keeps the day picked when the days before it go', (t) async {
      await _book(
        t,
        _app(
          reply: (o) {
            if (o.method != 'GET' || o.path != _booking) return null;
            final screen = _screen(
              minutes: int.tryParse('${o.queryParameters['length']}') ?? 60,
            );
            final days = screen['days'] as List;
            final tuesday = {
              ...(days.last as Map<String, dynamic>),
              'date': '2026-12-15',
              'name': 'Tue',
              'number': '15',
              'label': 'Tue 15 Dec',
            };
            return jsonReply(200, {
              ...screen,
              'days': [
                if (o.queryParameters['length'] != '90') days.first,
                days.last,
                tuesday,
              ],
            });
          },
        ),
      );
      await _tap(t, find.text('14'));
      expect(shownDay(t), 'Mon 14 Dec');
      await _tapText(t, '1 h 30 min');
      expect(shownDay(t), 'Mon 14 Dec');
    });

    testPhone('says so when the day has no start that long, and shows no '
        'other day in its place', (t) async {
      final app = await _book(t, noLongSunday());
      // The first day, shown without a tap, counts once a start is picked.
      await _tapText(t, '7:00 am');
      await _tapText(t, '1 h 30 min');
      expect(shownDay(t), isNull);
      expect(
        find.text('No free 1 h 30 min times on Sun 13 Dec. Pick another day.'),
        findsOneWidget,
      );
      expect(find.text('9:00 am'), findsNothing);
      await _toCustom(t);
      expect(
        _requests(app, 'GET', _custom).single.queryParameters['day'],
        '2026-12-13',
      );
      await _tap(t, find.byTooltip('Back'));
      await _tap(t, find.text('14'));
      expect(find.textContaining('Pick another day.'), findsNothing);
      expect(find.text('9:00 am'), findsOneWidget);
    });

    testPhone('an answer still coming for the length before says nothing of a '
        'start picked at this one', (t) async {
      final slow = Completer<void>();
      var away = false;
      final app = await _book(
        t,
        _app(
          wait: (o) =>
              away && o.path == _booking && o.queryParameters['length'] == '90'
              ? slow.future
              : null,
          reply: (o) => o.queryParameters['length'] != '90'
              ? null
              : jsonReply(200, {
                  ..._screen(minutes: 90),
                  'days': [(_screen()['days'] as List).last],
                }),
        ),
      );
      await _tapText(t, '1 h 30 min');
      away = true;
      await awayAndBack(t);
      expect(_requests(app, 'GET', _booking), hasLength(3));
      await _tapText(t, '1 h');
      await _tapText(t, '7:00 am');
      slow.complete();
      await t.pumpAndSettle();
      expect(find.words('Sun 13 Dec, 7:00 am'), findsOneWidget);
      expect(find.textContaining("isn't free any more"), findsNothing);
    });

    testPhone('before a day is picked, opens on the first with a start', (
      t,
    ) async {
      await _book(t, noLongSunday());
      await _tapText(t, '1 h 30 min');
      expect(shownDay(t), 'Mon 14 Dec');
      expect(find.textContaining('Pick another day.'), findsNothing);
    });
  });

  group('The details', () {
    testPhone("show the API's heading, rows and money line", (t) async {
      final app = await _book(t, _app());
      await _toDetails(t, ['7:00 am', '5:00 pm']);
      final asked = _requests(app, 'GET', '$_booking/details').single;
      expect(asked.queryParameters['times[]'], [
        '2026-12-13T07:00:00+08:00',
        '2026-12-13T17:00:00+08:00',
      ]);
      expect(asked.queryParameters['length'], '60');
      expect(find.words('Wed 16 Dec, 7:00 am'), findsOneWidget);
      expect(find.words('1 h of tennis with Daniel, S\$80'), findsOneWidget);
      expect(find.text(_held), findsOneWidget);
      for (final word in [
        'Who is it for?',
        'Me',
        'Chloe',
        'A new child',
        'Repeat every week',
        'Place',
        'Agree with Daniel',
        'Court booking',
        'Not sure yet',
        'Title and note',
        'Promo code',
      ]) {
        expect(find.text(word), findsOneWidget, reason: word);
      }
      // The note and the promo code, neither set.
      expect(find.text('Add'), findsNWidgets(2));
    });

    testPhone('on a keyboard, Next goes to the heading, and Tab on from it', (
      t,
    ) async {
      await _book(t, _app());
      await _tapText(t, '7:00 am');
      Focus.of(t.element(find.text('Next'))).requestFocus();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      bool within(Finder f) => Focus.of(t.element(f)).hasPrimaryFocus;
      expect(within(find.words('Wed 16 Dec, 7:00 am')), isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
      expect(within(find.byIcon(Symbols.chevron_left_rounded)), isFalse);
      expect(within(find.words('Wed 16 Dec, 7:00 am')), isFalse);
    });

    for (final (width, scale) in [(320.0, 1.0), (320.0, 2.0), (390.0, 2.0)]) {
      testPhone('the days stay readable at $width wide and '
          '${scale}x text', (t) async {
        await t.runAsync(loadAppFonts);
        t.view.physicalSize = Size(width, 6000);
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final days = [
          for (final (name, date) in [
            ('Wed', '30 Dec'),
            ('Thu', '31 Dec'),
            ('Fri', '1 Jan'),
            for (var d = 2; d < 9; d++) ('Mon', '$d Jan'),
          ])
            {
              ...(_screen()['days'] as List).first as Map<String, dynamic>,
              'name': name,
              'number': date.split(' ').first,
              'label': '$name $date',
            },
        ];
        await _book(t, _app(screen: _screen(changes: {'days': days})));
        for (final words in ['1 Jan', '31', 'Wed']) {
          final shown = find.descendant(
            of: find.byType(HcDayStrip),
            matching: find.text(words),
          );
          // "1 Jan" is drawn a little smaller to fit, but never by much: its
          // size on the screen against the size it was laid out at.
          expect(
            t.getRect(shown).width / t.getSize(shown).width,
            greaterThan(0.75),
            reason: words,
          );
        }
      });
    }

    testPhone('large text shows the whole value of each row', (t) async {
      await _book(t, _app());
      await _toDetails(t);
      t.view.physicalSize = const Size(320, 4000);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
      for (final value in ['Agree with Daniel', 'Not sure yet']) {
        expect(
          t.renderObject<RenderParagraph>(find.text(value)).didExceedMaxLines,
          isFalse,
          reason: value,
        );
      }
    });

    testPhone('the money line is read again as the request changes', (t) async {
      final app = await _book(
        t,
        _app(
          reply: (o) =>
              o.path == '$_booking/details' &&
                  o.queryParameters['repeat'] == 'true'
              ? jsonReply(
                  200,
                  _details(money: 'Free to cancel until 24 hours before.'),
                )
              : null,
        ),
      );
      await _toDetails(t);
      expect(find.text(_held), findsOneWidget);
      await _tapText(t, 'Repeat every week');
      expect(
        _requests(app, 'GET', '$_booking/details').last.queryParameters,
        containsPair('repeat', 'true'),
      );
      expect(
        find.text('Free to cancel until 24 hours before.'),
        findsOneWidget,
      );
      expect(find.text(_held), findsNothing);
    });

    testPhone('a coach who counts the whole lesson: their weather rule stands '
        "under the money line, a class's once the server says so; no other "
        'coach has it', (t) async {
      const lesson =
          'If weather stops a lesson once it has started, the whole lesson '
          'counts as played, so no credit comes back.';
      const aClass =
          'If weather stops a class once it has started, the whole class '
          'counts as played, so the price stays the same.';
      String? said;
      await _book(
        t,
        _app(
          reply: (o) => o.path == '$_booking/details'
              ? jsonReply(200, _details()..['weather_line'] = said)
              : null,
        ),
      );
      await _toDetails(t);
      expect(find.textContaining('If weather'), findsNothing);
      said = lesson;
      await _tapText(t, 'Repeat every week');
      expect(
        t.getTopLeft(find.text(lesson)).dy,
        greaterThan(t.getTopLeft(find.text(_held)).dy),
      );
      said = aClass;
      await _tapText(t, 'Repeat every week');
      expect(find.text(aClass), findsOneWidget);
      expect(find.text(lesson), findsNothing);
    });

    testPhone('who it is for is asked about too: their holidays are not '
        'counted in what a weekly lesson renews', (t) async {
      final app = await _book(t, _app());
      await _toDetails(t);
      await _tapText(t, 'Chloe');
      final asked = _requests(app, 'GET', '$_booking/details').last;
      await _ask(t);
      expect(asked.queryParameters['learner_id'], isNotEmpty);
      expect(asked.queryParameters['learner_id'], _lastBody(app)['learner_id']);
    });

    for (final late in ['answer', 'failure']) {
      testPhone('a late $late about what was asked before changes nothing', (
        t,
      ) async {
        const now = 'Free to cancel until 24 hours before.';
        final slow = Completer<void>();
        bool older(RequestOptions o) =>
            o.path == '$_booking/details' &&
            o.queryParameters.containsKey('learner_id') &&
            !o.queryParameters.containsKey('repeat');
        await _book(
          t,
          _app(
            wait: (o) => older(o) ? slow.future : null,
            reply: (o) => o.path != '$_booking/details'
                ? null
                : !older(o)
                ? jsonReply(200, _details(money: now))
                : late == 'answer'
                ? jsonReply(200, _details())
                : jsonReply(500, 'oops'),
          ),
        );
        await _toDetails(t);
        await _tapText(t, 'Chloe');
        await _tapText(t, 'Repeat every week');
        expect(find.text(now), findsOneWidget);
        slow.complete();
        await t.pumpAndSettle();
        expect(find.text(now), findsOneWidget);
        expect(find.text(_held), findsNothing);
      });
    }

    testPhone('another start: the heading of the one before is not shown while '
        'it loads', (t) async {
      final slow = Completer<void>();
      var second = false;
      await _book(
        t,
        _app(
          wait: (o) =>
              second && o.path == '$_booking/details' ? slow.future : null,
        ),
      );
      await _toDetails(t);
      expect(find.words('Wed 16 Dec, 7:00 am'), findsOneWidget);
      await _tap(t, find.byTooltip('Back'));
      second = true;
      await _toDetails(t, ['5:00 pm']);
      expect(find.text('Who is it for?'), findsOneWidget);
      expect(find.words('Wed 16 Dec, 7:00 am'), findsNothing);
      slow.complete();
      await t.pumpAndSettle();
      expect(find.words('Wed 16 Dec, 7:00 am'), findsOneWidget);
    });

    testPhone(
      'pulled down, the price is read again and what was picked stays',
      (t) async {
        const now = 'Nothing is charged to your card.';
        var details = _details();
        final app = await _book(
          t,
          _app(
            reply: (o) =>
                o.path == '$_booking/details' ? jsonReply(200, details) : null,
          ),
        );
        await _toDetails(t);
        await _tapText(t, 'Chloe');
        details = _details(money: now);
        await _pull(t);
        expect(find.text(now), findsOneWidget);
        await _ask(t);
        expect(
          _lastBody(app)['learner_id'],
          '00000000-0000-4000-8000-000000000031',
        );
      },
    );

    testPhone('who it is for stays picked on the way back to the times and '
        'on again', (t) async {
      final app = await _book(t, _app());
      await _toDetails(t);
      await _tapText(t, 'Chloe');
      await _tap(t, find.byTooltip('Back'));
      await _toDetails(t, ['5:00 pm']);
      await _ask(t);
      expect(
        _lastBody(app)['learner_id'],
        '00000000-0000-4000-8000-000000000031',
      );
    });

    testPhone('a coach of two sports: the one picked is asked about and sent', (
      t,
    ) async {
      final app = await _book(
        t,
        _app(
          screen: _screen(
            changes: {
              'sports': [
                {'id': 's-tennis', 'label': 'Tennis'},
                {'id': 's-padel', 'label': 'Padel'},
              ],
            },
          ),
        ),
      );
      Object? asked() => _requests(
        app,
        'GET',
        '$_booking/details',
      ).last.queryParameters['sport_id'];
      await _toDetails(t);
      expect(asked(), 's-tennis');
      await _tapText(t, 'Padel');
      expect(asked(), 's-padel');
      await _ask(t);
      expect(_lastBody(app)['sport_id'], 's-padel');
    });

    testPhone('the money line failed: said, with a way to try again', (
      t,
    ) async {
      var fail = true;
      await _book(
        t,
        _app(
          reply: (o) => o.path == '$_booking/details' && fail
              ? jsonReply(500, 'oops')
              : null,
        ),
      );
      await _toDetails(t);
      expect(find.text("Couldn't load the price."), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Book now'))
            .onPressed,
        isNull,
      );
      fail = false;
      await _tapText(t, 'Try again');
      expect(find.text(_held), findsOneWidget);
    });

    testPhone('a lesson to pay for since: said with "Your card" in place of '
        'the form, and the times are open again once it is paid', (t) async {
      var owes = false;
      final app = await _book(
        t,
        _app(
          sharing: _FakeSharing(),
          reply: (o) => switch ((o.method, o.path)) {
            ('GET', '$_booking/details') when owes => errorReply(
              409,
              'payment_owed',
            ),
            ('GET', _booking) when owes => jsonReply(
              200,
              _screen(
                changes: {
                  'state': 'owes',
                  'state_line': "A lesson you've had isn't paid for yet.",
                  'web_label': 'Your card',
                  'web_url': _cardUrl,
                },
              ),
            ),
            _ => null,
          },
        ),
      );
      owes = true;
      await _toDetails(t);
      expect(find.text("Couldn't load the price."), findsNothing);
      expect(
        find.text("A lesson you've had isn't paid for yet."),
        findsOneWidget,
      );
      await _tap(t, find.widgetWithText(FilledButton, 'Your card'));
      owes = false;
      app.container.read(routerProvider).pop();
      await t.pumpAndSettle();
      expect(find.text('Morning'), findsOneWidget);
      expect(find.text('test message for payment_owed'), findsNothing);
    });

    for (final code in ['book_closed', 'account_stopped']) {
      testPhone('$code since: its own sentence, on the times', (t) async {
        await _book(
          t,
          _app(
            reply: (o) =>
                o.path == '$_booking/details' ? errorReply(409, code) : null,
          ),
        );
        await _toDetails(t);
        expect(find.text('test message for $code'), findsOneWidget);
        expect(find.text("Couldn't load the price."), findsNothing);
      });
    }

    testPhone('the rows show what is set and it is sent', (t) async {
      final app = await _book(t, _app());
      await _toDetails(t);
      await _tapText(t, 'Chloe');
      await _tapText(t, 'Court booking');
      expect(find.text('Who books the court?'), findsOneWidget);
      await _tapText(t, 'Daniel books the court');
      // One row is open at a time: the court row closes, saying what is set.
      await _tapText(t, 'Title and note');
      expect(find.text('Who books the court?'), findsNothing);
      expect(find.text('Daniel books the court'), findsOneWidget);
      await typeIn(t, 'Note for Daniel', 'Backhand please');
      await t.pumpAndSettle();
      expect(find.text('Backhand please'), findsNWidgets(2));
      await typeIn(t, 'Lesson title (optional)', 'Match play');
      await t.pumpAndSettle();
      expect(find.text('Match play, Backhand please'), findsOneWidget);
      await _ask(t);
      expect(_lastBody(app), {
        'times': ['2026-12-13T07:00:00+08:00'],
        'length': 60,
        'repeat': false,
        'learner_id': '00000000-0000-4000-8000-000000000031',
        'court_booker': 'coach',
        'title': 'Match play',
        'note': 'Backhand please',
        'shown_cents': 8000,
        'shown': 'hours24-part',
      });
    });

    group('the price changes before Book now is pressed:', () {
      const changed = 'The price changed. Check the new price and try again.';
      const dearer =
          'S\$90 is held on your card, not taken. Free to cancel until 24 '
          'hours before.';

      /// Each lesson is S$80 until "Book now" is first pressed, and S$90 from
      /// then on: a request that says S$80 is refused, as the server does it.
      TestApp dearerApp({bool weekly = false}) {
        var now = 8000;
        return _app(
          reply: (o) {
            if (o.method == 'GET' && o.path == _booking) {
              return jsonReply(
                200,
                _screen(
                  changes: {
                    'price_lines': ['S\$${now ~/ 100} an hour'],
                  },
                ),
              );
            }
            if (o.path == '$_booking/details') {
              return jsonReply(200, {
                ..._details(
                  weekly: weekly && o.queryParameters['repeat'] == null,
                  money: now == 8000 ? _held : dearer,
                ),
                // Of the two lessons in the weekly test, each its own price.
                'shown_cents': weekly && o.queryParameters['repeat'] == null
                    ? now * 2
                    : now,
              });
            }
            if (o.method == 'POST' && o.path == _booking) {
              now = 9000;
              if ((o.data as Map)['shown_cents'] != now) {
                return jsonReply(409, {
                  'error': {'code': 'book_price_changed', 'message': changed},
                });
              }
            }
            return null;
          },
        );
      }

      testPhone('nothing is booked, the new price shows, what was typed stays, '
          'and the next press sends the new one', (t) async {
        final app = await _book(t, dearerApp());
        await _toDetails(t);
        await _tapText(t, 'Chloe');
        await _tapText(t, 'Title and note');
        await typeIn(t, 'Note for Daniel', 'Backhand please');
        await t.pumpAndSettle();
        expect(find.text(_held), findsOneWidget);
        await _ask(t);
        expect(_lastBody(app), containsPair('shown_cents', 8000));
        expect(_path(app), Routes.studentBook('daniel-reyes'));
        expect(find.text(changed), findsOneWidget);
        expect(find.text(dearer), findsOneWidget);
        expect(find.text(_held), findsNothing);
        expect(find.text('Backhand please'), findsWidgets);

        await _ask(t);
        expect(_lastBody(app), {
          ..._requests(app, 'POST', _booking).first.data as Map,
          'shown_cents': 9000,
        });
        expect(_path(app), Routes.studentLesson(_lessonId));
      });

      testPhone('back on the times the new price shows too', (t) async {
        await _book(t, dearerApp());
        expect(find.text(r'S$80 an hour'), findsOneWidget);
        await _toDetails(t);
        await _ask(t);
        await _tap(t, find.byTooltip('Back'));
        expect(find.text(r'S$90 an hour'), findsOneWidget);
        expect(find.text(r'S$80 an hour'), findsNothing);
      });

      testPhone('a yes to the weekly question sends the price of each lesson '
          'the question gave', (t) async {
        final app = await _book(t, dearerApp(weekly: true));
        await _toDetails(t, ['7:00 am', '6:00 pm']);
        await _ask(t);
        await _tapToSend(t, 'Repeat every week');
        expect(_lastBody(app), containsPair('repeat', true));
        expect(_lastBody(app), containsPair('shown_cents', 8000));
        expect(find.text(changed), findsOneWidget);
        await _ask(t);
        expect(_lastBody(app), containsPair('shown_cents', 9000));
      });

      testPhone('a no sends what the lessons cost together', (t) async {
        final app = await _book(t, dearerApp(weekly: true));
        await _toDetails(t, ['7:00 am', '6:00 pm']);
        await _ask(t);
        await _tapToSend(t, 'Just this lesson');
        expect(_lastBody(app), containsPair('shown_cents', 16000));
      });
    });

    testPhone('the coach\'s rule for cancelling changed before Book now is '
        'pressed: nothing is booked, the new rule shows, and the next press '
        'books', (t) async {
      const changed =
          'How long you can cancel for free has changed, so nothing is booked '
          'yet. Check it and press again.';
      final stricter = _held.replaceFirst('24', '72');
      var now = 'hours24-part';
      final app = await _book(
        t,
        _app(
          reply: (o) {
            if (o.path == '$_booking/details') {
              return jsonReply(200, {
                ..._details(money: now == 'hours24-part' ? _held : stricter),
                'shown': now,
              });
            }
            if (o.method == 'POST' && o.path == _booking) {
              now = 'hours72-part';
              if ((o.data as Map)['shown'] != now) {
                return jsonReply(409, {
                  'error': {'code': 'shown_changed', 'message': changed},
                });
              }
            }
            return null;
          },
        ),
      );
      await _toDetails(t);
      await _tapText(t, 'Title and note');
      await typeIn(t, 'Note for Daniel', 'Backhand please');
      await t.pumpAndSettle();
      await _ask(t);
      expect(_lastBody(app), containsPair('shown', 'hours24-part'));
      expect(_path(app), Routes.studentBook('daniel-reyes'));
      expect(find.text(changed), findsOneWidget);
      expect(find.text(stricter), findsOneWidget);
      expect(find.text('Backhand please'), findsWidgets);

      await _ask(t);
      expect(_lastBody(app), {
        ..._requests(app, 'POST', _booking).first.data as Map,
        'shown': 'hours72-part',
      });
      expect(_path(app), Routes.studentLesson(_lessonId));
    });

    testPhone('a server that says nothing of the rules is sent nothing', (
      t,
    ) async {
      final app = await _book(t, _app(details: _details()..remove('shown')));
      await _toDetails(t);
      await _ask(t);
      expect(_lastBody(app), isNot(contains('shown')));
    });

    testPhone('a server that gives no amount is sent none', (t) async {
      final app = await _book(
        t,
        _app(details: _details()..remove('shown_cents')),
      );
      await _toDetails(t);
      await _ask(t);
      expect(_lastBody(app), isNot(contains('shown_cents')));
    });

    testPhone('a new child: name and birth year are sent', (t) async {
      final app = await _book(t, _app());
      await _toDetails(t);
      await _tapText(t, 'A new child');
      await typeIn(t, "New child's name", 'Ethan');
      await _tapText(t, 'Choose a year');
      await _tap(t, find.text('2025').last);
      await _ask(t);
      expect(_lastBody(app), containsPair('learner_id', 'new'));
      expect(_lastBody(app), containsPair('child_name', 'Ethan'));
      expect(_lastBody(app), containsPair('child_birth_year', 2025));
    });

    testPhone('a place picked from the suggestions, with its charge', (
      t,
    ) async {
      final app = await _book(t, _app());
      await _toDetails(t);
      await _tapText(t, 'Place');
      expect(find.text('Where?'), findsOneWidget);
      await typeIn(t, 'Where?', 'kall');
      await pause(t);
      await _tapText(t, 'Kallang Tennis Centre');
      final picked =
          _requests(app, 'POST', '$_booking/place').single.data
              as Map<String, dynamic>;
      expect(
        picked['ticket'],
        startsWith('eyJfcmFpbHMiOnsiZGF0YSI6WyJDaElKa2FsbGFuZzAxIl19fQ'),
      );
      expect(
        find.text('Daniel adds S\$20 for the trip to this place.'),
        findsOneWidget,
      );
      final read = _requests(app, 'GET', '$_booking/details').last;
      expect(read.queryParameters['place_ticket'], picked['ticket']);
      expect(read.queryParameters['place_charge_cents'], '2000');
      await _ask(t);
      final body = _lastBody(app);
      expect(body['location_name'], 'Kallang Tennis Centre');
      expect(body['place_ticket'], picked['ticket']);
      expect(body['place_charge_cents'], 2000);
      expect(body['place_session'], picked['session']);
      expect(body['place_shown'], 'dropped');
    });

    for (final (box, open) in [
      ("New child's name", 'A new child'),
      ('Where?', 'Place'),
      ('Court or meeting point (optional)', 'Place'),
      ('Lesson title (optional)', 'Title and note'),
      ('Note for Daniel', 'Title and note'),
      ('Promo code', 'Promo code'),
    ]) {
      testPhone('leaving with something typed in "$box" asks first, from the '
          'times too', (t) async {
        final app = await _book(t, _app());
        await _toDetails(t);
        await _tapText(t, open);
        await typeIn(t, box, 'Match');
        await pause(t);
        await _tap(t, find.byTooltip('Back'));
        expect(find.text('Morning'), findsOneWidget);
        await _tap(t, find.byTooltip('Back'));
        expect(find.text('Leave without saving?'), findsOneWidget);
        await _tapText(t, 'Keep writing');
        expect(find.text('Morning'), findsOneWidget);
        await _tap(t, find.byTooltip('Back'));
        await _tapText(t, 'Leave');
        expect(_path(app), Routes.studentHome);
      });
    }

    testPhone('other words typed over the picked place: it goes with its '
        'charge, and comes back with its own words', (t) async {
      const charge = 'Daniel adds S\$20 for the trip to this place.';
      final app = await _book(t, _app());
      Map<String, dynamic> asked() =>
          _requests(app, 'GET', '$_booking/details').last.queryParameters;
      await _toDetails(t);
      await _tapText(t, 'Place');
      await typeIn(t, 'Where?', 'kall');
      await pause(t);
      final before = _requests(app, 'GET', '$_booking/details').length;
      await _tapText(t, 'Kallang Tennis Centre');
      expect(_requests(app, 'GET', '$_booking/details'), hasLength(before + 1));
      final ticket = asked()['place_ticket'];
      expect(ticket, isNotNull);

      await typeIn(t, 'Where?', 'My condo');
      await t.pumpAndSettle();
      expect(find.text(charge), findsNothing);
      expect(asked(), isNot(contains('place_ticket')));
      expect(asked(), isNot(contains('place_charge_cents')));

      await typeIn(t, 'Where?', 'Kallang Tennis Centre');
      await t.pumpAndSettle();
      expect(find.text(charge), findsOneWidget);
      expect(asked()['place_ticket'], ticket);

      await typeIn(t, 'Where?', 'My condo');
      await t.pumpAndSettle();
      await _ask(t);
      final body = _lastBody(app);
      expect(body['location_name'], 'My condo');
      expect(body, isNot(contains('place_ticket')));
      expect(body, isNot(contains('place_charge_cents')));
    });

    testPhone('Back goes to the times with the starts still picked', (t) async {
      await _book(t, _app());
      await _toDetails(t);
      await _tap(t, find.byTooltip('Back'));
      expect(find.text('Morning'), findsOneWidget);
      expect(find.words('Sun 13 Dec, 7:00 am'), findsOneWidget);
    });
  });

  group('The promo code', () {
    const off = 'This lesson is S\$40 (S\$40 off with SUMMER10).';
    const held40 =
        'S\$40 is held on your card, not taken. Free to cancel until 24 hours '
        'before.';
    const unknown = "NOSUCH isn't a code we know. Check the spelling.";

    /// The details as the API answers a code: SUMMER10 takes half off, any
    /// other is unknown and changes nothing.
    ResponseBody? details(RequestOptions o) {
      if (o.path != '$_booking/details') return null;
      return switch (o.queryParameters['promo_code']) {
        null => null,
        'SUMMER10' => jsonReply(200, {
          ..._details(money: held40),
          'promo_line': off,
        }),
        _ => jsonReply(200, {
          ..._details(),
          'promo_line': unknown,
          'promo_refusal': unknown,
        }),
      };
    }

    Future<void> typeCode(WidgetTester t, String code) async {
      await _tap(t, find.byKey(const Key('booking-row-promo')));
      await typeIn(t, 'Promo code', code);
    }

    bool canAsk(WidgetTester t) =>
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Book now'))
            .onPressed !=
        null;

    testPhone('no row while the coach has no code running', (t) async {
      final app = await _book(
        t,
        _app(screen: _screen(changes: {'promo': null})),
      );
      await _toDetails(t);
      expect(find.text('Title and note'), findsOneWidget);
      expect(find.text('Promo code'), findsNothing);
      await _ask(t);
      expect(_lastBody(app), isNot(contains('promo_code')));
    });

    testPhone('a code typed is asked about once the typing stops, and the '
        "API's line shows before the money line", (t) async {
      final app = await _book(t, _app(reply: details));
      await _toDetails(t);
      await typeCode(t, 'summer10');
      expect(
        find.text('What it takes off shows above the button.'),
        findsOneWidget,
      );
      // In capitals as typed: in the box and on the row.
      expect(find.text('SUMMER10'), findsNWidgets(2));
      // Not asked yet, and the button waits for the answer.
      expect(_requests(app, 'GET', '$_booking/details'), hasLength(1));
      expect(canAsk(t), isFalse);
      await pause(t);
      final asked = _requests(app, 'GET', '$_booking/details');
      expect(asked, hasLength(2));
      expect(asked.last.queryParameters['promo_code'], 'SUMMER10');
      expect(asked.last.queryParameters['times[]'], [
        '2026-12-13T07:00:00+08:00',
      ]);
      expect(find.text('$off $held40'), findsOneWidget);
      expect(canAsk(t), isTrue);

      // Taken out again: asked without it, and the line goes.
      await typeIn(t, 'Promo code', '');
      await pause(t);
      expect(
        _requests(app, 'GET', '$_booking/details').last.queryParameters,
        isNot(contains('promo_code')),
      );
      expect(find.text(_held), findsOneWidget);
      expect(find.text('Add'), findsNWidgets(2));
    });

    testPhone('a short stop in the typing does not ask yet', (t) async {
      final app = await _book(t, _app(reply: details));
      await _toDetails(t);
      await typeCode(t, 'summer');
      await t.pump(const Duration(milliseconds: 300));
      await typeIn(t, 'Promo code', 'summer10');
      await t.pump(const Duration(milliseconds: 200));
      expect(_requests(app, 'GET', '$_booking/details'), hasLength(1));
      await pause(t);
      expect(
        [
          for (final o in _requests(app, 'GET', '$_booking/details').skip(1))
            o.queryParameters['promo_code'],
        ],
        ['SUMMER10'],
      );
    });

    for (final code in ['promo_class', 'promo_no_card']) {
      testPhone('$code when sending opens the code\'s row', (t) async {
        await _book(
          t,
          _app(
            reply: (o) => o.method == 'POST' && o.path == _booking
                ? errorReply(422, code)
                : details(o),
          ),
        );
        await _toDetails(t);
        await typeCode(t, 'summer10');
        await pause(t);
        await _tap(t, find.byKey(const Key('booking-row-promo')));
        await _ask(t);
        // Under the box and above the button.
        expect(find.text('test message for $code'), findsNWidgets(2));
      });
    }

    testPhone("a code that can't be used: the API's sentence says why", (
      t,
    ) async {
      await _book(t, _app(reply: details));
      await _toDetails(t);
      await typeCode(t, 'nosuch');
      await pause(t);
      // Once: under its box while the row is open, else with the money line.
      expect(find.text(unknown), findsOneWidget);
      expect(find.text(_held), findsOneWidget);
      await _tap(t, find.byKey(const Key('booking-row-promo')));
      expect(find.text(unknown), findsNothing);
      expect(find.text('$unknown $_held'), findsOneWidget);
      await _tap(t, find.byKey(const Key('booking-row-promo')));
      expect(find.text(unknown), findsOneWidget);

      // One that works: nothing under its box.
      await typeIn(t, 'Promo code', 'summer10');
      await pause(t);
      expect(find.text(unknown), findsNothing);
      expect(find.text(off), findsNothing);
    });

    for (final text in [1.0, 2.0]) {
      testAt(
        "why a code can't be used is under its box, over the keyboard",
        const Size(390, 844),
        text,
        (t) async {
          await t.runAsync(loadAppFonts);
          // The times are picked at the usual size: at 2x they are further
          // down than what the list has built.
          t.platformDispatcher.textScaleFactorTestValue = 1;
          await _book(t, _app(reply: details));
          await _toDetails(t);
          t.platformDispatcher.textScaleFactorTestValue = text;
          await t.pumpAndSettle();
          await typeCode(t, 'nosuch');
          // What a phone's keyboard takes of 844.
          t.view.viewInsets = const FakeViewPadding(bottom: 336);
          await t.pumpAndSettle();
          await pause(t);
          final said = t.getRect(find.text(unknown));
          expect(said.top, greaterThanOrEqualTo(0));
          expect(said.bottom, lessThanOrEqualTo(844 - 336));
          expect(find.text(unknown).hitTestable(), findsOneWidget);
          // Read out as it appears.
          expect(t.takeAnnouncements().map((a) => a.message), [unknown]);
          expect(t.takeException(), isNull);
        },
      );
    }

    testPhone('the code is sent with the request', (t) async {
      final app = await _book(t, _app(reply: details));
      await _toDetails(t);
      await typeCode(t, ' summer10 ');
      await pause(t);
      await _ask(t);
      expect(_lastBody(app), containsPair('promo_code', 'SUMMER10'));
      expect(_path(app), Routes.studentLesson(_lessonId));
    });

    testPhone('a refusal is said above the button and keeps the code, in its '
        'row opened to fix it', (t) async {
      final app = await _book(
        t,
        _app(
          reply: (o) => o.method == 'POST' && o.path == _booking
              ? jsonReply(422, {
                  'error': {'code': 'promo_code', 'message': unknown},
                })
              : details(o),
        ),
      );
      await _toDetails(t);
      await typeCode(t, 'nosuch');
      await pause(t);
      // The row shut again before asking.
      await _tap(t, find.byKey(const Key('booking-row-promo')));
      expect(find.text('NOSUCH'), findsOneWidget);
      await _ask(t);
      expect(_path(app), Routes.studentBook('daniel-reyes'));
      // Above the button and under the box.
      expect(find.text(unknown), findsNWidgets(2));
      expect(find.text('NOSUCH'), findsNWidgets(2));

      // Typed over, what was said about the old code goes.
      await typeIn(t, 'Promo code', 'summer10');
      await pause(t);
      expect(find.text(unknown), findsNothing);
      expect(find.text('$off $held40'), findsOneWidget);
    });

    testPhone("the coach's codes ended since it was typed: with the row gone, "
        'the code is not sent', (t) async {
      final app = await _book(
        t,
        _app(
          reply: (o) => o.path == _booking && o.method == 'GET'
              ? jsonReply(
                  200,
                  o.queryParameters['length'] == '90'
                      ? _screen(minutes: 90, changes: {'promo': null})
                      : _screen(),
                )
              : details(o),
        ),
      );
      await _toDetails(t);
      await typeCode(t, 'summer10');
      await pause(t);
      await _tap(t, find.byTooltip('Back'));
      await _tapText(t, '1 h 30 min');
      await _toDetails(t);
      expect(find.byKey(const Key('booking-row-promo')), findsNothing);
      expect(
        _requests(app, 'GET', '$_booking/details').last.queryParameters,
        isNot(contains('promo_code')),
      );
      await _ask(t);
      expect(_lastBody(app), isNot(contains('promo_code')));
    });

    testPhone('a custom time takes a code too', (t) async {
      final app = await _book(t, _app(reply: details));
      await _toCustom(t);
      await _tap(t, find.widgetWithText(FilledButton, 'Next'));
      await typeCode(t, 'summer10');
      await pause(t);
      final asked = _requests(app, 'GET', '$_booking/details').last;
      expect(asked.queryParameters['promo_code'], 'SUMMER10');
      expect(asked.queryParameters['day'], '2026-12-13');
      await _ask(t);
      expect(_lastBody(app), containsPair('promo_code', 'SUMMER10'));
    });
  });

  group('A group class', () {
    TestApp classApp({ResponseBody? Function(RequestOptions)? reply}) => _app(
      details: _details(weekly: true),
      reply: reply,
      screen: _screen(
        changes: {
          'class_label': 'How many students?',
          'class_choices': [
            {'value': '', 'label': 'Just one student'},
            {'value': '2', 'label': 'A group class of up to 2'},
          ],
          'class_lines': ['A class needs a place.'],
        },
      ),
    );
    const hint =
        'A group class needs a place, so your friends know where to go.';
    const lessonHint = 'Leave it empty to agree the place with Daniel.';

    testPhone('picking one opens Place, which says a class needs it', (
      t,
    ) async {
      await _book(t, classApp());
      await _toDetails(t);
      expect(find.text('Where?'), findsNothing);
      await _tapText(t, 'A group class of up to 2');
      expect(find.text('Where?'), findsWidgets);
      expect(find.text(hint), findsOneWidget);
      expect(find.text(lessonHint), findsNothing);

      await _tapText(t, 'Just one student');
      expect(find.text(lessonHint), findsOneWidget);
    });

    testPhone('without a place it is refused before the weekly question; with '
        'one the question comes', (t) async {
      const needs = 'test message for book_class_place';
      final app = await _book(
        t,
        classApp(
          reply: (o) => o.method == 'POST' && o.path == _booking
              ? errorReply(422, 'book_class_place')
              : null,
        ),
      );
      await _toDetails(t);
      await _tapText(t, 'A group class of up to 2');
      await _ask(t);
      expect(
        find.text(_example('booking_details')['weekly']['question']),
        findsNothing,
      );
      expect(find.text(needs), findsOneWidget);
      expect(_requests(app, 'POST', _booking), hasLength(1));

      await typeIn(t, 'Where?', 'kall');
      await pause(t);
      await _tapText(t, 'Kallang Tennis Centre');
      expect(find.text(needs), findsNothing);
      await _ask(t);
      expect(
        find.text(_example('booking_details')['weekly']['question']),
        findsOneWidget,
      );
    });
  });

  group('The weekly question', () {
    testPhone('"Just this lesson" sends the one lesson', (t) async {
      final app = await _book(t, _app(details: _details(weekly: true)));
      await _toDetails(t);
      await _ask(t);
      expect(find.text('Make this a weekly lesson?'), findsOneWidget);
      expect(
        find.text(
          'Every Wednesday, 7:00 to 8:00 am, with Daniel, at S\$80 a lesson.',
        ),
        findsOneWidget,
      );
      expect(_requests(app, 'POST', _booking), isEmpty);
      await _tapToSend(t, 'Just this lesson');
      expect(_lastBody(app)['repeat'], false);
    });

    for (final (answer, weekly) in [
      ('Just this lesson', false),
      ('Repeat every week', true),
    ]) {
      testPhone('a distance charge that comes behind the question, answered '
          'with "$answer": nothing is booked at a price it never gave', (
        t,
      ) async {
        const changed = 'The price changed. Check the new price and try again.';
        const dearer = r'S$100 is held on your card, not taken.';
        final place = Completer<void>();
        final app = await _book(
          t,
          _app(
            wait: (o) => o.path == '$_booking/place' ? place.future : null,
            reply: (o) {
              if (o.path == '$_booking/details') {
                final far = o.queryParameters['place_ticket'] != null;
                final cents = far ? 10000 : 8000;
                final details = _details(weekly: true);
                return jsonReply(200, {
                  ...details,
                  'money_line': far ? dearer : _held,
                  'shown_cents': cents,
                  'shown': far ? 'hours72-part' : 'hours24-part',
                  'weekly': {...details['weekly'] as Map, 'shown_cents': cents},
                });
              }
              if (o.method != 'POST' || o.path != _booking) return null;
              // As the server: the lesson with its charge, against what the
              // person was told.
              return (o.data as Map)['shown_cents'] == 10000
                  ? null
                  : jsonReply(409, {
                      'error': {
                        'code': 'book_price_changed',
                        'message': changed,
                      },
                    });
            },
          ),
        );
        await _toDetails(t);
        await _tapText(t, 'Place');
        await typeIn(t, 'Where?', 'kall');
        await pause(t);
        await _tapText(t, 'Kallang Tennis Centre');
        await _ask(t);
        expect(find.text('Make this a weekly lesson?'), findsOneWidget);
        place.complete();
        await t.pumpAndSettle();
        await _tapToSend(t, answer);
        expect(_lastBody(app), containsPair('shown_cents', 8000));
        expect(_lastBody(app), containsPair('shown', 'hours24-part'));
        expect(_lastBody(app), containsPair('place_charge_cents', 2000));
        expect(find.text(changed), findsOneWidget);
        expect(find.text(dearer), findsOneWidget);

        await _ask(t);
        expect(_requests(app, 'POST', _booking), hasLength(2));
        expect(_lastBody(app), containsPair('shown_cents', 10000));
        expect(_lastBody(app), containsPair('shown', 'hours72-part'));
        expect(_lastBody(app), containsPair('repeat', weekly));
        expect(_path(app), isNot(Routes.studentBook('daniel-reyes')));
      });
    }

    testPhone('answered with "Just this lesson", a refused request is sent '
        'again without asking twice', (t) async {
      final app = await _book(
        t,
        _app(
          details: _details(weekly: true),
          reply: (o) => o.method == 'POST' && o.path == _booking
              ? errorReply(409, 'card_hold_unavailable')
              : null,
        ),
      );
      await _toDetails(t);
      await _ask(t);
      await _tapToSend(t, 'Just this lesson');
      expect(
        find.text('test message for card_hold_unavailable'),
        findsOneWidget,
      );

      await _ask(t);
      expect(find.text('Make this a weekly lesson?'), findsNothing);
      expect(_requests(app, 'POST', _booking), hasLength(2));
      expect(_lastBody(app)['repeat'], false);
    });

    testPhone('"Just this lesson" for one time is no answer for another', (
      t,
    ) async {
      await _book(
        t,
        _app(
          reply: (o) {
            if (o.method == 'POST' && o.path == _booking) {
              return errorReply(409, 'card_hold_unavailable');
            }
            if (o.path != '$_booking/details') return null;
            final details = _details(weekly: true);
            details['weekly'] = {
              ...details['weekly'] as Map,
              'lines': ['Every week: ${o.queryParameters['times[]']}'],
            };
            return jsonReply(200, details);
          },
        ),
      );
      await _toDetails(t);
      await _ask(t);
      await _tapToSend(t, 'Just this lesson');
      await _tap(t, find.byTooltip('Back'));
      await _tapText(t, '7:00 am');
      await _toDetails(t, ['5:00 pm']);
      await _ask(t);
      expect(find.text('Make this a weekly lesson?'), findsOneWidget);
    });

    testPhone('closed without an answer, nothing is booked', (t) async {
      final app = await _book(t, _app(details: _details(weekly: true)));
      await _toDetails(t);
      await _ask(t);
      expect(find.text('Make this a weekly lesson?'), findsOneWidget);
      await t.tapAt(const Offset(195, 20));
      await t.pumpAndSettle();
      expect(find.text('Make this a weekly lesson?'), findsNothing);
      expect(_requests(app, 'POST', _booking), isEmpty);
      // And it is asked again.
      await _ask(t);
      expect(find.text('Make this a weekly lesson?'), findsOneWidget);
    });

    testPhone('"Repeat every week" sends the weekly request', (t) async {
      final app = await _book(t, _app(details: _details(weekly: true)));
      await _toDetails(t);
      await _ask(t);
      await _tapToSend(t, 'Repeat every week');
      expect(_lastBody(app)['repeat'], true);
    });

    testPhone('the first time with a coach "Just this lesson" is the green '
        'button, and after that "Repeat every week"', (t) async {
      for (final (first, green, other) in [
        (true, 'Just this lesson', 'Repeat every week'),
        (false, 'Repeat every week', 'Just this lesson'),
        (null, 'Repeat every week', 'Just this lesson'), // an older server
      ]) {
        final details = _details(weekly: true);
        details['weekly'] = {...details['weekly'] as Map, 'first_time': first};
        final app = await _book(t, _app(details: details));
        await _toDetails(t);
        await _ask(t);
        expect(find.widgetWithText(FilledButton, green), findsOneWidget);
        expect(find.widgetWithText(OutlinedButton, other), findsOneWidget);
        await _tapToSend(t, green);
        expect(_lastBody(app)['repeat'], green == 'Repeat every week');
        await t.pumpWidget(const SizedBox());
      }
    });

    // The times say "at S$80 a lesson", which leaves the distance charge out.
    for (final (name, cents) in [('names', 2000), ("doesn't name", 0)]) {
      testPhone('$name a distance charge of $cents cents', (t) async {
        await _book(
          t,
          _app(details: _details(weekly: true), placeChargeCents: cents),
        );
        await _toDetails(t);
        await _tapText(t, 'Place');
        await typeIn(t, 'Where?', 'kall');
        await pause(t);
        await _tapText(t, 'Kallang Tennis Centre');
        await _ask(t);
        expect(find.text('Make this a weekly lesson?'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text(
              'Daniel adds S\$20 for the trip to this place.',
            ),
          ),
          cents > 0 ? findsOneWidget : findsNothing,
        );
        await _tapToSend(t, 'Just this lesson');
      });
    }

    testPhone('waits for a new child to have a name and a birth year', (
      t,
    ) async {
      final app = await _book(
        t,
        _app(
          details: _details(weekly: true),
          reply: (o) => o.method == 'POST' && o.path == _booking
              ? errorReply(422, 'child_name')
              : null,
        ),
      );
      await _toDetails(t);
      await _tapText(t, 'A new child');
      await _ask(t);
      expect(find.text('Make this a weekly lesson?'), findsNothing);
      expect(_requests(app, 'POST', _booking), hasLength(1));
      // A name alone isn't enough.
      await typeIn(t, "New child's name", 'Ethan');
      await _ask(t);
      expect(find.text('Make this a weekly lesson?'), findsNothing);
      await _tapText(t, 'Choose a year');
      await _tap(t, find.text('2025').last);
      await _ask(t);
      expect(find.text('Make this a weekly lesson?'), findsOneWidget);
    });

    testPhone('is not asked when the API has none to ask', (t) async {
      final app = await _book(t, _app(details: _details()));
      await _toDetails(t);
      await _ask(t);
      expect(find.text('Make this a weekly lesson?'), findsNothing);
      expect(_requests(app, 'POST', _booking), hasLength(1));
    });
  });

  group('Sending', () {
    // Joshua, 23 Dec 2026: "theres no stages of completion to encourage the
    // user to finish the booking and also the ending page has no positive
    // feedback like a confirmation or green tick".
    testPhone("the steps move on, and the lesson's page opens with a green "
        'tick, once', (t) async {
      final app = await _book(t, _app());
      expect(_steps(t), ['Pick a time, current step', 'Book']);
      await _tapText(t, '7:00 am');
      expect(_steps(t), ['Pick a time, done', 'Book, current step']);
      await _tapText(t, '7:00 am');
      expect(_steps(t), ['Pick a time, current step', 'Book']);
      await _tapText(t, 'Set a custom time');
      await _tap(t, find.byTooltip('Back'));
      await _toDetails(t);
      expect(t.getTopLeft(find.byType(BookingSteps)).dy, greaterThan(0));
      expect(_steps(t), ['Pick a time, done', 'Book, current step']);
      final told = browserHistory(t);
      await _ask(t);
      expect(_path(app), Routes.studentLesson(_lessonId));
      expect(told.single.$2, isTrue, reason: "takes the form's place");
      expect(_steps(t), ['Pick a time, done', 'Book, done']);
      expect(find.text('Booking sent'), findsOneWidget);
      expect(
        find.text(
          'Daniel has to accept before the lesson is confirmed. '
          "You'll be told when Daniel answers.",
        ),
        findsOneWidget,
      );
      final router = app.container.read(routerProvider)..pop();
      await t.pumpAndSettle();
      expect(find.text('Booking sent'), findsNothing);
      unawaited(router.push(Routes.studentLesson(_lessonId)));
      await t.pumpAndSettle();
      expect(find.text('Booking sent'), findsNothing);
    });

    testPhone('the tick goes when the coach accepts while the page is open', (
      t,
    ) async {
      var accepted = false;
      final app = await _book(
        t,
        _app(
          reply: (o) =>
              accepted && o.path == '/api/v1/student/lessons/$_lessonId'
              ? jsonReply(200, _example('lesson'))
              : null,
        ),
      );
      await _toDetails(t);
      await _ask(t);
      expect(find.text('Booking sent'), findsOneWidget);
      accepted = true;
      app.container.invalidate(studentLessonProvider(_lessonId));
      await t.pumpAndSettle();
      expect(find.text('Booked'), findsOneWidget);
      expect(find.text('Booking sent'), findsNothing);
      expect(find.textContaining('has to accept'), findsNothing);
    });

    testPhone('the tick is still at once with motion turned off', (t) async {
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await _book(t, _app());
      await _toDetails(t);
      await _ask(t);
      final tick = t.widget<TweenAnimationBuilder<double>>(
        find.descendant(
          of: find.byType(BookingSentCard),
          matching: find.byType(TweenAnimationBuilder<double>),
        ),
      );
      expect((tick.tween.begin, tick.duration), (1.0, Duration.zero));
    });

    testPhone('several lessons open Lessons', (t) async {
      final app = await _book(
        t,
        _app(
          reply: (o) => o.method == 'POST' && o.path == _booking
              ? jsonReply(200, {
                  ..._sent(several: true),
                  'sent': {'title': '2 bookings sent', 'line': 'A line.'},
                })
              : null,
        ),
      );
      await _toDetails(t, ['7:00 am', '5:00 pm']);
      await _ask(t);
      expect(_path(app), Routes.studentLessons);
      expect(find.text('2 bookings sent'), findsOneWidget);
    });

    testPhone("weekly requests only open the first one's page", (t) async {
      final app = await _book(
        t,
        _app(
          reply: (o) => o.method == 'POST' && o.path == _booking
              ? jsonReply(200, {
                  ..._sent(several: true),
                  'lesson_ids': <String>[],
                  'weekly_request_ids': ['w1', 'w2'],
                })
              : null,
        ),
      );
      await _toDetails(t, ['7:00 am', '5:00 pm']);
      await _ask(t);
      expect(_path(app), Routes.studentWeeklyRequest('w1'));
      expect(find.byType(BookingSentCard), findsOneWidget);
      // Said as it appears, with the title alone as the heading.
      final h = t.ensureSemantics();
      await t.pump();
      expect(
        t.getSemantics(find.text('Booking sent')),
        isSemantics(label: 'Booking sent', isHeader: true, isLiveRegion: true),
      );
      h.dispose();
    });

    testPhone('lessons and weekly requests together open Lessons', (t) async {
      final app = await _book(
        t,
        _app(
          reply: (o) => o.method == 'POST' && o.path == _booking
              ? jsonReply(200, {
                  ..._sent(several: true),
                  'weekly_request_ids': ['w1'],
                })
              : null,
        ),
      );
      await _toDetails(t, ['7:00 am', '5:00 pm']);
      await _ask(t);
      expect(_path(app), Routes.studentLessons);
    });

    testPhone('a hold the bank wants approved opens its approval screen', (
      t,
    ) async {
      final sharing = _FakeSharing();
      const url = 'https://hicoach.app/account/pay/$_lessonId';
      final app = await _book(
        t,
        _app(
          sharing: sharing,
          reply: (o) => o.method == 'POST' && o.path == _booking
              ? jsonReply(
                  200,
                  _sent(
                    approve: {
                      'lesson_id': _lessonId,
                      'line': 'Your bank wants you to approve the S\$80 hold.',
                      'web_url': url,
                    },
                  ),
                )
              : null,
        ),
      );
      await _toDetails(t);
      final told = browserHistory(t);
      await _ask(t);
      expect(_path(app), Routes.studentLessonPayment(_lessonId));
      expect(told.single.$2, isTrue, reason: "takes the form's place");
      expect(sharing.opened, isEmpty);
      // Back from it, the lesson's page.
      app.container.read(routerProvider).pop();
      await t.pumpAndSettle();
      expect(_path(app), Routes.studentLesson(_lessonId));
    });

    testPhone('a hold that is someone else\'s to approve (no page) says its '
        'line and opens no approval screen', (t) async {
      final sharing = _FakeSharing();
      const line = "Lisa's bank wants Lisa to approve the payment.";
      final app = await _book(
        t,
        _app(
          sharing: sharing,
          reply: (o) => o.method == 'POST' && o.path == _booking
              ? jsonReply(
                  200,
                  _sent(
                    approve: {
                      'lesson_id': _lessonId,
                      'line': line,
                      'web_url': null,
                    },
                  ),
                )
              : null,
        ),
      );
      await _toDetails(t);
      await _ask(t);
      expect(_path(app), Routes.studentLesson(_lessonId));
      expect(sharing.opened, isEmpty);
      expect(find.textContaining(line), findsOneWidget);
      expect(
        app.adapter.requests.where((r) => r.path.contains('/payments/')),
        isEmpty,
      );
    });

    testPhone('a start gone meanwhile: said on the times, read again', (
      t,
    ) async {
      final app = await _book(
        t,
        _app(
          reply: (o) => o.method == 'POST' && o.path == _booking
              ? errorReply(422, 'slot_not_offered')
              : null,
        ),
      );
      await _toDetails(t);
      await _ask(t);
      expect(find.text('test message for slot_not_offered'), findsOneWidget);
      expect(find.text('Morning'), findsOneWidget);
      expect(find.words('Sun 13 Dec, 7:00 am'), findsNothing);
      expect(_requests(app, 'GET', _booking), hasLength(2));
    });

    for (final (another, words) in [
      ('start', '5:00 pm'),
      ('length', '1 h 30 min'),
    ]) {
      testPhone('what was said of the gone start goes with another $another', (
        t,
      ) async {
        await _book(
          t,
          _app(
            reply: (o) => o.method == 'POST' && o.path == _booking
                ? errorReply(422, 'slot_not_offered')
                : null,
          ),
        );
        await _toDetails(t);
        await _ask(t);
        expect(find.text('test message for slot_not_offered'), findsOneWidget);
        await _tapText(t, words);
        expect(find.text('test message for slot_not_offered'), findsNothing);
      });
    }

    testPhone("a declined lesson's button opens the times near it, and a gone "
        'start asks for others near that one', (t) async {
      const wanted = '2026-12-13T17:30:00+08:00';
      const address =
          '/my/coaches/daniel-reyes/book?length=60'
          '&wanted=2026-12-13T17%3A30%3A00%2B08%3A00';
      final near = {
        ..._start('5:00 pm', '17:00', '18:00'),
        'label': 'Sun 13 Dec, 5:00 pm',
      };
      final app = _app(
        screen: _screen(
          changes: {
            'suggested': {
              'label': 'Suggested',
              'starts': [near],
            },
          },
        ),
        reply: (o) => switch ((o.method, o.path)) {
          ('GET', '/api/v1/student/lessons/$_lessonId') => jsonReply(200, {
            ..._example('lesson'),
            'other_times': {'label': 'Pick another time', 'address': address},
          }),
          ('POST', _booking) => errorReply(422, 'slot_not_offered'),
          _ => null,
        },
      );
      await app.pump(t);
      app.container.read(routerProvider).go('/my/lessons/$_lessonId');
      await t.pumpAndSettle();
      await _tap(t, find.widgetWithText(FilledButton, 'Pick another time'));

      final asked = _requests(app, 'GET', _booking).single.queryParameters;
      expect(asked['length'], '60');
      expect(asked['wanted[]'], [wanted]);
      expect(
        t.getTopLeft(find.text('Suggested')).dy,
        lessThan(t.getTopLeft(find.text('Morning')).dy),
      );
      // The suggested start and the same one on its day are one pick.
      await _tapText(t, 'Sun 13 Dec, 5:00 pm');
      expect(find.text('Chosen'), findsNWidgets(2));
      await _tap(t, find.widgetWithText(FilledButton, 'Next'));
      await _ask(t);
      expect(_lastBody(app)['times'], [near['starts_at']]);
      expect(_requests(app, 'GET', _booking).last.queryParameters['wanted[]'], [
        near['starts_at'],
      ]);
      expect(find.text('Chosen'), findsNothing);
    });

    for (final code in ['child_name', 'child_birth_year']) {
      testPhone('$code: said under the new child', (t) async {
        await _book(
          t,
          _app(
            reply: (o) => o.method == 'POST' && o.path == _booking
                ? errorReply(422, code)
                : null,
          ),
        );
        await _toDetails(t);
        await _tapText(t, 'A new child');
        await _ask(t);
        final message = find.text('test message for $code');
        expect(message, findsOneWidget);
        expect(
          t.getTopLeft(message).dy,
          lessThan(t.getTopLeft(find.text('Repeat every week')).dy),
        );
      });
    }

    for (final code in [
      'place_pick',
      'detail_needs_place',
      'place_not_found',
      'places_unavailable',
      'link_distance_unmeasured',
      'book_charge_changed',
    ]) {
      testPhone('$code: the place row opens and says it there', (t) async {
        await _book(
          t,
          _app(
            reply: (o) => o.method == 'POST' && o.path == _booking
                ? errorReply(422, code)
                : null,
          ),
        );
        await _toDetails(t);
        await _ask(t);
        expect(find.text('Where?'), findsOneWidget);
        expect(find.text('test message for $code'), findsOneWidget);
      });
    }

    testPhone('a lesson to pay for: the message, and "Your card" opens in the '
        'app', (t) async {
      final sharing = _FakeSharing();
      final app = await _book(
        t,
        _app(
          sharing: sharing,
          reply: (o) => o.method == 'POST' && o.path == _booking
              ? jsonReply(409, {
                  'error': {
                    'code': 'payment_owed',
                    'message': "A lesson you've had isn't paid for yet.",
                    'web_url': _cardUrl,
                  },
                })
              : null,
        ),
      );
      await _toDetails(t);
      await _ask(t);
      expect(_path(app), Routes.studentCard);
      expect(sharing.opened, isEmpty);

      // Back after paying, the message is still there to send again.
      app.container.read(routerProvider).pop();
      await t.pumpAndSettle();
      expect(_path(app), Routes.studentBook('daniel-reyes'));
      expect(
        find.text("A lesson you've had isn't paid for yet."),
        findsOneWidget,
      );
    });

    // Joshua, 22 Dec 2026: "Pick time first".
    group('no card yet:', () {
      const next =
          'You add a card next. Nothing is taken when you add your card.';
      const asking = 'Add a card and your booking goes to Daniel.';
      const creditFirst =
          'Lessons are paid by card, after any credit you have with Daniel.';
      const time = 'Sun 13 Dec, 7:00 to 8:00 am';
      const steps = ['Pick a time', 'Add a card', 'Book'];

      /// Lisa with no card: sending is refused until the card is saved.
      TestApp noCard(FakeCardForm form, {bool thenFails = false}) {
        var saved = false;
        final card = {
          ..._example('card'),
          'owed': null,
          'card': null,
          'none_line': 'Lessons are paid by card.',
          'add_button': 'Add a card',
        };
        return _app(
          cardForm: form,
          screen: _screen(changes: {'card_line': next, 'steps': steps}),
          reply: (o) {
            switch ((o.method, o.path)) {
              case ('GET', '/api/v1/student/card'):
                return jsonReply(200, card);
              case ('POST', '/api/v1/student/card/setup'):
                return jsonReply(200, _example('card_setup'));
              case ('POST', '/api/v1/student/card'):
                saved = true;
                return jsonReply(200, card);
              case (_, '$_booking/details') when !saved:
                return jsonReply(200, {
                  ..._details(),
                  'card_line': next,
                  'steps': steps,
                });
              case ('POST', _booking) when !saved:
                return jsonReply(409, {
                  'error': {
                    'code': 'card_needed',
                    'message': 'Add a card before you book.',
                    'web_url': _cardUrl,
                    'asking': {
                      'steps': steps,
                      'line': asking,
                      'none_line': creditFirst,
                      'times': [time],
                      'money_line': _held,
                      'shown_cents': 9000,
                    },
                  },
                });
              case ('POST', _booking) when thenFails:
                return errorReply(500, 'server_error');
              default:
                return null;
            }
          },
        );
      }

      testPhone('a card saved on "Your card" sends the same request', (
        t,
      ) async {
        final app = await _book(t, noCard(FakeCardForm()));
        await _toDetails(t);
        expect(find.text(next), findsOneWidget);
        await _ask(t);
        expect(_path(app), Routes.studentCard);
        for (final words in [asking, creditFirst, time, _held]) {
          expect(find.text(words), findsOneWidget);
        }
        expect(find.text('Lessons are paid by card.'), findsNothing);
        expect(_steps(t), [
          'Pick a time, done',
          'Add a card, current step',
          'Book',
        ]);
        final told = browserHistory(t);
        await _tap(t, find.widgetWithText(FilledButton, 'Add a card'));
        expect(_path(app), Routes.studentLesson(_lessonId));
        expect(told.where((move) => !move.$2), isEmpty);
        expect(_steps(t), [for (final s in steps) '$s, done']);
        final sent = _requests(app, 'POST', _booking);
        expect(sent, hasLength(2));
        // The amount is what "Your card" said is held.
        expect(sent.first.data, containsPair('shown_cents', 8000));
        expect(sent.last.data, {
          ...sent.first.data as Map,
          'shown_cents': 9000,
        });
      });

      testPhone('a send that fails after the card is saved: the details count '
          'the card as done', (t) async {
        final app = await _book(t, noCard(FakeCardForm(), thenFails: true));
        await _toDetails(t);
        await _ask(t);
        await _tap(t, find.widgetWithText(FilledButton, 'Add a card'));
        expect(_path(app), Routes.studentBook('daniel-reyes'));
        expect(find.text('test message for server_error'), findsOneWidget);
        expect(find.text(next), findsNothing);
        expect(_steps(t), [
          'Pick a time, done',
          'Add a card, done',
          'Book, current step',
        ]);
      });

      testPhone('with credit, the details say whether a card comes next', (
        t,
      ) async {
        // The screen, before a time is picked, asks for none.
        Map<String, Object?> request(List<String> steps, String? line) => {
          ..._details(),
          'steps': steps,
          'card_line': line,
        };
        var covered = false;
        final short = [steps.first, steps.last];
        await _book(
          t,
          _app(
            screen: _screen(changes: {'card_line': null, 'steps': short}),
            reply: (o) => o.path == '$_booking/details'
                ? jsonReply(
                    200,
                    covered ? request(short, null) : request(steps, next),
                  )
                : null,
          ),
        );
        await _toDetails(t);
        expect(find.text(next), findsOneWidget);
        expect(_steps(t), [
          'Pick a time, done',
          'Add a card, current step',
          'Book',
        ]);

        covered = true;
        await _tap(t, find.byType(Switch));
        expect(find.text(next), findsNothing);
        expect(_steps(t), ['Pick a time, done', 'Book, current step']);
      });

      testPhone('an older server says it only once for the screen', (t) async {
        await _book(
          t,
          _app(
            screen: _screen(changes: {'card_line': next, 'steps': steps}),
            details: _details()
              ..remove('card_line')
              ..remove('steps'),
          ),
        );
        await _toDetails(t);
        expect(find.words(_details()['line'] as String), findsOneWidget);
        expect(find.text(next), findsOneWidget);
        expect(_steps(t), [
          'Pick a time, done',
          'Add a card, current step',
          'Book',
        ]);
      });

      testPhone('leaving without a card sends nothing and keeps the booking', (
        t,
      ) async {
        final app = await _book(
          t,
          noCard(FakeCardForm(end: CardFormEnd.closed)),
        );
        await _toDetails(t);
        await _ask(t);
        await _tap(t, find.widgetWithText(FilledButton, 'Add a card'));
        expect(_path(app), Routes.studentCard);
        app.container.read(routerProvider).pop();
        await t.pumpAndSettle();
        expect(_path(app), Routes.studentBook('daniel-reyes'));
        expect(find.text('Add a card before you book.'), findsOneWidget);
        // Nothing was declined, so there is no card to change.
        expect(find.text('Change your card'), findsNothing);
        expect(_requests(app, 'POST', _booking), hasLength(1));
      });
    });

    testPhone('a declined card: "Change your card" opens Your card, and a card '
        'saved there comes straight back to the same booking', (t) async {
      var saved = false;
      final card = {..._example('card'), 'owed': null};
      final app = await _book(
        t,
        _app(
          cardForm: FakeCardForm(),
          reply: (o) {
            switch ((o.method, o.path)) {
              case ('GET', '/api/v1/student/card'):
                return jsonReply(200, card);
              case ('POST', '/api/v1/student/card/setup'):
                return jsonReply(200, _example('card_setup'));
              case ('POST', '/api/v1/student/card'):
                saved = true;
                return jsonReply(200, card);
              case ('POST', _booking) when !saved:
                return jsonReply(409, {
                  'error': {
                    'code': 'card_declined',
                    'message': 'Your card was declined.',
                    'web_url': _cardUrl,
                  },
                });
              default:
                return null;
            }
          },
        ),
      );
      await _toDetails(t);
      await _tapText(t, 'Title and note');
      await typeIn(t, 'Note for Daniel', 'Backhand');
      await t.pumpAndSettle();
      await _ask(t);
      expect(_path(app), Routes.studentBook('daniel-reyes'));
      expect(find.text('Your card was declined.'), findsOneWidget);

      await _tap(t, find.widgetWithText(OutlinedButton, 'Change your card'));
      expect(_path(app), Routes.studentCard);
      await _tap(t, find.text('Use a different card'));
      expect(_path(app), Routes.studentBook('daniel-reyes'));
      expect(find.text('Your card was declined.'), findsNothing);
      // Booking stays the person's own tap.
      expect(_requests(app, 'POST', _booking), hasLength(1));

      await _ask(t);
      final sent = _requests(app, 'POST', _booking);
      expect(sent, hasLength(2));
      expect(sent.last.data, sent.first.data);
      expect(_path(app), Routes.studentLesson(_lessonId));
    });

    /// Declined at first, and refused for another reason when sent again.
    TestApp declined() {
      var sent = 0;
      return _app(
        cardForm: FakeCardForm(),
        reply: (o) => switch ((o.method, o.path)) {
          ('GET', '/api/v1/student/card') => jsonReply(200, _example('card')),
          ('POST', _booking) when sent++ == 0 => jsonReply(409, {
            'error': {
              'code': 'card_declined',
              'message': 'Your card was declined.',
              'web_url': _cardUrl,
            },
          }),
          ('POST', _booking) => errorReply(409, 'book_asked_already'),
          _ => null,
        },
      );
    }

    testPhone('back from "Change your card" with the same card, it is still '
        'the declined one', (t) async {
      final app = await _book(t, declined());
      await _toDetails(t);
      await _ask(t);
      await _tapText(t, 'Change your card');
      expect(_path(app), Routes.studentCard);
      app.container.read(routerProvider).pop();
      await t.pumpAndSettle();
      expect(find.text('Your card was declined.'), findsOneWidget);
      expect(find.text('Change your card'), findsOneWidget);
    });

    testPhone('"Change your card" goes when the next refusal is about '
        'something else', (t) async {
      await _book(t, declined());
      await _toDetails(t);
      await _ask(t);
      expect(find.text('Change your card'), findsOneWidget);
      await _ask(t);
      expect(find.text('test message for book_asked_already'), findsOneWidget);
      expect(find.text('Change your card'), findsNothing);
    });

    testPhone('while it is sent, Back and the choices wait for the answer', (
      t,
    ) async {
      final gate = Completer<void>();
      final app = await _book(
        t,
        _app(
          wait: (o) =>
              o.method == 'POST' && o.path == _booking ? gate.future : null,
          reply: (o) => o.method == 'POST' && o.path == _booking
              ? errorReply(409, 'book_asked_already')
              : null,
        ),
      );
      await _toDetails(t);
      await _tapText(t, 'Court booking');
      await t.tap(find.widgetWithText(FilledButton, 'Book now'));
      await t.pump();
      await t.tap(find.byTooltip('Back'), warnIfMissed: false);
      await t.binding.handlePopRoute();
      await t.pump();
      expect(find.text('Who is it for?'), findsOneWidget);
      await t.tap(find.text('Chloe'));
      await t.tap(find.text('Daniel books the court'));
      await t.pump();
      gate.complete();
      await t.pumpAndSettle();
      expect(find.text('test message for book_asked_already'), findsOneWidget);
      await _ask(t);
      // What was sent is what is still picked.
      final [first, second] = _requests(app, 'POST', _booking);
      expect(second.data, first.data);
    });

    testPhone('a double tap books once', (t) async {
      final app = await _book(t, _app());
      await _toDetails(t);
      final book = find.widgetWithText(FilledButton, 'Book now');
      await t.tap(book);
      await t.tap(book);
      await t.pumpAndSettle();
      expect(_requests(app, 'POST', _booking), hasLength(1));
    });

    testPhone('booked from a lesson on Lessons, Lessons is read again', (
      t,
    ) async {
      const lessons = '/api/v1/student/lessons';
      final app = _app();
      await app.pump(t);
      final router = app.container.read(routerProvider)
        ..go(Routes.studentLessons);
      await t.pumpAndSettle();
      unawaited(router.push(Routes.studentBook('daniel-reyes')));
      await t.pumpAndSettle();
      await _toDetails(t);
      final read = _requests(app, 'GET', lessons).length;
      await _ask(t);
      expect(_requests(app, 'GET', lessons).length, greaterThan(read));
    });

    testPhone('while it is sent, the button turns and says so', (t) async {
      final gate = Completer<void>();
      await _book(
        t,
        _app(
          wait: (o) =>
              o.method == 'POST' && o.path == _booking ? gate.future : null,
        ),
      );
      await _toDetails(t);
      await t.tap(find.widgetWithText(FilledButton, 'Book now'));
      await t.pump();
      final sending = find.widgetWithText(FilledButton, 'Sending your booking');
      expect(sending, findsOneWidget);
      expect(t.widget<FilledButton>(sending).onPressed, isNull);
      expect(
        find.descendant(
          of: sending,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      gate.complete();
      await t.pumpAndSettle();
    });

    testPhone('any other refusal is said above the button', (t) async {
      await _book(
        t,
        _app(
          reply: (o) => o.method == 'POST' && o.path == _booking
              ? errorReply(409, 'book_asked_already')
              : null,
        ),
      );
      await _toDetails(t);
      await _ask(t);
      expect(find.text('test message for book_asked_already'), findsOneWidget);
      expect(find.text('Who is it for?'), findsOneWidget);
    });

    testPhone('sent again after a dropped connection, it is the same request', (
      t,
    ) async {
      var drop = true;
      final app = await _book(
        t,
        _app(
          reply: (o) {
            if (o.method != 'POST' || o.path != _booking || !drop) return null;
            drop = false;
            return offline(o);
          },
        ),
      );
      await _toDetails(t);
      await _tapText(t, 'Chloe');
      await _tapText(t, 'Title and note');
      await typeIn(t, 'Note for Daniel', 'Backhand');
      await t.pumpAndSettle();
      await _ask(t);
      expect(
        find.text(
          'Could not reach HiCoach. Check your connection and try again.',
        ),
        findsOneWidget,
      );
      expect(_path(app), Routes.studentBook('daniel-reyes'));
      await _ask(t);
      final sends = _requests(app, 'POST', _booking);
      expect(sends, hasLength(2));
      expect(sends.last.data, sends.first.data);
      expect(_path(app), Routes.studentLesson(_lessonId));
    });
  });

  group('The custom time', () {
    testPhone('opens on the day shown and the length picked, with the '
        "API's answer", (t) async {
      final app = await _book(t, _app());
      await _tapText(t, '7:00 am');
      await _toCustom(t);
      expect(_requests(app, 'GET', _custom).single.queryParameters, {
        'day': '2026-12-13',
        'minutes': '60',
      });
      expect(find.text('Custom time'), findsOneWidget);
      expect(find.text('Tennis with Daniel, S\$80 an hour'), findsOneWidget);
      for (final word in [
        'Day',
        'Sun 13 Dec',
        'Starts',
        '6:00 am',
        'Ends',
        'An hour later',
        _free,
        'Span 2026-12-13 06:00 60',
        '1 h 15 min, S\$100',
      ]) {
        expect(find.text(word), findsOneWidget, reason: word);
      }
      expect(_nextOn(t), isTrue);
    });

    testPhone('a change of time asks again; taken holds Next', (t) async {
      final app = await _book(t, _app());
      await _toCustom(t);
      await _pickCustom(t, 'starts', '5:45 pm');
      expect(_requests(app, 'GET', _custom).last.queryParameters, {
        'day': '2026-12-13',
        'starts': '17:45',
        'minutes': '60',
      });
      expect(find.words(_clash), findsOneWidget);
      expect(find.text(_free), findsNothing);
      expect(find.text('5:45 pm'), findsOneWidget);
      expect(_nextOn(t), isFalse);
      await _pickCustom(t, 'minutes', '75 min later');
      expect(
        _requests(app, 'GET', _custom).last.queryParameters['minutes'],
        '75',
      );
      await _pickCustom(t, 'starts', '7:00 am');
      expect(find.text(_free), findsOneWidget);
      expect(_nextOn(t), isTrue);
    });

    for (final (day, line) in [('Sat 12 Dec', _soon), ('Sat 9 Jan', _far)]) {
      testPhone('$day: "$line", and Next held', (t) async {
        await _book(t, _app());
        await _toCustom(t);
        await _pickCustom(t, 'day', day);
        expect(find.text(line), findsOneWidget);
        expect(_nextOn(t), isFalse);
      });
    }

    testPhone('a late answer to an older question is dropped', (t) async {
      final slow = Completer<void>();
      await _book(
        t,
        _app(
          wait: (o) =>
              o.path == _custom && o.queryParameters['starts'] == '07:00'
              ? slow.future
              : null,
        ),
      );
      await _toCustom(t);
      await _pickCustom(t, 'starts', '7:00 am');
      // Asked, not answered yet: Next waits.
      expect(_nextOn(t), isFalse);
      await _pickCustom(t, 'starts', '5:45 pm');
      expect(find.words(_clash), findsOneWidget);
      slow.complete();
      await t.pumpAndSettle();
      expect(find.words(_clash), findsOneWidget);
      expect(find.text(_free), findsNothing);
      expect(find.text('5:45 pm'), findsOneWidget);
      expect(_nextOn(t), isFalse);
    });

    testPhone('two rows changed before the first is answered: both are asked '
        'for', (t) async {
      final slow = Completer<void>();
      final app = await _book(
        t,
        _app(
          wait: (o) =>
              o.path == _custom && o.queryParameters.containsKey('starts')
              ? slow.future
              : null,
        ),
      );
      await _toCustom(t);
      await _pickCustom(t, 'starts', '7:00 am');
      await _pickCustom(t, 'minutes', '75 min later');
      expect(_requests(app, 'GET', _custom).last.queryParameters, {
        'day': '2026-12-13',
        'starts': '07:00',
        'minutes': '75',
      });
      slow.complete();
      await t.pumpAndSettle();
      expect(find.text('Span 2026-12-13 07:00 75'), findsOneWidget);
    });

    testPhone('a late failure of an older question is dropped', (t) async {
      final slow = Completer<void>();
      bool older(RequestOptions o) =>
          o.path == _custom && o.queryParameters['starts'] == '07:00';
      await _book(
        t,
        _app(
          wait: (o) => older(o) ? slow.future : null,
          reply: (o) => older(o) ? offline(o) : null,
        ),
      );
      await _toCustom(t);
      await _pickCustom(t, 'starts', '7:00 am');
      await _pickCustom(t, 'day', 'Wed 16 Dec');
      await _pickCustom(t, 'starts', '5:45 pm');
      slow.complete();
      await t.pumpAndSettle();
      expect(find.words(_clash), findsOneWidget);
      expect(find.text("Couldn't check this time."), findsNothing);
    });

    testPhone('opened again, it does not show the time before while it loads', (
      t,
    ) async {
      final slow = Completer<void>();
      var again = false;
      await _book(
        t,
        _app(wait: (o) => again && o.path == _custom ? slow.future : null),
      );
      await _toCustom(t);
      expect(find.text('Span 2026-12-13 06:00 60'), findsOneWidget);
      await _tap(t, find.byTooltip('Back'));
      await _tap(t, find.text('14'));
      again = true;
      await t.tap(find.text('Set a custom time'));
      await t.pump();
      expect(find.text('Span 2026-12-13 06:00 60'), findsNothing);
      slow.complete();
      await t.pumpAndSettle();
      expect(find.text('Span 2026-12-14 06:00 60'), findsOneWidget);
    });

    testPhone('pulled down, the time is asked about again', (t) async {
      final slow = Completer<void>();
      var gone = false;
      await _book(
        t,
        _app(
          wait: (o) => gone && o.path == _custom ? slow.future : null,
          reply: (o) => gone && o.path == _custom
              ? jsonReply(200, {
                  ..._customAnswer(o.queryParameters),
                  'free': false,
                  'said_line': 'Daniel is away then.',
                })
              : null,
        ),
      );
      await _toCustom(t);
      gone = true;
      await t.fling(find.text('Starts'), const Offset(0, 1200), 1500);
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      // Asked, not answered yet: Next waits.
      expect(find.text(_free), findsOneWidget);
      expect(_nextOn(t), isFalse);
      slow.complete();
      await t.pumpAndSettle();
      expect(find.text('Daniel is away then.'), findsOneWidget);
      expect(_nextOn(t), isFalse);
      expect(
        t
            .getSemantics(find.text('Daniel is away then.'))
            .flagsCollection
            .isLiveRegion,
        isTrue,
        reason: 'a screen reader reads the answer out',
      );
    });

    testPhone('Next opens the details for that one time, never weekly', (
      t,
    ) async {
      final app = await _book(t, _app());
      await _tapText(t, '7:00 am');
      await _toCustom(t);
      await _tap(t, find.widgetWithText(FilledButton, 'Next'));
      final asked = _requests(app, 'GET', '$_booking/details').single;
      expect(asked.queryParameters, {
        'day': '2026-12-13',
        'starts': '06:00',
        'minutes': '60',
      });
      expect(find.words('Wed 16 Dec, 7:00 am'), findsOneWidget);
      expect(find.text(_held), findsOneWidget);
      expect(find.text('Who is it for?'), findsOneWidget);
      expect(find.text('Repeat every week'), findsNothing);
      await _ask(t);
      expect(_lastBody(app), {
        'day': '2026-12-13',
        'starts': '06:00',
        'minutes': '60',
        'learner_id': '',
        'shown_cents': 8000,
        'shown': 'hours24-part',
      });
      expect(_path(app), Routes.studentLesson(_lessonId));
    });

    testPhone('a weekly switch left on for the starts is not sent with it', (
      t,
    ) async {
      final app = await _book(t, _app());
      await _toDetails(t);
      await _tapText(t, 'Repeat every week');
      await _tap(t, find.byTooltip('Back'));
      await _toCustom(t);
      await _tap(t, find.widgetWithText(FilledButton, 'Next'));
      expect(
        _requests(app, 'GET', '$_booking/details').last.queryParameters,
        isNot(contains('repeat')),
      );
      await _ask(t);
      expect(_lastBody(app), isNot(contains('repeat')));
      expect(_lastBody(app), isNot(contains('times')));
    });

    testPhone('Back: the details to the time still set, then the times with '
        'the starts still picked', (t) async {
      await _book(t, _app());
      await _tapText(t, '7:00 am');
      await _toCustom(t);
      await _pickCustom(t, 'starts', '7:00 am');
      await _tap(t, find.widgetWithText(FilledButton, 'Next'));
      await _tap(t, find.byTooltip('Back'));
      expect(find.text('Custom time'), findsOneWidget);
      expect(find.text('7:00 am'), findsOneWidget);
      expect(find.text(_free), findsOneWidget);
      await _tap(t, find.byTooltip('Back'));
      expect(find.text('Morning'), findsOneWidget);
      expect(find.words('Sun 13 Dec, 7:00 am'), findsOneWidget);
    });

    testPhone('sent again after a dropped connection, the same body', (
      t,
    ) async {
      var drop = true;
      final app = await _book(
        t,
        _app(
          reply: (o) {
            if (o.method != 'POST' || o.path != _booking || !drop) return null;
            drop = false;
            return offline(o);
          },
        ),
      );
      await _toCustom(t);
      await _tap(t, find.widgetWithText(FilledButton, 'Next'));
      await _tapText(t, 'Chloe');
      await _ask(t);
      expect(
        find.text(
          'Could not reach HiCoach. Check your connection and try again.',
        ),
        findsOneWidget,
      );
      await _ask(t);
      final sends = _requests(app, 'POST', _booking);
      expect(sends, hasLength(2));
      expect(sends.last.data, sends.first.data);
      expect(sends.first.data, containsPair('starts', '06:00'));
    });

    testPhone('switched off meanwhile: said on the times, which are read '
        'again without the button', (t) async {
      var off = false;
      final app = await _book(
        t,
        _app(
          reply: (o) => switch ((o.method, o.path)) {
            ('GET', _custom) when off => errorReply(409, 'book_custom_off'),
            ('GET', _booking) when off => jsonReply(
              200,
              _screen(changes: {'custom_label': null}),
            ),
            _ => null,
          },
        ),
      );
      await _tapText(t, '7:00 am');
      await _toCustom(t);
      off = true;
      await _pickCustom(t, 'starts', '7:00 am');
      expect(find.text('test message for book_custom_off'), findsOneWidget);
      expect(find.text('Morning'), findsOneWidget);
      expect(find.text('Set a custom time'), findsNothing);
      expect(_requests(app, 'GET', _booking), hasLength(2));
    });

    testPhone('switched off when sending: said on the times', (t) async {
      final app = await _book(
        t,
        _app(
          reply: (o) => o.method == 'POST' && o.path == _booking
              ? errorReply(409, 'book_custom_off')
              : null,
        ),
      );
      await _toCustom(t);
      await _tap(t, find.widgetWithText(FilledButton, 'Next'));
      await _ask(t);
      expect(find.text('test message for book_custom_off'), findsOneWidget);
      expect(find.text('Morning'), findsOneWidget);
      // A start can be booked in its place.
      await _tapText(t, '7:00 am');
      expect(_nextOn(t), isTrue);
      await _tap(t, find.widgetWithText(FilledButton, 'Next'));
      await _ask(t);
      expect(_lastBody(app)['times'], ['2026-12-13T07:00:00+08:00']);
    });

    for (final code in ['slot_not_offered', 'book_custom_time']) {
      testPhone('$code when sending: said on the custom time, asked again', (
        t,
      ) async {
        final app = await _book(
          t,
          _app(
            reply: (o) => o.method == 'POST' && o.path == _booking
                ? errorReply(422, code)
                : null,
          ),
        );
        await _toCustom(t);
        await _tap(t, find.widgetWithText(FilledButton, 'Next'));
        await _ask(t);
        expect(find.text('test message for $code'), findsOneWidget);
        expect(find.text('Starts'), findsOneWidget);
        expect(
          _requests(app, 'GET', _custom).last.queryParameters['starts'],
          '06:00',
        );
        await _pickCustom(t, 'starts', '7:00 am');
        expect(find.text('test message for $code'), findsNothing);
      });
    }

    testPhone('loading, then failed with a way to try again', (t) async {
      var fail = true;
      final gate = Completer<void>();
      await _book(
        t,
        _app(
          wait: (o) =>
              o.path == _custom && !gate.isCompleted ? gate.future : null,
          reply: (o) => o.path == _custom && fail ? offline(o) : null,
        ),
      );
      await t.tap(find.text('Set a custom time'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.bySemanticsLabel('Loading'), findsOneWidget);
      gate.complete();
      await t.pumpAndSettle();
      expect(
        find.text(
          'Could not reach HiCoach. Check your connection and try again.',
        ),
        findsOneWidget,
      );
      fail = false;
      await _tapText(t, 'Try again');
      expect(find.text(_free), findsOneWidget);
    });

    testPhone("a change that couldn't be checked holds Next, with Try "
        'again', (t) async {
      var fail = false;
      await _book(
        t,
        _app(reply: (o) => o.path == _custom && fail ? offline(o) : null),
      );
      await _toCustom(t);
      fail = true;
      await _pickCustom(t, 'starts', '7:00 am');
      expect(find.text("Couldn't check this time."), findsOneWidget);
      expect(_nextOn(t), isFalse);
      fail = false;
      await _tapText(t, 'Try again');
      expect(find.text(_free), findsOneWidget);
      expect(_nextOn(t), isTrue);
    });
  });

  group("The coach's badge, tags and video", () {
    const badge = 'Verified Coach';
    const line =
        "HiCoach has checked this coach's ID and coaching certificate.";
    const watch = "Watch Daniel's video";

    Map<String, dynamic> coach(Map<String, dynamic> changes) {
      final screen = _screen();
      return {
        ...screen,
        'coach': {...screen['coach'] as Map<String, dynamic>, ...changes},
      };
    }

    const without = {
      'video_url': null,
      'video_label': null,
      'verified': false,
      'badge': null,
      'tags': <String>[],
    };

    test('the model reads them, and copes with a server without them', () {
      final full = BookingScreen.fromJson(_screen());
      expect(full.coachBadge?.label, badge);
      expect(full.coachBadge?.spoken, 'Verified coach');
      expect(full.coachBadge?.line, line);
      expect(full.coachTags, ['Balls provided', 'Kid-friendly']);
      expect(full.coachVideo?.label, watch);
      expect(full.coachVideo?.url, startsWith('https://storage.googleapis'));

      final none = BookingScreen.fromJson(coach(without));
      expect(none.coachBadge, isNull);
      expect(none.coachTags, isEmpty);
      expect(none.coachVideo, isNull);

      final older = _screen();
      (older['coach'] as Map).removeWhere((k, _) => without.containsKey(k));
      final old = BookingScreen.fromJson(older);
      expect(old.coachBadge, isNull);
      expect(old.coachTags, isEmpty);
      expect(old.coachVideo, isNull);
    });

    testPhone('under the price: the badge, its line on a tap, the tags and '
        'the video button', (t) async {
      await _book(t, _app());
      expect(find.text('Tennis · S\$80 an hour'), findsOneWidget);
      expect(find.text(badge), findsOneWidget);
      expect(find.text('Balls provided'), findsOneWidget);
      expect(find.text('Kid-friendly'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, watch), findsOneWidget);
      // In that order, as on hicoach.app.
      final price = t.getTopLeft(find.text('Tennis · S\$80 an hour')).dy;
      final seal = t.getTopLeft(find.text(badge)).dy;
      final tags = t.getTopLeft(find.text('Balls provided')).dy;
      expect(price < seal && seal < tags, isTrue);

      expect(find.text(line), findsNothing);
      await _tapText(t, badge);
      expect(find.text(line), findsOneWidget);
      await _tapText(t, badge);
      expect(find.text(line), findsNothing);
    });

    testPhone('what the coach wrote about themselves, after the times and '
        'before the reviews', (t) async {
      const about = 'Junior squads since 2012. I play on clay and hard courts.';
      await _book(t, _app());
      expect(find.text('About Daniel'), findsOneWidget);
      final words = t.getTopLeft(find.text(about)).dy;
      expect(
        words,
        greaterThan(t.getTopLeft(find.text('Set a custom time')).dy),
      );
      expect(words, lessThan(t.getTopLeft(find.text('Reviews')).dy));

      final none = BookingScreen.fromJson(
        coach({'about': null, 'about_heading': null}),
      );
      expect(none.coachAbout, isNull);
      final older = _screen();
      (older['coach'] as Map)
        ..remove('about')
        ..remove('about_heading');
      expect(BookingScreen.fromJson(older).coachAbout, isNull);
    });

    testPhone('how fast the coach replies, under the tags; nothing until the '
        'server can say', (t) async {
      await _book(t, _app());
      expect(
        t.getTopLeft(find.text('Usually replies within 1 hour')).dy,
        greaterThan(t.getTopLeft(find.text('Balls provided')).dy),
      );
      final none = BookingScreen.fromJson(coach({'reply_line': null}));
      expect(none.replyLine, isNull);
      final older = _screen();
      (older['coach'] as Map).remove('reply_line');
      expect(BookingScreen.fromJson(older).replyLine, isNull);
    });

    testPhone('a screen reader hears the badge with its line, as a 44px '
        'button', (t) async {
      final semantics = t.ensureSemantics();
      await _book(t, _app());
      final button = find.widgetWithText(TextButton, badge);
      expect(t.getSize(button).height, greaterThanOrEqualTo(44));
      final data = t.getSemantics(button).getSemanticsData();
      expect(data.label, 'Verified coach. $line');
      expect(data.flagsCollection.isButton, isTrue);
      final video = find.widgetWithText(OutlinedButton, watch);
      expect(t.getSize(video).height, greaterThanOrEqualTo(48));
      expect(t.getSemantics(video).getSemanticsData().label, contains(watch));
      semantics.dispose();
    });

    testPhone('an ID alone reads "ID checked", with the outline', (t) async {
      final idOnly = {
        ...without,
        'badge': {
          'label': 'ID checked',
          'spoken': 'ID checked',
          'line': "HiCoach has checked this coach's ID.",
          'seal': false,
        },
      };
      await _book(t, _app(screen: coach(idOnly)));
      expect(find.text('ID checked'), findsOneWidget);
      expect(t.widget<BadgeSeal>(find.byType(BadgeSeal)).filled, isFalse);
      await _tapText(t, 'ID checked');
      expect(find.text("HiCoach has checked this coach's ID."), findsOneWidget);
      expect(find.text(badge), findsNothing);
    });

    test('a badge from a server without "seal" is a verified one', () {
      final old = CoachBadge.fromJson({
        'label': badge,
        'spoken': 'Verified coach',
        'line': line,
      });
      expect(old.seal, isTrue);
    });

    testPhone('Message Daniel opens the chat, also while he takes no '
        'bookings; none from an older server', (t) async {
      final message = find.widgetWithText(OutlinedButton, 'Message Daniel');
      final app = await _book(
        t,
        _app(screen: {...coach({}), 'state': 'closed', 'state_line': 'Closed'}),
      );
      expect(t.getSize(message).height, greaterThanOrEqualTo(48));
      await _tap(t, message);
      expect(
        app.requestsTo('GET', '/api/v1/student/chats/daniel-reyes'),
        isNotEmpty,
      );

      final older = coach({});
      (older['coach'] as Map).remove('message_label');
      expect(BookingScreen.fromJson(older).messageLabel, isNull);
    });

    testPhone('a coach without them shows none of them', (t) async {
      await _book(t, _app(screen: coach(without)));
      expect(find.text('Book Daniel Reyes'), findsOneWidget);
      expect(find.text(badge), findsNothing);
      expect(find.text('Balls provided'), findsNothing);
      expect(find.text(watch), findsNothing);
    });

    testPhone('nothing of the video loads until its button is pressed; then '
        'it plays, pauses and goes back', (t) async {
      final made = <_FakeVideo>[];
      await _book(
        t,
        _app(
          video: (url) {
            final video = _FakeVideo(url);
            made.add(video);
            return video;
          },
        ),
      );
      expect(made, isEmpty);
      await _tap(t, find.widgetWithText(OutlinedButton, watch));
      expect(made.single.dataSource, startsWith('https://storage.googleapis'));
      expect(made.single.value.isInitialized, isTrue);
      expect(made.single.value.isPlaying, isTrue);

      await _tap(t, find.byTooltip('Pause'));
      expect(made.single.value.isPlaying, isFalse);
      await _tap(t, find.byTooltip('Play'));
      expect(made.single.value.isPlaying, isTrue);

      await _tap(t, find.byTooltip('Back'));
      expect(find.text('Book Daniel Reyes'), findsOneWidget);
      expect(made, hasLength(1));
    });

    testPhone('in the browser it opens paused on Play: a play() the browser '
        'refuses after the load is never made', (t) async {
      final made = <_FakeVideo>[];
      await _book(
        t,
        _app(
          web: true,
          video: (url) {
            final video = _FakeVideo(url)..tapped = false;
            made.add(video);
            return video;
          },
        ),
      );
      await _tap(t, find.widgetWithText(OutlinedButton, watch));
      expect(made.single.value.isInitialized, isTrue);
      expect(find.text(coachVideoFailed), findsNothing);
      expect(find.byTooltip('Play'), findsOneWidget);
      made.single.tapped = true;
      await _tap(t, find.byTooltip('Play'));
      expect(made.single.value.isPlaying, isTrue);
      expect(find.byTooltip('Pause'), findsOneWidget);
    });

    testPhone('buttons on Ink ring Emerald 400 on focus', (t) async {
      await _book(t, _app(video: (url) => _FakeVideo(url)));
      final c = HiCoachColors.brand;
      BorderSide? focused(ButtonStyle? style) =>
          style?.side?.resolve({WidgetState.focused});
      final band = t.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, watch),
      );
      expect(focused(band.style)?.color, c.emerald400);
      expect(band.style?.side?.resolve({})?.color, c.line);
      final seal = t.widget<TextButton>(find.widgetWithText(TextButton, badge));
      expect(focused(seal.style)?.color, c.emerald400);
      await _tap(t, find.widgetWithText(OutlinedButton, watch));
      for (final tip in ['Back', 'Pause']) {
        final button = t.widget<IconButton>(
          find.ancestor(
            of: find.byTooltip(tip),
            matching: find.byType(IconButton),
          ),
        );
        expect(focused(button.style)?.color, c.emerald400, reason: tip);
      }
    });

    testPhone("a video that doesn't load says so, with the way back", (
      t,
    ) async {
      await _book(t, _app(video: (url) => _FakeVideo(url, fails: true)));
      await _tap(t, find.widgetWithText(OutlinedButton, watch));
      expect(find.text(coachVideoFailed), findsOneWidget);
      expect(find.byTooltip('Pause'), findsNothing);
      await _tap(t, find.widgetWithText(OutlinedButton, 'Back'));
      expect(find.text('Book Daniel Reyes'), findsOneWidget);
    });

    testWidgets('they fit a small phone at 2x text', (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final app = _app(
        video: (url) => _FakeVideo(url, fails: true),
        screen: coach({
          'tags': [
            'Balls provided',
            'Kid-friendly',
            'Court provided',
            'Group lessons',
            'Court provided',
            'Court booking required',
          ],
        }),
      );
      await app.pump(t);
      await t.scrollUntilVisible(
        find.widgetWithText(FilledButton, 'Book'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await _tap(t, find.widgetWithText(FilledButton, 'Book'));
      await _tapText(t, badge);
      expect(find.text(line), findsOneWidget);
      expect(find.text('Court booking required'), findsOneWidget);
      expect(t.takeException(), isNull);
      await _tap(t, find.widgetWithText(OutlinedButton, watch));
      expect(find.text(coachVideoFailed), findsOneWidget);
      expect(t.takeException(), isNull);
      // At the largest an iPhone has, the way back is scrolled to.
      t.platformDispatcher.textScaleFactorTestValue = 3.1;
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await _tap(t, find.widgetWithText(OutlinedButton, 'Back'));
      expect(find.text(coachVideoFailed), findsNothing);
    });
  });

  testWidgets("the credit left is under the coach's price", (t) async {
    const credit = '10 h of credit until 22 Dec 2027';
    await _book(
      t,
      _app(
        screen: _screen(
          changes: {
            'credit_lines': [credit],
          },
        ),
      ),
    );
    expect(
      t.getTopLeft(find.text(credit)).dy,
      greaterThan(t.getTopLeft(find.text('Tennis · S\$80 an hour')).dy),
    );
    // A server from before it sends none.
    final older = _screen()..remove('credit_lines');
    expect(BookingScreen.fromJson(older).creditLines, isEmpty);
  });

  for (final scale in [1.3, 2.0]) {
    testWidgets('the times and the details fit a small phone at ${scale}x '
        'text', (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final app = _app();
      await app.pump(t);
      await t.scrollUntilVisible(
        find.widgetWithText(FilledButton, 'Book'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await _tap(t, find.widgetWithText(FilledButton, 'Book'));
      expect(t.takeException(), isNull);
      await t.scrollUntilVisible(
        find.text('5:00 pm'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await _tapText(t, '5:00 pm');
      await _tapText(t, '7:30 am');
      expect(t.takeException(), isNull);
      await _tap(t, find.widgetWithText(FilledButton, 'Next'));
      await t.scrollUntilVisible(
        find.text('Court booking'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await _tapText(t, 'Court booking');
      expect(t.takeException(), isNull);
      await _tap(t, find.byKey(const Key('booking-row-promo')));
      expect(t.takeException(), isNull);
      await _tapText(t, 'Place');
      await _tapText(t, 'A new child');
      expect(t.takeException(), isNull);
      await t.scrollUntilVisible(
        find.byTooltip('Back'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await _tap(t, find.byTooltip('Back'));
      await t.scrollUntilVisible(
        find.text('Set a custom time'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await _toCustom(t);
      expect(t.takeException(), isNull);
      await t.scrollUntilVisible(
        find.byKey(const Key('custom-row-starts')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await _pickCustom(t, 'starts', '5:45 pm');
      expect(find.words(_clash), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  group('The calendar card after a first booking', () {
    const googleTitle = 'Add your lessons to Google Calendar';
    const iphoneTitle = 'Add your lessons to your calendar';
    const line =
        "Your lessons go into a calendar called HiCoach, and the booking page "
        "shows when you're busy.";
    const connect = 'Connect Google Calendar';
    const choose = 'Choose a calendar';

    /// `calendar_offer` as Student::CalendarPage.app_offer writes it.
    Map<String, dynamic> offer({bool google = true}) => {
      'google': google,
      'title': google ? googleTitle : null,
      'line': google ? line : null,
      'button_label': google ? connect : null,
      'iphone': {'title': iphoneTitle, 'line': line, 'button_label': choose},
    };

    /// Sends a first booking that answers [sent] with [calendarOffer].
    Future<TestApp> firstBooking(
      WidgetTester t, {
      Object? calendarOffer,
      Map<String, dynamic>? sent,
      PhoneCalendar? iphone,
      bool web = false,
    }) async {
      final app = await _book(
        t,
        _app(
          iphone: iphone,
          web: web,
          reply: (o) => o.method == 'POST' && o.path == _booking
              ? jsonReply(200, {
                  ...sent ?? _sent(),
                  'calendar_offer': calendarOffer,
                })
              : null,
        ),
      );
      await _toDetails(t);
      await _ask(t);
      return app;
    }

    final card = find.byKey(const ValueKey('calendar-offer'));

    testPhone("Android: Google's words at the top of the lesson's page", (
      t,
    ) async {
      final app = await firstBooking(t, calendarOffer: offer());
      expect(_path(app), Routes.studentLesson(_lessonId));
      expect(find.text(googleTitle), findsOneWidget);
      expect(find.text(line), findsOneWidget);
      expect(find.widgetWithText(FilledButton, connect), findsOneWidget);
      expect(find.text(iphoneTitle), findsNothing);
      // Above everything the lesson's page says.
      expect(
        t.getTopLeft(card).dy,
        lessThan(t.getTopLeft(find.text('Place')).dy),
      );
    });

    testPhone("the browser: Google's words", (t) async {
      await firstBooking(t, calendarOffer: offer(), web: true);
      expect(find.text(googleTitle), findsOneWidget);
    });

    testPhone("an iPhone: the iPhone's words, also with Google on", (t) async {
      await firstBooking(
        t,
        calendarOffer: offer(),
        iphone: FakePhoneCalendar(),
      );
      expect(find.text(iphoneTitle), findsOneWidget);
      expect(find.widgetWithText(FilledButton, choose), findsOneWidget);
      expect(find.text(googleTitle), findsNothing);
      expect(find.text(connect), findsNothing);
    });

    testPhone("an iPhone with Google off: the iPhone's words", (t) async {
      await firstBooking(
        t,
        calendarOffer: offer(google: false),
        iphone: FakePhoneCalendar(),
      );
      expect(find.text(iphoneTitle), findsOneWidget);
    });

    testPhone('Google off, not an iPhone: no card', (t) async {
      final app = await firstBooking(
        t,
        calendarOffer: offer(google: false),
        web: true,
      );
      expect(_path(app), Routes.studentLesson(_lessonId));
      expect(find.text('Place'), findsOneWidget);
      expect(card, findsNothing);
    });

    testPhone('not offered (null): no card', (t) async {
      final app = await firstBooking(t, iphone: FakePhoneCalendar());
      expect(_path(app), Routes.studentLesson(_lessonId));
      expect(find.text('Place'), findsOneWidget);
      expect(card, findsNothing);
    });

    testPhone('the button opens the calendar screen; back, no card', (t) async {
      final app = await firstBooking(t, calendarOffer: offer());
      await _tap(t, find.widgetWithText(FilledButton, connect));
      expect(_path(app), Routes.studentCalendar);
      await _tap(t, find.byTooltip('Back'));
      expect(_path(app), Routes.studentLesson(_lessonId));
      expect(find.text('Place'), findsOneWidget);
      expect(card, findsNothing);
    });

    testPhone("leaving the lesson's page and opening it again: no card", (
      t,
    ) async {
      final app = await firstBooking(t, calendarOffer: offer());
      expect(card, findsOneWidget);
      await _tap(t, find.byTooltip('Back'));
      expect(_path(app), Routes.studentLessons);
      expect(card, findsNothing);
      app.container.read(routerProvider).push(Routes.studentLesson(_lessonId));
      await t.pumpAndSettle();
      expect(find.text('Place'), findsOneWidget);
      expect(card, findsNothing);
    });

    testPhone("weekly requests only: on the weekly request's page", (t) async {
      final app = await firstBooking(
        t,
        calendarOffer: offer(),
        sent: {
          ..._sent(several: true),
          'lesson_ids': <String>[],
          'weekly_request_ids': ['w1'],
        },
      );
      expect(_path(app), Routes.studentWeeklyRequest('w1'));
      expect(find.text(googleTitle), findsOneWidget);
    });

    testPhone('several lessons: at the top of Lessons, once', (t) async {
      final app = await firstBooking(
        t,
        calendarOffer: offer(),
        sent: _sent(several: true),
      );
      expect(_path(app), Routes.studentLessons);
      expect(find.text(googleTitle), findsOneWidget);
      await _tap(t, find.widgetWithText(FilledButton, connect));
      expect(_path(app), Routes.studentCalendar);
      await _tap(t, find.byTooltip('Back'));
      expect(_path(app), Routes.studentLessons);
      expect(card, findsNothing);
    });

    testPhone('several lessons: a lesson opened from Lessons and closed again '
        'leaves the card on Lessons; after the button it is gone', (t) async {
      final app = await firstBooking(
        t,
        calendarOffer: offer(),
        sent: _sent(several: true),
      );
      expect(card, findsOneWidget);
      await _tapText(t, "Chloe's backhand with Daniel");
      expect(_path(app), startsWith('/my/lessons/'));
      expect(card, findsNothing);
      await _tap(t, find.byTooltip('Back'));
      expect(_path(app), Routes.studentLessons);
      expect(card, findsOneWidget);
      await _tap(t, find.widgetWithText(FilledButton, connect));
      expect(_path(app), Routes.studentCalendar);
      await _tap(t, find.byTooltip('Back'));
      expect(_path(app), Routes.studentLessons);
      expect(card, findsNothing);
    });

    testPhone('a card still waiting is dropped when another person signs in', (
      t,
    ) async {
      final app = _app(
        reply: (o) => switch ((o.method, o.path)) {
          ('POST', '/api/v1/sessions') => jsonReply(201, {
            'token': 'tom-token',
            'user': {
              ...userJson(sides: ['student']),
              'id': 'u2',
              'name': 'Tom Lee',
            },
          }),
          ('DELETE', '/api/v1/session') => ResponseBody.fromString('', 204),
          _ => null,
        },
      );
      await app.pump(t);
      final iphoneWords = CalendarOffer.fromJson(offer()).iphone;
      app.container.read(afterBookingProvider.notifier).hold((
        at: Routes.studentLessons,
        sent: (title: 'Booking sent', line: '', steps: const []),
        offer: iphoneWords,
      ));
      final session = app.container.read(sessionControllerProvider.notifier);
      unawaited(session.signOut());
      await t.pumpAndSettle();
      unawaited(session.signInWithEmail('tom@example.com', 'a password'));
      await t.pumpAndSettle();
      expect(app.container.read(afterBookingProvider), isNull);
      final router = app.container.read(routerProvider);
      router.go(Routes.studentLessons);
      await t.pumpAndSettle();
      expect(find.text('Coming up'), findsOneWidget);
      expect(card, findsNothing);
      router.push(Routes.studentLesson(_lessonId));
      await t.pumpAndSettle();
      expect(find.text('Place'), findsOneWidget);
      expect(card, findsNothing);
    });

    testPhone('a 48px button with its label, and 2x text fits', (t) async {
      final semantics = t.ensureSemantics();
      await firstBooking(t, calendarOffer: offer());
      final button = find.widgetWithText(FilledButton, connect);
      expect(t.getSize(button).height, greaterThanOrEqualTo(48));
      final data = t.getSemantics(button).getSemanticsData();
      expect(data.label, connect);
      expect(data.flagsCollection.isButton, isTrue);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text(googleTitle), findsOneWidget);
      semantics.dispose();
    });
  });
}
