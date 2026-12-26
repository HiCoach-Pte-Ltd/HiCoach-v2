import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/core/widgets/hc_text_field.dart';
import 'package:hi_coach/features/student_side/agenda_card.dart';
import 'package:hi_coach/features/student_side/card_form.dart';
import 'package:hi_coach/features/student_side/student_page.dart'
    show openOnTheWebsite;
import 'package:material_ui/material_ui.dart';

import '../../app/student_screens_follow_test.dart' show awayAndBack;
import '../../support/button_look.dart';
import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../links/links_test.dart' show FakeSharing, tapText, typeIn;
import '../places/place_field_test.dart' show pause, placesReply;
import 'student_card_test.dart' show FakeCardForm;
import '../../support/find_words.dart';

// A lesson the coach sent (piece A7), on the API's example answer
// (docs/api/examples/student_lesson_link.json): Daniel sent Lisa a lesson for
// Chloe. The app says only the API's words.

/// What `errorReply` says of a refusal, here one that lands late.
const _late = 'test message for closed';
const _code = 'K7QM4-XP2RD';
const _path = '/api/v1/student/lesson_links/$_code';
const _homePath = '/api/v1/student/home';
const _lessonsPath = '/api/v1/student/lessons';
const _notice = 'You declined this lesson. Nothing is charged.';

Map<String, dynamic> _example(String name) =>
    readExample('student_$name')! as Map<String, dynamic>;

/// The example link with [changes].
Map<String, dynamic> _link([Map<String, dynamic> changes = const {}]) => {
  ..._example('lesson_link'),
  ...changes,
};

/// As it reads when this login can't answer it any more.
Map<String, dynamic> _closed(String title, List<String> lines) => _link({
  'title': title,
  'question': null,
  'lines': lines,
  'rows': <Object>[],
  'notes': <Object>[],
  'payment_line': null,
  'buttons': {'accept': null, 'decline': null, 'message': 'Message Daniel'},
  'accept': null,
  'decline': null,
});

const _accepted = 'Daniel has been told. See you on Wed 16 Dec, 8:00 am.';
const _cardLine =
    'Lessons are paid by card. Nothing is taken when you add your card.';
const _cardUrl =
    'https://hicoach.app/account/card?return_to=%2Fl%2FK7QM4-XP2RD';
const _approveLine =
    'Your bank wants you to approve this payment. Approve it, then '
    'confirm again.';
const _firstLesson = '00000000-0000-4000-8000-000000000701';
const _approveUrl =
    'https://hicoach.app/account/pay/$_firstLesson'
    '?return_to=%2Fl%2FK7QM4-XP2RD';
const _distanceHint =
    'Daniel adds a distance charge for a place 5 km or more away. You\'ll '
    'see the price before you accept.';

/// `accept` when nothing more is asked, as in the example.
Map<String, dynamic> get _acceptNone =>
    _example('lesson_link')['accept'] as Map<String, dynamic>;

/// A link to a new child, with the place left to Lisa: typed, or with
/// [search] picked from Google's suggestions ([picked] once one is, at
/// [price]).
Map<String, dynamic> _asking({
  bool search = false,
  bool picked = false,
  String price = 'S\$80',
}) => _link({
  'rows': [
    {'label': 'Price', 'value': price, 'maps_url': null},
  ],
  'accept': {
    ..._acceptNone,
    'name': {
      'label': "Your child's name",
      'hint': 'So Daniel knows who the lesson is for.',
      'value': null,
      'max_length': 80,
    },
    'birth_year': {
      'label': "Your child's birth year",
      'years': [2016, 2017, 2018],
    },
    'place': {
      'label': 'Where would you like the lesson?',
      'search': search,
      'hint': picked ? null : _distanceHint,
      'picked': picked
          ? {
              'name': 'Kallang Tennis Centre',
              'address': '52 Stadium Rd, Singapore',
            }
          : null,
      'type_hint': 'For example, Condo court, East Coast',
      'detail_label': 'Court or meeting point (optional)',
      'detail_max_length': 60,
      'place_path': '$_path/place',
    },
  },
});

/// What Accept sent.
Map<String, dynamic> _sent(TestApp app) =>
    (app.requestsTo('POST', '$_path/accept').single.data
        as Map<String, dynamic>?) ??
    {};

Map<String, dynamic> get _booked =>
    _closed('Your lesson is booked', [_accepted]);

Map<String, dynamic> get _declined => _closed('You declined this lesson', [
  'Nothing is charged. If another time suits you better, message Daniel.',
]);

/// Home without the link's card, as it reads once declined.
Map<String, dynamic> get _homeWithoutLink {
  final home = _example('home');
  return {
    ...home,
    'waiting_for_you': [
      for (final card in home['waiting_for_you'] as List)
        if (card['kind'] != 'lesson_link') card,
    ],
  };
}

/// The link's card on Lessons, as Home has it.
Map<String, dynamic> get _card => (_example('home')['waiting_for_you'] as List)
    .cast<Map<String, dynamic>>()
    .firstWhere((c) => c['kind'] == 'lesson_link');

/// Lisa's phone, signed in, with Daniel's lesson in "Waiting for you" on Home
/// and Lessons. [reply] answers first.
TestApp _app({
  ResponseBody? Function(RequestOptions)? reply,
  Sharing? sharing,
  CardForm? cardForm,
}) => TestApp(
  token: 'tok',
  overrides: [
    if (sharing != null) sharingProvider.overrideWithValue(sharing),
    if (cardForm != null) cardFormProvider.overrideWithValue(cardForm),
  ],
  reply: (o) =>
      reply?.call(o) ??
      switch (o.path) {
        '/api/v1/me' => jsonReply(200, {
          'user': userJson(sides: ['student']),
        }),
        _homePath => jsonReply(200, _example('home')),
        _lessonsPath => jsonReply(200, {
          'lessons': [_card],
        }),
        _path => jsonReply(200, _link()),
        _ => errorReply(404, 'not_found'),
      },
);

