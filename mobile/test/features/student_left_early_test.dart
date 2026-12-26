import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_api.dart';
import '../support/parse_example.dart' show readExample;
import '../support/slow_answer.dart';
import '../support/find_words.dart';

const _side = '/api/v1/student';
const _id = '00000000-0000-4000-8000-000000000001';
const _lesson = '$_side/lessons/$_id';
const _code = 'K7QM4-XP2RD';
const _link = '$_side/lesson_links/$_code';
const _classId = '00000000-0000-4000-8000-000000000501';
const _class = '$_side/group_classes/$_classId';
const _weekId = '00000000-0000-4000-8000-000000000007';
const _week = '$_side/skipped_weeks/$_weekId';
const _review = '$_side/coaches/daniel-reyes/review';
const _booking = '$_side/coaches/daniel-reyes/booking';
const _chat = '$_side/chats/daniel-reyes';
const _holidays = '$_side/holidays';

/// What the server refuses with in these tests, as the family reads it.
final _refused = find.text('test message for refused');
ResponseBody _refuse() => errorReply(409, 'refused');

Map<String, dynamic> _example(String name) =>
    readExample('student_$name')! as Map<String, dynamic>;

/// The lesson with what each screen starts from.
Map<String, dynamic> get _theLesson => {
  ..._example('lesson'),
  'own_request': (_example('lesson_change')['lesson'] as Map)['own_request'],
};

/// Lisa's phone, signed in. Every write is refused unless [answers] has it, and
/// [gone] can't be read any more.
TestApp _app([
  Map<String, Object?> answers = const {},
  String? gone,
]) => TestApp(
  token: 'tok',
  reply: (o) {
    if (o.method != 'GET' && !o.path.endsWith('/read')) {
      final answer = answers[o.path];
      return answer == null ? _refuse() : jsonReply(200, answer);
    }
    if (o.path == gone) return errorReply(404, 'not_found');
    final json = switch (o.path) {
      '/api/v1/me' => {
        'user': userJson(sides: ['student']),
      },
      '$_side/home' => _example('home'),
      '$_side/account' => _example('account'),
      '$_side/lessons' => _example('lessons'),
      _lesson => _theLesson,
      '$_lesson/cancel' => _example('cancel'),
      '$_lesson/move' => _example('move'),
      '$_lesson/weather' => _example('weather'),
      '$_lesson/no_show' => _example('no_show'),
      '$_lesson/disagreement' => _example('disagreement'),
      _week => _example('skipped_week'),
      _review => _example('review'),
      '$_side/explore' => _example('explore'),
      _booking => _example('booking'),
      '$_booking/details' => {..._example('booking_details'), 'weekly': null},
      _chat => _example('chat'),
      '$_chat/read' => {'unread': 0},
      '$_side/chats' => _example('chats'),
      '$_side/children' => _example('children'),
      _holidays => _example('holidays'),
      _link => _example('lesson_link'),
      _class => _example('group_class'),
      '$_side/account_closure' => _example('account_closure_ready'),
      final p when p.endsWith('/change_preview') => _example(
        'holiday_change_preview',
      ),
      _ => null,
    };
    return json == null ? errorReply(404, 'not_found') : jsonReply(200, json);
  },
);

String _at(TestApp app) => app.container.read(routerProvider).state.uri.path;

