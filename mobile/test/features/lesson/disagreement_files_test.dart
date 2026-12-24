import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/media/media_picker.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import 'lesson_support.dart';

// Daniel adds photos and PDFs to show what happened in Chloe's lesson: with
// his words, or to the words he has sent, and opens the ones Lisa sent.

const bucket = 'https://storage.googleapis.com/hicoach/';

class FakePicker implements MediaPicker {
  FakePicker({this.photo, this.pdf});

  final PickedPhoto? photo;
  final PickedPdf? pdf;

  @override
  Future<PickedPhoto?> pickPhoto() async => null;

  @override
  Future<PickedVideo?> pickVideo() async => null;

  @override
  Future<PickedPhoto?> pickEvidencePhoto() async => photo;

  @override
  Future<PickedPdf?> pickPdf() async => pdf;

  @override
  Future<LostPick?> lost() async => null;
}

/// The phone's own picker, over the app: the app is put away and comes back.
class OverTheApp extends FakePicker {
  OverTheApp(this.t, {super.pdf});

  final WidgetTester t;

  @override
  Future<PickedPdf?> pickPdf() async {
    const away = [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ];
    away.forEach(t.binding.handleAppLifecycleStateChanged);
    [
      ...away.reversed.skip(1),
      AppLifecycleState.resumed,
    ].forEach(t.binding.handleAppLifecycleStateChanged);
    return this.pdf;
  }
}

/// A photo that is only in iCloud, with no signal.
class BrokenPicker extends FakePicker {
  @override
  Future<PickedPhoto?> pickEvidencePhoto() async =>
      throw PlatformException(code: 'invalid_image');

  @override
  Future<PickedPdf?> pickPdf() async =>
      throw PlatformException(code: 'invalid_image');
}

class FakeSharing implements Sharing {
  final opened = <String>[];

  @override
  Future<bool> open(Uri uri) async {
    opened.add('$uri');
    return true;
  }

  @override
  Future<void> copy(String text) async {}

  @override
  Future<void> share(
    String text, {
    required Rect origin,
    String? subject,
  }) async {}

  @override
  Future<void> saveFile(
    Uint8List bytes, {
    required String name,
    required String type,
    required Rect origin,
  }) async {}
}

PickedPdf pdf({int byteSize = 1000, String start = '%PDF-1.7'}) => PickedPdf(
  name: 'court-booking.pdf',
  byteSize: byteSize,
  read: () async => Uint8List(byteSize)..setAll(0, start.codeUnits),
);

Map<String, dynamic> addFiles(int left) => {
  'label': 'Add photos or PDFs',
  'line': 'Screenshots work too. Up to $left files, 10 MB each.',
  'left': left,
  'max_bytes': 10 * 1024 * 1024,
};

String get lessonId => (example('coach_lesson')['lesson'] as Map)['id'];
String get path => '/api/v1/coach/lessons/$lessonId/disagreement';

/// A lesson that is over. [sent]: Daniel has written, with these files;
/// null while he can still disagree.
Map<String, dynamic> lesson({List<String>? sent, int left = 5}) =>
    example('coach_lesson')
      ..['actions'] = ['waive']
      ..['disagree'] = sent != null
          ? null
          : {
              'label': 'Report',
              'title': 'Report a problem with this lesson',
              'lines': ['Lisa sees what you write and can answer.'],
              'field': 'What happened?',
              'max_length': 1000,
              'files': addFiles(left),
            }
      ..['disagreement'] = sent == null
          ? null
          : {
              'title': 'Disagreement',
              'line': 'Lisa is told and can send their side.',
              'messages': [
                {
                  'label': 'You wrote',
                  'text': 'We finished at 12.',
                  'files': [
                    for (final (i, label) in sent.indexed)
                      {'id': 'file-$i', 'label': label},
                  ],
                },
              ],
              'add_files': left == 0 ? null : addFiles(left),
            };

/// No signal, as a browser says it: never whether the request arrived.
DioException _browserOffline(RequestOptions o) => DioException.connectionError(
  requestOptions: o,
  reason: 'The XMLHttpRequest onError callback was called.',
);

