import 'package:material_ui/material_ui.dart';

// A sheet can be closed by hand while what it asked for is on its way: a tap
// outside, a drag down, the phone's back button. The answer still comes, so a
// sheet that waits for the server closes with [closeLessonSheet] and says a
// refusal with [saidOnceClosed].

/// Closes the sheet [context] is in, answering [result], if it is still open.
/// A plain `pop` when the answer lands would close the page under a sheet that
/// was closed by hand.
void closeLessonSheet<T>(BuildContext context, [T? result]) {
  final sheet = ModalRoute.of(context);
  if (sheet == null || !sheet.isActive) return;
  final navigator = Navigator.of(context);
  sheet.isCurrent
      ? navigator.pop(result)
      : navigator.removeRoute(sheet, result);
}

/// For words that may arrive once their sheet was closed by hand: says
/// [message] over the page on the screen, through the [messenger] taken before
/// the call, and answers true. False while the sheet is open, which says it
/// itself.
bool saidOnceClosed(
  State sheet,
  ScaffoldMessengerState messenger,
  String message,
) {
  if (sheet.mounted && (ModalRoute.of(sheet.context)?.isActive ?? false)) {
    return false;
  }
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
  return true;
}
