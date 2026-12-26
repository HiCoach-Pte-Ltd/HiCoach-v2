import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/core/widgets/page_band.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/read_aloud.dart' show readingOrder;
import '../../support/slow_answer.dart';
import '../../support/student_screens.dart' show spoken;
import '../links/links_test.dart' show FakeSharing;

// The Account tab and "Your children" (piece A9, 2), on the API's example
// answers (docs/api/examples/student_account.json and student_children.json):
// Lisa, her daughter Chloe (who has had lessons, and Tom as a second parent)
// and Ethan (with a link open for another parent). The app says only the
// API's words.

const _accountPath = '/api/v1/student/account';
const _childrenPath = '/api/v1/student/children';
const _chloe = '00000000-0000-4000-8000-000000000104';
const _ethan = '00000000-0000-4000-8000-000000000105';
const _tom = '00000000-0000-4000-8000-000000000031';
const _inviteUrl = 'https://hicoach.app/parent/K7QM4-XP2RD';

Map<String, dynamic> _example(String name) =>
    readExample('student_$name')! as Map<String, dynamic>;

Map<String, dynamic> _account([Map<String, dynamic> changes = const {}]) => {
  ..._example('account'),
  ...changes,
};

/// The account with the children's line as [line].
Map<String, dynamic> _accountWith(String? line) => _account({
  'children': {
    ...(_example('account')['children'] as Map<String, dynamic>),
    'line': line,
  },
});

Map<String, dynamic> get _screen => _example('children');

List<Map<String, dynamic>> get _kids =>
    (_screen['children'] as List).cast<Map<String, dynamic>>();

Map<String, dynamic> _kid(
  String id, [
  Map<String, dynamic> changes = const {},
]) => {..._kids.firstWhere((k) => k['id'] == id), ...changes};

/// The screen with [children] instead.
Map<String, dynamic> _screenWith(List<Map<String, dynamic>> children) => {
  ..._screen,
  'children': children,
  'none_line': children.isEmpty ? "You haven't added a child yet" : null,
  'none_hint': children.isEmpty
      ? 'Add one below, and you can then book lessons for them.'
      : null,
};

Map<String, dynamic> get _mia => _kid(_ethan, {
  'id': 'mia',
  'name': 'Mia',
  'birth_year': 2020,
  'age_line': '6 this year',
  'remove_label': 'Remove Mia',
  'invite': null,
  'add_parent': {
    'label': 'Add another parent',
    'hint': 'Makes a link to send to the other parent.',
  },
});

ResponseBody _refused(int status, String code, String message) =>
    jsonReply(status, {
      'error': {'code': code, 'message': message},
    });

/// Lisa's phone, signed in, on the student side. [reply] answers first;
/// [account] is what the Account tab reads each time.
TestApp _app({
  ResponseBody? Function(RequestOptions)? reply,
  Map<String, dynamic> Function()? account,
  Sharing? sharing,
}) => TestApp(
  token: 'tok',
  overrides: [if (sharing != null) sharingProvider.overrideWithValue(sharing)],
  reply: (o) =>
      reply?.call(o) ??
      switch ((o.method, o.path)) {
        ('GET', '/api/v1/me') => jsonReply(200, {
          'user': userJson(sides: ['student']),
        }),
        ('GET', '/api/v1/student/home') => jsonReply(200, _example('home')),
        ('GET', _accountPath) => jsonReply(200, account?.call() ?? _account()),
        ('GET', _childrenPath) => jsonReply(200, _screen),
        _ => errorReply(404, 'not_found'),
      },
);

void testPhone(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, (t) async {
      t.view.physicalSize = const Size(390, 3200);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await body(t);
    });

GoRouter _router(TestApp app) => app.container.read(routerProvider);

String _at(TestApp app) => _router(app).state.uri.path;

Future<TestApp> _onAccount(WidgetTester t, TestApp app) async {
  await app.pump(t);
  _router(app).go(Routes.studentAccount);
  await t.pumpAndSettle();
  return app;
}

/// "Your children", opened over Account as its row does.
Future<TestApp> _onChildren(WidgetTester t, TestApp app) async {
  await _onAccount(t, app);
  _router(app).push(Routes.studentChildren);
  await t.pumpAndSettle();
  return app;
}

/// The row of Account named [name].
Finder _row(String name) => find.ancestor(
  of: find.text(name),
  matching: find.byWidgetPredicate((w) => w is MergeSemantics),
);

Finder _card(String id) => find.byKey(ValueKey('child-$id'));

Finder _inCard(String id, Finder f) =>
    find.descendant(of: _card(id), matching: f);

Finder _nameField(String id) => _inCard(id, find.byType(TextField));

/// The birth year list of child [id], or of "Add a child".
Finder _years([String? id]) => id == null
    ? find.byType(DropdownButtonFormField<int?>).last
    : _inCard(id, find.byType(DropdownButtonFormField<int?>));

Finder get _addName => find.byType(TextField).last;

Finder _button(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
);

