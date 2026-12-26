import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/push/push_phone.dart';
import 'package:hi_coach/features/student_side/card_form.dart';
import 'package:material_ui/material_ui.dart';

import '../features/lesson/lesson_support.dart' show deepCopy;
import '../features/links/links_test.dart' show typeIn;
import '../features/student_side/student_card_test.dart' show FakeCardForm;
import '../support/fake_api.dart';
import '../support/fake_push.dart';
import '../support/parse_example.dart';
import 'student_screens_follow_test.dart' show awayAndBack, settle;
import '../support/find_words.dart';

// A student's screens are read again when something changed elsewhere
// (student_screens_follow_test.dart), and someone half way through booking,
// paying, typing or answering loses nothing by it: what they typed and picked
// stays, no payment step closes, nothing is sent twice, a time taken meanwhile
// is no longer on offer, and a price that changed is said.

const _api = '/api/v1/student';
const _slug = 'daniel-reyes';
const _booking = '$_api/coaches/$_slug/booking';
const _card = '$_api/card';
const _lesson = '00000000-0000-4000-8000-000000000041';
const _payment = '$_api/payments/lessons/$_lesson';
const _code = 'K7QM4-XP2RD';
const _package = '$_api/package_links/$_code';
const _link = '$_api/lesson_links/$_code';

Map<String, dynamic> _example(String name) =>
    deepCopy(readExample('student_$name')) as Map<String, dynamic>;

/// What each address answers now: a test changes it as someone else would.
class _Server {
  final answers = <String, Object>{
    'GET $_api/home': _example('home'),
    'GET $_api/lessons': _example('lessons'),
    'GET $_api/lessons/$_lesson': _example('lesson'),
    'GET $_booking': _times(),
    'GET $_booking/details': _details(),
    'GET $_booking/custom': _example('booking_custom'),
    'POST $_booking': _example('booking_sent'),
    'GET $_card': _example('card'),
    'POST $_card/setup': _example('card_setup'),
    'POST $_card': {..._example('card'), 'owed': null},
    'GET $_payment': _example('payment'),
    'POST $_payment/setup': _example('payment_setup'),
    'POST $_payment': {'done': true},
    'GET $_api/packages': _example('packages'),
    'GET $_api/children': _example('children'),
    'GET $_package': _example('package_link'),
    'GET $_link': _example('lesson_link'),
    'GET $_api/lessons/$_lesson/disagreement': _example('disagreement'),
  };

  /// A POST waits for this before it is answered.
  Completer<void>? hold;

  /// What is asked of this address waits too, whatever the method.
  String? holdPath;

  Map<String, dynamic> read(String path) =>
      answers['GET $path']! as Map<String, dynamic>;
}

/// Sunday 13 Dec, with [free] on offer; 7:30 am is taken all along.
Map<String, dynamic> _times({
  Set<String> free = const {'07:00', '17:00'},
  String price = r'S$80 each',
}) {
  Map<String, dynamic> start(String at, String label) => {
    'label': label,
    'starts_at': '2026-12-13T$at:00+08:00',
    'ends_at': '2026-12-13T${at == '07:00' ? '08' : '18'}:00:00+08:00',
    'free': free.contains(at),
    'span': 'Sun 13 Dec, $label',
    'taken_line': free.contains(at) ? null : 'Daniel is busy then.',
    'busy': false,
  };
  final screen = _example('booking');
  final sunday = (screen['days'] as List).first as Map<String, dynamic>;
  return {
    ...screen,
    'suggested': null,
    'classes': <Object?>[],
    'length_price_lines': [price],
    'days': [
      {
        ...sunday,
        'parts': [
          {
            'name': 'Any time',
            'starts': [start('07:00', '7:00 am'), start('17:00', '5:00 pm')],
          },
        ],
      },
    ],
  };
}

Map<String, dynamic> _details([String price = r'S$80']) => {
  ..._example('booking_details'),
  'line': '1 h of tennis with Daniel, $price',
  'money_line': '$price is held on your card, not taken.',
  'weekly': null,
};

