import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_theme.dart';
import '../format/sg_format.dart';
import 'focus_ring.dart';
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

/// The answer that can't be undone in an `AlertDialog` ("Delete", "Disconnect"):
/// it closes the dialog with true. The way out beside it is a text button.
class HcDangerAnswer extends StatelessWidget {
  const HcDangerAnswer(this.label, {super.key});

  final String label;

  static const _side = HiCoachShape.space12;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: () => Navigator.of(context).pop(true),
    style: dangerButtonStyle(context.colors).copyWith(
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: _side, vertical: HiCoachShape.space12),
      ),
    ),
    // Wrapped words sit in the middle, as the button's one line does.
    child: DefaultTextStyle.merge(
      textAlign: TextAlign.center,
      child: HcWholeWords(
        label,
        style: const TextStyle(),
        // A dialog can't measure its buttons, so the space is worked out: the
        // screen, less 40 outside the dialog and 24 inside it on each side.
        width: MediaQuery.sizeOf(context).width - 2 * (40 + 24 + _side),
      ),
    ),
  );
}

/// Asks for a day of Singapore's calendar with Flutter's own; null when closed.
/// [now] rings today as Singapore has it: the phone can be set to London, where
/// it is still yesterday. A form left open for days can hold an [initial] that
/// has passed: it then opens on [first].
Future<DateTime?> pickDay(
  BuildContext context, {
  required DateTime now,
  required DateTime initial,
  required DateTime first,
  required DateTime last,
  String? helpText,
}) async {
  final picked = await showDatePicker(
    context: context,
    dayBuilder: hcCalendarDay,
    currentDate: SgFormat.toSingapore(now),
    initialDate: initial.isBefore(first) ? first : initial,
    firstDate: first,
    lastDate: last,
    helpText: helpText,
    builder: _calendarThatFits,
  );
  return picked == null
      ? null
      : DateTime.utc(picked.year, picked.month, picked.day);
}

/// Flutter's calendar, for `showDatePicker`'s `builder`. Seven days across a
/// phone leave no room for numbers at twice their size: "10" broke in two. They
/// stop growing at 130%.
Widget _calendarThatFits(BuildContext context, Widget? child) =>
    MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: child!);
