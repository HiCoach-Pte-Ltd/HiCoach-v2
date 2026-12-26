import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:dio/dio.dart';
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/media/media_picker.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/features/student_side/student_models.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/browser_history.dart';
import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../lesson/disagreement_files_test.dart'
    show FakePicker, FakeSharing, OverTheApp, pdf;
import '../../support/find_words.dart';

// Report (a disagreement) with photos and PDFs (piece A10, 3): the lesson's
// "Report", "Send your side" and "Add photos or PDFs" open the Report screen,
// and the lesson shows what each side wrote, on the API's example answers
// (docs/api/examples/student_disagreement*.json). The app says only the
// API's words, apart from the coach app's file buttons.

const _id = '00000000-0000-4000-8000-000000000001';
const _lessonPath = '/api/v1/student/lessons/$_id';
const _path = '$_lessonPath/disagreement';
const _filesPath = '$_path/files';
const _lessons = '/api/v1/student/lessons';
const _bucket = 'https://storage.googleapis.com/hicoach-media/';
const _sent = 'Sent. Daniel is told, and HiCoach looks into it.';
const _added = 'Added. Daniel is told.';
const _cantDisagree =
    "That can't be sent now: it was sent already, or the 48 hours after the "
    'lesson are over.';
const _noUpload = "The upload didn't arrive. Try again.";
const _lisaWords = 'Daniel left at 11:30, half an hour early.';
const _danielWords = 'We finished at 12, as booked.';
const _decision =
    'HiCoach looked at both sides: half the lesson goes back to Lisa.';

Map<String, dynamic> _example(String name) =>
    readExample('student_$name')! as Map<String, dynamic>;

Map<String, dynamic> get _sentAnswer => _example('disagreement_sent');

/// The lesson once the family has written, as the API answers a send.
Map<String, dynamic> get _writtenLesson =>
    _sentAnswer['lesson'] as Map<String, dynamic>;

/// The lesson after it ended, offering Report and nothing written yet.
Map<String, dynamic> get _endedLesson => {
  ..._writtenLesson,
  'disagreement': null,
  'report_disagreement': {'label': 'Report', 'api_path': _path},
  'add_disagreement_files': null,
};

/// The written screen once file [id] is among what Lisa sent.
Map<String, dynamic> _withFile(String id) {
  final screen = _example('disagreement_written');
  final written = screen['disagreement'] as Map<String, dynamic>;
  final message = (written['messages'] as List).single as Map<String, dynamic>;
  return {
    ...screen,
    'disagreement': {
      ...written,
      'messages': [
        {
          ...message,
          'files': [
            ...message['files'] as List,
            {'id': id, 'label': 'Photo 3', 'api_path': '$_filesPath/$id'},
          ],
        },
      ],
    },
  };
}

/// What Daniel wrote first, with one PDF.
Map<String, dynamic> get _danielFirst => {
  'title': 'Disagreement',
  'line':
      'Daniel disagrees about this lesson. Send your side, then HiCoach '
      'decides.',
  'messages': [
    {
      'label': 'Daniel wrote',
      'text': _danielWords,
      'files': [
        {
          'id': 'daniel-file',
          'label': 'attendance.pdf',
          'api_path': '$_filesPath/daniel-file',
        },
      ],
    },
  ],
  'add_files': null,
};

/// The lesson when Daniel wrote first: "Send your side" under his words.
Map<String, dynamic> get _danielFirstLesson => {
  ..._endedLesson,
  'disagreement': _danielFirst,
  'report_disagreement': {'label': 'Send your side', 'api_path': _path},
};

/// The screen when Daniel wrote first: his words, then the form.
Map<String, dynamic> get _danielFirstScreen {
  final form = _example('disagreement');
  return {
    ...form,
    'disagreement': _danielFirst,
    'disagree': {
      ...form['disagree'] as Map<String, dynamic>,
      'label': 'Send your side',
      'title': 'Your side',
    },
  };
}

/// HiCoach decided: its words last, nothing more to send or add.
Map<String, dynamic> _decided(Map<String, dynamic> withDisagreement) {
  final written = withDisagreement['disagreement'] as Map<String, dynamic>;
  return {
    ...withDisagreement,
    'disagreement': {
      ...written,
      'line': 'HiCoach has decided.',
      'messages': [
        ...written['messages'] as List,
        {'label': 'HiCoach wrote', 'text': _decision, 'files': <Object>[]},
      ],
      'add_files': null,
    },
  };
}

ResponseBody _refusal(int status, String code, String message) =>
    jsonReply(status, {
      'error': {'code': code, 'message': message},
    });

