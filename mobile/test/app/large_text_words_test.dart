import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/widgets/side_menu.dart';
import 'package:material_ui/material_ui.dart';

import '../features/chat/chat_test.dart' show chatApp, openLisa;
import '../features/holiday/holiday_change_screens_test.dart' show changeApp;
import '../features/home/home_screen_test.dart' show appWith, home;
import '../features/home/large_text_test.dart' show testAt;
import '../features/insights/earnings_screen_test.dart' show earningsApp;
import '../features/links/group_class_test.dart' as group_class;
import '../features/links/links_test.dart' as links;
import '../features/schedule/schedule_support.dart';
import '../features/setup/setup_screens_test.dart' as setup;
import '../features/students/students_screen_test.dart' show loadAppFonts;
import '../support/fake_api.dart';
import '../support/parse_example.dart';
import '../support/word_split.dart';
import 'sides_test.dart' show sidesApp;

const _phone = Size(390, 844);

/// Schedule with a group class today and one over earlier in the week, and a
/// connected Apple Calendar with busy times.
TestApp _busySchedule() => scheduleApp(
  schedule: example('coach_schedule')
    ..['calendar_label'] = 'Apple Calendar connected'
    ..['busy_label'] = 'Busy · Apple Calendar'
    ..['busy'] = [
      {
        'starts_at': '2026-12-12T17:00:00+08:00',
        'ends_at': '2026-12-12T18:00:00+08:00',
      },
    ]
    ..['group_classes'] = [
      classCard(),
      classCard(
        id: 'c0',
        start: '2026-12-08T15:00:00+08:00',
        end: '2026-12-08T16:30:00+08:00',
        ended: 'completed',
      ),
    ],
);

/// Down the screen's own list, past the fold at this text size.
Future<void> _scrollTo(WidgetTester t, Finder what) async {
  for (var i = 0; i < 50 && what.evaluate().isEmpty; i++) {
    await t.drag(find.byType(Scrollable).last, const Offset(0, -150));
    await t.pumpAndSettle();
  }
  await t.ensureVisible(what.first);
  await t.pumpAndSettle();
}

/// Coach screens audit, finding 1, on the screens the first pass
/// (large_text_test.dart) didn't open: with the phone's text at 200% a word or
/// an amount stays in one piece, and nothing runs out of its box.
void main() {
  for (final (name, open) in <(String, Future<void> Function(WidgetTester))>[
    (
      "Home's first days",
      (t) => appWith(
        home({
          'setup': readExample('coach_setup'),
          'today.lessons': <Object?>[],
          'today.next_lesson': null,
          'money.earned_cents': null,
          'money.wallet_cents': 0,
          'money.pending_cents': 0,
          'money.booked_cents': 38060,
        }),
      ).pump(t),
    ),
    (
      "Schedule's day",
      (t) async {
        await openSchedule(t, _busySchedule());
        await t.tap(find.text('Day').first);
        await t.pumpAndSettle();
        await _scrollTo(t, find.text("Beginners' clinic"));
      },
    ),
    (
      "Schedule's week",
      (t) async {
        await openSchedule(t, _busySchedule());
        await _scrollTo(t, find.text("Beginners' clinic"));
      },
    ),
    (
      'Students away',
      (t) async {
        await links.open(t, earningsApp(), Routes.studentsAwayIn('2027-01'));
        expect(find.text(r'-S$685.08'), findsOneWidget);
      },
    ),
    ('Your holidays', (t) => links.open(t, changeApp(), Routes.holidays)),
    ('Weekly hours', (t) => setup.open(t, setup.setupApp(), Routes.setupHours)),
    (
      'One day of the weekly hours',
      (t) async {
        await setup.open(t, setup.setupApp(), Routes.setupHours);
        await _scrollTo(t, find.text('Tue'));
        await t.tap(find.text('Tue'));
        await t.pumpAndSettle();
        await t.ensureVisible(find.byKey(const ValueKey('hours-also-all')));
        await t.tap(find.byKey(const ValueKey('hours-also-all')));
        await t.pumpAndSettle();
      },
    ),
    (
      'A group class',
      (t) => links.open(
        t,
        group_class.classApp(),
        Routes.groupClass(group_class.classId),
      ),
    ),
    (
      'Notifications',
      (t) async {
        await links.open(t, group_class.classApp(), Routes.notices);
        expect(find.text('Notifications'), findsOneWidget);
      },
    ),
    (
      'A new lesson from a chat',
      (t) async {
        await openLisa(
          t,
          chatApp(
            replies: {
              ('GET', '/api/v1/coach/students'): (_) =>
                  jsonReply(200, {'students': <Object?>[]}),
            },
          ),
        );
        await t.tap(find.byKey(const ValueKey('chat-add')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('add-lesson')));
        await t.pumpAndSettle();
        expect(find.text('Someone new'), findsOneWidget);
      },
    ),
  ]) {
    testAt('$name breaks no word in the middle', _phone, 2, (t) async {
      await t.runAsync(loadAppFonts);
      await open(t);
      expect(brokenWords(t), isEmpty);
    });
  }

  testAt(
    'someone new is asked for their side in whole words',
    const Size(320, 640),
    2,
    (t) async {
      await t.runAsync(loadAppFonts);
      await sidesApp(const []).pump(t);
      expect(find.text('How will you use HiCoach?'), findsOneWidget);
      expect(brokenWords(t), isEmpty);
    },
  );

  testAt("the leaderboard shows every student's whole name", _phone, 2, (
    t,
  ) async {
    await t.runAsync(loadAppFonts);
    await appWith(home()).pump(t);
    // The top scrolls too at large text: the list is the scroll area in it.
    await t.scrollUntilVisible(
      find.text('Alex Tan'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await t.pumpAndSettle();
    final name = t.renderObject<RenderParagraph>(
      find.descendant(
        of: find.text('Alex Tan'),
        matching: find.byType(RichText),
      ),
    );
    expect(name.didExceedMaxLines, isFalse);
    expect(
      name.getMinIntrinsicWidth(double.infinity),
      lessThan(name.size.width),
    );
  });

  testAt("the side menu's words stay whole", const Size(1280, 800), 2, (
    t,
  ) async {
    await t.runAsync(loadAppFonts);
    await appWith(
      home(),
      requests: readExample('coach_requests') as Map<String, dynamic>,
    ).pump(t);
    expect(find.byType(HcSideMenu), findsOneWidget);
    expect(brokenWords(t), isEmpty);
  });
}