/// Home, then each of [routes] over it.
Future<void> _open(WidgetTester t, TestApp app, List<String> routes) async {
  await app.pump(t);
  for (final route in routes) {
    app.container.read(routerProvider).push(route);
    await t.pumpAndSettle();
  }
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Finder _button(String label) => find.ancestor(
  of: find.text(label),
  matching: find.bySubtype<ButtonStyleButton>(),
);

Finder _inSheet(Finder f) =>
    find.descendant(of: find.byType(BottomSheet), matching: f);

void _testPhone(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, (t) async {
      t.view.physicalSize = const Size(390, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await body(t);
    });

/// One thing a family confirms: [open] gets as far as its button.
typedef _Case = ({
  String name,
  List<String> routes,
  Future<Finder> Function(WidgetTester t) button,

  /// Where it is sent, and what a yes answers.
  String path,
  Map<String, dynamic> yes,

  /// What a yes says.
  String said,

  /// The page a yes lands on when Back, or closing the sheet, came first.
  String backOn,
});

Map<String, dynamic> _changed(String notice) => {
  'notice': notice,
  'lesson': _example('lesson'),
};

final List<_Case> _cases = [
  (
    name: 'asking to move a lesson',
    routes: [Routes.studentLesson(_id), Routes.studentMove(_id)],
    button: (t) async {
      await _tap(t, find.words('7:00 am').first);
      return _button('Ask Daniel');
    },
    path: '$_lesson/move',
    yes: _changed('Daniel has your request.'),
    said: 'Daniel has your request.',
    backOn: Routes.studentLesson(_id),
  ),
  (
    name: 'reporting weather',
    routes: [Routes.studentLesson(_id), Routes.studentWeather(_id)],
    button: (t) async {
      await _tap(t, find.textContaining('11:05\u00A0am'));
      return _button('Report weather');
    },
    path: '$_lesson/weather',
    yes: _changed('Daniel has your report.'),
    said: 'Daniel has your report.',
    backOn: Routes.studentLesson(_id),
  ),
  (
    name: "reporting that the coach didn't show up",
    routes: [Routes.studentLesson(_id), Routes.studentNoShow(_id)],
    button: (_) async => _button('Yes, report it'),
    path: '$_lesson/no_show',
    yes: _changed('Daniel has your report.'),
    said: 'Daniel has your report.',
    backOn: Routes.studentLesson(_id),
  ),
  (
    name: 'reporting a problem',
    routes: [Routes.studentLesson(_id), Routes.studentDisagreement(_id)],
    button: (t) async {
      await t.enterText(find.byType(TextField), 'We played 30 min.');
      await t.pumpAndSettle();
      return _button('Send');
    },
    path: '$_lesson/disagreement',
    yes: _changed('Daniel has your side.'),
    said: 'Daniel has your side.',
    backOn: Routes.studentLesson(_id),
  ),
  (
    name: 'taking a request back',
    routes: [Routes.studentLesson(_id)],
    button: (_) async => _button('Take back request'),
    path:
        '$_lesson/requests/${(_theLesson['own_request'] as Map)['id']}'
        '/take_back',
    yes: _changed('Your request is taken back.'),
    said: 'Your request is taken back.',
    backOn: Routes.studentHome,
  ),
  (
    name: 'cancelling a lesson',
    routes: [Routes.studentLesson(_id)],
    button: (t) async {
      await _tap(t, find.text('Cancel lesson'));
      return _inSheet(_button('Cancel lesson'));
    },
    path: '$_lesson/cancel',
    yes: _changed('The lesson is cancelled.'),
    said: 'The lesson is cancelled.',
    backOn: Routes.studentLesson(_id),
  ),
  (
    name: 'asking for another time in a skipped week',
    routes: [Routes.studentSkippedWeek(_weekId)],
    button: (t) async {
      await _tap(t, find.bySemanticsLabel('Suggested, Sat 2 Jan, 10:00 am'));
      return _button('Ask Daniel');
    },
    path: _week,
    yes: _example('skipped_week_sent'),
    said: "Daniel has your request. You'll be told when Daniel answers.",
    backOn: Routes.studentHome,
  ),
  (
    name: 'saving a review',
    routes: [Routes.studentReview('daniel-reyes')],
    button: (t) async {
      await _tap(t, find.bySemanticsLabel('5 stars'));
      return _button('Save review');
    },
    path: _review,
    yes: _example('review_saved'),
    said: 'Thanks. Your review of Daniel is saved.',
    backOn: Routes.studentHome,
  ),
  (
    name: 'adding a child',
    routes: [Routes.studentChildren],
    button: (t) async {
      await t.enterText(find.byType(TextField).last, 'Mia');
      await t.pumpAndSettle();
      return _button('Add child');
    },
    path: '$_side/children',
    yes: {'notice': 'Mia is added.', 'screen': _example('children')},
    said: 'Mia is added.',
    backOn: Routes.studentHome,
  ),
  (
    name: 'changing the dates of a holiday',
    routes: [
      Routes.studentHolidays,
      Routes.studentHolidayChange('00000000-0000-4000-8000-000000000501'),
    ],
    button: (t) async {
      await _tap(t, _button('See what it changes'));
      return _inSheet(_button('Change dates'));
    },
    path: '$_holidays/00000000-0000-4000-8000-000000000501',
    yes: {'notice': 'The holiday is changed.', 'screen': _example('holidays')},
    said: 'The holiday is changed.',
    backOn: Routes.studentHolidays,
  ),
  (
    name: 'removing a holiday',
    routes: [Routes.studentHolidays],
    button: (t) async {
      await _tap(t, _button('Remove holiday'));
      return _inSheet(find.byType(FilledButton));
    },
    path: '$_holidays/00000000-0000-4000-8000-000000000501',
    yes: {'notice': 'The holiday is removed.', 'screen': _example('holidays')},
    said: 'The holiday is removed.',
    backOn: Routes.studentHome,
  ),
  (
    name: "accepting a coach's lesson",
    routes: [Routes.studentLink(_code)],
    button: (_) async => _button('Accept'),
    path: '$_link/accept',
    yes: {'notice': "You're booked.", 'lesson_link': _example('lesson_link')},
    said: "You're booked.",
    backOn: Routes.studentHome,
  ),
  (
    name: "declining a coach's lesson",
    routes: [Routes.studentLink(_code)],
    button: (t) async {
      await _tap(t, _button('Decline'));
      return _inSheet(_button('Decline'));
    },
    path: '$_link/decline',
    yes: {
      'notice': 'You declined this lesson.',
      'lesson_link': _example('lesson_link'),
    },
    said: 'You declined this lesson.',
    backOn: Routes.studentHome,
  ),
  (
    name: 'leaving the waiting list',
    routes: [Routes.studentClass(_classId)],
    button: (_) async => find.text('Take Ethan off the waiting list'),
    path: '$_class/stop_waiting',
    yes: {'notice': 'The place in line is given up.', 'group_class': null},
    said: 'The place in line is given up.',
    backOn: Routes.studentHome,
  ),
  (
    // The answer has no notice: the class's page says it.
    name: 'joining a class',
    routes: [Routes.studentClass(_classId)],
    button: (t) async {
      await _tap(t, _button('Add to the class').first);
      return _inSheet(_button('Add to the class'));
    },
    path: '$_class/join',
    yes: {
      'notice': null,
      'group_class': {..._example('group_class'), 'approvals': <Object>[]},
    },
    said: 'Daniel has been told. Chloe is in',
    backOn: Routes.studentClass(_classId),
  ),
  (
    name: "cancelling a class's place",
    routes: [Routes.studentClass(_classId)],
    button: (t) async {
      await _tap(t, find.text("Cancel Chloe's place"));
      return _button('Yes, cancel the place');
    },
    path: '$_class/leave',
    yes: {'notice': "Chloe's place is cancelled.", 'group_class': null},
    said: "Chloe's place is cancelled.",
    backOn: Routes.studentHome,
  ),
];

/// A family leaves a page, or closes a sheet, before a slow answer comes. What
/// they confirmed is sent once; the result or the refusal is told on the page
/// they are on now; and that page stays.
void main() {
  Future<void> away(WidgetTester t, TestApp app) =>
      goTo(t, app, Routes.studentAccount);

  int sent(TestApp app, String path) => app.adapter.requests
      .where((r) => r.method != 'GET' && r.path == path)
      .length;

  for (final c in _cases) {
    group(c.name, () {
      _testPhone('refused after leaving is told', (t) async {
        final app = _app();
        await _open(t, app, c.routes);
        await answeredAfter(t, app, await c.button(t), () => away(t, app));
        expect(sent(app, c.path), 1);
        expect(_refused, findsOneWidget);
        expect(_at(app), Routes.studentAccount);
      });

      _testPhone('done after leaving is told', (t) async {
        final app = _app({c.path: c.yes});
        await _open(t, app, c.routes);
        await answeredAfter(t, app, await c.button(t), () => away(t, app));
        expect(sent(app, c.path), 1);
        expect(find.textContaining(c.said), findsOneWidget);
        expect(_at(app), Routes.studentAccount);
      });

      _testPhone('an answer as Back is tapped closes no other page', (t) async {
        final app = _app({c.path: c.yes});
        await _open(t, app, c.routes);
        final button = await c.button(t);
        final router = app.container.read(routerProvider);
        await answeredAfter(t, app, button, () async {
          // A holiday's sheet closes as its button is pressed.
          for (var i = 0; c.path.startsWith(_holidays) && i < 5; i++) {
            await t.pump(const Duration(milliseconds: 100));
          }
          router.pop();
          await t.pump();
          await t.pump(const Duration(milliseconds: 50));
        });
        expect(find.textContaining(c.said), findsOneWidget);
        expect(sent(app, c.path), 1);
        expect(_at(app), c.backOn);
      });
    });
  }

  group('booking', () {
    Future<void> toSend(WidgetTester t, TestApp app) async {
      await _open(t, app, [Routes.studentBook('daniel-reyes')]);
      await _tap(t, find.words('7:00 am').first);
      await _tap(t, _button('Next'));
    }

    _testPhone('refused after leaving is told', (t) async {
      final app = _app();
      await toSend(t, app);
      await answeredAfter(t, app, _button('Book now'), () => away(t, app));
      expect(sent(app, _booking), 1);
      expect(_refused, findsOneWidget);
      expect(_at(app), Routes.studentAccount);
    });

    _testPhone('sent after leaving is told, and nothing opens over the page', (
      t,
    ) async {
      final app = _app({_booking: _example('booking_sent')});
      await toSend(t, app);
      await answeredAfter(t, app, _button('Book now'), () => away(t, app));
      expect(
        find.textContaining('Booking sent\nDaniel has to accept'),
        findsOneWidget,
      );
      expect(_at(app), Routes.studentAccount);
      expect(sent(app, _booking), 1);
    });
  });

  _testPhone('booked after leaving, with a payment to approve, says so', (
    t,
  ) async {
    const line = 'Your bank wants you to approve the S\$80 hold.';
    final app = _app({
      _booking: {
        ..._example('booking_sent'),
        'approve': {
          'lesson_id': _id,
          'line': line,
          'web_url': 'https://hicoach.app/account/pay/$_id',
        },
      },
    });
    await _open(t, app, [Routes.studentBook('daniel-reyes')]);
    await _tap(t, find.words('7:00 am').first);
    await _tap(t, _button('Next'));
    await answeredAfter(t, app, _button('Book now'), () => away(t, app));
    expect(find.textContaining(line), findsOneWidget);
  });

  group('a chat', () {
    _testPhone('a message refused after leaving is told', (t) async {
      final app = _app();
      await _open(t, app, [Routes.studentChat('daniel-reyes')]);
      await t.enterText(find.byKey(const ValueKey('chat-text')), 'See you.');
      await t.pump();
      await answeredAfter(
        t,
        app,
        find.byKey(const ValueKey('chat-send')),
        () => away(t, app),
      );
      expect(_refused, findsOneWidget);
    });

    _testPhone('Block refused after leaving is told', (t) async {
      final app = _app();
      await _open(t, app, [Routes.studentChat('daniel-reyes')]);
      await _tap(t, find.byKey(const ValueKey('chat-menu')));
      await _tap(t, find.byKey(const ValueKey('menu-block')));
      await answeredAfter(t, app, _button('Block Daniel'), () => away(t, app));
      expect(_refused, findsOneWidget);
    });
  });

  _testPhone('a heart refused after leaving is told', (t) async {
    final app = _app();
    await _open(t, app, [Routes.studentFind]);
    await answeredAfter(
      t,
      app,
      find.byKey(const ValueKey('heart-daniel-reyes')).first,
      () => away(t, app),
    );
    expect(_refused, findsOneWidget);
  });

  group('the WhatsApp number', () {
    Future<void> typed(WidgetTester t, TestApp app) async {
      await _open(t, app, [Routes.studentAccount, Routes.studentNumber]);
      await t.enterText(find.byType(TextField), '87654321');
      await t.pump();
    }

    _testPhone('refused after leaving is told', (t) async {
      final app = _app();
      await typed(t, app);
      await answeredAfter(t, app, _button('Save'), () => away(t, app));
      expect(_refused, findsOneWidget);
    });

    _testPhone('saved after leaving is told', (t) async {
      final app = _app({
        '/api/v1/me': {
          'user': userJson(sides: ['student']),
        },
      });
      await typed(t, app);
      await answeredAfter(t, app, _button('Save'), () => away(t, app));
      expect(find.text('WhatsApp number saved.'), findsOneWidget);
      expect(_at(app), Routes.studentAccount);
    });
  });

  _testPhone('closing the account, refused after leaving, is told', (t) async {
    final app = _app();
    await _open(t, app, [Routes.studentCloseAccount]);
    await t.enterText(find.byType(TextField), 'CLOSE');
    await t.pump();
    await answeredAfter(
      t,
      app,
      _button('Close my account'),
      () => away(t, app),
    );
    expect(_refused, findsOneWidget);
  });

  _testPhone('left while the lesson is read again after a refusal, it is '
      'still told', (t) async {
    final app = _app();
    await _open(t, app, [Routes.studentLesson(_id), Routes.studentMove(_id)]);
    await _tap(t, find.words('7:00 am').first);
    final refusal = slow(app);
    await t.tap(_button('Ask Daniel'));
    await t.pump();
    refusal();
    final read = slow(app);
    await t.pump(const Duration(milliseconds: 100));
    await away(t, app);
    read();
    await t.pumpAndSettle();
    expect(_refused, findsOneWidget);
  });

  _testPhone('a lesson found gone as Back is tapped moves to no other page', (
    t,
  ) async {
    final app = _app(const {}, '$_lesson/move');
    await _open(t, app, [Routes.studentLesson(_id)]);
    final answer = slow(app);
    final router = app.container.read(routerProvider)
      ..push(Routes.studentMove(_id));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    router.pop();
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    answer();
    await t.pumpAndSettle();
    expect(_at(app), Routes.studentLesson(_id));
  });

  _testPhone('a holiday whose question comes after Back asks nothing', (
    t,
  ) async {
    final app = _app();
    await _open(t, app, [Routes.studentAccount, Routes.studentHolidays]);
    await answeredAfter(t, app, _button('Remove holiday'), () async {
      app.container.read(routerProvider).pop();
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
    });
    expect(find.byType(BottomSheet), findsNothing);
    expect(_at(app), Routes.studentAccount);
  });

  _testPhone('a holiday whose question was never answered is not sent', (
    t,
  ) async {
    final app = _app();
    await _open(t, app, [Routes.studentHolidays]);
    await answeredAfter(t, app, _button('Remove holiday'), () => away(t, app));
    expect(app.adapter.requests.where((r) => r.method == 'DELETE'), isEmpty);
    expect(find.byType(BottomSheet), findsNothing);
  });
}