class FilesApp {
  FilesApp({
    MediaPicker? picker,
    List<String>? sent,
    int left = 5,
    int bucketStatus = 200,
    bool noSignal = false,
  }) {
    var now = lesson(sent: sent, left: left);
    app = TestApp(
      token: 'tok',
      now: saturdayMorning,
      overrides: [
        mediaPickerProvider.overrideWithValue(picker ?? FakePicker()),
        sharingProvider.overrideWithValue(sharing),
      ],
      reply: (o) {
        if (o.method == 'PUT' && o.path.startsWith(bucket)) {
          return jsonReply(bucketStatus, null);
        }
        if (o.method == 'POST' && o.path == '$path/files') {
          if (noSignal) throw _browserOffline(o);
          uploads++;
          return jsonReply(201, {
            'id': 'upload-$uploads',
            'upload_url': '$bucket$uploads',
            'headers': {'Content-Type': (o.data as Map)['content_type']},
            'expires_at': '2026-12-12T12:45:00+08:00',
          });
        }
        if (o.path == path || o.path == '$path/files') {
          now = lesson(sent: ['court-booking.pdf'], left: 4);
          return jsonReply(200, now);
        }
        if (o.path == '$path/files/file-0') {
          return jsonReply(200, {'url': '${bucket}signed'});
        }
        return switch (o.path) {
          '/api/v1/me' => jsonReply(200, {'user': userJson()}),
          '/api/v1/coach/home' => jsonReply(200, example('coach_home')),
          '/api/v1/coach/schedule' => jsonReply(200, example('coach_schedule')),
          '/api/v1/coach/requests' => jsonReply(200, example('coach_requests')),
          final p when p == '/api/v1/coach/lessons/$lessonId' => jsonReply(
            200,
            now,
          ),
          _ => errorReply(404, 'not_found'),
        };
      },
    );
  }

  late final TestApp app;
  final sharing = FakeSharing();
  int uploads = 0;

  Iterable<RequestOptions> get sentToBucket =>
      app.adapter.requests.where((o) => o.path.startsWith(bucket));

  Future<void> open(WidgetTester t) async {
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.lesson(lessonId));
    await t.pumpAndSettle();
  }
}

Future<void> tapText(WidgetTester t, String text) async {
  await t.ensureVisible(find.text(text));
  await t.pumpAndSettle();
  await t.tap(find.text(text));
  await t.pumpAndSettle();
}

