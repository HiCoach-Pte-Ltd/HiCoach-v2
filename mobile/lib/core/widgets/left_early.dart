import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:material_ui/material_ui.dart';

import '../api/api_error.dart';
import '../media/bucket_upload.dart' show UploadFailed;

const _notUnderstood = 'The server sent something the app does not understand.';

/// The API's words for a refusal, or why a file didn't arrive; anything else is
/// a fault of the app's, said as [other].
String refusalMessage(Object error, {String other = _notUnderstood}) =>
    switch (error) {
      ApiError(:final message) || UploadFailed(:final message) => message,
      _ => other,
    };

/// Whether the screen or sheet [state] draws is still open. False from the
/// moment it is closed or left: it stays mounted while it slides away, and a
/// `pop` then would close the page under it.
bool stillOpen(State state) =>
    state.mounted && (ModalRoute.of(state.context)?.isActive ?? false);

/// For a refusal that may arrive once its screen was left or its sheet closed:
/// says it over the page on the screen, through the [messenger] taken before
/// the call, and answers true. False while [state] is open, which says it
/// itself. A 401 is a sign-out the session is already acting on.
bool saidOnceClosed(
  State state,
  ScaffoldMessengerState messenger,
  Object error, {
  String other = _notUnderstood,
}) {
  if (stillOpen(state)) return false;
  if (error is ApiError && error.status == 401) return true;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(refusalMessage(error, other: other))),
    );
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