Future<void> _pickYear(WidgetTester t, Finder list, String year) async {
  await t.tap(list);
  await t.pumpAndSettle();
  await t.tap(find.text(year).last);
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  group('the Account tab', () {
    testPhone("shows Lisa's rows in the API's words, in the drawing's order", (
      t,
    ) async {
      await _onAccount(t, _app());
      expect(find.text('Lisa Moh'), findsNWidgets(2));
      final rows = [
        ('Your card', 'Visa ending 4242'),
        ('Payments', null),
        ('Your children', 'Chloe'),
        ('Holidays', 'No holidays set'),
        ('Google Calendar', 'Connected to lisa.moh@gmail.example'),
        ('Your name', 'Lisa Moh'),
        ('WhatsApp number', '+65 9123 4567'),
        ('Find a coach', null),
        ('Start coaching on HiCoach', null),
      ];
      double? above;
      for (final (name, line) in rows) {
        expect(_row(name), findsOneWidget, reason: name);
        if (line != null) {
          expect(
            find.descendant(of: _row(name), matching: find.text(line)),
            findsOneWidget,
            reason: line,
          );
        }
        final top = t.getTopLeft(_row(name)).dy;
        if (above != null) expect(top, greaterThan(above), reason: name);
        above = top;
      }
      expect(find.text('Sign out'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testPhone('a screen reader hears each row as one button with its line, '
        'and which tab this is', (t) async {
      final h = t.ensureSemantics();
      await _onAccount(t, _app());
      final heard = spoken(t);
      for (final row in [
        'Your card\nVisa ending 4242',
        'Your children\nChloe',
        'Find a coach',
        'Close your account',
      ]) {
        expect(
          heard.where((s) => s.words == row && s.control),
          hasLength(1),
          reason: row,
        );
        expect(
          t.getSemantics(find.bySemanticsLabel(row)),
          isSemantics(isButton: true, hasTapAction: true),
          reason: row,
        );
      }
      final selected = readingOrder(t)
          .where((s) => s.flagsCollection.isSelected == Tristate.isTrue);
      expect(selected.single.label, contains('Account'));
      h.dispose();
    });

    testPhone('leaves Google Calendar out while it is switched off', (t) async {
      await _onAccount(
        t,
        _app(account: () => _account({'google_calendar': null})),
      );
      expect(find.text('Google Calendar'), findsNothing);
      expect(find.text('Holidays'), findsOneWidget);
      expect(find.text('WhatsApp number'), findsOneWidget);
    });

    testPhone('with no child or number, the rows have no line or ask for one', (
      t,
    ) async {
      await _onAccount(
        t,
        _app(
          account: () => {
            ..._accountWith(null),
            'whatsapp': {'label': 'WhatsApp number', 'line': null},
          },
        ),
      );
      expect(_row('Your children'), findsOneWidget);
      expect(find.text('Chloe'), findsNothing);
      expect(
        find.descendant(
          of: _row('WhatsApp number'),
          matching: find.text('Add your number'),
        ),
        findsOneWidget,
      );
    });

    testPhone('shows the wait, and Sign out meanwhile', (t) async {
      final answer = Completer<void>();
      final app = _app();
      await app.pump(t);
      app.adapter.hold = answer.future;
      _router(app).go(Routes.studentAccount);
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.bySemanticsLabel('Loading'), findsOneWidget);
      expect(find.text('Sign out'), findsOneWidget);
      answer.complete();
      app.adapter.hold = null;
      await t.pumpAndSettle();
      expect(find.text('No holidays set'), findsOneWidget);
    });

    testPhone('Sign out goes to Sign in without reading the account again', (
      t,
    ) async {
      final app = await _onAccount(
        t,
        _app(
          reply: (o) => switch ((o.method, o.path)) {
            ('DELETE', '/api/v1/session') => ResponseBody.fromString('', 204),
            _ => null,
          },
        ),
      );
      expect(app.requestsTo('GET', _accountPath), hasLength(1));
      await _tap(t, find.text('Sign out'));
      expect(_at(app), Routes.signIn);
      expect(app.requestsTo('GET', _accountPath), hasLength(1));
    });

    testPhone('Sign out on all phones asks first, then goes to Sign in', (
      t,
    ) async {
      const notice = 'You are signed out on every phone and in every browser.';
      final app = await _onAccount(
        t,
        _app(
          reply: (o) => switch ((o.method, o.path)) {
            ('DELETE', '/api/v1/sessions') => jsonReply(200, {
              'notice': notice,
            }),
            _ => null,
          },
        ),
      );
      await _tap(t, find.text('Sign out on all phones'));
      expect(app.requestsTo('DELETE', '/api/v1/sessions'), isEmpty);
      await _tap(t, find.byKey(const ValueKey('calendar-sheet-confirm')));
      expect(_at(app), Routes.signIn);
      expect(find.text(notice), findsOneWidget);
    });

    testPhone('says when it could not load, and tries again', (t) async {
      var fail = true;
      final app = await _onAccount(
        t,
        _app(
          reply: (o) => o.path == _accountPath && fail
              ? errorReply(500, 'server_error')
              : null,
        ),
      );
      expect(find.text("Couldn't load your account."), findsOneWidget);
      expect(find.text('Sign out'), findsOneWidget);
      // Whose account it is, from the sign-in.
      expect(find.text('Mei Tan'), findsOneWidget);
      fail = false;
      await _tap(t, find.text('Try again'));
      expect(find.text("Couldn't load your account."), findsNothing);
      expect(find.text('No holidays set'), findsOneWidget);
      expect(app.requestsTo('GET', _accountPath), hasLength(2));
    });

    testPhone('a card changed on another phone and seen on "Your card" shows '
        'in the row on the way back', (t) async {
      var line = 'Visa ending 4242';
      final app = await _onAccount(
        t,
        _app(
          account: () => {
            ..._account(),
            'card': {'label': 'Your card', 'line': line},
          },
          reply: (o) => o.path == '/api/v1/student/card'
              ? jsonReply(200, _example('card'))
              : null,
        ),
      );
      await _tap(t, _row('Your card'));
      expect(_at(app), Routes.studentCard);
      line = 'Mastercard ending 5454';
      await _tap(t, find.byTooltip('Back'));
      expect(_at(app), Routes.studentAccount);
      expect(find.text(line), findsOneWidget);
      expect(find.text('Visa ending 4242'), findsNothing);
    });

    testPhone('reads again when pulled down', (t) async {
      var line = 'Chloe';
      final app = await _onAccount(t, _app(account: () => _accountWith(line)));
      line = 'Chloe and Ethan';
      // A pull of a quarter of the screen's height reads again.
      await t.fling(find.text('Holidays'), const Offset(0, 1200), 1500);
      await t.pumpAndSettle();
      expect(find.text('Chloe and Ethan'), findsOneWidget);
      expect(app.requestsTo('GET', _accountPath), hasLength(2));
    });

    testPhone('Google Calendar opens the app\'s own screen, not hicoach.app', (
      t,
    ) async {
      final sharing = FakeSharing();
      final app = await _onAccount(
        t,
        _app(
          sharing: sharing,
          reply: (o) =>
              o.method == 'GET' && o.path == '/api/v1/student/calendar'
              ? jsonReply(200, readExample('student_calendar'))
              : null,
        ),
      );
      await _tap(t, _row('Google Calendar'));
      expect(_at(app), Routes.studentCalendar);
      expect(sharing.opened, isEmpty);
      expect(app.requestsTo('GET', '/api/v1/student/calendar'), hasLength(1));
      expect(find.text('Disconnect'), findsOneWidget);
      final reads = app.requestsTo('GET', _accountPath).length;
      // Back returns to Account, whose line is read again (connected or
      // disconnected there).
      await _tap(t, find.byTooltip('Back'));
      expect(_at(app), Routes.studentAccount);
      expect(app.requestsTo('GET', _accountPath), hasLength(reads + 1));
    });

    testPhone('help, the terms and the privacy policy open on hicoach.app', (
      t,
    ) async {
      final sharing = FakeSharing();
      final app = await _onAccount(t, _app(sharing: sharing));
      for (final name in ['Help and contact', 'Terms', 'Privacy policy']) {
        await _tap(t, _row(name));
      }
      expect(sharing.opened.map((uri) => '$uri'), [
        'https://hicoach.app/support',
        'https://hicoach.app/terms',
        'https://hicoach.app/privacy',
      ]);
      expect(_at(app), Routes.studentAccount);
      expect(find.byType(SnackBar), findsNothing);
    });

    testPhone('a help page that will not open says where to read it', (
      t,
    ) async {
      await _onAccount(t, _app(sharing: FakeSharing(opens: false)));
      await _tap(t, _row('Privacy policy'));
      expect(
        find.text(
          "Couldn't open the page. You can read it at hicoach.app/privacy.",
        ),
        findsOneWidget,
      );
    });

    testPhone('Find a coach opens the app\'s own screen, and Back returns', (
      t,
    ) async {
      final sharing = FakeSharing();
      final app = await _onAccount(
        t,
        _app(
          sharing: sharing,
          reply: (o) => o.method == 'GET' && o.path == '/api/v1/student/explore'
              ? jsonReply(200, readExample('student_explore'))
              : null,
        ),
      );
      await _tap(t, _row('Find a coach'));
      expect(_at(app), Routes.studentFind);
      expect(sharing.opened, isEmpty);
      expect(find.text('Your area'), findsOneWidget);
      await _tap(t, find.byTooltip('Back'));
      expect(_at(app), Routes.studentAccount);
    });

    testPhone('Holidays opens the app\'s own screen, not hicoach.app', (
      t,
    ) async {
      final sharing = FakeSharing();
      final app = await _onAccount(
        t,
        _app(
          sharing: sharing,
          reply: (o) =>
              o.method == 'GET' && o.path == '/api/v1/student/holidays'
              ? jsonReply(200, readExample('student_holidays'))
              : null,
        ),
      );
      await _tap(t, _row('Holidays'));
      expect(_at(app), Routes.studentHolidays);
      expect(sharing.opened, isEmpty);
      expect(app.requestsTo('GET', '/api/v1/student/holidays'), hasLength(1));
      expect(find.text('Add a holiday'), findsOneWidget);
      // Back returns to Account.
      await _tap(t, find.byTooltip('Back'));
      expect(_at(app), Routes.studentAccount);
    });

    testPhone('"Your children" opens the app\'s own screen', (t) async {
      final app = await _onAccount(t, _app());
      await _tap(t, _row('Your children'));
      expect(_at(app), Routes.studentChildren);
      expect(find.text(_screen['intro'] as String), findsOneWidget);
      // Back returns to Account.
      await _tap(t, find.byTooltip('Back'));
      expect(_at(app), Routes.studentAccount);
    });
  });

  testPhone('"Your name" is changed, and Account shows the new name', (
    t,
  ) async {
    var name = 'Lisa Moh';
    final app = await _onAccount(
      t,
      _app(
        account: () => _account({'name': name}),
        reply: (o) {
          if (o.method != 'PATCH' || o.path != '/api/v1/me') return null;
          name = (o.data as Map)['name'] as String;
          return jsonReply(200, {
            'user': {
              ...userJson(sides: ['student']),
              'name': name,
            },
          });
        },
      ),
    );
    await _tap(t, _row('Your name'));
    expect(_at(app), Routes.studentName);
    expect(find.textContaining('Your coach sees it'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'Lisa Mok');
    await _tap(t, find.text('Save'));
    expect(_at(app), Routes.studentAccount);
    expect(
      find.descendant(of: _row('Your name'), matching: find.text('Lisa Mok')),
      findsOneWidget,
    );
  });

  for (final (row, typed, send) in [
    ('Your name', 'Lisa Mok', {'name': 'Lisa Mok'}),
    ('WhatsApp number', '8000 0001', {'whatsapp_number': '8000 0001'}),
  ]) {
    testPhone('"$row" sent again after a refusal: the reason goes, and a '
        'second tap sends nothing more', (t) async {
      final app = await _onAccount(
        t,
        _app(
          reply: (o) => o.method == 'PATCH'
              ? _refused(422, 'refused', 'Not like that.')
              : null,
        ),
      );
      await _tap(t, _row(row));
      await t.enterText(find.byType(TextField), typed);
      await _tap(t, find.text('Save'));
      expect(find.text('Not like that.'), findsOneWidget);
      expect(find.text(typed), findsOneWidget);

      final answer = Completer<void>();
      app.adapter.hold = answer.future;
      await t.tap(find.text('Save'));
      await t.pump(const Duration(milliseconds: 100));
      expect(find.text('Not like that.'), findsNothing);
      await t.tap(find.text('Save'), warnIfMissed: false);
      await t.pump(const Duration(milliseconds: 100));
      app.adapter.hold = null;
      answer.complete();
      await t.pumpAndSettle();
      final sent = app.requestsTo('PATCH', '/api/v1/me').toList();
      expect(sent, hasLength(2));
      expect(sent.last.data, send);
    });

    testPhone('"$row" typed on after a refusal: the reason goes', (t) async {
      await _onAccount(
        t,
        _app(
          reply: (o) => o.method == 'PATCH'
              ? _refused(422, 'refused', 'Not like that.')
              : null,
        ),
      );
      await _tap(t, _row(row));
      await t.enterText(find.byType(TextField), typed);
      await _tap(t, find.text('Save'));
      expect(find.text('Not like that.'), findsOneWidget);
      await t.enterText(find.byType(TextField), '$typed 2');
      await t.pump();
      expect(find.text('Not like that.'), findsNothing);
    });
  }

  group('the WhatsApp number', () {
    testPhone('is changed, and the row shows the new number', (t) async {
      var line = '+65 9123 4567';
      final app = await _onAccount(
        t,
        _app(
          account: () => _account({
            'whatsapp': {'label': 'WhatsApp number', 'line': line},
          }),
          reply: (o) {
            if (o.method != 'PATCH' || o.path != '/api/v1/me') return null;
            line = '+65 8000 0001';
            return jsonReply(200, {
              'user': userJson(
                sides: ['student'],
                whatsappNumber: '+6580000001',
              ),
            });
          },
        ),
      );
      await _tap(t, _row('WhatsApp number'));
      expect(_at(app), Routes.studentNumber);
      // The Ink band of every Account page.
      expect(find.byType(HcPageBand), findsOneWidget);
      expect(find.textContaining('Your coach uses it'), findsOneWidget);
      await t.enterText(find.byType(TextField), '8000 0001');
      await _tap(t, find.text('Save'));
      expect(app.requestsTo('PATCH', '/api/v1/me').single.data, {
        'whatsapp_number': '8000 0001',
      });
      expect(_at(app), Routes.studentAccount);
      expect(
        find.descendant(
          of: _row('WhatsApp number'),
          matching: find.text('+65 8000 0001'),
        ),
        findsOneWidget,
      );
    });

    testPhone('a refusal says why and keeps what was typed', (t) async {
      final app = await _onAccount(
        t,
        _app(
          reply: (o) => o.method == 'PATCH'
              ? _refused(
                  422,
                  'invalid_number',
                  "That doesn't look like a phone number.",
                )
              : null,
        ),
      );
      await _tap(t, _row('WhatsApp number'));
      await t.enterText(find.byType(TextField), '12');
      await _tap(t, find.text('Save'));
      expect(
        find.text("That doesn't look like a phone number."),
        findsOneWidget,
      );
      expect(find.text('12'), findsOneWidget);
      expect(_at(app), Routes.studentNumber);
    });
  });

  group('"Your children"', () {
    testPhone(
      'shows Chloe, kept on the list, with Tom and "Add another parent"',
      (t) async {
        await _onChildren(t, _app());
        for (final text in [
          'Your children',
          _screen['intro'] as String,
          'Chloe',
          '9 this year',
          'Chloe has had a lesson or class booked, so Chloe stays on your list.',
          'Parents: you and Tom Lee.',
          'Remove Tom Lee as a parent',
          'Add another parent',
          'Makes a link to send to the other parent. They sign in, and can then '
              "book for Chloe and see and change Chloe's lessons.",
        ]) {
          expect(find.text(text), findsWidgets, reason: text);
        }
        expect(find.text('Remove Chloe'), findsNothing);
        // The form to change the name and year, filled in.
        expect(
          t.widget<TextField>(_nameField(_chloe)).controller!.text,
          'Chloe',
        );
        expect(_inCard(_chloe, find.text('2017')), findsOneWidget);
        // "Add a child", at the end.
        expect(find.text('Add a child'), findsOneWidget);
        expect(find.text("Child's name"), findsOneWidget);
        expect(_button('Add child'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );

    testPhone(
      'a child with an open link shows it, to copy or send on WhatsApp',
      (t) async {
        final sharing = FakeSharing();
        await _onChildren(t, _app(sharing: sharing));
        expect(
          _inCard(
            _ethan,
            find.text(
              'Send this link to the other parent. It works once, until Sat 19 Dec.',
            ),
          ),
          findsOneWidget,
        );
        expect(
          _inCard(_ethan, find.text('hicoach.app/parent/K7QM4-XP2RD')),
          findsOneWidget,
        );
        expect(_inCard(_ethan, find.text('Add another parent')), findsNothing);
        expect(_inCard(_ethan, find.text('Remove Ethan')), findsOneWidget);
        await _tap(t, _inCard(_ethan, find.text('Copy')));
        expect(sharing.copied, [_inviteUrl]);
        expect(find.text('Link copied'), findsOneWidget);
        await _tap(t, _inCard(_ethan, find.text('Send on WhatsApp')));
        expect(sharing.opened.single.host, 'wa.me');
        expect(
          sharing.opened.single.toString(),
          (_kid(_ethan)['invite'] as Map)['whatsapp_url'],
        );
      },
    );

    testPhone('a phone without WhatsApp says to copy the link', (t) async {
      await _onChildren(t, _app(sharing: FakeSharing(opens: false)));
      await _tap(t, _inCard(_ethan, find.text('Send on WhatsApp')));
      expect(
        find.text("Couldn't open that app. Copy the link instead."),
        findsOneWidget,
      );
    });

    testPhone("a screen reader hears whose name, year and Save each is", (
      t,
    ) async {
      final semantics = t.ensureSemantics();
      await _onChildren(t, _app());
      for (final name in ['Chloe', 'Ethan']) {
        expect(find.bySemanticsLabel('Save $name'), findsOneWidget);
        expect(
          find.bySemanticsLabel(RegExp('^Birth year, $name')),
          findsOneWidget,
        );
      }
      semantics.dispose();
    });

    testPhone('Tom, as a second parent with his own link open, sees it', (
      t,
    ) async {
      final invite = _kid(_ethan)['invite'];
      await _onChildren(
        t,
        _app(
          reply: (o) => o.method == 'GET' && o.path == _childrenPath
              ? jsonReply(
                  200,
                  _screenWith([
                    _kid(_chloe, {
                      'parents_line': 'Parents: you and Lisa Moh.',
                      'parents': [
                        {
                          'id': 'lisa',
                          'name': 'Lisa Moh',
                          'removable': false,
                          'remove_label': null,
                        },
                      ],
                      'add_parent': null,
                      'invite': invite,
                    }),
                  ]),
                )
              : null,
        ),
      );
      expect(find.text('Parents: you and Lisa Moh.'), findsOneWidget);
      expect(find.textContaining('Remove Lisa'), findsNothing);
      expect(find.text('Send on WhatsApp'), findsOneWidget);
      expect(find.text('Add another parent'), findsNothing);
    });

    testPhone('a child with 4 parents says so, with no "Add another parent"', (
      t,
    ) async {
      const full = 'Chloe already has 4 parents, the most a child can have.';
      await _onChildren(
        t,
        _app(
          reply: (o) => o.method == 'GET' && o.path == _childrenPath
              ? jsonReply(
                  200,
                  _screenWith([
                    _kid(_chloe, {'add_parent': null, 'full_line': full}),
                  ]),
                )
              : null,
        ),
      );
      expect(find.text(full), findsOneWidget);
      expect(find.text('Add another parent'), findsNothing);
    });

    testPhone('with no child, says so and offers "Add a child"', (t) async {
      await _onChildren(
        t,
        _app(
          reply: (o) => o.method == 'GET' && o.path == _childrenPath
              ? jsonReply(200, _screenWith([]))
              : null,
        ),
      );
      expect(find.text("You haven't added a child yet"), findsOneWidget);
      expect(
        find.text('Add one below, and you can then book lessons for them.'),
        findsOneWidget,
      );
      expect(find.text('Add a child'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
    });

    testPhone('says when it could not load, and tries again', (t) async {
      var fail = true;
      await _onChildren(
        t,
        _app(
          reply: (o) => o.path == _childrenPath && fail
              ? errorReply(500, 'server_error')
              : null,
        ),
      );
      expect(find.text("Couldn't load your children."), findsOneWidget);
      fail = false;
      await _tap(t, find.text('Try again'));
      expect(find.text('9 this year'), findsOneWidget);
    });

    testPhone('adds a child, shows the notice and the screen it answers with, '
        'and the Account line is up to date on going back', (t) async {
      var line = 'Chloe and Ethan';
      final app = await _onChildren(
        t,
        _app(
          account: () => _accountWith(line),
          reply: (o) {
            if (o.method != 'POST' || o.path != _childrenPath) return null;
            line = 'Chloe, Ethan and Mia';
            return jsonReply(201, {
              'notice': 'Mia is added.',
              'screen': _screenWith([..._kids, _mia]),
            });
          },
        ),
      );
      final reads = app.requestsTo('GET', _childrenPath).length;
      await t.enterText(_addName, 'Mia ');
      await _pickYear(t, _years(), '2020');
      await _tap(t, _button('Add child'));
      expect(app.requestsTo('POST', _childrenPath).single.data, {
        'name': 'Mia',
        'birth_year': 2020,
      });
      expect(find.text('Mia is added.'), findsOneWidget);
      expect(_card('mia'), findsOneWidget);
      expect(find.text('6 this year'), findsOneWidget);
      // Redrawn from the answer, with no second request.
      expect(app.requestsTo('GET', _childrenPath), hasLength(reads));
      // The form is empty again.
      expect(t.widget<TextField>(_addName).controller!.text, isEmpty);
      expect(
        find.descendant(of: _years(), matching: find.text('Choose a year')),
        findsOneWidget,
      );
      // Its year too: the next child is sent without one.
      await t.enterText(_addName, 'Leo');
      await _tap(t, _button('Add child'));
      expect(app.requestsTo('POST', _childrenPath).last.data, {
        'name': 'Leo',
        'birth_year': null,
      });
      await _tap(t, find.byTooltip('Back'));
      expect(
        find.descendant(
          of: _row('Your children'),
          matching: find.text('Chloe, Ethan and Mia'),
        ),
        findsOneWidget,
      );
    });

    testPhone('sends only the birth year when only that was changed', (
      t,
    ) async {
      final app = await _onChildren(
        t,
        _app(
          reply: (o) => o.method == 'PATCH'
              ? jsonReply(200, {'notice': 'Saved.', 'screen': _screen})
              : null,
        ),
      );
      await _pickYear(t, _years(_ethan), '2018');
      await _tap(t, _inCard(_ethan, _button('Save')));
      expect(app.requestsTo('PATCH', '$_childrenPath/$_ethan').single.data, {
        'birth_year': 2018,
        'shown_birth_year': '${_kids.last['birth_year']}',
      });
    });

    testPhone('a name the other parent changed since: said on the card, what '
        'was typed stays, and Save then sends the name seen', (t) async {
      const said =
          'Nothing was done: somebody changed this, after you opened it. The '
          'name now: Ethan Lee.';
      var changed = false;
      final app = await _onChildren(
        t,
        _app(
          reply: (o) {
            if (o.method == 'PATCH') {
              changed = true;
              return _refused(409, 'child_changed', said);
            }
            return changed && o.path == _childrenPath
                ? jsonReply(
                    200,
                    _screenWith([
                      _kids.first,
                      _kid(_ethan, {'name': 'Ethan Lee'}),
                    ]),
                  )
                : null;
          },
        ),
      );
      await t.enterText(_nameField(_ethan), 'Ethan M');
      await _tap(t, _inCard(_ethan, _button('Save')));
      expect(_inCard(_ethan, find.text(said)), findsOneWidget);
      expect(
        t.widget<TextField>(_nameField(_ethan)).controller!.text,
        'Ethan M',
      );
      await _tap(t, _inCard(_ethan, _button('Save')));
      expect(app.requestsTo('PATCH', '$_childrenPath/$_ethan').last.data, {
        'name': 'Ethan M',
        'shown_name': 'Ethan Lee',
      });
    });

    testPhone('a birth year taken out again is sent as none', (t) async {
      final app = await _onChildren(
        t,
        _app(
          reply: (o) => o.method == 'PATCH'
              ? jsonReply(200, {'notice': 'Saved.', 'screen': _screen})
              : null,
        ),
      );
      await _pickYear(t, _years(_ethan), 'Choose a year');
      await _tap(t, _inCard(_ethan, _button('Save')));
      expect(app.requestsTo('PATCH', '$_childrenPath/$_ethan').single.data, {
        'birth_year': null,
        'shown_birth_year': '${_kids.last['birth_year']}',
      });
    });

    testPhone('birth years the other parent changed: the one picked here '
        'stays, the other follows', (t) async {
      var changed = false;
      await _onChildren(
        t,
        _app(
          reply: (o) => changed && o.path == _childrenPath
              ? jsonReply(
                  200,
                  _screenWith([
                    _kid(_chloe, {'birth_year': 2016}),
                    _kid(_ethan, {'birth_year': 2016}),
                  ]),
                )
              : null,
        ),
      );
      await _pickYear(t, _years(_ethan), '2018');
      changed = true;
      await t.drag(find.byType(Scrollable).first, const Offset(0, 1500));
      await t.pumpAndSettle();
      expect(_inCard(_chloe, find.text('2016')), findsOneWidget);
      expect(_inCard(_ethan, find.text('2018')), findsOneWidget);
    });

    testPhone('changes a child\'s name and birth year', (t) async {
      final app = await _onChildren(
        t,
        _app(
          reply: (o) =>
              o.method == 'PATCH' && o.path == '$_childrenPath/$_ethan'
              ? jsonReply(200, {
                  'notice': 'Ethan M is saved.',
                  'screen': _screenWith([
                    _kids.first,
                    _kid(_ethan, {
                      'name': 'Ethan M',
                      'birth_year': 2018,
                      'age_line': '8 this year',
                    }),
                  ]),
                })
              : null,
        ),
      );
      await t.enterText(_nameField(_ethan), 'Ethan M');
      await _pickYear(t, _years(_ethan), '2018');
      await _tap(t, _inCard(_ethan, _button('Save')));
      expect(app.requestsTo('PATCH', '$_childrenPath/$_ethan').single.data, {
        'name': 'Ethan M',
        'shown_name': 'Ethan',
        'birth_year': 2018,
        'shown_birth_year': '${_kids.last['birth_year']}',
      });
      expect(find.text('Ethan M is saved.'), findsOneWidget);
      expect(_inCard(_ethan, find.text('8 this year')), findsOneWidget);
      expect(
        t.widget<TextField>(_nameField(_ethan)).controller!.text,
        'Ethan M',
      );
    });

    testPhone('removes a child after asking; "Keep Ethan" changes nothing', (
      t,
    ) async {
      final app = await _onChildren(
        t,
        _app(
          reply: (o) =>
              o.method == 'DELETE' && o.path == '$_childrenPath/$_ethan'
              ? jsonReply(200, {
                  'notice': 'Ethan is removed.',
                  'screen': _screenWith([_kids.first]),
                })
              : null,
        ),
      );
      await _tap(t, find.text('Remove Ethan'));
      expect(find.text('Remove Ethan?'), findsOneWidget);
      expect(find.text('Ethan comes off your list.'), findsOneWidget);
      await _tap(t, find.text('Keep Ethan'));
      expect(app.requestsTo('DELETE', '$_childrenPath/$_ethan'), isEmpty);
      expect(_card(_ethan), findsOneWidget);

      await _tap(t, find.text('Remove Ethan'));
      await _tap(t, find.widgetWithText(OutlinedButton, 'Remove Ethan').last);
      expect(app.requestsTo('DELETE', '$_childrenPath/$_ethan'), hasLength(1));
      expect(find.text('Ethan is removed.'), findsOneWidget);
      expect(_card(_ethan), findsNothing);
      expect(_card(_chloe), findsOneWidget);
    });

    testPhone('a child whose parent they no longer are has the reason and '
        'nothing to change', (t) async {
      await _onChildren(
        t,
        _app(
          reply: (o) => o.method == 'GET' && o.path == _childrenPath
              ? jsonReply(
                  200,
                  _screenWith([
                    _kid(_chloe, {
                      'editable': false,
                      'add_parent': null,
                      'full_line': "You're no longer Chloe's parent.",
                    }),
                  ]),
                )
              : null,
        ),
      );
      final card = _card(_chloe);
      expect(
        find.descendant(
          of: card,
          matching: find.text("You're no longer Chloe's parent."),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.byType(TextField)),
        findsNothing,
      );
      expect(
        find.descendant(of: card, matching: find.text('Save')),
        findsNothing,
      );
    });

    testPhone('removes Tom as a parent after asking', (t) async {
      final app = await _onChildren(
        t,
        _app(
          reply: (o) =>
              o.method == 'DELETE' &&
                  o.path == '$_childrenPath/$_chloe/parents/$_tom'
              ? jsonReply(200, {
                  'notice': 'Tom Lee is no longer a parent of Chloe.',
                  'screen': _screenWith([
                    _kid(_chloe, {'parents_line': null, 'parents': <Object>[]}),
                    _kids.last,
                  ]),
                })
              : null,
        ),
      );
      await _tap(t, find.text('Remove Tom Lee as a parent'));
      expect(find.text('Remove Tom Lee as a parent?'), findsOneWidget);
      expect(find.text('Keep Tom Lee'), findsOneWidget);
      expect(
        find.textContaining(
          "Tom Lee can no longer book for Chloe or see the lessons and classes others book for Chloe.",
        ),
        findsOneWidget,
      );
      await _tap(
        t,
        find.widgetWithText(OutlinedButton, 'Remove Tom Lee as a parent').last,
      );
      expect(
        app.requestsTo('DELETE', '$_childrenPath/$_chloe/parents/$_tom'),
        hasLength(1),
      );
      expect(
        find.text('Tom Lee is no longer a parent of Chloe.'),
        findsOneWidget,
      );
      expect(find.text('Parents: you and Tom Lee.'), findsNothing);
    });

    testPhone('"Add another parent" shows the link it answers with', (t) async {
      final invite = _kid(_ethan)['invite'];
      final app = await _onChildren(
        t,
        _app(
          reply: (o) =>
              o.method == 'POST' &&
                  o.path == '$_childrenPath/$_chloe/parent_link'
              ? jsonReply(200, {
                  'link': invite,
                  'screen': _screenWith([
                    _kid(_chloe, {'add_parent': null, 'invite': invite}),
                    _kids.last,
                  ]),
                })
              : null,
        ),
      );
      await _tap(t, _inCard(_chloe, _button('Add another parent')));
      expect(
        app.requestsTo('POST', '$_childrenPath/$_chloe/parent_link'),
        hasLength(1),
      );
      expect(_inCard(_chloe, find.text('Send on WhatsApp')), findsOneWidget);
      expect(_inCard(_chloe, find.text('Add another parent')), findsNothing);
    });

    testPhone('a second tap while saving sends once', (t) async {
      final answer = Completer<void>();
      final app = await _onChildren(
        t,
        _app(
          reply: (o) => o.method == 'POST' && o.path == _childrenPath
              ? jsonReply(201, {
                  'notice': 'Mia is added.',
                  'screen': _screenWith([..._kids, _mia]),
                })
              : null,
        ),
      );
      await t.enterText(_addName, 'Mia');
      await _pickYear(t, _years(), '2020');
      app.adapter.hold = answer.future;
      await t.tap(_button('Add child'));
      await t.pump();
      await t.tap(_button('Add child'), warnIfMissed: false);
      await t.tap(_inCard(_ethan, _button('Save')), warnIfMissed: false);
      await t.pump();
      // What is being sent, and every other change, waits.
      expect([
        for (final box in t.widgetList<TextField>(find.byType(TextField)))
          box.enabled,
      ], everyElement(isFalse));
      for (final button in [
        _inCard(_chloe, _button('Add another parent')),
        _button('Remove Tom Lee as a parent'),
        _button('Remove Ethan'),
      ]) {
        expect(t.widget<ButtonStyleButton>(button).onPressed, isNull);
      }
      answer.complete();
      app.adapter.hold = null;
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', _childrenPath), hasLength(1));
      expect(app.requestsTo('PATCH', '$_childrenPath/$_ethan'), isEmpty);
    });

    group('a refusal says the server\'s sentence, keeps what was typed and '
        'changes nothing', () {
      Future<void> refusedAdd(
        WidgetTester t, {
        required String typed,
        required String? year,
        required ResponseBody answer,
        required String message,
      }) async {
        final app = await _onChildren(
          t,
          _app(
            reply: (o) =>
                o.method == 'POST' && o.path == _childrenPath ? answer : null,
          ),
        );
        await t.enterText(_addName, typed);
        if (year != null) await _pickYear(t, _years(), year);
        await _tap(t, _button('Add child'));
        expect(find.text(message), findsOneWidget);
        expect(t.widget<TextField>(_addName).controller!.text, typed);
        if (year != null) {
          expect(
            find.descendant(of: _years(), matching: find.text(year)),
            findsOneWidget,
          );
        }
        expect(_card(_chloe), findsOneWidget);
        expect(_card(_ethan), findsOneWidget);
        expect(app.requestsTo('GET', _childrenPath), hasLength(1));
      }

      testPhone('the same name twice', (t) async {
        const said = 'You already have a child called Ethan.';
        await refusedAdd(
          t,
          typed: 'Ethan',
          year: '2019',
          answer: _refused(422, 'child_twice', said),
          message: said,
        );
      });

      testPhone('put right and sent again, or pulled down, it is not said any '
          'more', (t) async {
        var refuse = true;
        await _onChildren(
          t,
          _app(
            reply: (o) => switch (o.method) {
              'POST' when refuse => errorReply(422, 'child_twice'),
              'POST' => jsonReply(201, {
                'notice': 'Mia is added.',
                'screen': _screenWith([..._kids, _mia]),
              }),
              _ => null,
            },
          ),
        );
        final said = find.text('test message for child_twice');
        await t.enterText(_addName, 'Ethan');
        await _tap(t, _button('Add child'));
        expect(said, findsOneWidget);
        await t.drag(find.byType(Scrollable).first, const Offset(0, 1500));
        await t.pumpAndSettle();
        expect(said, findsNothing);
        expect(t.widget<TextField>(_addName).controller!.text, 'Ethan');

        await _tap(t, _button('Add child'));
        expect(said, findsOneWidget);
        refuse = false;
        await t.enterText(_addName, 'Mia');
        await _tap(t, _button('Add child'));
        expect(said, findsNothing);
      });

      testPhone('left while the children are read again after it: told', (
        t,
      ) async {
        late final TestApp app;
        late final void Function() read;
        app = _app(
          reply: (o) {
            if (o.method != 'PATCH') return null;
            read = slow(app);
            return errorReply(409, 'child_changed');
          },
        );
        await _onChildren(t, app);
        final save = _inCard(_ethan, _button('Save'));
        await t.ensureVisible(save);
        await t.tap(save);
        for (var i = 0; i < 5; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(app.requestsTo('GET', _childrenPath), hasLength(2));
        await goTo(t, app, Routes.studentLessons);
        read();
        await t.pumpAndSettle();
        expect(find.text('test message for child_changed'), findsOneWidget);
      });

      testPhone('no name', (t) async {
        const said = "Type your child's name, up to 80 characters.";
        await refusedAdd(
          t,
          typed: '',
          year: '2019',
          answer: _refused(422, 'child_name', said),
          message: said,
        );
      });

      testPhone('no birth year', (t) async {
        const said = "Choose Mia's birth year.";
        await refusedAdd(
          t,
          typed: 'Mia',
          year: null,
          answer: _refused(422, 'child_birth_year', said),
          message: said,
        );
      });

      testPhone('a child who has had lessons, under that child', (t) async {
        const said =
            "Ethan has had a lesson or class booked, so Ethan can't be removed.";
        await _onChildren(
          t,
          _app(
            reply: (o) => o.method == 'DELETE'
                ? _refused(409, 'child_in_use', said)
                : null,
          ),
        );
        await _tap(t, find.text('Remove Ethan'));
        await _tap(t, find.widgetWithText(OutlinedButton, 'Remove Ethan').last);
        expect(_inCard(_ethan, find.text(said)), findsOneWidget);
        expect(_card(_ethan), findsOneWidget);
      });

      testPhone('another family\'s child, keeping the name typed', (t) async {
        const said = "That child isn't on your list.";
        await _onChildren(
          t,
          _app(
            reply: (o) =>
                o.method == 'PATCH' ? _refused(404, 'not_found', said) : null,
          ),
        );
        await t.enterText(_nameField(_ethan), 'Ethan M');
        await _tap(t, _inCard(_ethan, _button('Save')));
        expect(_inCard(_ethan, find.text(said)), findsOneWidget);
        expect(
          t.widget<TextField>(_nameField(_ethan)).controller!.text,
          'Ethan M',
        );
        expect(_inCard(_ethan, find.text('Ethan')), findsOneWidget);
      });

      testPhone('a child taken off the list meanwhile, who then goes from the '
          'screen', (t) async {
        const said = "That child isn't on your list.";
        var kids = _kids;
        await _onChildren(
          t,
          _app(
            reply: (o) => switch ((o.method, o.path)) {
              ('GET', _childrenPath) => jsonReply(200, _screenWith(kids)),
              ('PATCH', _) => _refused(404, 'not_found', said),
              _ => null,
            },
          ),
        );
        kids = [_kids.first];
        await _tap(t, _inCard(_ethan, _button('Save')));
        expect(find.text(said), findsOneWidget);
        expect(_card(_ethan), findsNothing);
        expect(_card(_chloe), findsOneWidget);
      });

      testPhone('a child removed again after a lost answer: says that the '
          'child is removed', (t) async {
        var sent = 0;
        var offline = false;
        await _onChildren(
          t,
          _app(
            reply: (o) {
              if (o.method == 'DELETE') {
                offline = ++sent == 1;
                return offline
                    ? noAnswer(o)
                    : _refused(
                        404,
                        'not_found',
                        "That child isn't on your list.",
                      );
              }
              if (o.path != _childrenPath) return null;
              return offline
                  ? noAnswer(o)
                  : jsonReply(
                      200,
                      _screenWith(sent > 0 ? [_kids.first] : _kids),
                    );
            },
          ),
        );
        for (var press = 1; press <= 2; press++) {
          expect(find.text('Ethan is removed.'), findsNothing);
          await _tap(t, _inCard(_ethan, find.text('Remove Ethan')));
          offline = false;
          await _tap(
            t,
            find.descendant(
              of: find.byType(BottomSheet),
              matching: find.text('Remove Ethan'),
            ),
          );
        }
        expect(find.text('Ethan is removed.'), findsOneWidget);
        expect(_card(_ethan), findsNothing);
        expect(sent, 2);
      });

      testPhone('a child taken off the list by the other parent: the Account '
          'line is up to date on going back', (t) async {
        var gone = false;
        await _onChildren(
          t,
          _app(
            account: () => _accountWith(gone ? 'Chloe' : 'Chloe and Ethan'),
            reply: (o) {
              if (o.method == 'PATCH') {
                gone = true;
                return errorReply(404, 'not_found');
              }
              return gone && o.path == _childrenPath
                  ? jsonReply(200, _screenWith([_kids.first]))
                  : null;
            },
          ),
        );
        await _tap(t, _inCard(_ethan, _button('Save')));
        await _tap(t, find.byTooltip('Back'));
        expect(
          find.descendant(
            of: _row('Your children'),
            matching: find.text('Chloe'),
          ),
          findsOneWidget,
        );
      });

      testPhone('one removal with its answer lost, then another child who is '
          "not found: the server's sentence, not that this one is removed", (
        t,
      ) async {
        const said = "That child isn't on your list.";
        await _onChildren(
          t,
          _app(
            reply: (o) => switch ((o.method, o.path)) {
              ('GET', _childrenPath) => jsonReply(
                200,
                _screenWith([..._kids, _mia]),
              ),
              ('DELETE', '$_childrenPath/$_ethan') => noAnswer(o),
              ('DELETE', _) => _refused(404, 'not_found', said),
              _ => null,
            },
          ),
        );
        for (final name in ['Ethan', 'Mia']) {
          await _tap(t, find.text('Remove $name'));
          await _tap(
            t,
            find.descendant(
              of: find.byType(BottomSheet),
              matching: find.text('Remove $name'),
            ),
          );
        }
        expect(_inCard('mia', find.text(said)), findsOneWidget);
        expect(find.text('Mia is removed.'), findsNothing);
      });

      testPhone('a parent already removed, who then goes from the card', (
        t,
      ) async {
        const said = 'You can only remove a parent you added.';
        var kids = _kids;
        await _onChildren(
          t,
          _app(
            reply: (o) => switch ((o.method, o.path)) {
              ('GET', _childrenPath) => jsonReply(200, _screenWith(kids)),
              ('DELETE', _) => _refused(409, 'parent_remove', said),
              _ => null,
            },
          ),
        );
        kids = [
          _kid(_chloe, {'parents_line': null, 'parents': <Object>[]}),
          _kids.last,
        ];
        await _tap(t, find.text('Remove Tom Lee as a parent'));
        await _tap(
          t,
          find
              .widgetWithText(OutlinedButton, 'Remove Tom Lee as a parent')
              .last,
        );
        expect(_inCard(_chloe, find.text(said)), findsOneWidget);
        expect(find.text('Remove Tom Lee as a parent'), findsNothing);
      });

      testPhone('a fifth parent', (t) async {
        const said = 'Chloe already has 4 parents, the most a child can have.';
        await _onChildren(
          t,
          _app(
            reply: (o) => o.path.endsWith('/parent_link')
                ? _refused(409, 'parent_limit', said)
                : null,
          ),
        );
        await _tap(t, _inCard(_chloe, _button('Add another parent')));
        expect(_inCard(_chloe, find.text(said)), findsOneWidget);
        expect(
          _inCard(_chloe, find.text('Add another parent')),
          findsOneWidget,
        );
      });

      testPhone('a parent this login did not add', (t) async {
        const said = 'Only the parent who sent the link can remove Tom Lee.';
        await _onChildren(
          t,
          _app(
            reply: (o) => o.method == 'DELETE'
                ? _refused(409, 'parent_remove', said)
                : null,
          ),
        );
        await _tap(t, find.text('Remove Tom Lee as a parent'));
        await _tap(
          t,
          find
              .widgetWithText(OutlinedButton, 'Remove Tom Lee as a parent')
              .last,
        );
        expect(_inCard(_chloe, find.text(said)), findsOneWidget);
        expect(find.text('Parents: you and Tom Lee.'), findsOneWidget);
      });
    });

    testPhone('fits large text', (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await _onAccount(t, _app());
      expect(t.takeException(), isNull);
      _router(app).push(Routes.studentChildren);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.ensureVisible(find.text('Remove Ethan'));
      await t.pumpAndSettle();
      await _tap(t, find.text('Remove Ethan'));
      expect(find.text('Ethan comes off your list.'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });

  testWidgets('the number screen scrolls to Save with large text on a phone', (
    t,
  ) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final app = await _onAccount(
      t,
      _app(
        reply: (o) => o.method == 'PATCH'
            ? _refused(
                422,
                'invalid_number',
                'Type your WhatsApp number, like 9123 4567, or with its '
                    'country code, like +60 12 345 6789.',
              )
            : null,
      ),
    );
    _router(app).push(Routes.studentNumber);
    await t.pumpAndSettle();
    // At this size the words above the box fill the screen.
    await t.scrollUntilVisible(
      find.byType(TextField),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '12');
    await t.ensureVisible(find.text('Save'));
    await _tap(t, find.text('Save'));
    expect(t.takeException(), isNull);
    expect(app.requestsTo('PATCH', '/api/v1/me'), hasLength(1));
    // The whole sentence, not cut short.
    final said = find.textContaining('like +60 12 345 6789.');
    expect(said, findsOneWidget);
    expect(t.renderObject<RenderParagraph>(said).didExceedMaxLines, isFalse);
  });
}
