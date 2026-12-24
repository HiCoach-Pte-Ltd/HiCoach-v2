import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/sharing/sharing.dart';

void main() {
  // Before, the tap on Messages said nothing on an Android tablet.
  testWidgets('an address no app on an Android phone opens gives false', (
    t,
  ) async {
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/url_launcher'),
      (call) async => throw PlatformException(code: 'ACTIVITY_NOT_FOUND'),
    );
    expect(await PluginSharing().open(ShareLinks.sms('Hello')), isFalse);
  });
}
