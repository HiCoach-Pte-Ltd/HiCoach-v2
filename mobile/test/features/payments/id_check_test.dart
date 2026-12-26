import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart' show RequestOptions, ResponseBody;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/media/media_picker.dart';
import 'package:hi_coach/features/payments/id_check_controller.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../../support/coach_screens.dart';
import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../lesson/disagreement_files_test.dart' show FakePicker;

// Daniel sends a picture of each side of his ID (D132). The pictures are plain
// colours.

const _path = '/api/v1/coach/id_check';

Uint8List colour(int red) => img.encodePng(
  img.fill(
    img.Image(width: 60, height: 38),
    color: img.ColorRgb8(red, 120, 120),
  ),
);

class IdPicker extends FakePicker {
  IdPicker({this.cameraWorks = true, this.kept});

  final bool cameraWorks;
  final LostPick? kept;

  @override
  Future<PickedPhoto?> takePhoto() async => cameraWorks
      ? PickedPhoto(colour(10))
      : throw PlatformException(code: 'camera_access_denied');

  @override
  Future<PickedPhoto?> pickEvidencePhoto() async => PickedPhoto(colour(200));

  @override
  Future<LostPick?> lost() async => kept;
}

Map<String, dynamic> page({String state = 'send', String? again}) => {
  ...readExample('coach_id_check')! as Map<String, dynamic>,
  'asked_again_line': again,
  if (state != 'send') ...{
    'state': state,
    'lines': ['HiCoach has your pictures and is checking them.'],
    'sides': <Object>[],
    'button': null,
  },
};

const _row = {
  'title': 'Send a picture of your ID',
  'line': 'HiCoach checks it before your first payout.',
  'button': 'Send',
};

/// What went to the bucket, and what HiCoach was told.
class Sent {
  final sides = <String>[];
  final files = <Uint8List>[];
  Object? ids;
}

TestApp _app(
  Sent sent, {
  Map<String, dynamic>? first,
  FakePicker? picker,
  ResponseBody Function()? put,
  Map<String, dynamic> Function()? later,
}) {
  var state = first ?? page();
  return coachAppWith(
    overrides: [mediaPickerProvider.overrideWithValue(picker ?? IdPicker())],
    (RequestOptions o) {
      if (o.uri.host == 'storage.googleapis.com') {
        return ResponseBody.fromString('', 200);
      }
      switch ((o.method, o.path)) {
        case ('POST', '$_path/files'):
          sent.sides.add((o.data as Map)['side'] as String);
          return jsonReply(201, {
            ...readExample('coach_id_check_upload')! as Map<String, dynamic>,
            'id': 'pic-${sent.sides.length}',
          });
        case ('PUT', _path):
          sent.ids = (o.data as Map)['file_ids'];
          state = page(state: 'waiting');
          return put?.call() ?? jsonReply(200, state);
        case ('GET', _path):
          return jsonReply(200, later?.call() ?? state);
        case ('GET', '/api/v1/coach/wallet'):
          return jsonReply(200, {
            ...readExample('coach_wallet')! as Map<String, dynamic>,
            'id_check': _row,
          });
      }
      return null;
    },
  );
}

