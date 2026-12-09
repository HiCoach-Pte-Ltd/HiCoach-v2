import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import 'lesson_support.dart';

const jamesId = 'ece6dc8b-b141-50ea-b922-a510e1814fd2';

Finder button(String label) => find.widgetWithText(FilledButton, label);

/// The late cancellation after a waiver of [minutes].
ResponseBody waivedReply(RequestOptions o) {
  final minutes = (o.data as Map)['minutes'] as int;
  final body = example('coach_lesson_cancelled_late');
  final c = body['cancellation'] as Map<String, dynamic>;
  c['waived_minutes'] = minutes;
  c['waived_at'] = '2026-12-12T08:45:00+08:00';
  c['waived_line'] =
      'Waived Sat 12 Dec: James gets $minutes min of credit back.';
  (c['waiver'] as Map<String, dynamic>)['current_minutes'] = minutes;
  for (final opt in (c['waiver'] as Map)['options'] as List) {
    final m = opt as Map<String, dynamic>;
    m['button'] = m['minutes'] == minutes ? null : 'Change to ${m['label']}';
  }
  return jsonReply(200, body);
}

/// The late cancellation with 35 min already given.
void given35(Map<String, dynamic> j) {
  final c = j['cancellation'] as Map<String, dynamic>;
  c['waived_minutes'] = 35;
  c['waived_at'] = '2026-12-12T08:40:00+08:00';
  c['waived_line'] = 'Waived Sat 12 Dec: James gets 35 min of credit back.';
  (c['waiver'] as Map<String, dynamic>)['current_minutes'] = 35;
  for (final opt in (c['waiver'] as Map)['options'] as List) {
    final m = opt as Map<String, dynamic>;
    m['button'] = m['minutes'] == 35 ? null : 'Change to ${m['label']}';
  }
}

