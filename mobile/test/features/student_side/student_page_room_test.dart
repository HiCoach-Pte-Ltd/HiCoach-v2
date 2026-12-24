import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/widgets/page_foot.dart';
import 'package:hi_coach/features/chat/chat_parts.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/student_screens.dart';
import '../../support/word_split.dart';
import '../home/large_text_test.dart' show testAt;
import '../students/students_screen_test.dart' show loadAppFonts;

// Student app audit (24 Dec 2026): with very large text, or on a phone on its
// side, the bar at the bottom of these pages ran off the screen or left no
// room to read, and the keyboard hid the box being typed in.

/// The pages with a bar at the bottom, and whether they have a box to type in.
final _pages = <(String, String, bool)>[
  ('Booking', Routes.studentBook('daniel-reyes'), false),
  ('Moving a lesson', Routes.studentMove('l1'), true),
  ('A skipped week', Routes.studentSkippedWeek('w1'), true),
  ('Weather', Routes.studentWeather('l1'), false),
  ('A no-show', Routes.studentNoShow('l1'), false),
  ('A disagreement', Routes.studentDisagreement('l1'), true),
  ('WhatsApp number', Routes.studentNumber, true),
  ('Closing an account', Routes.studentCloseAccount, true),
  ('Password', Routes.studentPassword, true),
  ('A chat', Routes.studentChat('daniel-reyes'), true),
];

/// The chat with Daniel, with [over] in place of what the example says.
TestApp _chat(Map<String, dynamic> over) => studentAppWith(
  (o) => o.path.endsWith('chats/daniel-reyes')
      ? jsonReply(200, {...readExample('student_chat') as Map, ...over})
      : null,
);

