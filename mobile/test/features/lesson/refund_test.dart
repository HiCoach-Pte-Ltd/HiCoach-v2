import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import 'lesson_support.dart';

String label(int minutes) => minutes == 60 ? '1 h' : '$minutes min';

/// What the API says about giving credit back for a lesson that was taught,
/// with [given] minutes given so far. [open] is false once the 2 weeks are
/// over.
Map<String, dynamic> refund({int? given, bool open = true}) => {
  'waived_minutes': given,
  'waived_at': given == null ? null : '2026-12-12T12:30:00+08:00',
  'waived_line': given == null
      ? null
      : 'Given back Sat 12 Dec: Lisa gets ${label(given)} of credit.',
  'waiver': !open
      ? null
      : {
          'max_minutes': 60,
          'of_line': 'of 1 h',
          'current_minutes': given,
          'options': [
            for (var m = 5; m <= 60; m += 5)
              {
                'minutes': m,
                'label': label(m),
                'button': m == given
                    ? null
                    : given == null
                    ? 'Give back ${label(m)}'
                    : 'Change to ${label(m)}',
                'lines': [
                  m == 60
                      ? 'Lisa gets the whole lesson back as credit with you.'
                      : 'Lisa gets ${label(m)} of credit back with you.',
                  "Your earnings for this lesson don't change.",
                ],
              },
          ],
        },
};

/// Chloe's lesson once it has been taught: nothing left to do but give credit
/// back.
void taught(Map<String, dynamic> j, {int? given, bool open = true}) {
  j['series'] = null;
  j['cancel'] = null;
  j['edit'] = null;
  j['actions'] = open ? ['waive'] : <String>[];
  j['refund'] = refund(given: given, open: open);
}

void main() {
  testPhone('a taught lesson has "Give credit back", which opens the picker at '
      'the whole lesson and posts the amount chosen', (t) async {
    final id = (example('coach_lesson')['lesson'] as Map)['id'] as String;
    final app = await pumpLesson(
      t,
      change: taught,
      waiverReply: (o) {
        final body = example('coach_lesson');
        taught(body, given: (o.data as Map)['minutes'] as int);
        return jsonReply(200, body);
      },
    );
    expect(find.text('Make an exception for Lisa'), findsNothing);
    expect(find.text('Credit given back'), findsNothing);
    await t.ensureVisible(find.text('Give credit back'));
    await t.tap(find.text('Give credit back'));
    await t.pumpAndSettle();
    for (final s in [
      'How much to give back?',
      '1 h',
      'of 1 h',
      'Lisa gets the whole lesson back as credit with you.',
      "Your earnings for this lesson don't change.",
    ]) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    for (var i = 0; i < 6; i++) {
      await t.tap(find.byTooltip('Give back less'));
      await t.pump();
    }
    await t.tap(find.widgetWithText(FilledButton, 'Give back 30 min'));
    await t.pumpAndSettle();
    final post = app
        .requestsTo('POST', '/api/v1/coach/lessons/$id/waiver')
        .single;
    expect(post.data, {'minutes': 30});
    // The sheet has closed; the lesson says what was given, with "Change".
    expect(find.text('How much to give back?'), findsNothing);
    expect(find.text('Credit given back'), findsOneWidget);
    expect(
      find.text('Given back Sat 12 Dec: Lisa gets 30 min of credit.'),
      findsOneWidget,
    );
    expect(find.text('Change'), findsOneWidget);
    expect(find.text('Give credit back'), findsNothing);
  });

  testPhone('"Change" opens the picker at the amount given', (t) async {
    await pumpLesson(t, change: (j) => taught(j, given: 30));
    await t.ensureVisible(find.text('Change'));
    await t.tap(find.text('Change'));
    await t.pumpAndSettle();
    expect(find.text('How much to give back?'), findsOneWidget);
    expect(find.text('30 min'), findsOneWidget);
    await t.tap(find.byTooltip('Give back more'));
    await t.pump();
    expect(
      find.widgetWithText(FilledButton, 'Change to 35 min'),
      findsOneWidget,
    );
  });

  testPhone('once the 2 weeks are over the line stays, with no "Change"', (
    t,
  ) async {
    await pumpLesson(t, change: (j) => taught(j, given: 30, open: false));
    expect(
      find.text('Given back Sat 12 Dec: Lisa gets 30 min of credit.'),
      findsOneWidget,
    );
    expect(find.text('Change'), findsNothing);
    expect(find.text('Give credit back'), findsNothing);
  });

  testPhone('a lesson from a backend with no "refund" still opens', (t) async {
    await pumpLesson(t, change: (j) => j.remove('refund'));
    expect(find.text('Credit given back'), findsNothing);
  });
}
