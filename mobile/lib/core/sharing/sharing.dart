import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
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

  /// The phone's or browser's share sheet.
  Future<void> share(String text, {String? subject});

  /// Gives the person a file: a browser downloads it, and a phone opens its
  /// share sheet, where it can be saved or sent. [origin] is the button's
  /// place on the screen, which an iPad points the sheet at.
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

  @override
  Future<bool> open(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

  @override
  Future<void> share(String text, {String? subject}) async {
    await SharePlus.instance.share(ShareParams(text: text, subject: subject));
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
