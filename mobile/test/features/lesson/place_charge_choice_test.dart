import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/widgets/refusal.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart' show readExample;
import '../../support/word_split.dart';
import '../home/large_text_test.dart' show testAt;
import '../links/links_test.dart'
    show lessonId, linksApp, open, sentBody, tapText, typeIn;
import '../students/students_screen_test.dart' show loadAppFonts;
import 'lesson_support.dart';

/// A coach moves a lesson link that somebody's card was already charged for,
/// and says whether anyone else pays the new place's distance charge (M242).
void main() {
  const path = '/api/v1/coach/lessons/$lessonId';
  const label = r'Charge S$30 for the distance';
  final charge =
      readExample('coach_place_charge_choice')! as Map<String, dynamic>;
  final choice = charge['choice'] as Map<String, dynamic>;
  final onLine = choice['on_line'] as String;
  final offLine = choice['off_line'] as String;

  Map<String, dynamic> lesson() =>
      (deepCopy(readExample('coach_lesson')) as Map<String, dynamic>)
        ..['edit'] = {
          'scopes': ['this_lesson'],
        };

  /// The sheet, once the place is emptied and the server has answered with
  /// each of [charges] in turn; the last one stays.
  Future<TestApp> openSheet(
    WidgetTester t, {
    List<Map<String, dynamic>?> charges = const [],
    List<int> saves = const [200],
  }) async {
    var asked = 0;
    var saved = 0;
    final answers = charges.isEmpty ? [charge] : charges;
    final app = await open(
      t,
      linksApp(
        lesson: lesson(),
        reply: (o) {
          if (o.path == '$path/place_charge') {
            final answer = answers[(asked++).clamp(0, answers.length - 1)];
            return answer == null
                ? errorReply(500, 'server_error')
                : jsonReply(200, answer);
          }
          if (o.method != 'PATCH') return null;
          return saves[(saved++).clamp(0, saves.length - 1)] == 200
              ? jsonReply(200, lesson())
              : jsonReply(409, {
                  'error': {
                    'code': 'place_charge_changed',
                    'message': 'Check it, then save again.',
                  },
                });
        },
      ),
      Routes.lesson(lessonId),
    );
    await tapText(t, 'Edit details');
    await typeIn(t, 'Place', '');
    await t.pumpAndSettle();
    return app;
  }

  Map<String, dynamic> lastSave(TestApp app) =>
      app.requestsTo('PATCH', path).last.data as Map<String, dynamic>;

  testPhone('it starts on, and is sent with what the sheet showed', (t) async {
    final app = await openSheet(t);
    expect(find.text(choice['line'] as String), findsOneWidget);
    expect(find.text(charge['line'] as String), findsNothing);
    expect(t.widget<Switch>(find.byType(Switch)).value, isTrue);
    expect(find.text(onLine), findsOneWidget);
    await tapText(t, 'Save');
    expect(sentBody(app, 'PATCH', path), {
      'scope': 'this_lesson',
      'location_name': '',
      'charge_distance': true,
      'shown': {'place_charge': charge['seen']},
    });
  });

  testPhone('switched off, it says what everyone pays then', (t) async {
    final app = await openSheet(t);
    await tapText(t, label);
    expect(find.text(offLine), findsOneWidget);
    expect(find.text(onLine), findsNothing);
    await tapText(t, 'Save');
    expect(lastSave(app)['charge_distance'], isFalse);
  });

  testPhone('without a choice there is no switch and no answer is sent', (
    t,
  ) async {
    final plain = readExample('coach_place_charge')! as Map<String, dynamic>;
    final app = await openSheet(t, charges: [plain]);
    expect(find.text(plain['line'] as String), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
    await tapText(t, 'Save');
    expect(lastSave(app), isNot(contains('charge_distance')));
    expect(lastSave(app)['shown'], {'place_charge': plain['seen']});
  });

  testPhone('another place starts on again', (t) async {
    await openSheet(t);
    await tapText(t, label);
    await typeIn(t, 'Place', 'Farrer');
    expect(find.byType(Switch), findsNothing);
    await typeIn(t, 'Place', '');
    await t.pumpAndSettle();
    expect(t.widget<Switch>(find.byType(Switch)).value, isTrue);
  });

  testPhone('changed since it was shown: nothing is saved, the sheet says '
      'how it is now, and keeps the answer', (t) async {
    final now = {
      ...charge,
      'choice': {...choice, 'off_line': r'Everyone pays S$90 now.'},
      'seen': 'newer',
    };
    final app = await openSheet(t, charges: [charge, now], saves: [409, 200]);
    await tapText(t, label);
    await tapText(t, 'Save');
    expect(find.byType(HcRefusal), findsOneWidget);
    expect(find.text('Check it, then save again.'), findsOneWidget);
    expect(find.text(r'Everyone pays S$90 now.'), findsOneWidget);
    // The lesson's page is as old as the sheet was.
    expect(app.requestsTo('GET', path), hasLength(2));
    await tapText(t, 'Save');
    expect(lastSave(app)['charge_distance'], isFalse);
    expect(lastSave(app)['shown'], {'place_charge': 'newer'});
    expect(find.text('Save'), findsNothing);
  });

  testPhone('changed since, and no choice any more: the switch goes', (
    t,
  ) async {
    final plain = readExample('coach_place_charge')! as Map<String, dynamic>;
    final app = await openSheet(t, charges: [charge, plain], saves: [409, 200]);
    await tapText(t, label);
    await tapText(t, 'Save');
    expect(find.byType(Switch), findsNothing);
    expect(find.text(plain['line'] as String), findsOneWidget);
    await tapText(t, 'Save');
    expect(lastSave(app), isNot(contains('charge_distance')));
  });

  testPhone('changed since, but the new answer does not come: the old one '
      'stays, which the server refuses again', (t) async {
    final app = await openSheet(t, charges: [charge, null], saves: [409]);
    await tapText(t, label);
    await tapText(t, 'Save');
    expect(find.text(offLine), findsOneWidget);
    await tapText(t, 'Save');
    expect(lastSave(app)['charge_distance'], isFalse);
    expect(lastSave(app)['shown'], {'place_charge': charge['seen']});
  });

  testPhone('a screen reader hears the choice, its state and what it does', (
    t,
  ) async {
    final h = t.ensureSemantics();
    await openSheet(t);
    expect(
      t.getSemantics(find.byType(SwitchListTile)),
      isSemantics(
        label: '$label\n$onLine',
        hasToggledState: true,
        isToggled: true,
        hasEnabledState: true,
        isEnabled: true,
        isFocusable: true,
        hasTapAction: true,
        hasFocusAction: true,
      ),
    );
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(textContrastGuideline));
    h.dispose();
  });

  // Held up, and on its side.
  for (final phone in const [Size(320, 568), Size(390, 844)]) {
    for (final text in [1.0, 2.0, 3.1]) {
      testAt('the choice reads whole', phone, text, (t) async {
        await t.runAsync(loadAppFonts);
        await openSheet(t);
        for (final size in [phone, phone.flipped]) {
          t.view.physicalSize = size;
          await t.pumpAndSettle();
          for (final line in [onLine, offLine]) {
            expect(find.text(line), findsOneWidget);
            expect(brokenWords(t), isEmpty);
            await tapText(t, label);
          }
          final tile = t.getSize(find.byType(SwitchListTile));
          expect(tile.height, greaterThanOrEqualTo(48));
        }
      });
    }
  }
}
