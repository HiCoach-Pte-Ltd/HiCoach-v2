/// An error answer from the API: `{"error": {"code", "message"}}`.
/// Match on [code]; [message] is for people. [status] is the HTTP status, or 0
/// when there was no answer at all (no connection).
class ApiError implements Exception {
  const ApiError(this.code, this.message, this.status);

  final String code;
  final String message;
  final int status;

  @override
  String toString() => 'ApiError($code, $message, $status)';
}
