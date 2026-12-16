import '../../core/models/json_fields.dart';

/// "Your packages" (`GET /api/v1/student/packages`): the login's credit and
/// packages with each coach, in hicoach.app's words.
class StudentPackages {
  StudentPackages.fromJson(Map<String, dynamic> j)
    : title = jsonString(j, 'title'),
      coaches = jsonList(j, 'coaches', PackageCoach.fromJson),
      noneLine = jsonOptString(j, 'none_line');

  final String title;
  final List<PackageCoach> coaches;

  /// "You have no packages or credit yet.", only with no coach listed.
  final String? noneLine;
}

class PackageCoach {
  PackageCoach.fromJson(Map<String, dynamic> j)
    : name = jsonString(j, 'name'),
      photoUrl = jsonOptString(j, 'photo_url'),
      creditLines = jsonStrings(j, 'credit_lines'),
      packages = jsonList(j, 'packages', PackageEntry.fromJson);

  final String name;
  final String? photoUrl;

  /// "10 h of tennis credit, expires 11 Dec 2027", one for each sport.
  final List<String> creditLines;
  final List<PackageEntry> packages;
}

/// A package whose auto-renew can be switched.
class PackageEntry {
  PackageEntry.fromJson(Map<String, dynamic> j)
    : id = jsonString(j, 'id'),
      line = jsonString(j, 'line'),
      button = jsonString(j, 'button'),
      autoRenew = jsonBool(j, 'auto_renew'),
      renewNowLine = jsonOptString(j, 'renew_now_line'),
      apiPath = jsonOptString(j, 'api_path'),
      webUrl = jsonOptString(j, 'web_url');

  final String id;

  /// "Your 10 hours of tennis renews automatically."
  final String line;

  /// "Turn off", "Turn on" or "Add a card to turn it on".
  final String button;
  final bool autoRenew;

  /// "Turning this on buys the next package now: S$955 from your card.",
  /// when turning it on charges the card at once; it is asked first.
  final String? renewNowLine;

  /// Posted to switch it; null while a card is needed first.
  final String? apiPath;

  /// hicoach.app's card page when a card is needed; null while payments are
  /// off there.
  final String? webUrl;
}
