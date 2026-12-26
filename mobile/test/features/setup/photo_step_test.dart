import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart'
    show LogicalKeyboardKey, PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/media/media_picker.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart'
    show
        CircularProgressIndicator,
        FocusManager,
        InteractiveViewer,
        Rect,
        Size,
        SnackBar;

import '../../support/fake_api.dart';
import '../../support/focus_ring.dart';
import '../../support/parse_example.dart';
import '../../support/slow_answer.dart';

/// Sat 12 Dec 2026, 8:45 am Singapore time, as an instant.
final _saturdayMorning = DateTime.utc(2026, 12, 12, 0, 45);

class FakeMediaPicker implements MediaPicker {
  FakeMediaPicker({this.photo, this.video});

  final PickedPhoto? photo;
  final PickedVideo? video;

  @override
  Future<PickedPhoto?> pickPhoto() async => photo;

  @override
  Future<PickedVideo?> pickVideo() async => video;

  @override
  Future<PickedPhoto?> pickEvidencePhoto() async => null;

  @override
  Future<PickedPhoto?> takePhoto() async => null;

  @override
  Future<PickedPdf?> pickPdf() async => null;

  @override
  Future<LostPick?> lost() async => null;
}

/// A photo that is only in iCloud, with no signal.
class BrokenPicker extends FakeMediaPicker {
  @override
  Future<PickedPhoto?> pickPhoto() async =>
      throw PlatformException(code: 'invalid_image');

  @override
  Future<PickedVideo?> pickVideo() async =>
      throw PlatformException(code: 'invalid_image');
}

/// Fails until [opens], and is then left without picking anything.
class SecondTimePicker extends BrokenPicker {
  bool opens = false;

  @override
  Future<PickedPhoto?> pickPhoto() async => opens ? null : super.pickPhoto();

  @override
  Future<PickedVideo?> pickVideo() async => opens ? null : super.pickVideo();
}

/// A 300 by 200 PNG, as the picker would answer.
PickedPhoto landscapePhoto() =>
    PickedPhoto(img.encodePng(img.Image(width: 300, height: 200)));

PickedVideo video({
  String name = 'serve.mp4',
  String? contentType = 'video/mp4',
  int byteSize = 1000,
  Duration? length = const Duration(seconds: 45),
}) => PickedVideo(
  name: name,
  byteSize: byteSize,
  contentType: contentType,
  length: length,
  open: () => Stream.value(Uint8List(byteSize)),
);

const _storage = 'https://storage.googleapis.com/';

/// The coach's media as the API answers it: [photo] and [video] say which
/// are added; the limits are the example's.
Map<String, dynamic> media({bool photo = false, bool video = false}) {
  final example = readExample('coach_media')! as Map<String, dynamic>;
  return {
    'photo': photo ? example['photo'] : null,
    'video': video ? example['video'] : null,
    'limits': example['limits'],
  };
}

/// A signed-in coach on the photo and video step. Uploads succeed unless
/// [storageReply] says otherwise; attaching or removing changes what GET
/// answers.
class MediaApp {
  MediaApp({
    required MediaPicker picker,
    this.photo = false,
    this.video = false,
    ResponseBody Function(RequestOptions)? storageReply,
    ResponseBody Function(RequestOptions)? uploadsReply,
    bool answersLost = false,
  }) {
    app = TestApp(
      token: 'tok',
      now: _saturdayMorning,
      overrides: [mediaPickerProvider.overrideWithValue(picker)],
      reply: (o) {
        if (o.method == 'PUT' && o.path.startsWith(_storage)) {
          return storageReply?.call(o) ?? jsonReply(200, null);
        }
        return switch ((o.method, o.path)) {
          (_, '/api/v1/me') => jsonReply(200, {'user': userJson()}),
          ('GET', '/api/v1/coach/media') => _now(),
          ('POST', '/api/v1/coach/media/uploads') =>
            uploadsReply?.call(o) ??
                jsonReply(201, readExample('coach_media_upload')),
          ('PUT', '/api/v1/coach/media/photo') => _set(photo: true),
          ('PUT', '/api/v1/coach/media/video') => switch (_set(video: true)) {
            _ when answersLost => noAnswer(o),
            final answer => answer,
          },
          ('DELETE', '/api/v1/coach/media/photo') => _set(photo: false),
          ('DELETE', '/api/v1/coach/media/video') => _set(video: false),
          ('GET', '/api/v1/coach/setup') => jsonReply(
            200,
            readExample('coach_setup'),
          ),
          _ => errorReply(404, 'not_found'),
        };
      },
    );
  }

