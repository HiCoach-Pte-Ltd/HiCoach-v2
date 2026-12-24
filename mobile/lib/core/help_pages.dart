import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../app/web_links.dart';
import 'sharing/sharing.dart';

/// The pages of hicoach.app that Settings and the student's Account list, for
/// someone already signed in. Apple asks for the privacy policy and a way to
/// reach HiCoach inside the app (App Review Guidelines 5.1.1(i), 1.2 and 1.5).
enum HelpPage {
  help('Help and contact', '/support', Symbols.help_rounded),
  terms('Terms', '/terms', Symbols.description_rounded),
  privacy('Privacy policy', '/privacy', Symbols.shield_rounded);

  const HelpPage(this.title, this.path, this.icon);

  final String title;
  final String path;
  final IconData icon;

  /// Opens the page in the phone's browser, or says where it can be read.
  Future<void> open(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await ref.read(sharingProvider).open(Uri.https(webHost, path));
    } on Object {
      // Nothing on the phone opens the page.
    }
    if (opened) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            "Couldn't open the page. You can read it at $webHost$path.",
          ),
        ),
      );
  }
}
