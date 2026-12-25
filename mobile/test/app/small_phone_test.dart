import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/widgets/day_strip.dart';
import 'package:hi_coach/core/widgets/whole_text.dart';
import 'package:hi_coach/features/chat/chat_parts.dart' show ChatHeader;
import 'package:material_ui/material_ui.dart';

import '../features/home/large_text_test.dart' show testAt;
import '../features/students/students_screen_test.dart' show loadAppFonts;
import '../support/coach_screens.dart';
import '../support/controls.dart';
import '../support/fake_api.dart';
import '../support/parse_example.dart';
import '../support/student_screens.dart';
import '../support/word_split.dart';

/// A small phone, and the same with the whole page in view, so everything on
/// it is built.
const _phone = Size(320, 568);
const _tall = Size(320, 14000);

/// The words cut short, but for a chat's last message, which Messages shows
/// one line of at every size.
List<String> _cut(WidgetTester t) => [
  for (final object in t.allRenderObjects)
    if (object is RenderParagraph &&
        object.attached &&
        object.didExceedMaxLines &&
        !_lastMessages.contains(object.text.toPlainText()))
      object.text.toPlainText(),
];

const _lastMessages = {
  'Great, see you at 11.',
  'HiCoach: Court 3 today.',
  "HiCoach: Hi both, HiCoach here. Marcus's refund for Tuesday has gone "
      'through.',
  "You: Hi Priya, bring the new racket on Monday and we'll try it.",
};

/// Words drawn at less than one and a half times their size when twice is asked
/// for: beside a button they shrank to fit, where the button should go under
/// them. A week's days are left out: seven share the width.
List<String> _small(WidgetTester t) => [
  for (final e
      in find
          .descendant(
            of: find.byType(HcWholeWords),
            matching: find.byType(Text),
          )
          .evaluate())
    if (e.widget case Text(:final data?, :final textScaler?)
        when textScaler.scale(10) < 15 &&
            e.findAncestorWidgetOfExactType<HcDayStrip>() == null)
      data,
];

/// Under 44 by 44 on a 320px phone, and why that stands: seven days, or
/// Stats' seven weekdays, share the width, and Home's "See all rankings" is
/// words in a card that is one button.
final _tight = RegExp(
  r'^(\d+, )?(Mon|Tues|Wednes|Thurs|Fri|Satur|Sun|Tue|Wed|Thu|Sat)(day)?\b'
  r'|^See all rankings$',
);

/// Nothing that can be tapped is without a name or too small for a finger.
void _controlsAreFine(WidgetTester t) {
  final all = controls(t);
  expect(all, isNotEmpty);
  expect(all.where((c) => c.words.isEmpty), isEmpty);
  expect(
    all.where(
      (c) =>
          (c.size.width < 44 || c.size.height < 44) &&
          !_tight.hasMatch(c.words),
    ),
    isEmpty,
  );
}

