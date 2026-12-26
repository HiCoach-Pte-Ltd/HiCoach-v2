import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/media/media_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/browser_history.dart';
import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../lesson/disagreement_files_test.dart' show FakePicker, pdf;

// Report (a disagreement) about one of the family's places in a group class:
// a lesson's screen and box (student_disagreement_test.dart) with the place's
// own addresses, from the class's page and back to it.

const _id = '00000000-0000-4000-8000-000000000501';
const _place = 'place-1';
const _class = '/api/v1/student/group_classes/$_id';
const _path = '$_class/disagreements/$_place';
const _bucket = 'https://storage.googleapis.com/hicoach-media/';
const _button = 'Report for Chloe';
const _sent = 'Sent. Daniel is told, and HiCoach looks into it.';
const _words = 'Chloe waited until 8:30.';
const _closed = 'test message for cant_disagree';

Map<String, dynamic> _example(String name) =>
    readExample('student_$name')! as Map<String, dynamic>;

Map<String, dynamic> _action(String label) => {
  'place_id': _place,
  'label': label,
  'api_path': _path,
};

/// Declined by the coach, with nothing written yet.
Map<String, dynamic> get _open => {
  ..._example('group_class'),
  'disagreements': <Object>[],
  'report_disagreement': [_action(_button)],
};

Map<String, dynamic> _said({
  required String label,
  Map<String, dynamic>? report,
  Map<String, dynamic>? addFiles,
}) => {
  ..._open,
  'disagreements': [
    {
      'title': 'Disagreement',
      'line': 'Where it stands.',
      'messages': [
        {'label': label, 'text': _words, 'files': <Object>[]},
      ],
      'report': report,
      'add_files_button': addFiles,
    },
  ],
  'report_disagreement': <Object>[],
};

/// Lisa's phone on the class's page, which reads as the last answer left it.
Future<TestApp> _onClass(
  WidgetTester t,
  Map<String, dynamic> page, {
  ResponseBody? Function(RequestOptions)? reply,
}) async {
  t.view.physicalSize = const Size(390, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  var now = page;
  final app = TestApp(
    token: 'tok',
    overrides: [mediaPickerProvider.overrideWithValue(FakePicker(pdf: pdf()))],
    reply: (o) {
      if (reply?.call(o) case final first?) return first;
      if (o.path.startsWith(_bucket)) return jsonReply(200, null);
      final written = _said(
        label: 'You wrote',
        addFiles: _action('Add photos or PDFs'),
      );
      return switch ((o.method, o.path)) {
        (_, '/api/v1/me') => jsonReply(200, {
          'user': userJson(sides: ['student']),
        }),
        ('GET', '/api/v1/student/home') => jsonReply(200, _example('home')),
        ('GET', _class) => jsonReply(200, now),
        ('GET', _path) => jsonReply(200, {
          ..._example(
            identical(now, page) ? 'disagreement' : 'disagreement_written',
          ),
          'files_api_path': '$_path/files',
          'back_label': 'Back to the class',
        }),
        ('POST', '$_path/files') => jsonReply(
          201,
          _example('disagreement_upload'),
        ),
        ('POST', _path) || ('PUT', '$_path/files') => jsonReply(200, {
          'notice': _sent,
          'group_class': now = written,
        }),
        _ => errorReply(404, 'not_found'),
      };
    },
  );
  await app.pump(t);
  app.container.read(routerProvider).push(Routes.studentClass(_id));
  await t.pumpAndSettle();
  return app;
}

Future<void> _tap(WidgetTester t, String label) async {
  await t.ensureVisible(find.text(label));
  await t.pumpAndSettle();
  await t.tap(find.text(label));
  await t.pumpAndSettle();
}

String _at(TestApp app) => app.container.read(routerProvider).state.uri.path;

void main() {
  testWidgets('is written with a file, then more files are added, for that '
      'place', (t) async {
    final app = await _onClass(t, _open);
    await _tap(t, _button);
    expect(_at(app), Routes.studentClassDisagreement(_id, _place));
    await t.enterText(find.byType(TextField), _words);
    await _tap(t, 'Add a PDF');
    final told = browserHistory(t);
    await _tap(t, 'Send');
    expect(told.single.$2, isTrue, reason: "takes the form's place");
    final file = _example('disagreement_upload')['id'];
    expect(app.requestsTo('POST', _path).single.data, {
      'text': _words,
      'file_ids': [file],
    });
    expect(_at(app), Routes.studentClass(_id));
    for (final words in [_sent, 'You wrote', _words]) {
      expect(find.text(words), findsOneWidget, reason: words);
    }
    expect(find.text(_button), findsNothing);

    // The notice leaves the bottom of the screen, where Send is.
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    await _tap(t, 'Add photos or PDFs');
    await _tap(t, 'Add a PDF');
    await _tap(t, 'Send');
    expect(app.requestsTo('PUT', '$_path/files').single.data, {
      'file_ids': [file],
    });
    expect(_at(app), Routes.studentClass(_id));
  });

  testWidgets('sent from one week of the class, that page asks no more', (
    t,
  ) async {
    final app = await _onClass(t, _open);
    app.container
        .read(routerProvider)
        .push(Routes.studentClassLink(_id, week: '2026-12-16'));
    await t.pumpAndSettle();
    await _tap(t, _button);
    await t.enterText(find.byType(TextField), _words);
    await _tap(t, 'Send');
    expect(find.text('You wrote'), findsOneWidget);
    expect(find.text(_button), findsNothing);
  });

  testWidgets('a file on the class opens at the address the API gives', (
    t,
  ) async {
    const file = '$_path/files/file-1';
    final page = _said(label: 'Daniel wrote');
    final said = (page['disagreements'] as List).single as Map<String, dynamic>;
    ((said['messages'] as List).single as Map<String, dynamic>)['files'] = [
      {'id': 'file-1', 'label': 'Photo 1', 'api_path': file},
    ];
    final app = await _onClass(
      t,
      page,
      reply: (o) => o.path == file ? errorReply(409, 'file_checked') : null,
    );
    await _tap(t, 'Photo 1');
    expect(app.requestsTo('GET', file), hasLength(1));
    expect(find.text('test message for file_checked'), findsOneWidget);
  });

  testWidgets("the family's side is asked for under the coach's words", (
    t,
  ) async {
    final app = await _onClass(
      t,
      _said(label: 'Daniel wrote', report: _action('Send your side')),
    );
    expect(find.text('Daniel wrote'), findsOneWidget);
    await _tap(t, 'Send your side');
    expect(_at(app), Routes.studentClassDisagreement(_id, _place));
  });

  testWidgets('one that can no longer be sent goes back to the class and '
      'says so', (t) async {
    final app = await _onClass(
      t,
      _open,
      reply: (o) => o.path == _path && o.method == 'POST'
          ? errorReply(409, 'cant_disagree')
          : null,
    );
    await _tap(t, _button);
    await t.enterText(find.byType(TextField), _words);
    await _tap(t, 'Send');
    expect(_at(app), Routes.studentClass(_id));
    expect(find.text(_closed), findsOneWidget);
  });

  testWidgets('a server from before it offers nothing', (t) async {
    await _onClass(
      t,
      _example('group_class')
        ..remove('disagreements')
        ..remove('report_disagreement'),
    );
    expect(find.text('Your place is booked'), findsOneWidget);
    expect(find.text(_button), findsNothing);
  });
}
