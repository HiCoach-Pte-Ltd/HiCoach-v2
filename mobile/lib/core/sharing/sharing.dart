import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show BuildContext, RenderBox;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'contacts_picker_stub.dart'
    if (dart.library.js_interop) 'contacts_picker_web.dart';

/// Copying, opening another app (WhatsApp, Messages, Mail) and the phone's
/// own share sheet. Tests replace it to see what would be shared.
abstract class Sharing {
  Future<void> copy(String text);

  /// Opens [uri] outside the app; false when nothing can open it.
  Future<bool> open(Uri uri);

  /// The phone's or browser's share sheet. [origin] is the button's place on
  /// the screen ([placeOf]), which an iPad points the sheet at.
  Future<void> share(String text, {required Rect origin, String? subject});

  /// Gives the person a file: a browser downloads it, and a phone opens its
  /// share sheet, where it can be saved or sent. [origin] is the button's
  /// place on the screen, as for [share].
  Future<void> saveFile(
    Uint8List bytes, {
    required String name,
    required String type,
    required Rect origin,
  });
}

class PluginSharing implements Sharing {
  @override
  Future<void> copy(String text) =>
      Clipboard.setData(ClipboardData(text: text));

  /// On an iPhone a hicoach.app page opens in Safari's view inside the app,
  /// which never hands a link to an app: every hicoach.app address opens this
  /// app (Runner.entitlements), so the page the app sends someone to (the
  /// card, paying, accepting a lesson) could otherwise open the app again.
  /// Android opens only the paths in AndroidManifest.xml in the app, and
  /// those leave out the pages the app sends people to.
  @override
  Future<bool> open(Uri uri) async {
    try {
      return await launchUrl(
        uri,
        mode: launchModeFor(
          uri,
          iPhone: !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS,
        ),
      );
    } on PlatformException {
      // How Android says that nothing opens it: a tablet without Messages.
      return false;
    }
  }

  @override
  Future<void> share(
    String text, {
    required Rect origin,
    String? subject,
  }) async {
    await SharePlus.instance.share(
      ShareParams(text: text, subject: subject, sharePositionOrigin: origin),
    );
  }

  @override
  Future<void> saveFile(
    Uint8List bytes, {
    required String name,
    required String type,
    required Rect origin,
  }) async {
    final file = XFile.fromData(bytes, name: name, mimeType: type);
    if (kIsWeb) return file.saveTo(name);
    await SharePlus.instance.share(
      ShareParams(
        files: [file],
        fileNameOverrides: [name],
        sharePositionOrigin: origin,
      ),
    );
  }
}

final sharingProvider = Provider<Sharing>((_) => PluginSharing());

/// Where [button] is on the screen, for an iPad's share sheet to point at.
Rect placeOf(BuildContext button) {
  final box = button.findRenderObject()! as RenderBox;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// Said when [copyText] couldn't: a browser can refuse, and so can the one
/// inside another app.
const copyRefused = "Couldn't copy it here. Share it instead.";

/// Copies [text]; false when the phone or browser refused.
Future<bool> copyText(Sharing sharing, String text) async {
  try {
    await sharing.copy(text);
    return true;
  } on Object {
    return false;
  }
}

/// Goes to [uri] in the browser build's own tab. A new tab, which
/// [Sharing.open] makes, is blocked when no tap asked for it.
final leaveForProvider = Provider<Future<bool> Function(Uri uri)>(
  (_) =>
      (uri) => launchUrl(uri, webOnlyWindowName: '_self'),
);

/// How [PluginSharing.open] opens [uri]: on an iPhone a hicoach.app web page
/// in Safari's view inside the app (the same host as webHost in
/// app/web_links.dart), anything else in its own app.
LaunchMode launchModeFor(Uri uri, {required bool iPhone}) =>
    iPhone &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host == 'hicoach.app'
    ? LaunchMode.inAppBrowserView
    : LaunchMode.externalApplication;

/// Shows a hicoach.app page in a web view inside the app. For Android only:
/// an address its App Links filter hands the app that the app can't show
/// (AndroidManifest.xml), which the browser, or Chrome's view, would hand
/// straight back to the app.
final webViewProvider = Provider<Future<bool> Function(Uri uri)>(
  (_) =>
      (uri) => launchUrl(uri, mode: LaunchMode.inAppWebView),
);

/// Signs hicoach.app's pages inside the app out (that web view, and Safari's
/// view on an iPhone) and forgets what they kept: they have cookies of their
/// own, so the next person on the phone would be signed in there as the last
/// one (MainActivity.kt, AppDelegate.swift).
final forgetWebViewProvider = Provider<Future<void> Function()>(
  (_) =>
      () =>
          const MethodChannel('com.app.hiCoach/alarm')
              .invokeMethod<void>('forgetWebPages'),
);

/// The WhatsApp, Messages and Mail addresses for a message.
abstract final class ShareLinks {
  static Uri whatsapp(String message) =>
      Uri.parse('https://wa.me/?text=${Uri.encodeComponent(message)}');

  static Uri sms(String message) =>
      Uri.parse('sms:?&body=${Uri.encodeComponent(message)}');

  static Uri mail(String subject, String message) => Uri.parse(
    'mailto:?subject=${Uri.encodeComponent(subject)}'
    '&body=${Uri.encodeComponent(message)}',
  );
}

/// A name and number picked from the phone's contacts.
class PickedContact {
  const PickedContact({required this.name, required this.mobile});

  final String name;
  final String mobile;
}

/// Picks contacts where the browser can read them (Chrome on Android; spec,
/// "Lesson links and Invite: answers of 7 Dec 2026"). Elsewhere [available]
/// is false and "Add from contacts" isn't shown.
abstract class ContactsPicker {
  bool get available;

  /// The contacts chosen (none if the coach closes the picker).
  Future<List<PickedContact>> pick();
}

final contactsPickerProvider = Provider<ContactsPicker>(
  (_) => createContactsPicker(),
);
