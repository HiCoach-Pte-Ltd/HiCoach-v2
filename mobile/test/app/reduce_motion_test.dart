import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/app.dart';
import 'package:hi_coach/features/auth/court_rally.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_api.dart';

/// Whether anything still moves two seconds after the app opens on its first
/// page, where the ball's rally takes about five.
Future<bool> _moving(WidgetTester t, FakeAccessibilityFeatures phone) async {
  t.platformDispatcher.accessibilityFeaturesTestValue = phone;
  addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
  final app = TestApp(welcomeMotion: true, reply: (_) => jsonReply(404, {}));
  addTearDown(app.container.dispose);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: app.container,
      child: const HiCoachApp(),
    ),
  );
  for (var i = 0; i < 20; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
  expect(find.byType(HcCourtRally), findsOneWidget);
  final moving = SchedulerBinding.instance.hasScheduledFrame;
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(minutes: 2));
  return moving;
}

void main() {
  testWidgets('the ball rallies on the first page', (t) async {
    expect(await _moving(t, const FakeAccessibilityFeatures()), isTrue);
  });

  testWidgets("it rests with an iPhone's Reduce Motion", (t) async {
    const phone = FakeAccessibilityFeatures(reduceMotion: true);
    expect(await _moving(t, phone), isFalse);
  });

  testWidgets("it rests with Android's Remove animations", (t) async {
    const phone = FakeAccessibilityFeatures(disableAnimations: true);
    expect(await _moving(t, phone), isFalse);
  });
}
