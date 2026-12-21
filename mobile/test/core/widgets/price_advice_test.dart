import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/models/price_advice.dart';
import 'package:hi_coach/core/widgets/hc_text_field.dart';
import 'package:hi_coach/core/widgets/price_advice.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/pump.dart';

final _receive = priceAdviceJson['receive_line']! as String;
const _advice = 'To receive S\$80, charge S\$85.';
const _use = 'Use S\$85';
const _failed = "Couldn't load what you receive.";

/// What the API says under S$90: nothing to suggest.
const _ninety = {
  'receive_line': 'For a 1-hour lesson you receive S\$85.76.',
  'advice_line': null,
  'suggested_cents': null,
  'use_label': null,
};

TestApp _api([FutureOr<ResponseBody> Function(RequestOptions)? reply]) =>
    TestApp(
      token: 'tok',
      reply: reply ?? (_) => jsonReply(200, priceAdviceJson),
    );

/// A rate box holding [text] with its advice under it.
Future<TextEditingController> _pump(
  WidgetTester t,
  TestApp app, {
  String text = '',
  bool perStudent = false,
  bool enabled = true,
  ValueChanged<String>? onUse,
}) async {
  final box = TextEditingController(text: text);
  addTearDown(app.container.dispose);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: app.container,
      child: wrap(
        Column(
          children: [
            HcTextField(label: 'S\$ an hour', controller: box),
            RateAdvice(
              controller: box,
              perStudent: perStudent,
              enabled: enabled,
              onUse: onUse,
            ),
          ],
        ),
      ),
    ),
  );
  return box;
}

/// Past the pause after typing, and the answer.
Future<void> _answered(WidgetTester t) async {
  await t.pump(const Duration(milliseconds: 500));
  await t.pumpAndSettle();
}

Iterable<Map<String, dynamic>> _asked(TestApp app) =>
    app.requestsTo('GET', priceAdvicePath).map((r) => r.queryParameters);