void main() {
  testPhone('a PDF goes with his words, straight to the bucket', (t) async {
    final a = FilesApp(picker: FakePicker(pdf: pdf()));
    await a.open(t);
    await tapText(t, 'Report');
    await t.enterText(find.byType(TextField), 'We finished at 12.');
    await tapText(t, 'Add a PDF');
    expect(find.text('court-booking.pdf'), findsOneWidget);
    expect(a.app.requestsTo('POST', '$path/files').single.data, {
      'name': 'court-booking.pdf',
      'content_type': 'application/pdf',
      'byte_size': 1000,
    });
    final put = a.sentToBucket.single;
    expect(put.headers['Content-Type'], 'application/pdf');
    expect(put.headers.containsKey('Authorization'), isFalse);

    await tapText(t, 'Send');
    expect(a.app.requestsTo('POST', path).single.data, {
      'text': 'We finished at 12.',
      'file_ids': ['upload-1'],
    });
    expect(find.text('Report a problem with this lesson'), findsNothing);
    expect(find.text('court-booking.pdf'), findsOneWidget);
  });

  testPhone('the words stay when the phone opens its picker over the app', (
    t,
  ) async {
    final a = FilesApp(picker: OverTheApp(t, pdf: pdf()));
    await a.open(t);
    await tapText(t, 'Report');
    await t.enterText(find.byType(TextField), 'We finished at 12.');
    await tapText(t, 'Add a PDF');
    expect(find.text('We finished at 12.'), findsOneWidget);
    expect(find.text('court-booking.pdf'), findsOneWidget);
  });

  testPhone('a photo goes as a JPEG, and a removed file is not sent', (
    t,
  ) async {
    final png = img.encodePng(img.Image(width: 30, height: 20));
    final a = FilesApp(
      picker: FakePicker(photo: PickedPhoto(png), pdf: pdf()),
    );
    await a.open(t);
    await tapText(t, 'Report');
    await t.enterText(find.byType(TextField), 'We finished at 12.');
    await tapText(t, 'Add a PDF');
    await t.ensureVisible(find.text('Add a photo'));
    // The photo is made again on another thread, which needs real time.
    // Wait for its row, not for the upload request: the row appears only
    // after the upload has finished, and a busy machine can take a while.
    await t.runAsync(() async {
      await t.tap(find.text('Add a photo'));
      for (var i = 0; i < 400 && find.text('Photo 1').evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await t.pump();
      }
    });
    await t.pumpAndSettle();
    expect(find.text('Photo 1'), findsOneWidget);
    expect(
      a.app.requestsTo('POST', '$path/files').last.data,
      containsPair('content_type', 'image/jpeg'),
    );

    await t.ensureVisible(find.text('Remove').first);
    await t.tap(find.text('Remove').first);
    await t.pumpAndSettle();
    expect(find.text('court-booking.pdf'), findsNothing);
    await tapText(t, 'Send');
    expect(
      a.app.requestsTo('POST', path).single.data,
      containsPair('file_ids', ['upload-2']),
    );
  });

  testPhone('a file the phone can\'t hand over says so', (t) async {
    final a = FilesApp(picker: BrokenPicker());
    await a.open(t);
    await tapText(t, 'Report');
    await tapText(t, 'Add a photo');
    expect(
      find.text("Couldn't open that photo. Try again, or pick another one."),
      findsOneWidget,
    );
    await tapText(t, 'Add a PDF');
    expect(
      find.text("Couldn't open that PDF. Try again, or pick another one."),
      findsOneWidget,
    );
  });

  testPhone('a PDF that is too big says so', (t) async {
    final big = FilesApp(picker: FakePicker(pdf: pdf(byteSize: 10485761)));
    await big.open(t);
    await tapText(t, 'Report');
    await tapText(t, 'Add a PDF');
    expect(find.text('A file can be up to 10 MB.'), findsOneWidget);
    expect(big.uploads, 0);
  });

  testPhone('a file that is no PDF is refused by itself, before it is sent', (
    t,
  ) async {
    final a = FilesApp(
      picker: FakePicker(pdf: pdf(start: 'PK')),
    );
    await a.open(t);
    await tapText(t, 'Report');
    await tapText(t, 'Add a PDF');
    expect(
      find.text("court-booking.pdf isn't a PDF. Pick a PDF."),
      findsOneWidget,
    );
    expect(find.text('Remove'), findsNothing);
    expect(a.uploads, 0);
  });

  testPhone('with no signal in a browser it says to try again, as nothing was '
      'added', (t) async {
    final a = FilesApp(picker: FakePicker(pdf: pdf()), noSignal: true);
    await a.open(t);
    await tapText(t, 'Report');
    await tapText(t, 'Add a PDF');
    expect(
      find.text(
        'Could not reach HiCoach. Check your connection and try again.',
      ),
      findsOneWidget,
    );
    expect(find.text('court-booking.pdf'), findsNothing);
  });

  testPhone('an upload that does not arrive is not listed', (t) async {
    final a = FilesApp(picker: FakePicker(pdf: pdf()), bucketStatus: 403);
    await a.open(t);
    await tapText(t, 'Report');
    await tapText(t, 'Add a PDF');
    expect(find.text("The upload didn't finish. Try again."), findsOneWidget);
    expect(find.text('court-booking.pdf'), findsNothing);
  });

  testPhone('files are added to words already sent, up to the limit', (
    t,
  ) async {
    final a = FilesApp(
      picker: FakePicker(pdf: pdf()),
      sent: [],
      left: 1,
    );
    await a.open(t);
    await tapText(t, 'Add photos or PDFs');
    final send = find.widgetWithText(FilledButton, 'Send');
    expect(t.widget<FilledButton>(send).onPressed, isNull);
    await tapText(t, 'Add a PDF');
    expect(find.text('Add a PDF'), findsNothing);
    await tapText(t, 'Send');
    expect(a.app.requestsTo('PUT', '$path/files').single.data, {
      'file_ids': ['upload-1'],
    });
    expect(find.text('Your files'), findsNothing);
    expect(find.text('court-booking.pdf'), findsOneWidget);
  });

  testPhone('tapping a file opens it through a fresh link', (t) async {
    final a = FilesApp(sent: ['Photo 1'], left: 0);
    await a.open(t);
    expect(find.text('Add photos or PDFs'), findsNothing);
    await tapText(t, 'Photo 1');
    expect(a.sharing.opened, ['${bucket}signed']);
  });

  test('a photo loses what the phone saved inside it, such as the place', () {
    final photo = img.Image(width: 8, height: 4);
    photo.exif.imageIfd['Make'] = 'Phone';
    photo.exif.gpsIfd['GPSLatitudeRef'] = 'N';
    final withPlace = img.encodeJpg(photo);
    expect(img.decodeJpg(withPlace)!.exif.isEmpty, isFalse);

    final plain = plainPhoto(withPlace)!;
    expect(img.decodeJpg(plain)!.exif.isEmpty, isTrue);
    expect(plainPhoto(Uint8List.fromList([1, 2, 3])), isNull);
  });
}
