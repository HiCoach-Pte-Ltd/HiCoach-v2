import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:url_launcher/url_launcher.dart' show LaunchMode;

// Where a link the app opens goes. On an iPhone every hicoach.app web address
// opens this app (Runner.entitlements), so the app shows those pages in
// Safari's view inside it; anything else goes to its own app, as before.
void main() {
  test('on an iPhone a hicoach.app page opens in Safari inside the app', () {
    for (final link in [
      'https://hicoach.app/account/card',
      'http://hicoach.app/p/K7QM4-XP2RD',
    ]) {
      expect(
        launchModeFor(Uri.parse(link), iPhone: true),
        LaunchMode.inAppBrowserView,
        reason: link,
      );
    }
  });

  test('anything that is not a hicoach.app web page goes to its own app', () {
    for (final link in [
      'mailto:hello@hicoach.app',
      'intent://hicoach.app/home#Intent;scheme=https;end',
      'ftp://hicoach.app/home',
      'com.app.hicoach://hicoach.app/home',
      'https://wa.me/6591234567',
      'https://www.hicoach.app/home',
      'sms:+6591234567',
    ]) {
      expect(
        launchModeFor(Uri.parse(link), iPhone: true),
        LaunchMode.externalApplication,
        reason: link,
      );
    }
  });

  test('on Android and in the browser everything goes to its own app', () {
    expect(
      launchModeFor(Uri.parse('https://hicoach.app/l/K7QM4'), iPhone: false),
      LaunchMode.externalApplication,
    );
  });
}