  late final TestApp app;

  /// Whether the photo and the video are added, as the API now says.
  bool photo;
  bool video;

  ResponseBody _now() => jsonReply(200, media(photo: photo, video: video));

  ResponseBody _set({bool? photo, bool? video}) {
    this.photo = photo ?? this.photo;
    this.video = video ?? this.video;
    return _now();
  }

  Future<void> open(WidgetTester t) async {
    await app.pump(t);
    final router = app.container.read(routerProvider);
    router.go(Routes.setup);
    await t.pumpAndSettle();
    router.push(Routes.setupPhoto);
    await t.pumpAndSettle();
  }

  Iterable<RequestOptions> get storagePuts => app.adapter.requests.where(
    (r) => r.method == 'PUT' && r.path.startsWith(_storage),
  );

  Iterable<RequestOptions> requestsTo(String method, String path) =>
      app.requestsTo(method, path);
}

void testPhone(String name, Future<void> Function(WidgetTester t) body) {
  testWidgets(name, (t) async {
    t.view.physicalSize = const Size(390, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await body(t);
  });
}

void main() {
  testPhone('with nothing added, it offers both', (t) async {
    final m = MediaApp(picker: FakeMediaPicker());
    await m.open(t);
    expect(find.text('2 of 6 done'), findsOneWidget);
    expect(find.text('Add a photo'), findsOneWidget);
    expect(find.text('Add a video'), findsOneWidget);
    expect(
      find.text(
        'Show yourself coaching: up to 60 seconds and 100 MB, MP4 or MOV. '
        'You can add it later.',
      ),
      findsOneWidget,
    );
    expect(find.text('Save and continue'), findsNothing);
    expect(find.text('Continue'), findsNothing);
  });

  testPhone('with only the photo added, Continue goes on to the next step', (
    t,
  ) async {
    final m = MediaApp(picker: FakeMediaPicker(), photo: true);
    await m.app.pump(t);
    m.app.container.read(routerProvider).go(Routes.setup);
    await t.pumpAndSettle();
    await t.tap(find.text('Photo and showcase video'));
    await t.pumpAndSettle();
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(find.text('Set your rate'), findsOneWidget);
  });

  testPhone('a photo is cropped square, sent to storage, then attached', (
    t,
  ) async {
    final m = MediaApp(picker: FakeMediaPicker(photo: landscapePhoto()));
    await m.open(t);
    await t.tap(find.text('Add a photo'));
    await t.pumpAndSettle();
    expect(
      find.text('Move and zoom it so your face fills the square.'),
      findsOneWidget,
    );
    await t.tap(find.text('Use photo'));
    await t.pumpAndSettle();
    final ask = m.requestsTo('POST', '/api/v1/coach/media/uploads').single;
    final body = ask.data as Map<String, dynamic>;
    expect(body['kind'], 'photo');
    expect(body['content_type'], 'image/jpeg');
    expect(body['byte_size'], greaterThan(0));
    final put = m.storagePuts.single;
    expect(put.headers['x-goog-content-length-range'], '0,10485760');
    // The sign-in token never goes to storage.
    expect(put.headers['Authorization'], isNull);
    expect(m.requestsTo('PUT', '/api/v1/coach/media/photo').single.data, {
      'key': (readExample('coach_media_upload')! as Map)['key'],
    });
    expect(find.text('Change photo'), findsOneWidget);
    expect(find.text('Remove photo'), findsOneWidget);
  });

  testPhone('a photo or video the phone can\'t hand over says so', (t) async {
    final m = MediaApp(picker: BrokenPicker());
    await m.open(t);
    await t.tap(find.text('Add a photo'));
    await t.pumpAndSettle();
    expect(
      find.text("Couldn't open that photo. Try again, or pick another one."),
      findsOneWidget,
    );
    await t.tap(find.text('Add a video'));
    await t.pumpAndSettle();
    expect(
      find.text("Couldn't open that video. Try again, or pick another one."),
      findsOneWidget,
    );
  });

  for (final what in ['photo', 'video']) {
    testPhone("what was said about a $what goes when another is picked", (
      t,
    ) async {
      final picker = SecondTimePicker();
      await MediaApp(picker: picker).open(t);
      final said = find.text(
        "Couldn't open that $what. Try again, or pick another one.",
      );
      await t.tap(find.text('Add a $what'));
      await t.pumpAndSettle();
      expect(said, findsOneWidget);
      picker.opens = true;
      await t.tap(find.text('Add a $what'));
      await t.pumpAndSettle();
      expect(said, findsNothing);
    });
  }

  testPhone('while the photo is read, its page says so', (t) async {
    final m = MediaApp(picker: FakeMediaPicker(photo: landscapePhoto()));
    await m.open(t);
    await t.tap(find.text('Add a photo'));
    // Up to the crop's first frame; the photo is read right after it, while the
    // page is still coming in, so what is said is read off the circle.
    final circle = find.byType(CircularProgressIndicator);
    for (var i = 0; i < 10 && circle.evaluate().isEmpty; i++) {
      await t.pump();
    }
    expect(
      t.widget<CircularProgressIndicator>(circle).semanticsLabel,
      'Loading',
    );
    await t.pumpAndSettle();
    expect(circle, findsNothing);
  });

  testPhone('Back on the crop sends nothing', (t) async {
    final m = MediaApp(picker: FakeMediaPicker(photo: landscapePhoto()));
    await m.open(t);
    await t.tap(find.text('Add a photo'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Back').last);
    await t.pumpAndSettle();
    expect(m.requestsTo('POST', '/api/v1/coach/media/uploads'), isEmpty);
    expect(find.text('Add a photo'), findsOneWidget);
  });

  testPhone('a file that is not a photo says so', (t) async {
    final m = MediaApp(
      picker: FakeMediaPicker(photo: PickedPhoto(Uint8List.fromList([1, 2]))),
    );
    await m.open(t);
    await t.tap(find.text('Add a photo'));
    await t.pumpAndSettle();
    expect(
      find.text("This photo can't be read. Pick a JPG or PNG."),
      findsOneWidget,
    );
  });

  testPhone('a video is sent, attached and can be watched', (t) async {
    final m = MediaApp(picker: FakeMediaPicker(video: video()));
    await m.open(t);
    await t.tap(find.text('Add a video'));
    await t.pumpAndSettle();
    expect(m.requestsTo('POST', '/api/v1/coach/media/uploads').single.data, {
      'kind': 'video',
      'content_type': 'video/mp4',
      'byte_size': 1000,
    });
    expect(m.storagePuts, hasLength(1));
    expect(m.requestsTo('PUT', '/api/v1/coach/media/video'), hasLength(1));
    expect(find.text('Video added'), findsOneWidget);
    expect(find.text('Watch'), findsOneWidget);
    expect(find.text('Replace video'), findsOneWidget);
  });

  group('a video is checked before it is sent', () {
    for (final (what, picked, message) in [
      (
        'over 60 seconds',
        video(length: const Duration(seconds: 75)),
        'A video can be up to 60 seconds. This one is 75 seconds.',
      ),
      (
        'not MP4 or MOV',
        video(name: 'serve.avi', contentType: null),
        'Pick an MP4 or MOV video.',
      ),
      (
        'over 100 MB',
        video(byteSize: 104857601),
        'A video can be up to 100 MB.',
      ),
      (
        'a length that cannot be read',
        video(length: null),
        "Couldn't read how long this video is. Try an MP4 or MOV.",
      ),
    ]) {
      testPhone(what, (t) async {
        final m = MediaApp(picker: FakeMediaPicker(video: picked));
        await m.open(t);
        await t.tap(find.text('Add a video'));
        await t.pumpAndSettle();
        expect(find.text(message), findsOneWidget);
        expect(m.requestsTo('POST', '/api/v1/coach/media/uploads'), isEmpty);
      });
    }

    testPhone('exactly 60 seconds is fine', (t) async {
      final m = MediaApp(
        picker: FakeMediaPicker(
          video: video(length: const Duration(milliseconds: 60400)),
        ),
      );
      await m.open(t);
      await t.tap(find.text('Add a video'));
      await t.pumpAndSettle();
      expect(m.requestsTo('POST', '/api/v1/coach/media/uploads'), hasLength(1));
    });
  });

  testPhone('a video whose answer was lost shows, so nobody sends it again', (
    t,
  ) async {
    final m = MediaApp(
      picker: FakeMediaPicker(video: video()),
      answersLost: true,
    );
    await m.open(t);
    await t.tap(find.text('Add a video'));
    await t.pumpAndSettle();
    expect(find.textContaining("answer didn't arrive"), findsOneWidget);
    expect(find.text('Video added'), findsOneWidget);
    expect(find.text('Add a video'), findsNothing);
    expect(m.storagePuts, hasLength(1));
  });

  testPhone('an upload that fails says so and attaches nothing', (t) async {
    final m = MediaApp(
      picker: FakeMediaPicker(video: video()),
      storageReply: (_) => errorReply(403, 'forbidden'),
    );
    await m.open(t);
    await t.tap(find.text('Add a video'));
    await t.pumpAndSettle();
    expect(find.text("The upload didn't finish. Try again."), findsOneWidget);
    expect(m.requestsTo('PUT', '/api/v1/coach/media/video'), isEmpty);
    expect(find.text('Add a video'), findsOneWidget);
  });

  testPhone('with no signal in a browser it says to try again, as nothing was '
      'added', (t) async {
    // As a browser says it: never whether the request arrived.
    final m = MediaApp(
      picker: FakeMediaPicker(photo: landscapePhoto(), video: video()),
      uploadsReply: (o) => throw DioException.connectionError(
        requestOptions: o,
        reason: 'The XMLHttpRequest onError callback was called.',
      ),
    );
    await m.open(t);
    final tryAgain = find.text(
      'Could not reach HiCoach. Check your connection and try again.',
    );
    await t.tap(find.text('Add a photo'));
    await t.pumpAndSettle();
    await t.tap(find.text('Use photo'));
    await t.pumpAndSettle();
    expect(tryAgain, findsOneWidget);
    expect(find.text('Add a photo'), findsOneWidget);
    await t.tap(find.text('Add a video'));
    // Cleared by the new try, then said again under the video.
    await t.pumpAndSettle();
    expect(tryAgain, findsOneWidget);
    expect(m.requestsTo('POST', '/api/v1/coach/media/uploads'), hasLength(2));
    expect(find.text('Add a video'), findsOneWidget);
  });

  testPhone('a refused upload shows the API message', (t) async {
    final m = MediaApp(
      picker: FakeMediaPicker(video: video()),
      uploadsReply: (_) => errorReply(503, 'media_unavailable'),
    );
    await m.open(t);
    await t.tap(find.text('Add a video'));
    await t.pumpAndSettle();
    expect(find.text('test message for media_unavailable'), findsOneWidget);
    expect(m.storagePuts, isEmpty);
  });

  // Issue 252: the photo's refusal showed under the video, so by the photo
  // nothing seemed to have happened.
  testPhone('a refused photo upload shows the API message too', (t) async {
    final m = MediaApp(
      picker: FakeMediaPicker(photo: landscapePhoto()),
      uploadsReply: (_) => errorReply(503, 'media_unavailable'),
    );
    await m.open(t);
    await t.tap(find.text('Add a photo'));
    await t.pumpAndSettle();
    await t.tap(find.text('Use photo'));
    await t.pumpAndSettle();
    final message = find.text('test message for media_unavailable');
    expect(message, findsOneWidget);
    // By the photo, not down under the video where it was missed.
    expect(
      t.getTopLeft(message).dy,
      lessThan(t.getTopLeft(find.text('Showcase video')).dy),
    );
    expect(m.storagePuts, isEmpty);
    expect(find.text('Add a photo'), findsOneWidget);
  });

  testPhone('with both added, Save and continue returns to the path', (
    t,
  ) async {
    final m = MediaApp(picker: FakeMediaPicker(), photo: true, video: true);
    await m.open(t);
    await t.tap(find.text('Save and continue'));
    await t.pumpAndSettle();
    expect(find.text('Get set up'), findsOneWidget);
  });

  for (final what in ['photo', 'video']) {
    testPhone('Remove $what asks first, then takes it down', (t) async {
      final m = MediaApp(picker: FakeMediaPicker(), photo: true, video: true);
      await m.open(t);
      final path = '/api/v1/coach/media/$what';
      Future<void> tap(String text) async {
        await t.ensureVisible(find.text(text).last);
        await t.tap(find.text(text).last);
        await t.pumpAndSettle();
      }

      await tap('Remove $what');
      expect(find.text('Remove your $what?'), findsOneWidget);
      await tap('Keep it');
      expect(m.requestsTo('DELETE', path), isEmpty);

      await tap('Remove $what');
      await tap('Remove $what');
      expect(m.requestsTo('DELETE', path), hasLength(1));
      expect(find.text('Add a $what'), findsOneWidget);
    });
  }

  group('leaving before the answer', () {
    testPhone('a video is still attached', (t) async {
      final m = MediaApp(picker: FakeMediaPicker(video: video()));
      await m.open(t);
      await answeredAfter(
        t,
        m.app,
        find.text('Add a video'),
        () => goTo(t, m.app, Routes.setup),
      );
      expect(m.storagePuts, hasLength(1));
      expect(m.requestsTo('PUT', '/api/v1/coach/media/video'), hasLength(1));
    });

    testPhone('a video is not attached once another coach has signed in', (
      t,
    ) async {
      final gate = Completer<void>();
      late final MediaApp m;
      m = MediaApp(
        picker: FakeMediaPicker(video: video()),
        uploadsReply: (_) {
          m.app.adapter.hold = gate.future;
          return jsonReply(201, readExample('coach_media_upload'));
        },
      );
      await m.open(t);
      await t.tap(find.text('Add a video'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(m.storagePuts, hasLength(1));
      await changeSignIn(t, m.app, another: true);
      gate.complete();
      await t.pumpAndSettle();
      expect(m.requestsTo('PUT', '/api/v1/coach/media/video'), isEmpty);
      expect(find.byType(SnackBar), findsNothing);
    });

    testPhone('a video that did not arrive is told', (t) async {
      final m = MediaApp(
        picker: FakeMediaPicker(video: video()),
        storageReply: (_) => jsonReply(500, null),
      );
      await m.open(t);
      await answeredAfter(
        t,
        m.app,
        find.text('Add a video'),
        () => goTo(t, m.app, Routes.setup),
      );
      expect(find.byType(SnackBar), findsOneWidget);
    });
  });

  // First week in the browser, 24 Dec 2026: only a mouse or a finger could
  // move the photo.
  testPhone('the photo moves and zooms from the keyboard, never past its '
      'edge', (t) async {
    final m = MediaApp(picker: FakeMediaPicker(photo: landscapePhoto()));
    await m.open(t);
    await t.tap(find.text('Add a photo'));
    await t.pumpAndSettle();
    final photo = find.bySemanticsLabel('Your photo').last;
    Rect at() => t.getRect(photo);
    final frame = t.getRect(find.byType(InteractiveViewer));
    final centred = at();
    for (var i = 0; i < 6; i++) {
      if ((await pressTab(t)).rect == frame) break;
    }
    expect(FocusManager.instance.primaryFocus!.rect, frame);
    expect(await wearsFocusRing(t), isTrue);

    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    expect(at().left, closeTo(centred.left + 20, 0.1));
    for (var i = 0; i < 20; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    }
    await t.pumpAndSettle();
    expect(at().left, closeTo(frame.left, 0.1));

    await t.sendKeyEvent(LogicalKeyboardKey.equal);
    await t.pumpAndSettle();
    expect(at().width, closeTo(centred.width * 1.1, 0.1));
    for (var i = 0; i < 3; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.minus);
    }
    await t.pumpAndSettle();
    expect(at().width, closeTo(centred.width, 0.1));
    expect(at().left, lessThanOrEqualTo(frame.left + 0.1));
    expect(at().right, greaterThanOrEqualTo(frame.right - 0.1));
  });
}
