import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart' show RequestOptions;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/core/media/media_picker.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart' show Size, SizedBox, TextButton;

import '../../features/lesson/lesson_support.dart' show example;
import '../../support/coach_screens.dart';
import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/slow_answer.dart' show slow;

// Android closes HiCoach while Daniel picks a photo in the phone's picker, and
// hands the photo over when HiCoach asks after it opens again. It is offered
// on the page it was picked for, to the login that picked it, within 10
// minutes, and nowhere else.

/// The phone's picker. While [closes] no pick comes back: the app was closed
/// under it. [kept] is what Android then holds, which it hands over once.
class PhonePicker implements MediaPicker {
  PhonePicker({this.closes = false, this.kept, this.pdf, this.broken = false});

  final bool closes;
  LostPick? kept;
  final PickedPdf? pdf;

  /// Android can't say what it held.
  final bool broken;
  int handedOver = 0;
  int opened = 0;

  Future<T?> _pick<T>([T? picked]) {
    opened++;
    return closes ? Completer<T?>().future : Future.value(picked);
  }

  @override
  Future<PickedPhoto?> pickPhoto() => _pick();
  @override
  Future<PickedVideo?> pickVideo() => _pick();
  @override
  Future<PickedPhoto?> pickEvidencePhoto() => _pick();

  @override
  Future<PickedPhoto?> takePhoto() => _pick();
  @override
  Future<PickedPdf?> pickPdf() => _pick(pdf);

  @override
  Future<LostPick?> lost() async {
    handedOver++;
    if (broken) throw PlatformException(code: 'no_activity');
    final now = kept;
    kept = null;
    return now;
  }
}

LostPick _photo() => (
  photo: PickedPhoto(img.encodePng(img.Image(width: 300, height: 200))),
  video: null,
);

LostPick _video() => (
  photo: null,
  video: PickedVideo(
    name: '1000012.mp4',
    byteSize: 1000,
    contentType: 'video/mp4',
    length: const Duration(seconds: 45),
    open: () => Stream.value(Uint8List(1000)),
  ),
);

final _picked = DateTime.utc(2026, 12, 12, 0, 45);
const _stillPhoto = 'The photo you picked is still here.';
const _stillVideo = 'The video you picked is still here.';
const _bucket = 'https://storage.googleapis.com/';

final _lesson = (example('coach_lesson')['lesson'] as Map)['id'] as String;

/// A lesson Daniel can report a problem with, whatever its id, with room for
/// [left] files.
Map<String, dynamic> _reportable(String id, int left) => example('coach_lesson')
  ..['lesson']['id'] = id
  ..['disagreement'] = null
  ..['disagree'] = {
    'label': 'Report',
    'title': 'Report a problem with this lesson',
    'lines': ['Lisa sees what you write and can answer.'],
    'field': 'What happened?',
    'max_length': 1000,
    'files': {
      'label': 'Add photos or PDFs',
      'line': 'Screenshots work too. Up to 5 files, 10 MB each.',
      'left': left,
      'max_bytes': 10485760,
    },
  };

/// Opens the app on [page]. [kept] is the words the phone kept before.
Future<TestApp> _open(
  WidgetTester t,
  PhonePicker picker,
  String page, {
  String? kept,
  Duration later = Duration.zero,
  String login = 'u1',
  bool android = true,
  int left = 5,
}) async {
  final app = coachAppWith(
    (RequestOptions o) => switch ((o.method, o.path)) {
      (_, '/api/v1/me') => jsonReply(200, {
        'user': {...userJson(), 'id': login},
      }),
      ('POST', '/api/v1/coach/media/uploads') => jsonReply(
        201,
        readExample('coach_media_upload'),
      ),
      ('PUT', final p) when p.startsWith(_bucket) => jsonReply(200, null),
      ('PUT', '/api/v1/coach/media/video') => jsonReply(
        200,
        readExample('coach_media'),
      ),
      ('GET', final p) when p.startsWith('/api/v1/coach/lessons/') => jsonReply(
        200,
        _reportable(p.split('/').last, left),
      ),
      ('POST', final p) when p.endsWith('/files') => jsonReply(201, {
        'id': 'upload-1',
        'upload_url': '${_bucket}1',
        'headers': <String, String>{},
        'expires_at': '2026-12-12T12:45:00+08:00',
      }),
      _ => null,
    },
    android: android,
    now: _picked.add(later),
    overrides: [mediaPickerProvider.overrideWithValue(picker)],
  );
  if (kept != null) await app.picking.write(kept);
  await app.pump(t);
  app.container.read(routerProvider).go(page);
  await t.pumpAndSettle();
  if (page.startsWith('/lessons/')) {
    await t.ensureVisible(find.text('Report'));
    await t.pumpAndSettle();
    await t.tap(find.text('Report'));
    await t.pumpAndSettle();
  }
  return app;
}

