import 'json_fields.dart';

/// The row that opens "Your ID" (docs/api/README.md, "The coach's ID"), in the
/// API's words.
class IdCheckRow {
  const IdCheckRow({
    required this.title,
    required this.line,
    required this.button,
  });

  final String title;
  final String line;
  final String button;

  /// `id_check`; null when nothing has to be sent, and from a server from
  /// before it.
  static IdCheckRow? maybe(Map<String, dynamic> json) {
    final j = jsonOptMap(json, 'id_check');
    if (j == null) return null;
    return IdCheckRow(
      title: jsonString(j, 'title'),
      line: jsonString(j, 'line'),
      button: jsonString(j, 'button'),
    );
  }
}
