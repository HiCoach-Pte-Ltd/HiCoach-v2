import 'package:material_ui/material_ui.dart';

import 'whole_text.dart';

/// The question at the top of an `AlertDialog`, each word whole with very large
/// text: "Disconnect Google Calendar?" broke inside "Disconnect" on a small
/// phone. The dialog itself takes `scrollable: true`, so that its words are
/// never cut short either.
class HcDialogTitle extends StatelessWidget {
  const HcDialogTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => HcWholeWords(
    text,
    style: DefaultTextStyle.of(context).style,
    // A dialog can't measure its title, so the space is worked out: the
    // screen, less 40 outside the dialog and 24 inside it on each side.
    width: MediaQuery.sizeOf(context).width - 2 * (40 + 24),
  );
}

/// Flutter's calendar, for `showDatePicker`'s `builder`. Seven days across a
/// phone leave no room for numbers at twice their size: "10" broke in two. They
/// stop growing at 130%.
Widget calendarThatFits(BuildContext context, Widget? child) =>
    MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: child!);
