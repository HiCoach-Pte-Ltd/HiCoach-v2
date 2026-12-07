import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/features/auth/welcome_video.dart';
import 'package:material_ui/material_ui.dart' show ValueKey;

import '../../support/fake_api.dart';

TestApp signedOut({bool welcomeVideo = false}) => TestApp(
  welcomeVideo: welcomeVideo,
  reply: (o) => errorReply(404, 'not_found'),
);

void main() {
  testWidgets('without a clip the welcome is plain Ink', (t) async {
    await signedOut().pump(t);
    expect(find.text('Coach more.'), findsOneWidget);
    expect(find.byKey(const ValueKey('welcome-video-playing')), findsNothing);
    expect(find.byKey(const ValueKey('welcome-video-still')), findsNothing);
  });

  testWidgets('with a clip it plays behind the words', (t) async {
    await signedOut(welcomeVideo: true).pump(t);
    expect(find.byKey(const ValueKey('welcome-video-playing')), findsOneWidget);
    expect(find.text('Coach more.'), findsOneWidget);
    expect(find.text('Sign in or create an account'), findsOneWidget);
  });

  testWidgets('with motion turned off it shows a still frame', (t) async {
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await signedOut(welcomeVideo: true).pump(t);
    expect(find.byKey(const ValueKey('welcome-video-still')), findsOneWidget);
    expect(find.byKey(const ValueKey('welcome-video-playing')), findsNothing);
  });

  testWidgets('the build has no clip yet, so none is offered', (t) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final manifest = await t.runAsync(
      () => AssetManifest.loadFromAssetBundle(rootBundle),
    );
    expect(manifest!.listAssets(), contains('assets/video/README.md'));
    final available = await t.runAsync(
      () => container.read(welcomeVideoAvailableProvider.future),
    );
    expect(available, isFalse);
  });
}
