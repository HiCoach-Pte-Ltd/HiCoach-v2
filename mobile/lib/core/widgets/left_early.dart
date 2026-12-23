import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:material_ui/material_ui.dart';

import '../api/api_error.dart';
import '../media/bucket_upload.dart' show UploadFailed;

const _notUnderstood = 'The server sent something the app does not understand.';

/// The API's words for a refusal, or why a file didn't arrive; words are said as
/// they are, and anything else is a fault of the app's, said as [other].
String refusalMessage(Object error, {String other = _notUnderstood}) =>
    switch (error) {
      ApiError(:final message) || UploadFailed(:final message) => message,
      final String words => words,
      _ => other,
    };

/// Whether the screen or sheet [state] draws is still open. False from the
/// moment it is closed or left: it stays mounted while it slides away, and a
/// `pop` then would close the page under it.
bool stillOpen(State state) =>
    state.mounted && (ModalRoute.of(state.context)?.isActive ?? false);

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

/// For a refusal, or words, that may arrive once the screen was left or the
/// sheet closed: says it over the page on the screen, through the [messenger] taken before
/// the call, and answers true. False while [state] is open, which says it
/// itself. A 401 is a sign-out the session is already acting on.
bool saidOnceClosed(
  State state,
  ScaffoldMessengerState messenger,
  Object said, {
  String other = _notUnderstood,
}) {
  if (stillOpen(state)) return false;
  if (said is ApiError && said.status == 401) return true;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(refusalMessage(said, other: other))));
  return true;
}

/// Runs [call] to its end even if the person leaves meanwhile, when an
/// autoDispose [provider] would be dropped and what it still had to send with
/// it.
Future<T> keepUntilDone<T>(
  BuildContext context,
  ProviderListenable<Object?> provider,
  Future<T> Function() call,
) async {
  final kept = ProviderScope.containerOf(context)
      .listen(provider, (_, _) {}, onError: (_, _) {});
  try {
    return await call();
  } finally {
    kept.close();
  }
}