class _App {
  /// Lisa's phone, signed in. The lesson and the screen read as the last
  /// answer left them. [reply] answers first; the examples the rest.
  _App({
    FutureOr<ResponseBody>? Function(RequestOptions)? reply,
    Map<String, dynamic>? lesson,
    Map<String, dynamic>? screen,
    MediaPicker? picker,
    int bucketStatus = 200,
  }) {
    var currentLesson = lesson ?? _endedLesson;
    var currentScreen = screen ?? _example('disagreement');
    app = TestApp(
      token: 'tok',
      overrides: [
        mediaPickerProvider.overrideWithValue(picker ?? FakePicker()),
        sharingProvider.overrideWithValue(sharing),
      ],
      reply: (o) {
        final first = reply?.call(o);
        if (first != null) return first;
        if (o.method == 'PUT' && o.path.startsWith(_bucket)) {
          return jsonReply(bucketStatus, null);
        }
        if (o.method == 'GET' && o.path.startsWith('$_filesPath/')) {
          return jsonReply(200, _example('disagreement_file'));
        }
        return switch ((o.method, o.path)) {
          (_, '/api/v1/me') => jsonReply(200, {
            'user': userJson(sides: ['student']),
          }),
          ('GET', '/api/v1/student/home') => jsonReply(200, _example('home')),
          ('GET', _lessons) => jsonReply(200, _example('lessons')),
          ('GET', _lessonPath) => jsonReply(200, currentLesson),
          ('GET', _path) => jsonReply(200, currentScreen),
          ('POST', _filesPath) => () {
            uploads++;
            final ticket = _example('disagreement_upload');
            return jsonReply(201, {
              ...ticket,
              'id': 'upload-$uploads',
              'upload_url': '${_bucket}upload-$uploads',
              'headers': {
                ...ticket['headers'] as Map<String, dynamic>,
                'Content-Type': (o.data as Map)['content_type'],
              },
            });
          }(),
          ('POST', _path) => () {
            currentLesson = _writtenLesson;
            currentScreen = _example('disagreement_written');
            return jsonReply(200, _sentAnswer);
          }(),
          ('PUT', _filesPath) => jsonReply(200, {
            'notice': _added,
            'lesson': currentLesson,
          }),
          _ => errorReply(404, 'not_found'),
        };
      },
    );
  }

  late final TestApp app;
  final sharing = FakeSharing();
  int uploads = 0;

  Iterable<RequestOptions> get sentToBucket =>
      app.adapter.requests.where((o) => o.path.startsWith(_bucket));

  Iterable<RequestOptions> requests(String method, String path) =>
      app.requestsTo(method, path);

  String get route => app.container.read(routerProvider).state.uri.path;
}

void testPhone(
  String name,
  Future<void> Function(WidgetTester t) body, {
  Size size = const Size(390, 1800),
}) => testWidgets(name, (t) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await body(t);
});

/// The lesson's page over Home, as when its card is tapped.
Future<_App> _onLesson(WidgetTester t, _App a) async {
  await a.app.pump(t);
  a.app.container.read(routerProvider).push(Routes.studentLesson(_id));
  await t.pumpAndSettle();
  return a;
}

