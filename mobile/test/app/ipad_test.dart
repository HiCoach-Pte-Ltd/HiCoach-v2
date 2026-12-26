import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/widgets/side_menu.dart';
import 'package:hi_coach/core/widgets/tab_bar.dart';
import 'package:material_ui/material_ui.dart';

import '../features/students/students_screen_test.dart' show loadAppFonts;
import '../support/coach_screens.dart';
import '../support/fake_api.dart';
import '../support/parse_example.dart';
import '../support/student_screens.dart';
import '../support/find_words.dart';

/// An 11-inch iPad either way up, and half of it beside another app.
const _upright = Size(820, 1180);
const _side = Size(1180, 820);
const _half = Size(507, 1180);

/// As an app on an iPad of [size].
void _onIpad(String name, Size size, Future<void> Function(WidgetTester) body) {
  testWidgets(name, (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    t.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(t.view.reset);
    try {
      await body(t);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

Future<void> _turn(WidgetTester t, Size to) async {
  t.view.physicalSize = to;
  await t.pumpAndSettle();
}

int _lines(WidgetTester t, String text) {
  final words = t.renderObject<RenderParagraph>(
    find.descendant(of: find.words(text), matching: find.byType(RichText)),
  );
  return {
    for (final box in words.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: text.length),
    ))
      box.top.round(),
  }.length;
}

/// The box that is typed in.
EditableText _typing(WidgetTester t) => t.widget(
  find.byWidgetPredicate((w) => w is EditableText && w.focusNode.hasFocus),
);

void main() {
  _onIpad('a suggested time keeps its day and hour on one line', _upright, (
    t,
  ) async {
    await t.runAsync(loadAppFonts);
    final booking = readExample('student_booking')! as Map<String, dynamic>;
    final app = studentAppWith(
      (o) => o.path == '/api/v1/student/coaches/daniel-reyes/booking'
          ? jsonReply(200, {
              ...booking,
              'suggested': {
                'label': 'Suggested',
                'starts': [
                  for (final hour in ['07', '08'])
                    {
                      'starts_at': '2026-12-13T$hour:00:00+08:00',
                      'label': 'Sun 13 Dec, ${int.parse(hour)}:00 am',
                      'ends_at': '2026-12-13T$hour:30:00+08:00',
                      'span': 'Sun 13 Dec, ${int.parse(hour)}:00 am',
                      'free': true,
                      'taken_line': null,
                      'busy': false,
                    },
                ],
              },
            })
          : null,
    );
    await openStudent(t, app, Routes.studentMove('l1'));
    expect(_lines(t, 'Sun 13 Dec, 9:00 am'), 1);
    expect(_lines(t, 'Wed 16 Dec, 8:00 am'), 1);

    app.container.read(routerProvider).go(Routes.studentBook('daniel-reyes'));
    await t.pumpAndSettle();
    expect(_lines(t, 'Sun 13 Dec, 7:00 am'), 1);
  });

  _onIpad(
    'turning it with a sheet open keeps the sheet and what is typed',
    _side,
    (t) async {
      await openCoach(t, coachApp(), Routes.groupClass('c1'));
      expect(find.byType(HcSideMenu), findsOneWidget);
      await t.tap(find.text('Edit title and description'));
      await t.pumpAndSettle();
      final title = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(EditableText),
      );
      await t.enterText(title.first, 'Half typed');
      for (final size in [_upright, _half, _side]) {
        await _turn(t, size);
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(_typing(t).controller.text, 'Half typed');
      }
    },
  );

  _onIpad(
    'the menu and the tabs change places at 1024',
    const Size(1024, 1366),
    (t) async {
      await openCoach(t, coachApp(), Routes.students);
      expect(find.byType(HcSideMenu), findsOneWidget);
      await _turn(t, const Size(1023, 1366));
      expect(find.byType(HcSideMenu), findsNothing);
      expect(find.byType(HcTabBar).hitTestable(), findsOneWidget);
    },
  );

  _onIpad(
    'a hardware keyboard: Tab, Enter, and Esc asks before it closes',
    _side,
    (t) async {
      await openCoach(t, coachApp(), Routes.groupClass('c1'));
      final edit = find.text('Edit title and description');
      bool onEdit() => FocusManager.instance.primaryFocus!.context!
          .findRenderObject()!
          .paintBounds
          .shift(
            (FocusManager.instance.primaryFocus!.context!.findRenderObject()!
                    as RenderBox)
                .localToGlobal(Offset.zero),
          )
          .contains(t.getCenter(edit));
      for (var i = 0; i < 20; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pump();
        if (onEdit()) break;
      }
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);

      // Nothing typed: Esc closes it.
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);

      await t.tap(edit);
      await t.pumpAndSettle();
      final boxes = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(EditableText),
      );
      await t.enterText(boxes.first, 'Half typed');
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
      expect(_typing(t), t.widget(boxes.at(1)));
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsNothing);
      expect(find.text('Half typed'), findsOneWidget);
    },
  );
}