void main() {
  for (final (name, route) in coachScreens) {
    testAt('coach $name reads whole and can be tapped', _tall, 2, (t) async {
      final h = t.ensureSemantics();
      await t.runAsync(loadAppFonts);
      await openCoach(t, coachApp(), route);
      expect(brokenWords(t), isEmpty);
      expect(_cut(t), isEmpty);
      expect(_small(t), isEmpty);
      _controlsAreFine(t);
      await expectLater(t, meetsGuideline(textContrastGuideline));
      // Nothing overflows on a real screen's height either.
      t.view.physicalSize = _phone;
      await t.pumpAndSettle();
      h.dispose();
    });
  }

  // The largest text an iPhone has: no word is split, and nothing runs off a
  // small phone, held up or on its side.
  for (final (name, route) in coachScreens) {
    testAt('coach $name keeps its words whole', _tall, 3.1, (t) async {
      await t.runAsync(loadAppFonts);
      await openCoach(t, coachApp(), route);
      expect(brokenWords(t), isEmpty);
      for (final phone in [_phone, _phone.flipped]) {
        t.view.physicalSize = phone;
        await t.pumpAndSettle();
      }
    });
  }

  // What opens when a button is tapped: a question, a sheet, another view.
  for (final (name, route, button) in [
    ('Withdraw', Routes.wallet, find.textContaining('Withdraw S')),
    ('Change what was given back', Routes.lesson('late'), find.text('Change')),
    ('Day', Routes.schedule, find.text('Day')),
    ('Cancel class', Routes.groupClass('c1'), find.text('Cancel class')),
    (
      'A name of two who ask for one time',
      Routes.scheduleRequests,
      find.text('Priya'),
    ),
    (
      'Edit title and description',
      Routes.groupClass('c1'),
      find.text('Edit title and description'),
    ),
  ]) {
    testAt('"$name" opens with its words whole', _phone, 3.1, (t) async {
      await t.runAsync(loadAppFonts);
      await openCoach(t, coachApp(), route);
      await _press(t, button);
      expect(brokenWords(t), isEmpty);
    });
  }

  testAt('the box to write in stands above the keyboard', _phone, 3.1, (
    t,
  ) async {
    await t.runAsync(loadAppFonts);
    await openCoach(t, coachApp(), Routes.chat('c1'));
    final box = find.byKey(const ValueKey('chat-text'));
    await t.tap(box);
    t.view.viewInsets = const FakeViewPadding(bottom: 260);
    await t.pumpAndSettle();
    expect(t.getRect(box).bottom, lessThanOrEqualTo(_phone.height - 260));
    expect(
      t.getRect(box).top,
      greaterThan(t.getRect(find.byType(ChatHeader)).bottom),
    );
  });

  // Bold text, a setting of the phone, makes every word wider.
  testAt('coach Rates reads whole in bold', _tall, 2, (t) async {
    await t.runAsync(loadAppFonts);
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(boldText: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await openCoach(t, coachApp(), Routes.settingsRates);
    expect(brokenWords(t), isEmpty);
  });

  for (final (name, route) in studentScreens) {
    testAt('student $name can be tapped', _tall, 2, (t) async {
      final h = t.ensureSemantics();
      await t.runAsync(loadAppFonts);
      await openStudent(t, studentApp(), route);
      expect(_small(t), isEmpty);
      _controlsAreFine(t);
      await expectLater(t, meetsGuideline(textContrastGuideline));
      t.view.physicalSize = _phone;
      await t.pumpAndSettle();
      h.dispose();
    });
  }

  testAt("a long name on a student's Home stays whole", _tall, 2, (t) async {
    await t.runAsync(loadAppFonts);
    final home = readExample('student_home') as Map<String, dynamic>;
    (home['next_lesson'] as Map)['title'] = 'Tennis with Ananthapadmanabha';
    final user = userJson(sides: ['student'])..['name'] = 'Muhammad Nur';
    final app = studentAppWith(
      (o) => switch (o.path) {
        '/api/v1/me' => jsonReply(200, {'user': user}),
        '/api/v1/student/home' => jsonReply(200, home),
        _ => null,
      },
    );
    await openStudent(t, app, Routes.studentHome);
    expect(find.text('Hi Muhammad'), findsOneWidget);
    expect(find.text('Tennis with Ananthapadmanabha'), findsOneWidget);
    expect(brokenWords(t), isEmpty);
  });

  // The pages before someone is in, and those a new login is asked first.
  for (final (name, user, route) in [
    ('Sign in', null, Routes.signIn),
    ('Sign in with email', null, Routes.signInEmail),
    ('A forgotten password', null, Routes.signInForgot),
    ('Your name', userJson(nameNeeded: true), Routes.yourName),
    ('Your number', userJson(whatsappNumber: null), Routes.yourNumber),
    ('Student or coach', userJson(sides: []), Routes.welcome),
  ]) {
    testAt('$name reads whole and can be tapped', _tall, 2, (t) async {
      final h = t.ensureSemantics();
      await t.runAsync(loadAppFonts);
      final app = TestApp(
        token: user == null ? null : 'tok',
        reply: (o) => o.path == '/api/v1/me' && user != null
            ? jsonReply(200, {'user': user})
            : errorReply(404, 'not_found'),
      );
      await app.pump(t);
      final router = app.container.read(routerProvider)..go(route);
      await t.pumpAndSettle();
      expect(router.state.uri.toString(), route);
      expect(brokenWords(t), isEmpty);
      expect(_cut(t), isEmpty);
      expect(_small(t), isEmpty);
      _controlsAreFine(t);
      await expectLater(t, meetsGuideline(textContrastGuideline));
      t.view.physicalSize = _phone;
      await t.pumpAndSettle();
      h.dispose();
    });
  }

  // A sheet or a question is opened on a small phone, and its last button can
  // be reached: several ran off the bottom with no way to scroll to it.
  for (final (name, route, opens, last) in [
    (
      'cancelling a weekly lesson',
      Routes.lesson('l1'),
      find.text('Cancel'),
      find.text('Go back'),
    ),
    (
      'moving a weekly lesson',
      Routes.lesson('l1'),
      find.text('Reschedule'),
      find.text('Go back'),
    ),
    (
      'changing a weekly lesson',
      Routes.lesson('l1'),
      find.text('Edit details'),
      find.text('Go back'),
    ),
    (
      "a chat's menu",
      Routes.chat('c1'),
      find.byTooltip('Report or block'),
      find.byKey(const ValueKey('menu-block')),
    ),
    (
      'what to send in a chat',
      Routes.chat('c1'),
      find.byKey(const ValueKey('chat-add')),
      find.byKey(const ValueKey('add-whatsapp')),
    ),
    (
      'a new address for the booking page',
      Routes.invite,
      find.text('Change'),
      find.text('Save'),
    ),
    (
      'disconnecting Google Calendar',
      Routes.settingsCalendar,
      find.text('Disconnect'),
      find.text('Disconnect').last,
    ),
    (
      'picking a day for a new lesson',
      Routes.lessonLink,
      find.text('Mon 14 Dec'),
      find.text('OK'),
    ),
  ]) {
    testAt('$name fits and can be finished', _phone, 2, (t) async {
      await t.runAsync(loadAppFonts);
      await openCoach(t, coachApp(), route);
      await _press(t, opens);
      expect(brokenWords(t), isEmpty);
      await _reach(t, last);
    });
  }

  testAt('a login that could not be made a coach can go back', _phone, 2, (
    t,
  ) async {
    await t.runAsync(loadAppFonts);
    final app = studentApp();
    await openStudent(t, app, Routes.studentAccount);
    await _press(t, find.text('Start coaching on HiCoach'));
    await _reach(t, find.text('Go back'));
  });

  // The example text names the box until something is typed, and then goes. It
  // is still the same box: with a screen reader on, a browser made a new empty
  // one at each letter.
  for (final (name, route, box) in [
    ('Search by name', Routes.students, find.byType(TextField)),
    ('Search your students', Routes.lessonLink, find.byType(TextField).first),
    ('Message', Routes.chat('c1'), find.byKey(const ValueKey('chat-text'))),
    ('Your note about Chloe', Routes.student('l1'), find.byType(TextField)),
  ]) {
    testAt('"$name" is said once something is typed', _tall, 1, (t) async {
      final h = t.ensureSemantics();
      await openCoach(t, coachApp(), route);
      final before = t.getSemantics(box).id;
      await t.enterText(box, 'Li');
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(t.getSemantics(box), isSemantics(label: name, value: 'Li'));
      expect(t.getSemantics(box).id, before);
      h.dispose();
    });
  }
}

/// Scrolls to [what] and taps it.
Future<void> _press(WidgetTester t, Finder what) async {
  await _reach(t, what);
  await t.tap(what);
  await t.pumpAndSettle();
}

/// [what] can be brought where a finger reaches it.
Future<void> _reach(WidgetTester t, Finder what) async {
  if (what.evaluate().isEmpty) {
    await t.scrollUntilVisible(what, 200);
  } else {
    await t.ensureVisible(what);
  }
  await t.pumpAndSettle();
  expect(what.hitTestable(), findsOneWidget);
}