void main() {
  test('a suggestion is whole or absent', () {
    final advice = PriceAdvice.fromJson(priceAdviceJson);
    expect(advice.receiveLine, _receive);
    expect(advice.suggestion!.line, _advice);
    expect(advice.suggestion!.cents, 8500);
    expect(advice.suggestion!.useLabel, _use);
    expect(PriceAdvice.fromJson(_ninety).suggestion, isNull);
    // Null together, and always sent.
    expect(
      () => PriceAdvice.fromJson({..._ninety, 'suggested_cents': 9500}),
      throwsFormatException,
    );
    expect(
      () => PriceAdvice.fromJson({'receive_line': 'x'}),
      throwsFormatException,
    );
  });

  testWidgets('nothing shows, and nothing is asked, without a rate', (t) async {
    final app = _api();
    await _pump(t, app);
    await _answered(t);
    // The lowest rate follows HiCoach's fee, so only the API knows it: any
    // amount above zero is asked about, and S$0 is no rate.
    await t.enterText(find.byType(TextField), '0');
    await _answered(t);
    await t.enterText(find.byType(TextField), 'eighty');
    await _answered(t);
    expect(_asked(app), isEmpty);
    expect(find.byType(OutlinedButton), findsNothing);
    expect(find.text(_failed), findsNothing);
  });

  testWidgets('a rate is asked about once the coach pauses, and both lines '
      'show', (t) async {
    final app = _api();
    await _pump(t, app);
    await t.enterText(find.byType(TextField), '8');
    await t.pump(const Duration(milliseconds: 100));
    await t.enterText(find.byType(TextField), '80');
    expect(_asked(app), isEmpty);
    await _answered(t);
    expect(_asked(app), [
      {'rate_cents': '8000'},
    ]);
    expect(find.text(_receive), findsOneWidget);
    expect(find.text(_advice), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, _use), findsOneWidget);
    // The button is a full tap target.
    expect(
      t.getSize(find.byType(OutlinedButton)).height,
      greaterThanOrEqualTo(48),
    );
    // The cursor moving, or the same rate written another way, asks nothing.
    await t.enterText(find.byType(TextField), '80.00');
    await _answered(t);
    expect(_asked(app), hasLength(1));
  });

  testWidgets('a rate already in the box is asked about, for each student in '
      'a class', (t) async {
    final app = _api();
    await _pump(t, app, text: '60', perStudent: true);
    await _answered(t);
    expect(_asked(app), [
      {'rate_cents': '6000', 'per': 'student'},
    ]);
    expect(find.text(_receive), findsOneWidget);
  });

  testWidgets('Use puts the price in the box and asks about it', (t) async {
    final app = _api();
    final used = <String>[];
    final box = await _pump(t, app, text: '80', onUse: used.add);
    await _answered(t);
    await t.tap(find.text(_use));
    await t.pump();
    expect(box.text, '85');
    expect(used, ['85']);
    // Until the new answer comes the button waits.
    expect(
      t.widget<OutlinedButton>(find.byType(OutlinedButton)).enabled,
      isFalse,
    );
    await _answered(t);
    expect(_asked(app).last, {'rate_cents': '8500'});
    expect(
      t.widget<OutlinedButton>(find.byType(OutlinedButton)).enabled,
      isTrue,
    );
  });

  testWidgets('Use is off while the rate cannot be changed', (t) async {
    await _pump(t, _api(), text: '80', enabled: false);
    await _answered(t);
    expect(find.text(_advice), findsOneWidget);
    expect(
      t.widget<OutlinedButton>(find.byType(OutlinedButton)).enabled,
      isFalse,
    );
  });

  testWidgets('with nothing to suggest, only what the coach receives shows', (
    t,
  ) async {
    await _pump(t, _api((_) => jsonReply(200, _ninety)), text: '90');
    await _answered(t);
    expect(
      find.text('For a 1-hour lesson you receive S\$85.76.'),
      findsOneWidget,
    );
    expect(find.byType(OutlinedButton), findsNothing);
  });

  testWidgets('a rate the API does not take shows nothing', (t) async {
    await _pump(t, _api((_) => errorReply(422, 'invalid_rate')), text: '80');
    await _answered(t);
    expect(find.text(_failed), findsNothing);
    expect(find.textContaining('test message'), findsNothing);
    expect(find.byType(OutlinedButton), findsNothing);
  });

  testWidgets('no answer says so, and Try again asks again', (t) async {
    var online = false;
    final app = _api(
      (o) => online ? jsonReply(200, priceAdviceJson) : offline(o),
    );
    await _pump(t, app, text: '80');
    await _answered(t);
    expect(find.text(_failed), findsOneWidget);
    expect(find.text(_receive), findsNothing);

    online = true;
    await t.tap(find.text('Try again'));
    await _answered(t);
    expect(find.text(_failed), findsNothing);
    expect(find.text(_receive), findsOneWidget);
    expect(_asked(app), hasLength(2));
  });

  testWidgets('a late answer about an older rate is dropped', (t) async {
    final slow = Completer<ResponseBody>();
    final app = _api(
      (o) => o.queryParameters['rate_cents'] == '8000'
          ? slow.future
          : jsonReply(200, _ninety),
    );
    await _pump(t, app, text: '80');
    await t.pump(const Duration(milliseconds: 500));
    await t.enterText(find.byType(TextField), '90');
    await _answered(t);
    expect(
      find.text('For a 1-hour lesson you receive S\$85.76.'),
      findsOneWidget,
    );

    slow.complete(jsonReply(200, priceAdviceJson));
    await _answered(t);
    expect(
      find.text('For a 1-hour lesson you receive S\$85.76.'),
      findsOneWidget,
    );
    expect(find.text(_receive), findsNothing);
  });

  testWidgets('the lines fit a narrow phone at twice the text size', (t) async {
    t.view.physicalSize = const Size(320, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await _pump(t, _api(), text: '80');
    await _answered(t);
    expect(find.text(_advice), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