void main() {
  testPhone('the Late-cancel-waive board for James Wong, starting at the '
      'whole amount', (t) async {
    await pumpLesson(t, example: 'coach_lesson_cancelled_late');
    for (final s in [
      'Cancelled late',
      'James cancelled at 8:30 am today',
      'Inside your 24-hour cancellation window',
      "S\$80 charged to James's card",
      'Make an exception for James',
      'How much to give back?',
      '1 h',
      'of 1 h',
      'James gets this lesson back as 1 h of credit with you.',
      "Your earnings for this lesson don't change.",
    ]) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    expect(button('Waive late cancellation'), findsOneWidget);
    // The inline section replaces the action bar's button.
    expect(find.text('Give credit back'), findsNothing);
  });

  testPhone('stepping down to 35 min changes the line and the button', (
    t,
  ) async {
    await pumpLesson(t, example: 'coach_lesson_cancelled_late');
    for (var i = 0; i < 5; i++) {
      await t.tap(find.byTooltip('Give back less'));
      await t.pump();
    }
    await t.pumpAndSettle();
    expect(find.text('35 min'), findsOneWidget);
    expect(find.text('of 1 h'), findsOneWidget);
    expect(
      find.text('James gets 35 min of credit back with you.'),
      findsOneWidget,
    );
    expect(button('Give back 35 min'), findsOneWidget);
    expect(button('Waive late cancellation'), findsNothing);
  });

  testPhone('the stepper stops at 5 min and at 1 h', (t) async {
    await pumpLesson(t, example: 'coach_lesson_cancelled_late');
    IconButton less() => t.widget<IconButton>(
      find.widgetWithIcon(IconButton, Symbols.remove_rounded),
    );
    IconButton more() => t.widget<IconButton>(
      find.widgetWithIcon(IconButton, Symbols.add_rounded),
    );
    expect(more().onPressed, isNull);
    for (var i = 0; i < 11; i++) {
      await t.tap(find.byTooltip('Give back less'));
      await t.pump();
    }
    expect(find.text('5 min'), findsOneWidget);
    expect(less().onPressed, isNull);
    expect(more().onPressed, isNotNull);
    await t.tap(find.byTooltip('Give back more'));
    await t.pump();
    expect(find.text('10 min'), findsOneWidget);
  });

  testPhone('waiving posts the chosen minutes and shows the waived line with '
      '"Change"', (t) async {
    final app = await pumpLesson(
      t,
      example: 'coach_lesson_cancelled_late',
      waiverReply: waivedReply,
    );
    for (var i = 0; i < 5; i++) {
      await t.tap(find.byTooltip('Give back less'));
      await t.pump();
    }
    await t.tap(button('Give back 35 min'));
    await t.pumpAndSettle();
    final post = app
        .requestsTo('POST', '/api/v1/coach/lessons/$jamesId/waiver')
        .single;
    expect(post.data, {'minutes': 35});
    expect(
      find.text('Waived Sat 12 Dec: James gets 35 min of credit back.'),
      findsOneWidget,
    );
    expect(find.text('Change'), findsOneWidget);
    expect(find.text('Make an exception for James'), findsNothing);
    // Back on Home, it is read again.
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(app.requestsTo('GET', '/api/v1/coach/home').length, greaterThan(1));
  });

  testPhone('changing starts at the amount given; the button is "Change to '
      '50 min" and disabled at 35 min', (t) async {
    final app = await pumpLesson(
      t,
      example: 'coach_lesson_cancelled_late',
      change: given35,
      waiverReply: waivedReply,
    );
    expect(find.text('Make an exception for James'), findsNothing);
    await t.tap(find.text('Change'));
    await t.pumpAndSettle();
    expect(find.text('How much to give back?'), findsOneWidget);
    expect(find.text('35 min'), findsOneWidget);
    expect(
      t
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Change to 35 min'),
          )
          .onPressed,
      isNull,
    );
    for (var i = 0; i < 3; i++) {
      await t.tap(find.byTooltip('Give back more'));
      await t.pump();
    }
    await t.pump();
    expect(find.text('50 min'), findsOneWidget);
    expect(button('Change to 50 min'), findsOneWidget);
    expect(
      t.widget<FilledButton>(button('Change to 50 min')).onPressed,
      isNotNull,
    );
    await t.tap(button('Change to 50 min'));
    await t.pumpAndSettle();
    expect(
      app
          .requestsTo('POST', '/api/v1/coach/lessons/$jamesId/waiver')
          .single
          .data,
      {'minutes': 50},
    );
    expect(find.text('How much to give back?'), findsNothing);
    expect(
      find.text('Waived Sat 12 Dec: James gets 50 min of credit back.'),
      findsOneWidget,
    );
  });

  testPhone('button disabled while sending', (t) async {
    final gate = Completer<void>();
    final app = await pumpLesson(
      t,
      example: 'coach_lesson_cancelled_late',
      waiverReply: waivedReply,
    );
    app.adapter.hold = gate.future;
    await t.tap(button('Waive late cancellation'));
    await t.pump();
    expect(
      t.widget<FilledButton>(button('Waive late cancellation')).onPressed,
      isNull,
    );
    await t.tap(button('Waive late cancellation'), warnIfMissed: false);
    gate.complete();
    app.adapter.hold = null;
    await t.pumpAndSettle();
    expect(
      app.requestsTo('POST', '/api/v1/coach/lessons/$jamesId/waiver').length,
      1,
    );
  });

  testPhone('a refusal shows the API message and reads the lesson again', (
    t,
  ) async {
    final app = await pumpLesson(
      t,
      example: 'coach_lesson_cancelled_late',
      waiverReply: (_) => errorReply(409, 'not_waivable'),
    );
    await t.tap(button('Waive late cancellation'));
    await t.pumpAndSettle();
    expect(find.text('test message for not_waivable'), findsOneWidget);
    expect(app.requestsTo('GET', '/api/v1/coach/lessons/$jamesId').length, 2);
  });
}
