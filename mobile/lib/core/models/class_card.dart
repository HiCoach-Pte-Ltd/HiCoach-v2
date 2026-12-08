import 'json_fields.dart';

/// A group class at a glance, as Schedule and Home list it
/// (docs/api/README.md, "Group class card").
class ClassCard {
  const ClassCard({
    required this.id,
    required this.title,
    required this.startsAt,
    required this.endsAt,
    required this.locationName,
    required this.capacity,
    required this.joined,
    required this.joinedLine,
    this.weekly = false,
  });

  final String id;

  /// The class's own title, or "Tennis group class".
  final String title;

  /// Instants (show them through `SgFormat.toSingapore`).
  final DateTime startsAt;
  final DateTime endsAt;
  final String locationName;
  final int capacity;

  /// How many students are in the class.
  final int joined;

  /// "2 of 4 joined".
  final String joinedLine;

  /// One week of a class that repeats every week.
  final bool weekly;

  /// A weekly class holds the coach's time from the day it is made. A one-off
  /// class holds it once a student has joined; until then other students can
  /// still book the time.
  bool get held => weekly || joined > 0;

  Duration get duration => endsAt.difference(startsAt);

  factory ClassCard.fromJson(Map<String, dynamic> j) => ClassCard(
    id: jsonString(j, 'id'),
    title: jsonString(j, 'title'),
    startsAt: jsonInstant(j, 'starts_at'),
    endsAt: jsonInstant(j, 'ends_at'),
    locationName: jsonString(j, 'location_name'),
    capacity: jsonInt(j, 'capacity'),
    joined: jsonInt(j, 'joined'),
    joinedLine: jsonString(j, 'joined_line'),
    // Not sent by a server from before weekly classes.
    weekly: j['weekly'] == true,
  );

  /// The cards under [key]; none from a server that does not send them yet.
  static List<ClassCard> listFromJson(Map<String, dynamic> j, String key) =>
      j.containsKey(key) ? jsonList(j, key, ClassCard.fromJson) : const [];

  /// The card under [key], or null when it is null or not sent.
  static ClassCard? optFromJson(Map<String, dynamic> j, String key) {
    if (!j.containsKey(key)) return null;
    final card = jsonOptMap(j, key);
    return card == null ? null : ClassCard.fromJson(card);
  }
}

/// "2 lessons", "1 class", "2 lessons, 1 class"; null when there are neither.
String? lessonsAndClasses(int lessons, int classes) {
  final parts = [
    if (lessons > 0) lessons == 1 ? '1 lesson' : '$lessons lessons',
    if (classes > 0) classes == 1 ? '1 class' : '$classes classes',
  ];
  return parts.isEmpty ? null : parts.join(', ');
}