/// The lesson's page, then its button [label], as Lisa taps it.
Future<_App> _open(WidgetTester t, _App a, {String label = 'Report'}) async {
  await _onLesson(t, a);
  await _tap(t, find.text(label));
  return a;
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Finder get _send => find.widgetWithText(FilledButton, 'Send');
Finder get _field => find.byType(TextField);
Finder get _section => find.byKey(const ValueKey('disagreement'));

Future<void> _type(WidgetTester t, String text) async {
  await t.ensureVisible(_field);
  await t.enterText(_field, text);
  await t.pump();
}

void _reduceMotion(WidgetTester t) {
  t.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

void _bigText(WidgetTester t) {
  t.platformDispatcher.textScaleFactorTestValue = 2;
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
}

void main() {
  test('the examples parse', () {
    final form = DisagreementScreen.fromJson(_example('disagreement'));
    expect(form.title, 'Report a problem with this lesson');
    expect((form.disagree?.files?.left, form.disagreement), (5, null));
    expect(form.button, 'Send');
    final written = DisagreementScreen.fromJson(
      _example('disagreement_written'),
    );
    expect((written.title, written.disagree), ('Disagreement', null));
    expect(written.disagreement!.addFiles!.left, 3);
    expect(
      written.disagreement!.messages.single.files.first.apiPath,
      isNotNull,
    );
    final lesson = StudentLesson.fromJson(_example('lesson'));
    expect(
      (
        lesson.disagreement,
        lesson.reportDisagreement,
        lesson.addDisagreementFiles,
      ),
      (null, null, null),
    );
    final sent = StudentLesson.changed(_sentAnswer);
    expect(sent.notice, _sent);
    expect(sent.disagreement!.messages.single.label, 'You wrote');
    expect(
      (sent.reportDisagreement, sent.addDisagreementFiles),
      (null, 'Add photos or PDFs'),
    );
  });

  group("The lesson's page", () {
    testPhone('shows nothing of a disagreement when the API offers none', (
      t,
    ) async {
      await _onLesson(t, _App(lesson: _example('lesson')));
      expect(find.text('Move lesson'), findsOneWidget);
      expect(find.text('Report'), findsNothing);
      expect(find.text('Add photos or PDFs'), findsNothing);
      expect(_section, findsNothing);
    });

    testPhone("offers Report with the lesson's other actions, opening its "
        'screen', (t) async {
      final a = await _onLesson(t, _App());
      expect(_section, findsNothing);
      expect(
        find.descendant(
          of: find.bySemanticsLabel('Lesson actions'),
          matching: find.text('Report'),
        ),
        findsOneWidget,
      );
      await _tap(t, find.text('Report'));
      expect(a.route, Routes.studentDisagreement(_id));
      expect(a.requests('GET', _path), hasLength(1));
    });

    testPhone("shows Daniel's words first, with Send your side under them", (
      t,
    ) async {
      final a = await _onLesson(t, _App(lesson: _danielFirstLesson));
      expect(_section, findsOneWidget);
      for (final words in [
        'Disagreement',
        _danielFirst['line'] as String,
        'Daniel wrote',
        _danielWords,
        'attendance.pdf',
      ]) {
        expect(find.text(words), findsOneWidget, reason: words);
      }
      // Not a tile: it sits under what Daniel wrote, as on the coach's.
      expect(
        find.descendant(
          of: find.bySemanticsLabel('Lesson actions'),
          matching: find.text('Send your side'),
        ),
        findsNothing,
      );
      await _tap(t, find.widgetWithText(FilledButton, 'Send your side'));
      expect(a.route, Routes.studentDisagreement(_id));
    });

    testPhone('shows what Lisa wrote with her files, and adding more', (
      t,
    ) async {
      final a = await _onLesson(t, _App(lesson: _writtenLesson));
      for (final words in [
        'You wrote',
        _lisaWords,
        'Photo 1',
        'court-booking.pdf',
      ]) {
        expect(find.text(words), findsOneWidget, reason: words);
      }
      expect(find.text('Report'), findsNothing);
      await _tap(t, find.widgetWithText(OutlinedButton, 'Add photos or PDFs'));
      expect(a.route, Routes.studentDisagreement(_id));
    });

    testPhone('a file opens through a fresh 5-minute link', (t) async {
      final a = await _onLesson(t, _App(lesson: _writtenLesson));
      await _tap(t, find.text('court-booking.pdf'));
      final files =
          (_writtenLesson['disagreement'] as Map)['messages'][0]['files']
              as List;
      expect(a.requests('GET', files[1]['api_path'] as String), hasLength(1));
      expect(a.sharing.opened, [_example('disagreement_file')['url']]);
    });

    testPhone("once decided, shows HiCoach's words and offers nothing", (
      t,
    ) async {
      await _onLesson(
        t,
        _App(
          lesson: {..._decided(_writtenLesson), 'add_disagreement_files': null},
        ),
      );
      expect(find.text('HiCoach wrote'), findsOneWidget);
      expect(find.text(_decision), findsOneWidget);
      expect(find.text('Add photos or PDFs'), findsNothing);
      expect(find.text('Report'), findsNothing);
    });
  });

  group('The Report screen', () {
    testPhone("before writing: the lesson's top, the form and its file rules", (
      t,
    ) async {
      final a = await _open(t, _App());
      final form = _example('disagreement')['disagree'] as Map;
      for (final words in [
        'Report a problem with this lesson',
        'Today, 11:00 am',
        'Daniel Reyes',
        "Chloe's backhand with Daniel",
        'Chloe, 1 h',
        ...(form['lines'] as List).cast<String>(),
        'What happened?',
        'Add photos or PDFs',
        (form['files'] as Map)['line'] as String,
        'Add a photo',
        'Add a PDF',
        'Send',
        'Back to the lesson',
      ]) {
        expect(find.words(words), findsOneWidget, reason: words);
      }
      await _tap(t, find.text('Back to the lesson'));
      expect(a.route, Routes.studentLesson(_id));
      expect(a.requests('POST', _path), isEmpty);
    });

    testPhone(
      'writing without files sends the words, and the lesson shows the notice '
      'and what was written',
      (t) async {
        final a = await _open(t, _App());
        await _type(t, '  $_lisaWords ');
        await _tap(t, _send);
        expect(a.requests('POST', _path).single.data, {'text': _lisaWords});
        expect(a.route, Routes.studentLesson(_id));
        expect(find.text(_sent), findsOneWidget);
        expect(find.text('You wrote'), findsOneWidget);
        expect(find.text(_lisaWords), findsOneWidget);
        expect(find.text('Report'), findsNothing);
        expect(
          find.widgetWithText(OutlinedButton, 'Add photos or PDFs'),
          findsOneWidget,
        );
      },
    );

    testPhone(
      'writing with a PDF uploads it to the bucket first, then names it',
      (t) async {
        final a = await _open(t, _App(picker: FakePicker(pdf: pdf())));
        await _type(t, _lisaWords);
        await _tap(t, find.text('Add a PDF'));
        expect(a.requests('POST', _filesPath).single.data, {
          'name': 'court-booking.pdf',
          'content_type': 'application/pdf',
          'byte_size': 1000,
        });
        final put = a.sentToBucket.single;
        expect(put.path, '${_bucket}upload-1');
        expect(put.headers['Content-Type'], 'application/pdf');
        expect(put.headers['x-goog-content-length-range'], '0,10485760');
        expect(put.headers.containsKey('Authorization'), isFalse);
        expect(find.text('court-booking.pdf'), findsOneWidget);
        expect(a.requests('POST', _path), isEmpty);

        await _tap(t, _send);
        expect(a.requests('POST', _path).single.data, {
          'text': _lisaWords,
          'file_ids': ['upload-1'],
        });
        expect(find.text(_sent), findsOneWidget);
      },
    );

    testPhone("a file that doesn't reach the bucket says so, and isn't sent", (
      t,
    ) async {
      final a = await _open(
        t,
        _App(picker: FakePicker(pdf: pdf()), bucketStatus: 403),
      );
      await _type(t, _lisaWords);
      await _tap(t, find.text('Add a PDF'));
      expect(find.text("The upload didn't finish. Try again."), findsOneWidget);
      expect(find.text('court-booking.pdf'), findsNothing);
      expect(a.requests('POST', _path), isEmpty);
      await _tap(t, _send);
      expect(a.requests('POST', _path).single.data, {'text': _lisaWords});
    });

    for (final signal in [true, false]) {
      testPhone('the words stay when the phone opens its picker over the app '
          'and comes back ${signal ? 'online' : 'offline'}', (t) async {
        var away = false;
        final a = await _open(
          t,
          _App(
            picker: OverTheApp(t, pdf: pdf()),
            reply: (o) => away && !signal
                ? throw DioException.connectionError(
                    requestOptions: o,
                    reason: 'no signal',
                  )
                : null,
          ),
        );
        await _type(t, _lisaWords);
        away = true;
        await _tap(t, find.text('Add a PDF'));
        expect(t.widget<TextField>(_field).controller!.text, _lisaWords);
        expect(
          find.text('court-booking.pdf'),
          signal ? findsOneWidget : findsNothing,
        );
        expect(a.requests('POST', _path), isEmpty);
      });
    }

    testPhone('Send waits while a file is still uploading', (t) async {
      final a = _App(picker: FakePicker(pdf: pdf()));
      await _open(t, a);
      await _type(t, _lisaWords);
      final gate = Completer<void>();
      a.app.adapter.hold = gate.future;
      await t.ensureVisible(find.text('Add a PDF'));
      await t.tap(find.text('Add a PDF'));
      await t.pump();
      await t.pump();
      expect(find.text('court-booking.pdf, uploading'), findsOneWidget);
      expect(t.widget<FilledButton>(_send).onPressed, isNull);
      a.app.adapter.hold = null;
      gate.complete();
      await t.pumpAndSettle();
      expect(t.widget<FilledButton>(_send).onPressed, isNotNull);
    });

    testPhone("when Daniel wrote first: his words and files, then the form", (
      t,
    ) async {
      final a = await _open(
        t,
        _App(lesson: _danielFirstLesson, screen: _danielFirstScreen),
        label: 'Send your side',
      );
      expect(find.text('Your side'), findsOneWidget);
      expect(find.text('Daniel wrote'), findsOneWidget);
      expect(find.text(_danielWords), findsOneWidget);
      // His words come before the field.
      expect(
        t.getTopLeft(find.text(_danielWords)).dy,
        lessThan(t.getTopLeft(find.text('What happened?')).dy),
      );
      await _tap(t, find.text('attendance.pdf'));
      expect(a.requests('GET', '$_filesPath/daniel-file'), hasLength(1));
      expect(a.sharing.opened, hasLength(1));
      await _type(t, _lisaWords);
      await _tap(t, _send);
      expect(a.requests('POST', _path).single.data, {'text': _lisaWords});
      expect(find.text(_sent), findsOneWidget);
    });

    testPhone(
      'after writing: what Lisa wrote, and files added later with a PUT',
      (t) async {
        final a = await _open(
          t,
          _App(
            lesson: _writtenLesson,
            screen: _example('disagreement_written'),
            picker: FakePicker(pdf: pdf()),
          ),
          label: 'Add photos or PDFs',
        );
        final written = _example('disagreement_written')['disagreement'] as Map;
        for (final words in [
          'Disagreement',
          written['line'] as String,
          'You wrote',
          _lisaWords,
          'Photo 1',
          'court-booking.pdf',
          'Add photos or PDFs',
          (written['add_files'] as Map)['line'] as String,
        ]) {
          expect(find.text(words), findsOneWidget, reason: words);
        }
        expect(_field, findsNothing);
        // Nothing to send until a file has arrived.
        expect(t.widget<FilledButton>(_send).onPressed, isNull);
        await _tap(t, find.text('Add a PDF'));
        expect(a.sentToBucket, hasLength(1));
        final told = browserHistory(t);
        await _tap(t, _send);
        expect(told.single.$2, isTrue, reason: "takes the form's place");
        expect(a.requests('PUT', _filesPath).single.data, {
          'file_ids': ['upload-1'],
        });
        expect(a.requests('POST', _path), isEmpty);
        expect(a.route, Routes.studentLesson(_id));
        expect(find.text(_added), findsOneWidget);
      },
    );

    testPhone('a file opens through a fresh 5-minute link', (t) async {
      final a = await _open(
        t,
        _App(lesson: _writtenLesson, screen: _example('disagreement_written')),
        label: 'Add photos or PDFs',
      );
      await _tap(t, find.text('Photo 1'));
      final files =
          (_example('disagreement_written')['disagreement']
                  as Map)['messages'][0]['files']
              as List;
      expect(a.requests('GET', files[0]['api_path'] as String), hasLength(1));
      expect(a.sharing.opened, [_example('disagreement_file')['url']]);
    });

    testPhone("once decided: HiCoach's words, and nothing to send", (t) async {
      // The lesson still offers adding files; HiCoach decided meanwhile.
      await _open(
        t,
        _App(
          lesson: _writtenLesson,
          screen: {
            ..._decided(_example('disagreement_written')),
            'button': null,
          },
        ),
        label: 'Add photos or PDFs',
      );
      expect(find.text('HiCoach wrote'), findsOneWidget);
      expect(find.text(_decision), findsOneWidget);
      expect(find.text('Add a PDF'), findsNothing);
      expect(_send, findsNothing);
      expect(find.text('Back to the lesson'), findsOneWidget);
    });

    testPhone('a double tap sends once', (t) async {
      final a = await _open(t, _App());
      await _type(t, _lisaWords);
      await t.ensureVisible(_send);
      final gate = Completer<void>();
      a.app.adapter.hold = gate.future;
      await t.tap(_send);
      await t.pump();
      await t.tap(_send, warnIfMissed: false);
      await t.pump();
      a.app.adapter.hold = null;
      gate.complete();
      await t.pumpAndSettle();
      expect(a.requests('POST', _path), hasLength(1));
      expect(find.text(_sent), findsOneWidget);
    });
  });

  group('Refusals show the server\'s sentence', () {
    testPhone(
      'sent already (a retry after a lost answer): simply shows the lesson, '
      'with the sentence to read',
      (t) async {
        var refused = false;
        final a = await _open(
          t,
          _App(
            reply: (o) {
              if (o.method == 'POST' && o.path == _path) {
                refused = true;
                return _refusal(409, 'cant_disagree', _cantDisagree);
              }
              // The first send went through: the lesson says so.
              return refused && o.path == _lessonPath
                  ? jsonReply(200, _writtenLesson)
                  : null;
            },
          ),
        );
        await _type(t, _lisaWords);
        await _tap(t, _send);
        expect(a.route, Routes.studentLesson(_id));
        expect(find.text(_cantDisagree), findsOneWidget);
        expect(find.text('You wrote'), findsOneWidget);
        expect(find.text('Report'), findsNothing);
      },
    );

    testPhone(
      'files added again after a lost answer: simply shows the lesson, as the '
      'files are already there',
      (t) async {
        var added = false;
        final a = await _open(
          t,
          _App(
            lesson: _writtenLesson,
            screen: _example('disagreement_written'),
            picker: FakePicker(pdf: pdf()),
            reply: (o) {
              if (o.method == 'PUT' && o.path == _filesPath) {
                added = true;
                return _refusal(409, 'media_missing', _noUpload);
              }
              // The first add went through: the files are on what was sent.
              if (added && o.method == 'GET' && o.path == _path) {
                return jsonReply(200, _withFile('upload-1'));
              }
              return null;
            },
          ),
          label: 'Add photos or PDFs',
        );
        await _tap(t, find.text('Add a PDF'));
        await _tap(t, _send);
        expect(a.route, Routes.studentLesson(_id));
        // They did arrive, so the refusal's sentence isn't said.
        expect(find.text(_noUpload), findsNothing);
      },
    );

    testPhone(
      'a file that never arrived when adding is said under the files, not '
      'taken for one sent already',
      (t) async {
        final a = await _open(
          t,
          _App(
            lesson: _writtenLesson,
            screen: _example('disagreement_written'),
            picker: FakePicker(pdf: pdf()),
            reply: (o) => o.method == 'PUT' && o.path == _filesPath
                ? _refusal(409, 'media_missing', _noUpload)
                : null,
          ),
          label: 'Add photos or PDFs',
        );
        await _tap(t, find.text('Add a PDF'));
        await _tap(t, _send);
        expect(a.route, Routes.studentDisagreement(_id));
        expect(find.text(_noUpload), findsOneWidget);
        expect(
          t.getTopLeft(find.text(_noUpload)).dy,
          greaterThan(t.getTopLeft(find.text('Add a PDF')).dy),
        );
      },
    );

    testPhone('one of two files that never arrived is said too', (t) async {
      final a = await _open(
        t,
        _App(
          lesson: _writtenLesson,
          screen: _withFile('upload-1'),
          picker: FakePicker(pdf: pdf()),
          reply: (o) => o.method == 'PUT' && o.path == _filesPath
              ? _refusal(409, 'media_missing', _noUpload)
              : null,
        ),
        label: 'Add photos or PDFs',
      );
      await _tap(t, find.text('Add a PDF'));
      await _tap(t, find.text('Add a PDF'));
      await _tap(t, _send);
      expect(find.text(_noUpload), findsOneWidget);
      expect(a.route, Routes.studentDisagreement(_id));
    });

    testPhone('opening it when nothing can be sent says so, with the way '
        'back', (t) async {
      var refused = false;
      final a = await _open(
        t,
        _App(
          reply: (o) {
            if (o.method == 'GET' && o.path == _path) {
              refused = true;
              return _refusal(409, 'cant_disagree', _cantDisagree);
            }
            // The 48 hours ran out: the lesson no longer offers it.
            return refused && o.path == _lessonPath
                ? jsonReply(200, {..._endedLesson, 'report_disagreement': null})
                : null;
          },
        ),
      );
      expect(find.text(_cantDisagree), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      expect(_send, findsNothing);
      await _tap(t, find.text('Back to the lesson'));
      expect(a.route, Routes.studentLesson(_id));
      expect(find.text('Report'), findsNothing);
    });

    testPhone('the words refused: said under the field, with the words kept', (
      t,
    ) async {
      const said = 'Say what happened, in up to 1,000 characters.';
      var refuse = true;
      final a = await _open(
        t,
        _App(
          reply: (o) => o.method == 'POST' && o.path == _path && refuse
              ? _refusal(422, 'disagree_text', said)
              : null,
        ),
      );
      await _tap(t, _send);
      expect(a.requests('POST', _path).single.data, {'text': ''});
      final error = find.descendant(of: _field, matching: find.text(said));
      expect(error, findsOneWidget);
      await _type(t, _lisaWords);
      refuse = false;
      await _tap(t, _send);
      expect(find.text(_sent), findsOneWidget);
    });

    for (final (status, code, said) in [
      (422, 'file_type', 'Pick a JPG or PNG photo, or a PDF.'),
      (422, 'file_count', 'You can add up to 5 files.'),
      (409, 'media_missing', "The upload didn't arrive. Try again."),
    ]) {
      testPhone('$code: said under the files, with the words kept', (t) async {
        final a = await _open(
          t,
          _App(
            picker: FakePicker(pdf: pdf()),
            reply: (o) => o.method == 'POST' && o.path == _path
                ? _refusal(status, code, said)
                : null,
          ),
        );
        await _type(t, _lisaWords);
        await _tap(t, find.text('Add a PDF'));
        await _tap(t, _send);
        expect(find.text(said), findsOneWidget);
        expect(
          t.getTopLeft(find.text(said)).dy,
          greaterThan(t.getTopLeft(find.text('Add a PDF')).dy),
        );
        expect(find.text(_lisaWords), findsOneWidget);
        expect(a.route, Routes.studentDisagreement(_id));
        // It is no longer about the files that are there now.
        await _tap(t, find.text('Remove'));
        expect(find.text(said), findsNothing);
      });
    }

    testPhone('no file storage: said above the button, with the words kept', (
      t,
    ) async {
      const said = "Uploads aren't working right now. Try again soon.";
      var down = true;
      final a = await _open(
        t,
        _App(
          reply: (o) => o.method == 'POST' && o.path == _path && down
              ? _refusal(503, 'media_unavailable', said)
              : null,
        ),
      );
      await _type(t, _lisaWords);
      await _tap(t, _send);
      expect(find.text(said), findsOneWidget);
      expect(
        t.getTopLeft(find.text(said)).dy,
        lessThan(t.getTopLeft(_send).dy),
      );
      expect(find.text(_lisaWords), findsOneWidget);
      down = false;
      await _tap(t, _send);
      expect(a.requests('POST', _path), hasLength(2));
      expect(find.text(_sent), findsOneWidget);
    });

    testPhone('no file storage when asking for an upload link: said under the '
        'files, and the words can still go', (t) async {
      const said = "Uploads aren't working right now. Try again soon.";
      final a = await _open(
        t,
        _App(
          picker: FakePicker(pdf: pdf()),
          reply: (o) => o.method == 'POST' && o.path == _filesPath
              ? _refusal(503, 'media_unavailable', said)
              : null,
        ),
      );
      await _type(t, _lisaWords);
      await _tap(t, find.text('Add a PDF'));
      expect(find.text(said), findsOneWidget);
      expect(a.sentToBucket, isEmpty);
      await _tap(t, _send);
      expect(a.requests('POST', _path).single.data, {'text': _lisaWords});
    });
  });

  testPhone('waits, then says when it could not load, with a retry', (t) async {
    var up = false;
    final a = _App(
      reply: (o) => o.method == 'GET' && o.path == _path && !up
          ? errorReply(500, 'oops')
          : null,
    );
    await _onLesson(t, a);
    final gate = Completer<void>();
    a.app.adapter.hold = gate.future;
    await t.tap(find.text('Report'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    a.app.adapter.hold = null;
    gate.complete();
    await t.pumpAndSettle();
    expect(find.text('test message for oops'), findsOneWidget);
    expect(_send, findsNothing);
    up = true;
    await _tap(t, find.text('Try again'));
    expect(find.text('Report a problem with this lesson'), findsOneWidget);
  });

  for (final method in ['GET', 'POST']) {
    testPhone('a lesson gone ($method) says so and goes to Lessons', (t) async {
      final a = await _open(
        t,
        _App(
          reply: (o) => o.method == method && o.path == _path
              ? errorReply(404, 'not_found')
              : null,
        ),
      );
      if (method == 'POST') {
        await _type(t, _lisaWords);
        await _tap(t, _send);
      }
      expect(find.text('test message for not_found'), findsOneWidget);
      expect(a.route, Routes.studentLessons);
    });
  }

  testPhone('signed out meanwhile, it goes to Sign in without a failure', (
    t,
  ) async {
    final a = await _open(
      t,
      _App(
        reply: (o) => o.method == 'GET' && o.path == _path
            ? errorReply(401, 'unauthorized')
            : null,
      ),
    );
    expect(find.text('test message for unauthorized'), findsNothing);
    expect(a.route, Routes.signIn);
  });

  testPhone("a screen reader hears the lesson's files and buttons", (t) async {
    final semantics = t.ensureSemantics();
    SemanticsNode node(String label) =>
        find.semantics.byLabel(label).evaluate().single;
    await _onLesson(t, _App(lesson: _writtenLesson));
    expect(node('court-booking.pdf').flagsCollection.isButton, isTrue);
    expect(node('Add photos or PDFs').flagsCollection.isButton, isTrue);
    semantics.dispose();
  });

  testPhone('a screen reader hears the Report screen', (t) async {
    final semantics = t.ensureSemantics();
    SemanticsNode node(String label) =>
        find.semantics.byLabel(label).evaluate().single;
    await _onLesson(t, _App());
    expect(node('Report').flagsCollection.isButton, isTrue);
    await _tap(t, find.text('Report'));
    expect(
      t
          .getSemantics(find.text('Report a problem with this lesson'))
          .flagsCollection
          .isHeader,
      isTrue,
    );
    expect(node('Add a PDF').flagsCollection.isButton, isTrue);
    expect(node('Send').flagsCollection.isButton, isTrue);
    expect(node('Send').flagsCollection.isEnabled, Tristate.isTrue);
    expect(node('Back to the lesson').flagsCollection.isButton, isTrue);
    await _type(t, _lisaWords);
    await _tap(t, _send);
    // The notice is read out as it appears.
    expect(
      t.getSemantics(find.text(_sent)).flagsCollection.isLiveRegion,
      isTrue,
    );
    semantics.dispose();
  });

  group('With reduce motion', () {
    testPhone(
      'the words refused at 200% text: the sentence is in view at once',
      size: const Size(390, 844),
      (t) async {
        _reduceMotion(t);
        _bigText(t);
        const said = 'Say what happened, in up to 1,000 characters.';
        await _open(
          t,
          _App(
            reply: (o) => o.method == 'POST' && o.path == _path
                ? _refusal(422, 'disagree_text', said)
                : null,
          ),
        );
        // Scrolled to the bottom, past the field.
        await t.ensureVisible(find.text('Add a PDF'));
        await t.pumpAndSettle();
        expect(find.text('What happened?').hitTestable(), findsNothing);
        await t.tap(_send);
        final error = find.text(said);
        // The frame the answer lands in, and the jump to it: no animation.
        for (var i = 0; i < 20 && error.evaluate().isEmpty; i++) {
          await t.pump(const Duration(milliseconds: 1));
        }
        await t.pump();
        expect(error.hitTestable(), findsOne);
        expect(t.takeException(), isNull);
      },
    );

    testPhone('sending lands back on the lesson with its notice', (t) async {
      _reduceMotion(t);
      await _open(t, _App());
      await _type(t, _lisaWords);
      await _tap(t, _send);
      expect(find.text(_sent).hitTestable(), findsOne);
    });
  });

  group('At 200% text on a phone, nothing is cut off', () {
    testPhone('the screen', size: const Size(390, 844), (t) async {
      _bigText(t);
      final a = await _open(t, _App(picker: FakePicker(pdf: pdf())));
      expect(t.takeException(), isNull);
      expect(_send.hitTestable(), findsOne);
      expect(find.text('Back to the lesson').hitTestable(), findsOne);
      await _type(t, _lisaWords);
      await _tap(t, find.text('Add a PDF'));
      expect(find.text('court-booking.pdf').hitTestable(), findsOne);
      expect(t.takeException(), isNull);
      await _tap(t, _send);
      expect(t.takeException(), isNull);
      expect(a.requests('POST', _path), hasLength(1));
      expect(find.text(_sent), findsOneWidget);
    });

    for (final size in const [Size(390, 844), Size(320, 640)]) {
      testPhone(
        'a long refusal above the button leaves room for the words and files, '
        '${size.width.toInt()}x${size.height.toInt()}',
        size: size,
        (t) async {
          _bigText(t);
          const long =
              "Daniel can't take lessons right now, so nothing was sent. "
              'Message Daniel, or try again in a few minutes from the lesson. '
              "Daniel can't take lessons right now, so nothing was sent. "
              'Message Daniel, or try again in a few minutes from the lesson.';
          await _open(
            t,
            _App(
              reply: (o) => o.method == 'POST' && o.path == _path
                  ? _refusal(409, 'coach_off', long)
                  : null,
            ),
          );
          await _type(t, _lisaWords);
          await _tap(t, _send);
          expect(t.takeException(), isNull);
          // A bar this tall follows the page: the refusal is scrolled to, and
          // Send is under it.
          expect(find.text(long).hitTestable(), findsOneWidget);
          await t.ensureVisible(_send);
          await t.pumpAndSettle();
          expect(_send.hitTestable(), findsOne);
          // The screen keeps a third of the height to scroll in.
          expect(
            t.getSize(find.byType(Scrollable).first).height,
            greaterThan(size.height / 3),
          );
          await t.scrollUntilVisible(
            find.text('Add a PDF'),
            -200,
            scrollable: find.byType(Scrollable).first,
          );
          await t.pumpAndSettle();
          expect(find.text('Add a PDF').hitTestable(), findsOne);
        },
      );
    }

    testPhone(
      "the lesson's tile and what was written",
      size: const Size(390, 844),
      (t) async {
        _bigText(t);
        await _onLesson(t, _App(lesson: _danielFirstLesson));
        expect(t.takeException(), isNull);
        final button = find.widgetWithText(FilledButton, 'Send your side');
        await t.ensureVisible(button);
        await t.pumpAndSettle();
        expect(button.hitTestable(), findsOne);
        await t.ensureVisible(find.text(_danielWords));
        await t.pumpAndSettle();
        expect(find.text(_danielWords).hitTestable(), findsOne);
      },
    );
  });
}