TestApp _app(
  _Server server, {
  FakePushPhone? phone,
  CardForm? form,
  bool web = false,
}) => TestApp(
  web: web,
  token: 'saved',
  reply: (o) async {
    if (o.method == 'POST' || o.path == server.holdPath) {
      await server.hold?.future;
    }
    final answer = server.answers['${o.method} ${o.path}'];
    if (answer case final ResponseBody Function() refuses) return refuses();
    if (answer != null) return jsonReply(200, answer);
    return switch (o.path) {
      '/api/v1/me' => jsonReply(200, {
        'user': userJson(sides: ['student']),
      }),
      '/api/v1/notifications/unread' ||
      '$_api/chats/unread' => jsonReply(200, {'unread': 0}),
      _ => errorReply(404, 'not_found'),
    };
  },
  overrides: [
    pushPhoneProvider.overrideWithValue(phone ?? FakePushPhone(asked: true)),
    cardFormProvider.overrideWithValue(form ?? FakeCardForm()),
  ],
);

const _moves = PushNotice(
  kind: 'lesson_moved',
  address: '/my/lessons/$_lesson',
  channel: 'other',
  login: 'u1',
);

void _testPhone(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, (t) async {
      t.view.physicalSize = const Size(390, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await body(t);
    });

Future<TestApp> _open(WidgetTester t, TestApp app, String address) async {
  await app.pump(t);
  app.container.read(routerProvider).push(address);
  await t.pumpAndSettle();
  return app;
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await settle(t);
}

Future<void> _tapText(WidgetTester t, String text) => _tap(t, find.text(text));

int _count(TestApp app, String method, String path) =>
    app.requestsTo(method, path).length;

String _path(TestApp app) => app.container.read(routerProvider).state.uri.path;

void main() {
  group('booking', () {
    const gone = "Sun 13 Dec, 7:00 am isn't free any more.";
    const checkPrice =
        'What you pay for this changed. Check it before you book.';

    Future<TestApp> times(WidgetTester t, _Server server, {CardForm? form}) =>
        _open(t, _app(server, form: form), Routes.studentBook(_slug));

    Future<TestApp> details(
      WidgetTester t,
      _Server server, {
      CardForm? form,
    }) async {
      final app = await times(t, server, form: form);
      await _tapText(t, '7:00 am');
      await _tapText(t, 'Next');
      await _tapText(t, 'Title and note');
      await typeIn(t, 'Note for Daniel', 'Backhand please');
      return app;
    }

    _testPhone('a time picked and taken meanwhile is said and no longer on '
        'offer; the other stays picked', (t) async {
      final server = _Server();
      final app = await times(t, server);
      await _tapText(t, '7:00 am');
      await _tapText(t, '5:00 pm');
      server.answers['GET $_booking'] = _times(free: {'17:00'});
      await awayAndBack(t);
      expect(
        find.text('$gone Pick another time, or go on with the rest.'),
        findsOneWidget,
      );
      expect(find.words('Sun 13 Dec, 7:00 am'), findsNothing);
      expect(find.words('Sun 13 Dec, 5:00 pm'), findsOneWidget);
      await _tapText(t, '7:00 am');
      expect(find.text('Daniel is busy then.'), findsOneWidget);
      await _tapText(t, 'Next');
      expect(
        app.requestsTo('GET', '$_booking/details').last.queryParameters,
        containsPair('times[]', ['2026-12-13T17:00:00+08:00']),
      );
    });

    _testPhone('the times stay on screen while they are read again', (t) async {
      final phone = FakePushPhone(asked: true);
      await _open(t, _app(_Server(), phone: phone), Routes.studentBook(_slug));
      phone.arrive(_moves);
      for (var i = 0; i < 4; i++) {
        await t.pump();
        expect(find.text('5:00 pm'), findsOneWidget);
      }
      await settle(t);
    });

    _testPhone('on the details, a time taken goes back to the times, and what '
        'was typed is still there', (t) async {
      final server = _Server();
      final app = await details(t, server);
      server.answers['GET $_booking'] = _times(free: {'17:00'});
      await awayAndBack(t);
      expect(find.text('$gone Pick another time.'), findsOneWidget);
      await _tapText(t, '5:00 pm');
      await _tapText(t, 'Next');
      expect(find.text('Backhand please'), findsWidgets);
      expect(_count(app, 'POST', _booking), 0);
    });

    _testPhone('in a browser, news a minute later does the same', (t) async {
      const unread = 'GET /api/v1/notifications/unread';
      final server = _Server()
        ..answers[unread] = {'unread': 0, 'news_mark': 'one'};
      final app = _app(server, web: true);
      await _open(t, app, Routes.studentBook(_slug));
      await _tapText(t, '7:00 am');
      await _tapText(t, 'Next');
      await _tapText(t, 'Title and note');
      await typeIn(t, 'Note for Daniel', 'Backhand please');
      server.answers['GET $_booking'] = _times(free: {'17:00'});
      server.answers[unread] = {'unread': 1, 'news_mark': 'two'};
      await t.pump(const Duration(minutes: 1));
      await settle(t);
      expect(find.text('$gone Pick another time.'), findsOneWidget);
      await _tapText(t, '5:00 pm');
      await _tapText(t, 'Next');
      expect(find.text('Backhand please'), findsWidgets);
      expect(_count(app, 'POST', _booking), 0);
    });

    _testPhone('the details stay as typed, and Book now sends them once', (
      t,
    ) async {
      final app = await details(t, _Server());
      await awayAndBack(t);
      expect(find.text('Backhand please'), findsWidgets);
      expect(find.textContaining('changed'), findsNothing);
      await _tapText(t, 'Book now');
      final sent = app.requestsTo('POST', _booking).single.data as Map;
      expect(sent['note'], 'Backhand please');
      expect(sent['times'], ['2026-12-13T07:00:00+08:00']);
    });

    _testPhone('a price that changed is said over Book now', (t) async {
      final server = _Server();
      final app = await details(t, server);
      server.answers['GET $_booking/details'] = _details(r'S$90');
      await awayAndBack(t);
      expect(find.text(checkPrice), findsOneWidget);
      expect(find.textContaining(r'S$90 is held'), findsOneWidget);
      expect(find.text('Backhand please'), findsWidgets);
      expect(_count(app, 'POST', _booking), 0);
    });

    _testPhone('a promo code that takes less off by now is said', (t) async {
      final server = _Server();
      Map<String, dynamic> off(String line) => {
        ..._details(),
        'promo_line': line,
      };
      server.answers['GET $_booking/details'] = off(r'S$40 off with SUMMER10.');
      await details(t, server);
      server.answers['GET $_booking/details'] = off(r'S$10 off with SUMMER10.');
      await awayAndBack(t);
      expect(find.text(checkPrice), findsOneWidget);
    });

    for (final (what, changed) in [
      ('weather rule', {'weather_line': 'The whole lesson counts as played.'}),
      ('price of the lesson', {'line': r'1 h of tennis with Daniel, S$90'}),
    ]) {
      _testPhone('a $what that changed is said over Book now', (t) async {
        final server = _Server();
        await details(t, server);
        server.answers['GET $_booking/details'] = {..._details(), ...changed};
        await awayAndBack(t);
        expect(find.text(checkPrice), findsOneWidget);
      });
    }

    _testPhone('a price that changed and could only be read at the second try '
        'is said too', (t) async {
      final server = _Server();
      await details(t, server);
      server.answers['GET $_booking/details'] = () => errorReply(500, 'x');
      await awayAndBack(t);
      expect(find.text("Couldn't load the price."), findsOneWidget);
      server.answers['GET $_booking/details'] = _details(r'S$90');
      await _tapText(t, 'Try again');
      expect(find.text(checkPrice), findsOneWidget);
    });

    _testPhone('a price that changed after a declined card: what is said is no '
        'longer about the card', (t) async {
      final server = _Server();
      await details(t, server);
      server.answers['POST $_booking'] = () => jsonReply(409, {
        'error': {
          'code': 'card_declined',
          'message': 'Your card was declined.',
          'web_url': 'https://hicoach.app/account/card',
        },
      });
      await _tapText(t, 'Book now');
      expect(find.text('Change your card'), findsOneWidget);
      server.answers['GET $_booking/details'] = _details(r'S$90');
      await awayAndBack(t);
      expect(find.text(checkPrice), findsOneWidget);
      expect(find.text('Change your card'), findsNothing);
    });

    _testPhone('a custom time whose price changed says so', (t) async {
      final server = _Server();
      await times(t, server);
      await _tapText(t, 'Set a custom time');
      server.answers['GET $_booking/custom'] = {
        ..._example('booking_custom'),
        'price_lines': [r'1 h 15 min, S$110'],
      };
      await awayAndBack(t);
      expect(find.text(r'1 h 15 min, S$110'), findsOneWidget);
      expect(
        find.text('The price changed. Check it before you go on.'),
        findsOneWidget,
      );
    });

    _testPhone('back from a custom time still loading, a time taken meanwhile '
        'is said on the times', (t) async {
      final server = _Server();
      await times(t, server);
      await _tapText(t, '7:00 am');
      server.holdPath = '$_booking/custom';
      server.hold = Completer();
      await t.tap(find.text('Set a custom time'));
      await t.pump(const Duration(milliseconds: 50));
      await t.tap(find.byTooltip('Back'));
      await t.pump(const Duration(milliseconds: 50));
      server.hold!.complete();
      await settle(t);
      server.answers['GET $_booking'] = _times(free: {'17:00'});
      await awayAndBack(t);
      expect(find.text('$gone Pick another time.'), findsOneWidget);
    });

    _testPhone('Book now pressed while the times are read again: the time it '
        'books is not said to be gone', (t) async {
      final server = _Server();
      final app = await details(t, server);
      server.holdPath = _booking;
      server.hold = Completer();
      server.answers['GET $_booking'] = _times(free: {'17:00'});
      await _awayAndBackBusy(t);
      final reading = server.hold!;
      server.hold = Completer();
      await t.tap(find.text('Book now'));
      await t.pump(const Duration(milliseconds: 50));
      reading.complete();
      await t.pump(const Duration(milliseconds: 50));
      await t.pump(const Duration(milliseconds: 50));
      expect(find.textContaining("isn't free any more"), findsNothing);
      server.hold!.complete();
      await settle(t);
      expect(_count(app, 'POST', _booking), 1);
      expect(_path(app), startsWith('/my/lessons'));
    });

    _testPhone('a price that changed is said on the times', (t) async {
      final server = _Server();
      await times(t, server);
      await _tapText(t, '7:00 am');
      server.answers['GET $_booking'] = _times(price: r'S$90 each');
      await awayAndBack(t);
      expect(
        find.text('The price changed. Check it before you go on.'),
        findsOneWidget,
      );
      expect(find.text(r'S$90 each'), findsOneWidget);
      expect(find.words('Sun 13 Dec, 7:00 am'), findsOneWidget);
    });

    _testPhone('a custom time taken meanwhile goes back to the custom time', (
      t,
    ) async {
      final server = _Server();
      await times(t, server);
      await _tapText(t, 'Set a custom time');
      await _tapText(t, 'Next');
      await _tapText(t, 'Title and note');
      await typeIn(t, 'Note for Daniel', 'Backhand please');
      server.answers['GET $_booking/custom'] = {
        ..._example('booking_custom'),
        'answer': 'taken',
        'free': false,
        'said_line': "Daniel isn't free then.",
      };
      await awayAndBack(t);
      expect(find.text("Daniel isn't free then."), findsOneWidget);
      expect(
        t.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
    });

    _testPhone('a time picked before opening the custom time is said when it '
        'goes', (t) async {
      final server = _Server();
      await times(t, server);
      await _tapText(t, '7:00 am');
      await _tapText(t, 'Set a custom time');
      server.answers['GET $_booking'] = _times(free: {'17:00'});
      await awayAndBack(t);
      expect(find.text(gone), findsOneWidget);
      expect(find.text('Daniel has nothing on then.'), findsOneWidget);
      await _tap(t, find.byTooltip('Back'));
      expect(find.words('Sun 13 Dec, 7:00 am'), findsNothing);
    });

    _testPhone('a card being added for it: nothing is read under the form, '
        'then the same booking goes off once', (t) async {
      final server = _Server();
      final form = FakeCardForm()..hold = Completer();
      server.answers['GET $_card'] = {
        ..._example('card'),
        'card': null,
        'owed': null,
        'none_line': 'No card yet.',
        'add_button': 'Add a card',
      };
      server.answers['POST $_booking'] = () => jsonReply(409, {
        'error': {
          'code': 'card_needed',
          'message': 'Add a card before you book.',
          'web_url': 'https://hicoach.app/account/card',
          'asking': {
            'steps': ['Pick a time', 'Add a card', 'Book'],
            'line': 'For Daniel',
            'times': ['Sun 13 Dec, 7:00 am'],
            'money_line': 'Held, not taken.',
          },
        },
      });
      final app = await details(t, server, form: form);
      await _tapText(t, 'Book now');
      expect(_path(app), Routes.studentCard);
      await t.tap(find.widgetWithText(FilledButton, 'Add a card'));
      await t.pump(const Duration(milliseconds: 50));
      await t.pump(const Duration(milliseconds: 50));
      expect(form.sessions, hasLength(1));
      final read = [_count(app, 'GET', _card), _count(app, 'GET', _booking)];

      server.answers['GET $_booking'] = _times(free: {'17:00'});
      server.answers['POST $_booking'] = _example('booking_sent');
      await _awayAndBackBusy(t);
      expect([_count(app, 'GET', _card), _count(app, 'GET', _booking)], read);
      expect(_path(app), Routes.studentCard);

      form.hold!.complete();
      await settle(t);
      expect(_count(app, 'POST', _card), 1);
      final sent = app.requestsTo('POST', _booking).toList();
      expect(sent, hasLength(2));
      expect(sent.last.data, sent.first.data);
      expect(_path(app), startsWith('/my/lessons'));
    });

    _testPhone('a promo code typed and Back at once: a time taken '
        'meanwhile is still said on the times', (t) async {
      final server = _Server();
      await times(t, server);
      await _tapText(t, '7:00 am');
      await _tapText(t, 'Next');
      await _tap(t, find.byKey(const Key('booking-row-promo')));
      await typeIn(t, 'Promo code', 'SUMMER10');
      await t.tap(find.byTooltip('Back'));
      await settle(t);
      server.answers['GET $_booking'] = _times(free: {'17:00'});
      await awayAndBack(t);
      expect(find.text('$gone Pick another time.'), findsOneWidget);
    });

    _testPhone('pulled down, a time picked and taken meanwhile is no '
        'longer picked', (t) async {
      final server = _Server();
      final app = await times(t, server);
      await _tapText(t, '7:00 am');
      server.answers['GET $_booking'] = _times(free: {'17:00'});
      final read = _count(app, 'GET', _booking);
      await t.fling(find.text('Any time'), const Offset(0, 900), 1500);
      await settle(t);
      expect(_count(app, 'GET', _booking), read + 1);
      expect(find.words('Sun 13 Dec, 7:00 am'), findsNothing);
    });

    _testPhone('a lesson the coach sent: another place picked for it '
        'by someone else is the place shown', (t) async {
      Map<String, dynamic> asking(String? place) {
        final page = _example('lesson_link');
        return {
          ...page,
          'accept': {
            ...page['accept'] as Map<String, dynamic>,
            'place': {
              'label': 'Where would you like the lesson?',
              'search': true,
              'hint': null,
              'picked': place == null ? null : {'name': place, 'address': null},
              'type_hint': 'For example, Condo court',
              'detail_label': 'Court or meeting point (optional)',
              'detail_max_length': 60,
              'place_path': '$_link/place',
            },
          },
        };
      }

      final server = _Server()
        ..answers['GET $_link'] = asking('Kallang Tennis Centre');
      final app = await _open(t, _app(server), Routes.studentLink(_code));
      server.answers['GET $_link'] = asking('Bishan Courts');
      server.answers['POST $_link/accept'] = () => errorReply(500, 'x');
      await awayAndBack(t);
      await _tapText(t, 'Accept');
      final sent = app.requestsTo('POST', '$_link/accept').single.data as Map;
      expect(find.text(sent['shown_place'] as String), findsOneWidget);

      // Words half typed stay, whatever is picked meanwhile.
      await typeIn(t, 'Where would you like the lesson?', 'My con');
      server.answers['GET $_link'] = asking('Kallang Tennis Centre');
      await awayAndBack(t);
      expect(find.text('My con'), findsOneWidget);
      await _tapText(t, 'Accept');
      expect(find.textContaining('keep Kallang Tennis Centre'), findsOneWidget);
      expect(app.requestsTo('POST', '$_link/accept'), hasLength(1));
    });

    _testPhone('a booking on its way is sent once', (t) async {
      final server = _Server();
      final app = await details(t, server);
      server.hold = Completer();
      await t.tap(find.text('Book now'));
      await t.pump(const Duration(milliseconds: 50));
      final read = _count(app, 'GET', _booking);
      await _awayAndBackBusy(t);
      expect(_count(app, 'GET', _booking), read);
      server.hold!.complete();
      await settle(t);
      expect(_count(app, 'POST', _booking), 1);
    });
  });

  group('paying', () {
    _testPhone('Your card: what is owed changed, and it is said', (t) async {
      final server = _Server();
      final app = await _open(t, _app(server), Routes.studentCard);
      final owed = server.read(_card)['owed'] as Map<String, dynamic>;
      server.answers['GET $_card'] = {
        ...server.read(_card),
        'owed': {...owed, 'title': r'S$160 to pay', 'pay_button': r'Pay S$160'},
      };
      await awayAndBack(t);
      expect(find.text(r'Pay S$160'), findsOneWidget);
      expect(
        find.text('What you owe changed. Check it before you pay.'),
        findsOneWidget,
      );
      expect(_count(app, 'POST', '$_card/pay'), 0);
    });

    _testPhone('Your card: the form that is open stays, and saves once', (
      t,
    ) async {
      final form = FakeCardForm()..hold = Completer();
      final app = await _open(
        t,
        _app(_Server(), form: form),
        Routes.studentCard,
      );
      await t.tap(find.text('Use a different card'));
      await t.pump(const Duration(milliseconds: 50));
      await t.pump(const Duration(milliseconds: 50));
      final read = _count(app, 'GET', _card);
      await _awayAndBackBusy(t);
      expect(_count(app, 'GET', _card), read);
      form.hold!.complete();
      await settle(t);
      expect(form.sessions, hasLength(1));
      expect(_count(app, 'POST', _card), 1);
      // What changed meanwhile is read once the card is saved.
      expect(_count(app, 'GET', _card), read + 1);
    });

    _testPhone("a payment's bank form stays, and is approved once", (t) async {
      final form = FakeCardForm()..hold = Completer();
      final app = await _open(
        t,
        _app(_Server(), form: form),
        Routes.studentLessonPayment(_lesson),
      );
      await t.tap(find.text('Approve with your bank'));
      await t.pump(const Duration(milliseconds: 50));
      await t.pump(const Duration(milliseconds: 50));
      final read = _count(app, 'GET', _payment);
      await _awayAndBackBusy(t);
      expect(_count(app, 'GET', _payment), read);
      form.hold!.complete();
      await settle(t);
      expect(_count(app, 'POST', _payment), 1);
    });

    _testPhone('a payment whose amount changed says so', (t) async {
      final server = _Server();
      await _open(t, _app(server), Routes.studentLessonPayment(_lesson));
      server.answers['GET $_payment'] = {
        ...server.read(_payment),
        'rows': [
          {'label': 'Amount', 'value': r'S$90'},
        ],
      };
      await awayAndBack(t);
      expect(find.text(r'S$90'), findsOneWidget);
      expect(
        find.text('This payment changed. Check it before you approve it.'),
        findsOneWidget,
      );
    });

    _testPhone('a package: the box and the code stay, the price that changed '
        'is said, and Pay sends the new one', (t) async {
      final server = _Server();
      final app = await _open(
        t,
        _app(server),
        Routes.studentPackageLink(_code),
      );
      await _tap(t, find.byType(CheckboxListTile));
      await _tap(t, find.byKey(const ValueKey('package-promo-row')));
      await typeIn(t, 'Promo code', 'SUMMER');
      await t.pump(const Duration(seconds: 1));
      await settle(t);
      final buy = server.read(_package)['buy'] as Map<String, dynamic>;
      server.answers['GET $_package'] = {
        ...server.read(_package),
        'buy': {...buy, 'shown_cents': 99900, 'button': r'Pay S$999'},
      };
      await awayAndBack(t);
      expect(
        app.requestsTo('GET', _package).last.queryParameters['promo_code'],
        'SUMMER',
      );
      expect(find.text('SUMMER'), findsWidgets);
      expect(
        find.text('The price changed. Check it before you pay.'),
        findsOneWidget,
      );
      expect(_count(app, 'POST', '$_package/buy'), 0);
      await _tapText(t, r'Pay S$999');
      expect(app.requestsTo('POST', '$_package/buy').single.data, {
        'auto_renew': false,
        'promo_code': 'SUMMER',
        'shown_cents': 99900,
        'shown': '52+0',
        'shown_card': 'Visa ending 4242',
        'latest_purchase': 'none',
      });
    });

    _testPhone('a package whose credit lasts shorter by now says so, and Pay '
        'sends the new time', (t) async {
      final server = _Server();
      final app = await _open(
        t,
        _app(server),
        Routes.studentPackageLink(_code),
      );
      final buy = server.read(_package)['buy'] as Map<String, dynamic>;
      server.answers['GET $_package'] = {
        ...server.read(_package),
        'buy': {...buy, 'shown': '4'},
      };
      await awayAndBack(t);
      expect(
        find.text(
          'How long the credit lasts has changed. Check it before you pay.',
        ),
        findsOneWidget,
      );
      await _tapText(t, buy['button'] as String);
      expect(
        app.requestsTo('POST', '$_package/buy').single.data,
        containsPair('shown', '4'),
      );
    });

    _testPhone("a package's bank step stays open", (t) async {
      final server = _Server();
      final needed = _example('package_needs_approval');
      server.answers['POST $_package/buy'] = () => jsonReply(409, needed);
      final app = await _open(
        t,
        _app(server),
        Routes.studentPackageLink(_code),
      );
      await _tapText(t, r'Pay S$955');
      final step = find.byKey(const ValueKey('package-approval'));
      expect(step, findsOneWidget);
      final read = _count(app, 'GET', _package);
      await awayAndBack(t);
      expect(step, findsOneWidget);
      expect(_count(app, 'GET', _package), read);
      // "Not now" goes back to the package, read again then.
      await _tap(
        t,
        find.descendant(of: step, matching: find.byType(TextButton)),
      );
      expect(_count(app, 'GET', _package), read + 1);
    });

    for (final (way, now) in [('went up', 99900), ('went down', 89900)]) {
      _testPhone('Your packages: a price that $way is said by its button', (
        t,
      ) async {
        Map<String, dynamic> renewing(int cents) {
          final page = _example('packages');
          final coach = (page['coaches'] as List).first as Map<String, dynamic>;
          final package =
              (coach['packages'] as List).first as Map<String, dynamic>;
          package.addAll({
            'auto_renew': false,
            'button': 'Turn on and pay S\$${cents ~/ 100}',
            'renew_now_line': 'This buys the next package now.',
            'shown_cents': cents,
          });
          return page;
        }

        final server = _Server();
        server.answers['GET $_api/packages'] = renewing(95500);
        final app = await _open(t, _app(server), Routes.studentPackages);
        server.answers['GET $_api/packages'] = renewing(now);
        final read = _count(app, 'GET', '$_api/packages');

        // Asked with the old price: the question stays until it is answered.
        await _tapText(t, r'Turn on and pay S$955');
        await awayAndBack(t);
        expect(find.text('Not now'), findsOneWidget);
        expect(_count(app, 'GET', '$_api/packages'), read);
        await _tapText(t, 'Not now');
        expect(find.text('Turn on and pay S\$${now ~/ 100}'), findsOneWidget);
        expect(
          find.text('The price changed. Check it before you turn it on.'),
          findsOneWidget,
        );
      });
    }
  });

  group('typing', () {
    _testPhone('a lesson the coach sent: the name and place typed stay, and '
        'the price that changed is said', (t) async {
      Map<String, dynamic> asking(int cents) {
        final page = _example('lesson_link');
        return {
          ...page,
          'accept': {
            ...page['accept'] as Map<String, dynamic>,
            'shown_cents': cents,
            'name': {
              'label': "Your child's name",
              'hint': 'So Daniel knows.',
              'max_length': 60,
              'value': null,
            },
          },
        };
      }

      final server = _Server()..answers['GET $_link'] = asking(8000);
      final app = await _open(t, _app(server), Routes.studentLink(_code));
      await typeIn(t, "Your child's name", 'Chloe');
      server.answers['GET $_link'] = asking(9000);
      await awayAndBack(t);
      expect(find.text('Chloe'), findsWidgets);
      expect(
        find.text(
          'What your card pays for this lesson changed. Check it before you '
          'accept.',
        ),
        findsOneWidget,
      );
      await _tapText(t, 'Accept');
      final sent = app.requestsTo('POST', '$_link/accept').single.data as Map;
      expect(sent, {
        'learner_name': 'Chloe',
        'shown_cents': 9000,
        'shown': (_example('lesson_link')['accept'] as Map)['shown'],
      });
    });

    _testPhone('Your children: names being typed stay when the other parent '
        'changes the same child', (t) async {
      final server = _Server();
      await _open(t, _app(server), Routes.studentChildren);
      final names = find.byType(EditableText);
      String typed(int i) =>
          t.widget<EditableText>(names.at(i)).controller.text;
      await t.enterText(names.at(0), 'Chloe Tan');
      await t.enterText(names.last, 'Zoe');
      final page = _example('children');
      final [chloe, ethan, ...] = (page['children'] as List)
          .cast<Map<String, dynamic>>();
      chloe['name'] = 'Chlo';
      ethan['name'] = 'Ethan Tan';
      server.answers['GET $_api/children'] = page;
      await awayAndBack(t);
      expect(typed(0), 'Chloe Tan');
      // Nothing was typed over this one: it follows.
      expect(typed(1), 'Ethan Tan');
      expect(t.widget<EditableText>(names.last).controller.text, 'Zoe');
    });

    _testPhone('a report being written stays', (t) async {
      final phone = FakePushPhone(asked: true);
      final app = await _open(
        t,
        _app(_Server(), phone: phone),
        Routes.studentDisagreement(_lesson),
      );
      final box = find.byType(EditableText);
      await t.enterText(box, 'We waited 20 minutes');
      phone.arrive(_moves);
      await settle(t);
      await awayAndBack(t);
      expect(find.text('We waited 20 minutes'), findsOneWidget);
      expect(_count(app, 'POST', '$_api/lessons/$_lesson/disagreement'), 0);
    });
  });
}

/// As [awayAndBack], while a spinner turns, which never settles.
Future<void> _awayAndBackBusy(WidgetTester t) async {
  const [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ].forEach(t.binding.handleAppLifecycleStateChanged);
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 20));
  }
}