Future<void> _open(WidgetTester t, TestApp app, [String? route]) async {
  t.view.physicalSize = const Size(390, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await app.pump(t);
  unawaited(
    app.container.read(routerProvider).push(route ?? Routes.settingsIdCheck),
  );
  await t.pumpAndSettle();
}

/// The photo is read on another thread.
Future<void> _tapPick(WidgetTester t, String key) async {
  await t.runAsync(() async {
    await t.tap(find.byKey(ValueKey(key)));
    await Future<void>.delayed(const Duration(milliseconds: 400));
  });
  await t.pumpAndSettle();
}

Finder get _send => find.byKey(const ValueKey('id-check-send'));
bool _canSend(WidgetTester t) => t.widget<FilledButton>(_send).enabled;

void main() {
  testWidgets('both sides are picked, seen, and only then sent together', (
    t,
  ) async {
    final sent = Sent();
    await _open(t, _app(sent));
    expect(find.textContaining("Only HiCoach's staff see"), findsOneWidget);
    expect(_canSend(t), isFalse);

    await _tapPick(t, 'id-front-camera');
    expect(find.bySemanticsLabel('Your picture of the front'), findsOneWidget);
    expect(_canSend(t), isFalse);
    await _tapPick(t, 'id-back-photo');
    expect(find.bySemanticsLabel('Your picture of the back'), findsOneWidget);
    expect(sent.sides, isEmpty, reason: 'nothing leaves before Send');

    await t.tap(_send);
    await t.pump();
    expect(find.text('Sending…'), findsOneWidget);
    expect(_canSend(t), isFalse);
    await t.pumpAndSettle();
    expect(sent.sides, ['front', 'back']);
    expect(sent.ids, ['pic-1', 'pic-2']);
    expect(find.textContaining('is checking them'), findsOneWidget);
    expect(_send, findsNothing);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('it says why HiCoach asks again', (t) async {
    const again = 'HiCoach needs new pictures: The back is blurred.';
    await _open(t, _app(Sent(), first: page(again: again)));
    expect(find.text(again), findsOneWidget);
  });

  testWidgets('a camera that is not allowed says what to do', (t) async {
    await _open(t, _app(Sent(), picker: IdPicker(cameraWorks: false)));
    await _tapPick(t, 'id-front-camera');
    expect(find.textContaining("Couldn't open the camera"), findsOneWidget);
    await _tapPick(t, 'id-front-photo');
    expect(find.textContaining("Couldn't open the camera"), findsNothing);
  });

  testWidgets('a refusal is shown and the pictures stay', (t) async {
    final sent = Sent();
    await _open(t, _app(sent, put: () => errorReply(503, 'media_unavailable')));
    await _tapPick(t, 'id-front-camera');
    await _tapPick(t, 'id-back-camera');
    await t.tap(_send);
    await t.pumpAndSettle();
    expect(find.text('test message for media_unavailable'), findsOneWidget);
    expect(_canSend(t), isTrue);
  });

  testWidgets('sent before, but the answer was lost: it shows how it stands', (
    t,
  ) async {
    await _open(t, _app(Sent(), put: () => errorReply(409, 'id_waiting')));
    await _tapPick(t, 'id-front-camera');
    await _tapPick(t, 'id-back-camera');
    await t.tap(_send);
    await t.pumpAndSettle();
    expect(find.textContaining('test message'), findsNothing);
    expect(find.textContaining('is checking them'), findsOneWidget);
  });

  testWidgets('they arrived and the answer never does: no error stays', (
    t,
  ) async {
    var state = page();
    final app = _app(
      Sent(),
      put: () => noAnswer(RequestOptions(path: _path)),
      later: () => state,
    );
    await _open(t, app);
    await _tapPick(t, 'id-front-camera');
    await _tapPick(t, 'id-back-camera');
    state = page(state: 'waiting');
    await t.tap(_send);
    await t.pumpAndSettle();
    expect(find.textContaining('is checking them'), findsOneWidget);
    expect(find.textContaining("answer didn't arrive"), findsNothing);

    // Staff ask again: the old pictures aren't offered.
    state = page(again: 'HiCoach needs new pictures: The back is blurred.');
    app.container.invalidate(idCheckProvider);
    await t.pumpAndSettle();
    expect(find.textContaining('The back is blurred'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(_canSend(t), isFalse);
  });

  testWidgets('Wallet and Settings each have the row that opens it', (t) async {
    final app = _app(Sent());
    await _open(t, app, Routes.settings);
    await t.scrollUntilVisible(
      find.byKey(const ValueKey('settings-id-check')),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await t.tap(find.byKey(const ValueKey('settings-id-check')));
    await t.pumpAndSettle();
    expect(_send, findsOneWidget);

    app.container.read(routerProvider).go(Routes.wallet);
    await t.pumpAndSettle();
    expect(find.text(_row['line']!), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Send: Send a picture of your ID'));
    await t.pumpAndSettle();
    expect(_send, findsOneWidget);
  });
}
