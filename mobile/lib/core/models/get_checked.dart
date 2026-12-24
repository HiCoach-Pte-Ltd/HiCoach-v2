import 'json_fields.dart';

/// How a coach gets the "Verified Coach" mark, in the API's words: [url] opens
/// a WhatsApp chat with HiCoach with the first message written.
class GetChecked {
  const GetChecked({
    required this.title,
    required this.line,
    required this.button,
    required this.url,
  });

  final String title;
  final String line;
  final String button;
  final String url;

  /// `get_checked`; null for a coach who has the mark, and from a server from
  /// before it.
  static GetChecked? maybe(Map<String, dynamic> json) {
    if (json['get_checked'] == null) return null;
    final j = jsonMap(json, 'get_checked');
    return GetChecked(
      title: jsonString(j, 'title'),
      line: jsonString(j, 'line'),
      button: jsonString(j, 'button'),
      url: jsonString(j, 'url'),
    );
  }
}