void main() {
  for (final (phone, text) in const [
    (Size(320, 568), 2.0),
    (Size(320, 568), 3.1),
    (Size(568, 320), 1.3),
  ]) {
    for (final (name, route, _) in _pages) {
      testAt(
        '$name leaves half of the room to its page, '
        '${phone.height.toInt()} high',
        phone,
        text,
        (t) async {
          await t.runAsync(loadAppFonts);
          await openStudent(t, studentApp(), route);
          final room = t.getSize(find.byType(HcPageFoot));
          final page = find.descendant(
            of: find.byType(HcPageFoot),
            matching: find.byType(Expanded),
          );
          expect(
            t.getSize(page.first).height,
            greaterThanOrEqualTo(room.height / 2),
          );
        },
      );
    }
  }

  // 200 is what a phone's keyboard takes of 320.
  for (final (name, route, box) in _pages) {
    if (!box) continue;
    testAt(
      '$name shows the box over the keyboard on its side',
      const Size(568, 320),
      1.3,
      (t) async {
        await t.runAsync(loadAppFonts);
        await openStudent(t, studentApp(), route);
        final list = find.descendant(
          of: find.byType(HcPageFoot),
          matching: find.byType(Scrollable),
        );
        // A list builds what is far down only once it is scrolled near.
        while (find.byType(EditableText).evaluate().isEmpty) {
          await t.drag(list.first, const Offset(0, -100));
          await t.pumpAndSettle();
        }
        final field = find.byType(EditableText).last;
        await t.ensureVisible(field);
        await t.pumpAndSettle();
        await t.showKeyboard(field);
        t.view.viewInsets = const FakeViewPadding(bottom: 200);
        await t.pumpAndSettle();
        final typed = t.getRect(field);
        expect(typed.top, greaterThanOrEqualTo(0));
        expect(typed.bottom, lessThanOrEqualTo(120));
      },
    );
  }

  // 260 is what a phone's keyboard takes of 568.
  for (final (name, route, taps) in [
    ('Report a review', Routes.studentBook('daniel-reyes'), ['Report']),
    (
      'A new child in a class',
      Routes.studentClass('c1'),
      ['Add to the class', 'Add a child'],
    ),
  ]) {
    for (final text in [2.0, 3.1]) {
      testAt(
        "$name's box is over the keyboard in its sheet",
        const Size(320, 568),
        text,
        (t) async {
          await t.runAsync(loadAppFonts);
          await openStudent(t, studentApp(), route);
          for (final tap in taps) {
            while (find.text(tap).evaluate().isEmpty) {
              await t.drag(
                find.byType(Scrollable).first,
                const Offset(0, -300),
              );
              await t.pumpAndSettle();
            }
            await t.ensureVisible(find.text(tap).last);
            await t.pumpAndSettle();
            await t.tap(find.text(tap).last);
            await t.pumpAndSettle();
          }
          final field = find.byType(EditableText).last;
          await t.showKeyboard(field);
          t.view.viewInsets = const FakeViewPadding(bottom: 260);
          await t.pumpAndSettle();
          final box = t.getRect(field);
          expect(box.top, greaterThanOrEqualTo(0));
          expect(box.bottom, lessThanOrEqualTo(568 - 260));
        },
      );
    }
  }

  for (final (name, over, last) in [
    (
      'a chat they blocked',
      {
        'blocked': 'by_you',
        'blocked_line': 'You blocked Daniel. Unblock to send a message.',
      },
      'Unblock',
    ),
    (
      'a chat that asks for their number',
      {
        'can_write': false,
        'write_line': 'Add your WhatsApp number to send messages.',
      },
      'Add your WhatsApp number',
    ),
    (
      'a chat with no messages yet',
      {
        'messages': <Object>[],
        'conversation_id': null,
        'empty_line': 'Write to Daniel about lessons, times or places.',
      },
      'Send a photo or video on WhatsApp',
    ),
  ]) {
    testAt(
      '$name reads whole, and its button is in reach',
      const Size(320, 568),
      3.1,
      (t) async {
        await t.runAsync(loadAppFonts);
        await openStudent(t, _chat(over), Routes.studentChat('daniel-reyes'));
        expect(brokenWords(t), isEmpty);
        // The box has its name for a screen reader.
        if (find.byType(TextField).evaluate().isNotEmpty) {
          expect(
            t.getSemantics(find.byType(EditableText)).label,
            contains('Message'),
          );
        }
        final button = find.text(last);
        await t.ensureVisible(button);
        await t.pumpAndSettle();
        expect(button.hitTestable(), findsOneWidget);
      },
    );
  }

  for (final width in [320.0, 360.0]) {
    testAt(
      "a coach's name is whole over their chat and in Messages",
      Size(width, 640),
      1.3,
      (t) async {
        await t.runAsync(loadAppFonts);
        for (final route in [
          Routes.studentChat('daniel-reyes'),
          Routes.studentMessages,
        ]) {
          await openStudent(t, studentApp(), route);
          final name = find.text('Daniel Reyes').first;
          expect(
            t.renderObject<RenderParagraph>(name).didExceedMaxLines,
            isFalse,
          );
        }
      },
    );
  }

  testAt("the count of new messages isn't cut", const Size(320, 568), 3.1, (
    t,
  ) async {
    await t.runAsync(loadAppFonts);
    await openStudent(t, studentApp(), Routes.studentMessages);
    final count = find.descendant(
      of: find.byType(ChatRow),
      matching: find.text('2'),
    );
    final pill = find.ancestor(of: count, matching: find.byType(Container));
    expect(
      t.getSize(pill.first).height,
      greaterThanOrEqualTo(t.getSize(count).height),
    );
  });

  for (final (name, route) in [
    ('Lessons', Routes.studentLessons),
    ('Lessons', Routes.studentHistory),
    ('Messages', Routes.studentMessages),
    ('Account', Routes.studentAccount),
  ]) {
    for (final (phone, text) in const [
      (Size(320, 568), 3.1),
      (Size(568, 320), 1.0),
    ]) {
      // Two chats fit on a phone on its side, with nothing to scroll.
      if (name == 'Messages' && text == 1) continue;
      testAt(
        'the title of $route scrolls away with the list, '
        '${phone.height.toInt()} high',
        phone,
        text,
        (t) async {
          await t.runAsync(loadAppFonts);
          await openStudent(t, studentApp(), route);
          // The tab at the bottom has the same name.
          final title = find.text(name).first;
          final top = t.getRect(title).top;
          await t.drag(find.byType(Scrollable).first, const Offset(0, -60));
          await t.pumpAndSettle();
          expect(t.getRect(title).top, lessThan(top));
        },
      );
    }
    testAt(
      'the title of $route stays at the usual size',
      const Size(390, 844),
      1,
      (t) async {
        await openStudent(t, studentApp(), route);
        final top = t.getRect(find.text(name).first).top;
        await t.drag(find.byType(Scrollable).first, const Offset(0, -60));
        await t.pumpAndSettle();
        expect(t.getRect(find.text(name).first).top, top);
      },
    );
  }
}