/// Daniel presses [button] on [page] and Android closes the app under the
/// picker: what the phone kept of it.
Future<String> _closedWhilePicking(
  WidgetTester t,
  String page,
  String button,
) async {
  final app = await _open(t, PhonePicker(closes: true), page);
  await t.ensureVisible(find.text(button));
  await t.pumpAndSettle();
  await t.tap(find.text(button));
  await t.pump();
  final kept = await app.picking.read();
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(minutes: 1));
  return kept!;
}

void testPhone(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, (t) async {
      t.view.physicalSize = const Size(390, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await body(t);
    });

void main() {
  final report = Routes.lesson(_lesson);

  testPhone('the photo for the profile is offered there, and goes on to '
      'cropping', (t) async {
    final kept = await _closedWhilePicking(
      t,
      Routes.setupPhoto,
      'Change photo',
    );
    final app = await _open(
      t,
      PhonePicker(kept: _photo()),
      Routes.setupPhoto,
      kept: kept,
      later: const Duration(minutes: 3),
    );
    expect(find.text(_stillPhoto), findsOneWidget);
    expect(await app.picking.read(), isNull, reason: 'offered once');
    await t.runAsync(() async {
      await t.tap(find.text('Add this photo'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pumpAndSettle();
    expect(find.text('Use photo'), findsOneWidget);
    // Nothing is sent before the crop is agreed to.
    expect(app.requestsTo('POST', '/api/v1/coach/media/uploads'), isEmpty);
    // Used once: gone from the page, also when the crop is left.
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(find.text('Change photo'), findsOneWidget);
    expect(find.text(_stillPhoto), findsNothing);
  });

  for (final (what, button, other, kept) in [
    ('photo', 'Change photo', 'Remove video', _photo),
    ('video', 'Replace video', 'Remove photo', _video),
  ]) {
    testPhone('the $what for the profile waits while something else is sent, '
        'and can be left out', (t) async {
      final page = await _closedWhilePicking(t, Routes.setupPhoto, button);
      final app = await _open(
        t,
        PhonePicker(kept: kept()),
        Routes.setupPhoto,
        kept: page,
      );
      final add = find.widgetWithText(TextButton, 'Add this $what');
      expect(t.widget<TextButton>(add).onPressed, isNotNull);
      await t.tap(find.text(other));
      await t.pumpAndSettle();
      final answer = slow(app);
      await t.tap(find.text(other).last);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(t.widget<TextButton>(add).onPressed, isNull);
      answer();
      await t.pumpAndSettle();
      await t.tap(find.text('Leave it out'));
      await t.pumpAndSettle();
      expect(add, findsNothing);
    });
  }

  testPhone('the photo for a report is sent as it is, once, with no second '
      'pick', (t) async {
    final kept = await _closedWhilePicking(t, report, 'Add a photo');
    final picker = PhonePicker(kept: _photo());
    final app = await _open(t, picker, report, kept: kept);
    bool sent() => app.adapter.requests.any((o) => o.path.endsWith('/files'));
    await t.runAsync(() async {
      await t.tap(find.text('Add this photo'));
      for (var i = 0; i < 400 && !sent(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await t.pump();
      }
    });
    await t.pumpAndSettle();
    expect(sent(), isTrue);
    expect(picker.opened, 0);
    expect(find.text('Photo 1'), findsOneWidget);
    expect(find.text(_stillPhoto), findsNothing);
  });

  testPhone('the photo for a report waits while a PDF is sent, and goes when '
      'there is no room for it', (t) async {
    final kept = await _closedWhilePicking(t, report, 'Add a photo');
    final app = await _open(
      t,
      PhonePicker(
        kept: _photo(),
        pdf: PickedPdf(
          name: 'court.pdf',
          byteSize: 8,
          read: () async => utf8.encode('%PDF-1.7'),
        ),
      ),
      report,
      kept: kept,
      left: 1,
    );
    final answer = slow(app);
    await t.tap(find.text('Add a PDF'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(
      t
          .widget<TextButton>(find.widgetWithText(TextButton, 'Add this photo'))
          .onPressed,
      isNull,
    );
    answer();
    await t.pumpAndSettle();
    expect(find.text('court.pdf'), findsOneWidget);
    expect(find.text(_stillPhoto), findsNothing);
  });

  testPhone('Android failing to say what it held does not stop the next pick', (
    t,
  ) async {
    final picker = PhonePicker(broken: true);
    await _open(t, picker, report);
    await t.tap(find.text('Add a photo'));
    await t.pumpAndSettle();
    expect(picker.opened, 1);
  });

  testPhone('the showcase video is offered under the video, and is sent', (
    t,
  ) async {
    final kept = await _closedWhilePicking(
      t,
      Routes.setupPhoto,
      'Replace video',
    );
    final app = await _open(
      t,
      PhonePicker(kept: _video()),
      Routes.setupPhoto,
      kept: kept,
      later: const Duration(minutes: 3),
    );
    expect(find.text(_stillVideo), findsOneWidget);
    expect(app.requestsTo('POST', '/api/v1/coach/media/uploads'), isEmpty);
    await t.tap(find.text('Add this video'));
    await t.pumpAndSettle();
    expect(app.requestsTo('PUT', '/api/v1/coach/media/video'), hasLength(1));
    expect(find.text(_stillVideo), findsNothing);
  });

  testPhone('left out, the photo is gone', (t) async {
    final kept = await _closedWhilePicking(t, report, 'Add a photo');
    final app = await _open(t, PhonePicker(kept: _photo()), report, kept: kept);
    expect(find.text(_stillPhoto), findsOneWidget);
    await t.tap(find.text('Leave it out'));
    await t.pumpAndSettle();
    expect(find.text(_stillPhoto), findsNothing);
    expect(
      app.adapter.requests.where((o) => o.path.endsWith('/files')),
      isEmpty,
    );
  });

  group('the photo is never offered, and is thrown away,', () {
    Future<void> gone(
      WidgetTester t, {
      String on = Routes.setupPhoto,
      Duration later = const Duration(minutes: 3),
      String login = 'u1',
      bool forget = false,
    }) async {
      final kept = await _closedWhilePicking(t, report, 'Add a photo');
      final picker = PhonePicker(kept: _photo());
      final app = await _open(
        t,
        picker,
        on,
        kept: forget ? null : kept,
        later: later,
        login: login,
      );
      expect(find.text(_stillPhoto), findsNothing);
      expect(picker.kept, isNull);
      expect(await app.picking.read(), isNull);
    }

    testPhone('on another page', (t) => gone(t));
    testPhone(
      "in another lesson's report",
      (t) => gone(t, on: Routes.lesson('another')),
    );
    testPhone(
      'more than 10 minutes later',
      (t) => gone(t, on: report, later: const Duration(minutes: 11)),
    );
    testPhone(
      'when the clock was set back since',
      (t) => gone(t, on: report, later: const Duration(minutes: -1)),
    );
    testPhone('to another login', (t) => gone(t, on: report, login: 'u2'));
    testPhone(
      'when the phone does not know where it was picked',
      (t) => gone(t, on: report, forget: true),
    );
  });

  testPhone('an older photo Android still holds is thrown away before the '
      'next pick', (t) async {
    final picker = PhonePicker();
    await _open(t, picker, report);
    picker.kept = _photo();
    await t.tap(find.text('Add a photo'));
    await t.pumpAndSettle();
    expect(picker.kept, isNull);
  });

  testPhone('an iPhone keeps nothing and asks for nothing', (t) async {
    final picker = PhonePicker();
    final app = await _open(t, picker, report, android: false);
    await t.tap(find.text('Add a photo'));
    await t.pumpAndSettle();
    expect(picker.handedOver, 0);
    expect(await app.picking.read(), isNull);
  });

  testPhone('signing out forgets the page', (t) async {
    final kept = await _closedWhilePicking(t, report, 'Add a photo');
    expect((jsonDecode(kept) as Map)['body'], {
      'page': '/api/v1/coach/lessons/$_lesson/disagreement/files',
    });
    final app = await _open(t, PhonePicker(), Routes.home, kept: kept);
    expect(await app.picking.read(), isNotNull);
    unawaited(app.container.read(sessionControllerProvider.notifier).signOut());
    await t.pumpAndSettle();
    expect(await app.picking.read(), isNull);
  });
}