void testPhone(
  String name,
  Future<void> Function(WidgetTester t) body, {
  double width = 390,
}) => testWidgets(name, (t) async {
  t.view.physicalSize = Size(width, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await body(t);
});

/// Opens the page over Home, as its card does.
Future<TestApp> _open(WidgetTester t, TestApp app) async {
  await app.pump(t);
  app.container.read(routerProvider).push(Routes.studentLink(_code));
  await t.pumpAndSettle();
  return app;
}

String _at(TestApp app) => app.container.read(routerProvider).state.uri.path;

Finder get _accept => find.widgetWithText(FilledButton, 'Accept');

/// Decline on the page, and in the sheet that asks.
Finder get _decline => find.widgetWithText(OutlinedButton, 'Decline');

/// The card on Home or Lessons that says [line].
Finder _cardWith(String line) =>
    find.ancestor(of: find.text(line), matching: find.byType(AgendaCardView));

Future<void> _askToDecline(WidgetTester t) async {
  await t.tap(_decline);
  await t.pumpAndSettle();
}

/// Decline in the sheet, which is the last one on the screen.
Future<void> _confirmDecline(WidgetTester t) async {
  await t.tap(_decline.last);
  await t.pump();
}

Future<void> _pull(WidgetTester t) async {
  await t.fling(find.text('From Daniel'), const Offset(0, 900), 1500);
  await t.pumpAndSettle();
}

/// The page with Lisa's card screen behind it: a declined Accept, or with
/// [blockedUntilSaved] no Accept, until a card is saved there.
Future<TestApp> _openWithCard(
  WidgetTester t, {
  bool blockedUntilSaved = false,
}) {
  var saved = false;
  final card = {..._example('card'), 'owed': null};
  return _open(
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
          case ('GET', _path) when blockedUntilSaved && !saved:
            return jsonReply(
              200,
              _link({
                'accept': {
                  ..._acceptNone,
                  'blocked': {
                    'line': _cardLine,
                    'button': 'Add a card to accept',
                    'web_url': _cardUrl,
                  },
                },
              }),
            );
          case ('POST', '$_path/accept'):
            return saved
                ? jsonReply(200, {'notice': _accepted, 'lesson_link': _booked})
                : jsonReply(409, {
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
}

void main() {
  testPhone('shows what Daniel sent, in the API\'s words', (t) async {
    await _open(t, _app());
    for (final text in [
      'Wed 16 Dec, 8:00 am',
      "Chloe's serve with Daniel Reyes",
      'Accept this lesson?',
      'Others can still book this time until you accept.',
      '1 h',
      'Condo court, East Coast',
      'You book the court',
      'S\$80',
      'From Daniel',
      'Bring water.',
      'Message Daniel',
    ]) {
      expect(find.words(text), findsWidgets, reason: text);
    }
    expect(_accept, findsOneWidget);
    expect(_decline, findsOneWidget);
    // Side by side, as drawn.
    expect(t.getRect(_decline).top, t.getRect(_accept).top);
    expect(t.takeException(), isNull);
  });

  testPhone('says how it is paid when the API says it', (t) async {
    const line =
        'S\$80 is held on your card 6 days before the lesson. It is charged '
        'when the lesson ends.';
    await _open(
      t,
      _app(
        reply: (o) => o.path == _path
            ? jsonReply(200, _link({'payment_line': line}))
            : null,
      ),
    );
    expect(find.text(line), findsOneWidget);
  });

  testPhone('Message opens the app\'s chat', (t) async {
    final sharing = FakeSharing();
    final app = await _open(t, _app(sharing: sharing));
    await t.tap(find.text('Message Daniel'));
    await t.pumpAndSettle();
    expect(sharing.opened, isEmpty);
    expect(_at(app), Routes.studentChat('daniel-reyes'));
  });

  group('accepting', () {
    testPhone('with nothing asked, Accept sends once, says it once and '
        'shows the lesson booked', (t) async {
      final gate = Completer<void>();
      final app = await _open(
        t,
        _app(
          reply: (o) => o.method == 'POST' && o.path == '$_path/accept'
              ? jsonReply(200, {'notice': _accepted, 'lesson_link': _booked})
              : null,
        ),
      );
      app.adapter.hold = gate.future;
      final size = t.getSize(_accept);
      await t.tap(_accept);
      await t.pump();
      // On its way: a second tap sends nothing, and Decline waits too.
      await t.tap(_accept, warnIfMissed: false);
      await t.pump();
      expect(t.widget<FilledButton>(_accept).onPressed, isNull);
      expect(t.widget<OutlinedButton>(_decline).onPressed, isNull);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      // The spinner doesn't push the word onto a second line.
      expect(t.getSize(_accept), size);
      app.adapter.hold = null;
      gate.complete();
      await t.pumpAndSettle();

      expect(app.requestsTo('POST', '$_path/accept'), hasLength(1));
      expect(_sent(app), {
        'shown_cents': 8000,
        'shown': (_example('lesson_link')['accept'] as Map)['shown'],
      });
      // Said once, by the page, and not again in the bar at the bottom.
      expect(find.words(_accepted), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(
        t.getSemantics(find.words(_accepted)).flagsCollection.isLiveRegion,
        isTrue,
        reason: 'a screen reader reads the answer out',
      );
      expect(find.text('Your lesson is booked'), findsOneWidget);
      expect(find.text('Accept this lesson?'), findsNothing);
      expect(_at(app), Routes.studentLink(_code));
    });

    testPhone('a double tap accepts once', (t) async {
      final app = await _open(
        t,
        _app(
          reply: (o) => o.method == 'POST' && o.path == '$_path/accept'
              ? jsonReply(200, {'notice': _accepted, 'lesson_link': _booked})
              : null,
        ),
      );
      await t.tap(_accept);
      await t.tap(_accept);
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', '$_path/accept'), hasLength(1));
    });

    testPhone('asks for a new child and a typed place, and sends them', (
      t,
    ) async {
      final app = await _open(
        t,
        _app(
          reply: (o) => switch ((o.method, o.path)) {
            ('GET', _path) => jsonReply(200, _asking()),
            ('POST', '$_path/accept') => jsonReply(200, {
              'notice': _accepted,
              'lesson_link': _booked,
            }),
            _ => null,
          },
        ),
      );
      for (final text in [
        "Your child's name",
        'So Daniel knows who the lesson is for.',
        "Your child's birth year",
        'Where would you like the lesson?',
        'For example, Condo court, East Coast',
        'Court or meeting point (optional)',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      await typeIn(t, "Your child's name", 'Chloe');
      await tapText(t, 'Choose a year');
      await t.tap(find.text('2016').last);
      await t.pumpAndSettle();
      await typeIn(t, 'Where would you like the lesson?', 'Condo court');
      await typeIn(t, 'Court or meeting point (optional)', 'Court 2');
      await t.ensureVisible(_accept);
      await t.tap(_accept);
      await t.pumpAndSettle();
      expect(_sent(app), {
        'learner_name': 'Chloe',
        'birth_year': 2016,
        'location_name': 'Condo court',
        'location_detail': 'Court 2',
        'shown_cents': 8000,
        'shown': (_example('lesson_link')['accept'] as Map)['shown'],
        'shown_place': '',
      });
      expect(find.text('Your lesson is booked'), findsOneWidget);
    });

    testPhone('a place is picked from the search, and the price read again', (
      t,
    ) async {
      final app = await _open(
        t,
        _app(
          reply: (o) =>
              placesReply(o) ??
              switch ((o.method, o.path)) {
                ('GET', _path) => jsonReply(200, _asking(search: true)),
                ('POST', '$_path/place') => jsonReply(200, {
                  'lesson_link': _asking(
                    search: true,
                    picked: true,
                    price: 'S\$100',
                  ),
                }),
                ('POST', '$_path/accept') => jsonReply(200, {
                  'notice': _accepted,
                  'lesson_link': _booked,
                }),
                _ => null,
              },
        ),
      );
      expect(find.text(_distanceHint), findsOneWidget);
      await typeIn(t, 'Where would you like the lesson?', 'kall');
      await pause(t);
      await tapText(t, 'Kallang Tennis Centre');
      final picked =
          app.requestsTo('POST', '$_path/place').single.data
              as Map<String, dynamic>;
      expect(picked['ticket'], isNotEmpty);
      expect(picked['session'], isNotEmpty);
      expect(find.text('S\$100'), findsOneWidget);
      expect(find.text(_distanceHint), findsNothing);
      await typeIn(t, "Your child's name", 'Chloe');
      await tapText(t, 'Choose a year');
      await t.tap(find.text('2016').last);
      await t.pumpAndSettle();
      await t.ensureVisible(_accept);
      await t.tap(_accept);
      await t.pumpAndSettle();
      // The picked place is on the link already; nothing typed is sent.
      expect(_sent(app), {
        'learner_name': 'Chloe',
        'birth_year': 2016,
        'shown_cents': 8000,
        'shown': (_example('lesson_link')['accept'] as Map)['shown'],
        'shown_place': 'Kallang Tennis Centre',
      });
    });

    testPhone('Accept with no place asks for one; once it is picked, that line '
        'is gone', (t) async {
      const line = 'Pick the place from the suggestions.';
      await _open(
        t,
        _app(
          reply: (o) =>
              placesReply(o) ??
              switch ((o.method, o.path)) {
                ('GET', _path) => jsonReply(200, _asking(search: true)),
                ('POST', '$_path/place') => jsonReply(200, {
                  'lesson_link': _asking(search: true, picked: true),
                }),
                ('POST', '$_path/accept') => jsonReply(422, {
                  'error': {
                    'code': 'place_pick',
                    'message': line,
                    'details': <String, dynamic>{},
                  },
                }),
                _ => null,
              },
        ),
      );
      await t.ensureVisible(_accept);
      await t.tap(_accept);
      await t.pumpAndSettle();
      expect(find.text(line), findsOneWidget);
      await typeIn(t, 'Where would you like the lesson?', 'kall');
      await pause(t);
      await tapText(t, 'Kallang Tennis Centre');
      expect(find.text(line), findsNothing);
    });

    testPhone('a place typed and not picked: it is not sent, what stops it is '
        'said, and the words stay', (t) async {
      final app = await _open(
        t,
        _app(
          reply: (o) =>
              placesReply(o) ??
              switch ((o.method, o.path)) {
                ('GET', _path) => jsonReply(200, _asking(search: true)),
                ('POST', '$_path/accept') => errorReply(422, 'place_pick'),
                _ => null,
              },
        ),
      );
      await typeIn(t, 'Where would you like the lesson?', 'Bishan');
      await pause(t);
      await t.ensureVisible(_accept);
      await t.tap(_accept);
      await t.pumpAndSettle();
      expect(_sent(app), isNot(contains('location_name')));
      expect(find.text('test message for place_pick'), findsOneWidget);
      expect(find.text('Bishan'), findsOneWidget);
    });

    for (final (search, stage) in [
      (true, 'while the search works'),
      (false, 'before the search stopped working'),
    ]) {
      testPhone('a place picked $stage stays: its name and address, and Accept '
          'books it', (t) async {
        final app = await _open(
          t,
          _app(
            reply: (o) => switch ((o.method, o.path)) {
              ('GET', _path) => jsonReply(
                200,
                _asking(search: search, picked: true),
              ),
              ('POST', '$_path/accept') => jsonReply(200, {
                'notice': _accepted,
                'lesson_link': _booked,
              }),
              _ => null,
            },
          ),
        );
        expect(find.text('Kallang Tennis Centre'), findsOneWidget);
        expect(find.text('52 Stadium Rd, Singapore'), findsOneWidget);
        await t.ensureVisible(_accept);
        await t.tap(_accept);
        await t.pumpAndSettle();
        expect(app.requestsTo('POST', '$_path/accept'), hasLength(1));
        expect(_sent(app)['shown_place'], 'Kallang Tennis Centre');
        expect(_sent(app), isNot(contains('location_name')));
      });
    }

    testPhone('the name the coach gave is in the box, and is sent', (t) async {
      final page = _asking();
      final accept = page['accept'] as Map<String, dynamic>;
      final app = await _open(
        t,
        _app(
          reply: (o) => switch ((o.method, o.path)) {
            ('GET', _path) => jsonReply(200, {
              ...page,
              'accept': {
                ...accept,
                'name': {...accept['name'] as Map, 'value': 'Chloe Tan'},
              },
            }),
            ('POST', '$_path/accept') => jsonReply(200, {
              'notice': _accepted,
              'lesson_link': _booked,
            }),
            _ => null,
          },
        ),
      );
      expect(find.widgetWithText(TextField, 'Chloe Tan'), findsOneWidget);
      await t.ensureVisible(_accept);
      await t.tap(_accept);
      await t.pumpAndSettle();
      expect(_sent(app)['learner_name'], 'Chloe Tan');
    });

    testPhone('while Accept is on its way the boxes wait, and what was refused '
        'before is gone', (t) async {
      final gate = Completer<void>();
      final app = await _open(
        t,
        _app(
          reply: (o) => switch ((o.method, o.path)) {
            ('GET', _path) => jsonReply(200, _asking()),
            ('POST', '$_path/accept') => errorReply(422, 'child_birth_year'),
            _ => null,
          },
        ),
      );
      final refused = find.text('test message for child_birth_year');
      TextField name() => t.widget<TextField>(find.byType(TextField).first);
      await t.ensureVisible(_accept);
      await t.tap(_accept);
      await t.pumpAndSettle();
      expect(refused, findsOneWidget);
      expect(name().enabled, isTrue);
      app.adapter.hold = gate.future;
      await t.ensureVisible(_accept);
      await t.tap(_accept);
      await t.pump();
      expect(refused, findsNothing);
      expect(name().enabled, isFalse);
      app.adapter.hold = null;
      gate.complete();
      await t.pumpAndSettle();
      expect(refused, findsOneWidget);
      expect(name().enabled, isTrue);
    });

    testPhone(
      'a link that is gone when Accept is pressed: back to Lessons, which '
      'says so',
      (t) async {
        final app = await _open(
          t,
          _app(
            reply: (o) => o.method == 'POST' && o.path == '$_path/accept'
                ? errorReply(404, 'not_found')
                : null,
          ),
        );
        await t.tap(_accept);
        await t.pumpAndSettle();
        expect(_at(app), Routes.studentLessons);
        expect(find.text('test message for not_found'), findsOneWidget);
      },
    );

    testPhone('once accepted, the lesson is read again on coming back to the '
        'app', (t) async {
      final app = await _open(
        t,
        _app(
          reply: (o) => o.method == 'POST' && o.path == '$_path/accept'
              ? jsonReply(200, {'notice': _accepted, 'lesson_link': _booked})
              : null,
        ),
      );
      await t.tap(_accept);
      await t.pumpAndSettle();
      final read = app.requestsTo('GET', _path).length;
      await awayAndBack(t);
      expect(app.requestsTo('GET', _path).length, read + 1);
    });

    testPhone('pulled down, the lesson is read again and what was refused '
        'before is gone', (t) async {
      var page = _link();
      final app = await _open(
        t,
        _app(
          reply: (o) => switch ((o.method, o.path)) {
            ('GET', _path) => jsonReply(200, page),
            ('POST', '$_path/accept') => errorReply(422, 'busy'),
            _ => null,
          },
        ),
      );
      await t.tap(_accept);
      await t.pumpAndSettle();
      expect(find.text('test message for busy'), findsOneWidget);
      page = _link({'when': 'Thu 17 Dec, 9:00 am'});
      await _pull(t);
      expect(app.requestsTo('GET', _path), hasLength(2));
      expect(find.words('Thu 17 Dec, 9:00 am'), findsOneWidget);
      expect(find.text('test message for busy'), findsNothing);
    });

    testPhone('what the card pays is said while something else stops Accept', (
      t,
    ) async {
      const line = 'S\$80 is held on your card when you accept.';
      await _open(
        t,
        _app(
          reply: (o) => o.path == _path
              ? jsonReply(
                  200,
                  _link({
                    'payment_line': line,
                    'accept': {
                      ..._acceptNone,
                      'blocked': {
                        'line': _cardLine,
                        'button': 'Add a card',
                        'web_url': _cardUrl,
                      },
                    },
                  }),
                )
              : null,
        ),
      );
      expect(find.text(line), findsOneWidget);
    });

    testPhone('another place typed over the picked one and not picked: Accept '
        'waits', (t) async {
      final app = await _open(
        t,
        _app(
          reply: (o) =>
              placesReply(o) ??
              switch ((o.method, o.path)) {
                ('GET', _path) => jsonReply(
                  200,
                  _asking(search: true, picked: true),
                ),
                ('POST', '$_path/accept') => jsonReply(200, {
                  'notice': _accepted,
                  'lesson_link': _booked,
                }),
                _ => null,
              },
        ),
      );
      await typeIn(t, 'Where would you like the lesson?', 'Bishan');
      await pause(t);
      await t.ensureVisible(_accept);
      await t.tap(_accept);
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', '$_path/accept'), isEmpty);
      expect(
        find.text(
          'Pick the place from the suggestions, or clear what you typed to keep '
          'Kallang Tennis Centre.',
        ),
        findsOneWidget,
      );
      expect(find.text('Bishan'), findsOneWidget);

      await typeIn(t, 'Where would you like the lesson?', '');
      await t.ensureVisible(_accept);
      await t.tap(_accept);
      await t.pumpAndSettle();
      expect(_sent(app)['shown_place'], 'Kallang Tennis Centre');
    });

    testPhone('blocked: the line, and its button opens "Your card"', (t) async {
      final sharing = FakeSharing();
      final app = await _open(
        t,
        _app(
          sharing: sharing,
          reply: (o) => o.path == _path
              ? jsonReply(
                  200,
                  _link({
                    'accept': {
                      ..._acceptNone,
                      'blocked': {
                        'line': _cardLine,
                        'button': 'Add a card',
                        'web_url': _cardUrl,
                      },
                    },
                  }),
                )
              : null,
        ),
      );
      expect(find.text(_cardLine), findsOneWidget);
      expect(_accept, findsNothing);
      expect(_decline, findsOneWidget);
      await t.tap(find.widgetWithText(FilledButton, 'Add a card'));
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentCard);
      expect(sharing.opened, isEmpty);
      expect(app.adapter.requests.where((r) => r.method == 'POST'), isEmpty);
    });

    testPhone('a card added to accept comes straight back to the lesson, with '
        'Accept left to tap', (t) async {
      final app = await _openWithCard(t, blockedUntilSaved: true);
      await t.tap(find.widgetWithText(FilledButton, 'Add a card to accept'));
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentCard);
      await t.tap(find.text('Use a different card'));
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentLink(_code));
      expect(find.text('Your card is saved.'), findsOneWidget);
      expect(_accept.hitTestable(), findsOneWidget);
      expect(app.requestsTo('POST', '$_path/accept'), isEmpty);
    });

    testPhone('a declined card has a button to change it, which comes back to '
        'Accept', (t) async {
      final app = await _openWithCard(t);
      await t.tap(_accept);
      await t.pumpAndSettle();
      expect(find.text('Your card was declined.'), findsOneWidget);
      await t.tap(find.widgetWithText(OutlinedButton, 'Change your card'));
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentCard);
      await t.tap(find.text('Use a different card'));
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentLink(_code));
      expect(find.text('Your card was declined.'), findsNothing);
      await t.tap(_accept);
      await t.pumpAndSettle();
      expect(find.text('Your lesson is booked'), findsOneWidget);
    });

    testPhone('what the card pays is said in the box, right above Accept', (
      t,
    ) async {
      const line =
          'S\$80 is held on your card when you accept. It is charged when the '
          'lesson ends.';
      await _open(
        t,
        _app(
          reply: (o) => o.path == _path
              ? jsonReply(200, {..._asking(), 'payment_line': line})
              : null,
        ),
      );
      final said = t.getRect(find.text(line));
      final detail = t.getRect(find.text('Court or meeting point (optional)'));
      expect(said.top, greaterThan(detail.bottom));
      expect(said.bottom, lessThan(t.getRect(_accept).top));
    });

    testPhone('blocked with no way to fix it here: the line and Decline', (
      t,
    ) async {
      const line = 'Your account is stopped.';
      await _open(
        t,
        _app(
          reply: (o) => o.path == _path
              ? jsonReply(
                  200,
                  _link({
                    'accept': {
                      ..._acceptNone,
                      'blocked': {
                        'line': line,
                        'button': null,
                        'web_url': null,
                      },
                    },
                  }),
                )
              : null,
        ),
      );
      expect(find.text(line), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
      expect(_decline, findsOneWidget);
    });

    testPhone('the bank\'s approval refused says it, with a button to the '
        'app\'s approval screen; back, the link is read again', (t) async {
      final sharing = FakeSharing();
      final app = await _open(
        t,
        _app(
          sharing: sharing,
          reply: (o) => o.method == 'POST' && o.path == '$_path/accept'
              ? jsonReply(409, {
                  'error': {
                    'code': 'card_needs_approval',
                    'message': _approveLine,
                    'web_url': _approveUrl,
                  },
                })
              : null,
        ),
      );
      await t.tap(_accept);
      await t.pumpAndSettle();
      expect(find.text(_approveLine), findsOneWidget);
      // The question stays, to accept again once approved.
      expect(find.text('Accept this lesson?'), findsOneWidget);
      expect(app.requestsTo('GET', _path), hasLength(1));
      await t.tap(find.widgetWithText(OutlinedButton, 'Approve the payment'));
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentLessonPayment(_firstLesson));
      expect(sharing.opened, isEmpty);
      app.container.read(routerProvider).pop();
      await t.pumpAndSettle();
      expect(app.requestsTo('GET', _path), hasLength(2));
      expect(find.text(_approveLine), findsNothing);
    });

    testPhone('a refusal of what was typed says the server\'s sentence and '
        'keeps it', (t) async {
      final app = await _open(
        t,
        _app(
          reply: (o) => switch ((o.method, o.path)) {
            ('GET', _path) => jsonReply(200, _asking()),
            ('POST', '$_path/accept') => errorReply(422, 'child_birth_year'),
            _ => null,
          },
        ),
      );
      await typeIn(t, "Your child's name", 'Chloe');
      await t.ensureVisible(_accept);
      await t.tap(_accept);
      await t.pumpAndSettle();
      expect(find.text('test message for child_birth_year'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Chloe'), findsOneWidget);
      expect(find.text(openOnTheWebsite), findsNothing);
      expect(t.widget<FilledButton>(_accept).onPressed, isNotNull);
      expect(app.requestsTo('GET', _path), hasLength(1));
    });

    testPhone('a link closed meanwhile says so, and how it stands now', (
      t,
    ) async {
      var refused = false;
      final app = await _open(
        t,
        _app(
          reply: (o) => switch ((o.method, o.path)) {
            ('POST', '$_path/accept') => () {
              refused = true;
              return errorReply(409, 'link_closed');
            }(),
            ('GET', _path) when refused => jsonReply(200, {
              ..._closed('Daniel cancelled this lesson', [
                "Ask Daniel for a new link if you'd like another lesson.",
              ]),
              // The chat with him can't be opened any more.
              'chat_url': null,
            }),
            _ => null,
          },
        ),
      );
      await t.tap(_accept);
      await t.pumpAndSettle();
      expect(find.text('test message for link_closed'), findsOneWidget);
      expect(app.requestsTo('GET', _path), hasLength(2));
      expect(find.text('Daniel cancelled this lesson'), findsOneWidget);
      expect(_accept, findsNothing);
      expect(find.text('Message Daniel'), findsNothing);
    });

    testPhone('when what the card pays has changed, it says so, shows it as '
        'it is now, and Accept sends the new amount', (t) async {
      Map<String, dynamic> page(int cents, String line) => _link({
        'payment_line': line,
        'accept': {
          ..._example('lesson_link')['accept'] as Map<String, dynamic>,
          'shown_cents': cents,
          'shown': 'as with $cents',
        },
      });
      var refused = false;
      final app = await _open(
        t,
        _app(
          reply: (o) => switch ((o.method, o.path)) {
            ('POST', '$_path/accept') when !refused => () {
              refused = true;
              return errorReply(409, 'link_price_changed');
            }(),
            ('POST', '$_path/accept') => jsonReply(200, {
              'notice': _accepted,
              'lesson_link': _booked,
            }),
            ('GET', _path) => jsonReply(
              200,
              refused
                  ? page(8000, r'S$80 is held on your card when you accept.')
                  : page(0, 'Nothing is charged to your card.'),
            ),
            _ => null,
          },
        ),
      );
      await t.tap(_accept);
      await t.pumpAndSettle();
      expect(find.text('test message for link_price_changed'), findsOneWidget);
      expect(
        find.text(r'S$80 is held on your card when you accept.'),
        findsOneWidget,
      );
      await t.ensureVisible(_accept);
      await t.tap(_accept);
      await t.pumpAndSettle();
      expect(
        [
          for (final sent in app.requestsTo('POST', '$_path/accept'))
            [(sent.data as Map)['shown_cents'], (sent.data as Map)['shown']],
        ],
        [
          [0, 'as with 0'],
          [8000, 'as with 8000'],
        ],
      );
      expect(find.text('Your lesson is booked'), findsOneWidget);
    });

    testPhone('a weekly lesson is accepted as a whole', (t) async {
      const notice =
          'Daniel has been told. Your lessons are on Tuesdays at '
          '6:00 pm, from Tue 22 Dec.';
      final app = await _open(
        t,
        _app(
          reply: (o) => switch ((o.method, o.path)) {
            ('GET', _path) => jsonReply(
              200,
              _link({
                'weekly': true,
                'when': 'Tuesdays at 6:00 pm, from Tue 22 Dec',
                'question': 'Accept this weekly lesson?',
              }),
            ),
            ('POST', '$_path/accept') => jsonReply(200, {
              'notice': notice,
              'lesson_link': _closed('Your lessons are booked', [notice]),
            }),
            _ => null,
          },
        ),
      );
      await t.tap(_accept);
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', '$_path/accept'), hasLength(1));
      expect(find.words(notice), findsOneWidget);
      expect(find.text('Accept this weekly lesson?'), findsNothing);
    });

    testPhone('the question, the inputs and Accept are named', (t) async {
      final handle = t.ensureSemantics();
      await _open(
        t,
        _app(
          reply: (o) =>
              o.path == _path ? jsonReply(200, _asking(search: true)) : null,
        ),
      );
      for (final label in [
        "Your child's name",
        'Where would you like the lesson?',
        'Court or meeting point (optional)',
      ]) {
        expect(
          find.ancestor(
            of: find.text(label),
            matching: find.byType(HcTextField),
          ),
          findsOneWidget,
          reason: label,
        );
      }
      expect(
        t.getSemantics(find.text('Accept this lesson?')),
        matchesSemantics(label: 'Accept this lesson?', isHeader: true),
      );
      expect(
        t.getSemantics(_accept),
        matchesSemantics(
          label: 'Accept',
          isButton: true,
          hasEnabledState: true,
          isEnabled: true,
          isFocusable: true,
          hasTapAction: true,
          hasFocusAction: true,
        ),
      );
      handle.dispose();
    });
  });

  testPhone('Decline asks first, and "Keep it" changes nothing', (t) async {
    final app = await _open(t, _app());
    await _askToDecline(t);
    expect(find.text('Decline this lesson?'), findsOneWidget);
    expect(
      find.text("You can't undo this. Nothing is charged, and Daniel is told."),
      findsOneWidget,
    );
    await t.tap(find.text('Keep it'));
    await t.pumpAndSettle();
    expect(find.text('Decline this lesson?'), findsNothing);
    expect(app.requestsTo('POST', '$_path/decline'), isEmpty);
    expect(find.text('Accept this lesson?'), findsOneWidget);
    // And it can be asked again.
    await _askToDecline(t);
    expect(find.text('Decline this lesson?'), findsOneWidget);
  });

  testPhone(
    'a link that is gone when Decline is pressed: back to Lessons, which '
    'says so',
    (t) async {
      final app = await _open(
        t,
        _app(
          reply: (o) => o.method == 'POST' && o.path == '$_path/decline'
              ? errorReply(404, 'not_found')
              : null,
        ),
      );
      await _askToDecline(t);
      await _confirmDecline(t);
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(_at(app), Routes.studentLessons);
      expect(find.text('test message for not_found'), findsOneWidget);
    },
  );

  testPhone('declining sends once, says so, and goes back to a Home read '
      'again', (t) async {
    final gate = Completer<void>();
    var declined = false;
    final app = await _open(
      t,
      _app(
        reply: (o) => switch ((o.method, o.path)) {
          ('POST', '$_path/decline') => () {
            declined = true;
            return jsonReply(200, {
              'notice': _notice,
              'lesson_link': _declined,
            });
          }(),
          ('GET', _homePath) when declined => jsonReply(200, _homeWithoutLink),
          _ => null,
        },
      ),
    );
    await _askToDecline(t);
    expectWayOut(t, 'Keep it');
    expectDangerButton(t, 'Decline');
    app.adapter.hold = gate.future;
    await _confirmDecline(t);
    await t.tap(_decline.last, warnIfMissed: false);
    await t.pump();
    expect(t.widget<OutlinedButton>(_decline.last).onPressed, isNull);
    expect(
      t
          .widget<TextButton>(find.widgetWithText(TextButton, 'Keep it'))
          .onPressed,
      isNull,
    );
    app.adapter.hold = null;
    gate.complete();
    await t.pumpAndSettle();

    expect(app.requestsTo('POST', '$_path/decline'), hasLength(1));
    // What the sheet said, sent back as it came.
    expect(app.requestsTo('POST', '$_path/decline').single.data, {
      'shown': '0',
    });
    expect(find.text(_notice), findsOneWidget);
    expect(_at(app), Routes.studentHome);
    expect(find.text('Accept this lesson?'), findsNothing);
  });

  testPhone('declining goes back one page when the sheet was closed before a '
      'slow answer', (t) async {
    final gate = Completer<void>();
    final app = await _open(
      t,
      _app(
        reply: (o) => o.method == 'POST' && o.path == '$_path/decline'
            ? jsonReply(200, {'notice': _notice, 'lesson_link': _declined})
            : null,
      ),
    );
    await _askToDecline(t);
    app.adapter.hold = gate.future;
    await _confirmDecline(t);
    // The sheet closed by hand while the answer is on its way.
    await t.tapAt(const Offset(195, 20));
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    app.adapter.hold = null;
    gate.complete();
    await t.pumpAndSettle();
    expect(find.text(_notice), findsOneWidget);
    expect(_at(app), Routes.studentHome);
  });

  testPhone(
    'a refusal that comes once the sheet was closed is said on the page',
    (t) async {
      final gate = Completer<void>();
      final app = await _open(
        t,
        _app(
          reply: (o) => o.method == 'POST' && o.path == '$_path/decline'
              ? errorReply(409, 'closed')
              : null,
        ),
      );
      await _askToDecline(t);
      app.adapter.hold = gate.future;
      await _confirmDecline(t);
      await t.pump();
      // The sheet closed by hand while the answer is on its way.
      await t.tapAt(const Offset(195, 20));
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      app.adapter.hold = null;
      gate.complete();
      await t.pumpAndSettle();
      expect(find.text(_late), findsOneWidget);
      // The link is read again.
      expect(app.requestsTo('GET', _path), hasLength(2));
    },
  );

  testPhone('declining from Lessons goes back to Lessons, read again', (
    t,
  ) async {
    var declined = false;
    final app = _app(
      reply: (o) => switch ((o.method, o.path)) {
        ('POST', '$_path/decline') => () {
          declined = true;
          return jsonReply(200, {'notice': _notice, 'lesson_link': _declined});
        }(),
        ('GET', _lessonsPath) when declined => jsonReply(200, {
          'lessons': <Object>[],
        }),
        _ => null,
      },
    );
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.studentLessons);
    await t.pumpAndSettle();
    await t.tap(_cardWith('Accept this lesson?'));
    await t.pumpAndSettle();
    expect(_at(app), Routes.studentLink(_code));
    await _askToDecline(t);
    await _confirmDecline(t);
    await t.pumpAndSettle();
    expect(_at(app), Routes.studentLessons);
    expect(find.text(_notice), findsOneWidget);
    expect(find.text('Accept this lesson?'), findsNothing);
  });

  testPhone('a decline whose answer was lost can be sent again, and then '
      'reads as declined', (t) async {
    var tries = 0;
    final app = await _open(
      t,
      _app(
        reply: (o) => switch ((o.method, o.path)) {
          // The first reached the server, but its answer never came back;
          // the API answers a second send as it did the first.
          ('POST', '$_path/decline') when tries++ == 0 => offline(o),
          ('POST', '$_path/decline') => jsonReply(200, {
            'notice': _notice,
            'lesson_link': _declined,
          }),
          _ => null,
        },
      ),
    );
    await _askToDecline(t);
    await _confirmDecline(t);
    await t.pumpAndSettle();
    expect(
      find.text(
        'Could not reach HiCoach. Check your connection and try again.',
      ),
      findsOneWidget,
    );
    expect(find.text('Decline this lesson?'), findsOneWidget);
    await _confirmDecline(t);
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', '$_path/decline'), hasLength(2));
    expect(find.text(_notice), findsOneWidget);
    expect(find.textContaining('Could not reach'), findsNothing);
    expect(_at(app), Routes.studentHome);
  });

  testPhone("a refused decline says the server's sentence and how the link "
      'stands now', (t) async {
    var refused = false;
    final app = await _open(
      t,
      _app(
        reply: (o) => switch ((o.method, o.path)) {
          ('POST', '$_path/decline') => () {
            refused = true;
            return errorReply(409, 'link_closed');
          }(),
          ('GET', _path) when refused => jsonReply(
            200,
            _closed('Daniel cancelled this lesson', [
              "Ask Daniel for a new link if you'd like another lesson.",
            ]),
          ),
          _ => null,
        },
      ),
    );
    await _askToDecline(t);
    await _confirmDecline(t);
    await t.pumpAndSettle();
    expect(find.text('Decline this lesson?'), findsNothing);
    expect(find.text('test message for link_closed'), findsOneWidget);
    expect(app.requestsTo('GET', _path), hasLength(2));
    expect(find.text('Daniel cancelled this lesson'), findsOneWidget);
    expect(_accept, findsNothing);
    expect(_decline, findsNothing);
    expect(_at(app), Routes.studentLink(_code));
  });

  group('a link that can no longer be answered shows how it stands', () {
    final states = {
      'declined already': _declined,
      'confirmed already': _closed('Your lesson is booked', [
        'Daniel has been told. See you on Wed 16 Dec, 8:00 am.',
      ]),
      'closed at its end': _closed('This link has closed', [
        "It wasn't accepted before the lesson's end. Ask Daniel for a new "
            'link.',
      ]),
      'taken back by the coach': _closed('Daniel cancelled this lesson', [
        "Ask Daniel for a new link if you'd like another lesson.",
      ]),
      'taken by another booking': _closed('This time has been taken', [
        "Someone else booked this time before it was confirmed. Pick a new "
            "time on Daniel's booking page.",
      ]),
      'for another account': _closed('This link is for another account', [
        'Daniel sent this lesson to another HiCoach account. Sign out, then '
            'sign in with the account it was sent to.',
      ]),
    };
    for (final MapEntry(key: name, value: json) in states.entries) {
      testPhone(name, (t) async {
        await _open(
          t,
          _app(reply: (o) => o.path == _path ? jsonReply(200, json) : null),
        );
        expect(find.text(json['title'] as String), findsOneWidget);
        for (final line in json['lines'] as List) {
          expect(find.words(line as String), findsOneWidget);
        }
        expect(find.words('Wed 16 Dec, 8:00 am'), findsOneWidget);
        expect(find.text('Accept this lesson?'), findsNothing);
        expect(_accept, findsNothing);
        expect(_decline, findsNothing);
        expect(find.text('Message Daniel'), findsOneWidget);
      });
    }
  });

  testPhone('once accepted, the lesson opens from the page', (t) async {
    final app = await _open(
      t,
      _app(
        reply: (o) => switch ((o.method, o.path)) {
          ('POST', '$_path/accept') => jsonReply(200, {
            'notice': _accepted,
            'lesson_link': {
              ..._booked,
              'lesson': {'id': _firstLesson, 'label': 'See the lesson'},
            },
          }),
          _ => null,
        },
      ),
    );
    final see = find.widgetWithText(FilledButton, 'See the lesson');
    expect(see, findsNothing);
    await t.tap(_accept);
    await t.pumpAndSettle();
    await t.tap(see);
    await t.pumpAndSettle();
    expect(_at(app), Routes.studentLesson(_firstLesson));
  });

  testPhone('a weekly lesson is asked about as a whole', (t) async {
    await _open(
      t,
      _app(
        reply: (o) => o.path == _path
            ? jsonReply(
                200,
                _link({
                  'weekly': true,
                  'when': 'Tuesdays at 6:00 pm, from Tue 22 Dec',
                  'question': 'Accept this weekly lesson?',
                  'decline': {
                    ...(_link()['decline'] as Map<String, dynamic>),
                    'question': 'Decline this weekly lesson?',
                  },
                }),
              )
            : null,
      ),
    );
    expect(find.words('Tuesdays at 6:00 pm, from Tue 22 Dec'), findsOneWidget);
    expect(find.text('Accept this weekly lesson?'), findsOneWidget);
    await _askToDecline(t);
    expect(find.text('Decline this weekly lesson?'), findsOneWidget);
  });

  testPhone('opens from its card on Home and on Lessons', (t) async {
    final app = _app();
    await app.pump(t);
    await t.tap(_cardWith('Accept this lesson?'));
    await t.pumpAndSettle();
    expect(_at(app), Routes.studentLink(_code));
    expect(find.text("Chloe's serve with Daniel Reyes"), findsOneWidget);

    app.container.read(routerProvider).go(Routes.studentLessons);
    await t.pumpAndSettle();
    await t.tap(_cardWith('Accept this lesson?'));
    await t.pumpAndSettle();
    expect(_at(app), Routes.studentLink(_code));
  });

  testPhone('waits, then shows it', (t) async {
    final gate = Completer<void>();
    final app = _app();
    await app.pump(t);
    app.adapter.hold = gate.future;
    app.container.read(routerProvider).push(Routes.studentLink(_code));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    app.adapter.hold = null;
    gate.complete();
    await t.pumpAndSettle();
    expect(find.text('Accept this lesson?'), findsOneWidget);
  });

  testPhone('can try again when it fails', (t) async {
    var fail = true;
    await _open(
      t,
      _app(
        reply: (o) =>
            o.path == _path && fail ? errorReply(500, 'server_error') : null,
      ),
    );
    expect(find.text("Couldn't load this lesson."), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    fail = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text('Accept this lesson?'), findsOneWidget);
  });

  for (final scale in [1.3, 2.0]) {
    testWidgets('fits a small phone at ${scale}x text, the sheet too', (
      t,
    ) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await _open(t, _app());
      expect(t.takeException(), isNull);
      await t.ensureVisible(
        find.widgetWithText(OutlinedButton, 'Decline', skipOffstage: false),
      );
      await t.pumpAndSettle();
      // Too wide side by side: Decline goes under Accept, the width of both.
      final accept = t.getRect(_accept);
      final decline = t.getRect(_decline);
      expect(decline.top, greaterThan(accept.bottom));
      expect(decline.width, accept.width);
      await _askToDecline(t);
      expect(find.text('Decline this lesson?'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('what Accept asks for fits a 390px phone at 2x text', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await _open(
      t,
      _app(
        reply: (o) =>
            placesReply(o) ??
            (o.path == _path ? jsonReply(200, _asking(search: true)) : null),
      ),
    );
    expect(t.takeException(), isNull);
    await typeIn(t, 'Where would you like the lesson?', 'kall');
    await pause(t);
    expect(find.text('Kallang Tennis Centre'), findsOneWidget);
    await tapText(t, 'Choose a year');
    expect(t.takeException(), isNull);
    await t.tap(find.text('2016').last);
    await t.pumpAndSettle();
    await t.ensureVisible(_accept);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(t.getRect(_accept).right, lessThanOrEqualTo(390));
  });
}
