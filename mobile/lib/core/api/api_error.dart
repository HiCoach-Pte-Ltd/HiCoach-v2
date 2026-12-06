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
