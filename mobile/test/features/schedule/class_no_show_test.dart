import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/features/links/class_no_show.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/read_aloud.dart';
import '../links/group_class_test.dart' show classApp, classExample, classId;
import 'schedule_support.dart';

// A student's report that the coach didn't show up for a group class, as the
// coach answers it: in the requests and on the class itself.

const _line =
    "Lisa reported at 8:12 am that you didn't show up. If you agree, Lisa "
    "isn't charged for Chloe's place.";
const _by = "Answer by midnight. If you don't, Lisa isn't charged.";
const _settled =
    "You agreed that you didn't show up for Chloe, so Lisa isn't charged.";
const _report = {
  'id': 'place-1',
  'learner_name': 'Chloe',
  'line': _line,
  'answer_by_line': _by,
};
const _path = '/api/v1/coach/group_classes/$classId/no_show_reports/place-1';

Map<String, dynamic> _requests() => example('coach_requests')
  ..['requests'] = <Object>[]
  ..['class_no_show_reports'] = [
    {
      ..._report,
      'learner_photo_url': null,
      'answer_by': '2026-12-17T00:00:00+08:00',
      'group_class': {
        'id': classId,
        'title': "Beginners' clinic",
        'starts_at': '2026-12-16T08:00:00+08:00',
        'ends_at': '2026-12-16T09:00:00+08:00',
        'location_name': 'Kallang Tennis Centre',
      },
    },
  ];

Map<String, dynamic> _class(Map<String, dynamic> report) {
  final json = classExample();
  (json['group_class'] as Map<String, dynamic>)['no_show_reports'] = [report];
  return json;
}

void main() {
  testPhone("waits in the requests with a lesson's two answers", (t) async {
    final app = scheduleApp(
      requests: _requests(),
      answerReply: (_) => jsonReply(200, _class(_report)),
    );
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.scheduleRequests);
    await t.pumpAndSettle();
    for (final words in ['Chloe', "Beginners' clinic", _line, _by]) {
      expect(find.text(words), findsOneWidget, reason: words);
    }
    expect(find.text('Cancelled late'), findsNothing);
    final semantics = t.ensureSemantics();
    await t.pump();
    final heard = readAloud(t);
    expect(
      heard,
      containsAll(['I was there, Chloe, button', 'Agree, Chloe, button']),
    );
    // The card is named after the student, who isn't read again.
    expect(heard, isNot(contains(startsWith('Chloe'))));
    semantics.dispose();
    await t.tap(find.text('I was there'));
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', '$_path/decline'), hasLength(1));
    expect(
      find.text('Saved. The family is told you were there.'),
      findsOneWidget,
    );
  });

  testPhone('Agree in the requests is sent and said', (t) async {
    final app = scheduleApp(
      requests: _requests(),
      answerReply: (_) => jsonReply(200, _class(_report)),
    );
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.scheduleRequests);
    await t.pumpAndSettle();
    await t.tap(find.text('Agree'));
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', '$_path/agree'), hasLength(1));
    expect(find.text(classNoShowSaid(agree: true)), findsOneWidget);
  });

  testPhone('is answered on the class too, which then says how it was '
      'settled', (t) async {
    final app = classApp(
      details: _class(_report),
      reply: (o) => o.method == 'POST'
          ? jsonReply(
              200,
              _class({..._report, 'line': _settled, 'answer_by_line': null}),
            )
          : null,
    );
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.groupClass(classId));
    await t.pumpAndSettle();
    expect(find.text(_line), findsOneWidget);
    await t.ensureVisible(find.text('Agree'));
    await t.tap(find.text('Agree'));
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', '$_path/agree'), hasLength(1));
    expect(find.text(_settled), findsOneWidget);
    expect(find.text('I was there'), findsNothing);
  });

  group('a disagreement about the place', () {
    const path = '/api/v1/coach/group_classes/$classId/disagreements/place-1';
    const words = 'We waited until 8:30.';
    const line =
        "Lisa disagrees about Chloe's place. Send your side, then HiCoach "
        'decides.';
    const form = {
      'label': 'Report',
      'title': 'Report a problem with this class',
      'lines': ['You can send this once.'],
      'field': 'What happened?',
      'max_length': 1000,
      'files': {
        'label': 'Add photos or PDFs',
        'line': 'Up to 5 files, 10 MB each.',
        'left': 5,
        'max_bytes': 10485760,
      },
    };
    Map<String, dynamic> settled({
      Map<String, dynamic>? disagreement,
      Map<String, dynamic>? disagree,
    }) => _class({
      ..._report,
      'line': _settled,
      'answer_by_line': null,
      'disagreement': disagreement,
      'disagree': disagree,
    });
    Map<String, dynamic> said(String line, List<(String, String)> messages) => {
      'title': 'Disagreement',
      'line': line,
      'messages': [
        for (final (label, text) in messages)
          {
            'label': label,
            'text': text,
            'files': [
              {'id': 'file-1', 'label': 'Photo 1'},
            ],
          },
      ],
      'add_files': null,
    };

    testPhone('is sent from under how the report was settled', (t) async {
      final app = classApp(
        details: settled(disagree: form),
        reply: (o) => o.method == 'POST'
            ? jsonReply(
                200,
                settled(
                  disagreement: said('Lisa is told.', [('You wrote', words)]),
                ),
              )
            : null,
      );
      await app.pump(t);
      app.container.read(routerProvider).go(Routes.groupClass(classId));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Report'));
      await t.tap(find.text('Report'));
      await t.pumpAndSettle();
      expect(find.text('Report a problem with this class'), findsOneWidget);
      await t.enterText(find.byType(TextField).last, words);
      await t.pump();
      await t.tap(find.widgetWithText(FilledButton, 'Send'));
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', path).single.data, {'text': words});
      expect(find.text('You wrote'), findsOneWidget);
      expect(find.text('Report'), findsNothing);
      // A file is asked for under the place's own address.
      await t.ensureVisible(find.text('Photo 1'));
      await t.tap(find.text('Photo 1'));
      await t.pumpAndSettle();
      expect(app.requestsTo('GET', '$path/files/file-1'), hasLength(1));
    });

    testPhone("waits in the requests, and is answered on the class under the "
        "student's words", (t) async {
      final requests = _requests()
        ..['class_no_show_reports'] = <Object>[]
        ..['class_disagreements'] = [
          {
            'id': 'place-1',
            'learner_name': 'Chloe',
            'learner_photo_url': null,
            'line': line,
            'text': words,
            'group_class': (_requests()['class_no_show_reports'] as List)
                .first['group_class'],
          },
        ];
      final app = classApp(
        details: settled(
          disagreement: said(line, [('Lisa wrote', words)]),
          disagree: {...form, 'label': 'Send your side'},
        ),
        reply: (o) => o.path == '/api/v1/coach/requests'
            ? jsonReply(200, requests)
            : null,
      );
      await app.pump(t);
      app.container.read(routerProvider).go(Routes.scheduleRequests);
      await t.pumpAndSettle();
      expect(find.text(line), findsOneWidget);
      expect(find.text(words), findsOneWidget);
      expect(find.text('I was there'), findsNothing);
      await t.tap(find.text('Open the class'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Send your side'));
      expect(find.text('Lisa wrote'), findsOneWidget);
    });
  });
}
