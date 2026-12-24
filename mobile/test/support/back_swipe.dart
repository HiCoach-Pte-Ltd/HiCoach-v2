import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Android's Back as a swipe from the side of the screen (14 and later): what
/// lies under the page shows while the finger moves, and lifting it goes back.
Future<void> backSwipe(WidgetTester t) async {
  Future<void> send(String method, [double? progress]) async {
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.backGesture.name,
      SystemChannels.backGesture.codec.encodeMethodCall(
        MethodCall(
          method,
          progress == null
              ? null
              : {
                  'touchOffset': [5.0, 300.0],
                  'progress': progress,
                  'swipeEdge': 0,
                },
        ),
      ),
      (_) {},
    );
    await t.pump();
  }

  await send('startBackGesture', 0);
  await send('updateBackGestureProgress', 0.6);
  await send('commitBackGesture');
  await t.pumpAndSettle();
}
