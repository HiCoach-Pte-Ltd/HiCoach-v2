/// An error answer from the API: `{"error": {"code", "message"}}`.
/// Match on [code]; [message] is for people. [status] is the HTTP status, or 0
/// when there was no answer at all (no connection). [details] holds any extra
/// fields the API put inside `error` (e.g. `email` on `password_needed`).
class ApiError implements Exception {
  const ApiError(
    this.code,
    this.message,
    this.status, {
    this.details = const {},
  });

  final String code;
  final String message;
  final int status;
  final Map<String, dynamic> details;

  @override
  String toString() => 'ApiError($code, $message, $status)';
}

/// Whether the server gave no answer to [error]'s request, or one that can't be
/// read: what was asked may have been done all the same, so the page is read
/// again.
bool answerLost(Object error) =>
    error is! ApiError || error.status < 400 || error.status >= 500;

/// Whether [error] says that the request never left the phone.
bool neverSent(Object error) =>
    error is ApiError && error.code == 'network_error';
