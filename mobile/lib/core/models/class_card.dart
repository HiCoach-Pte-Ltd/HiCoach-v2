import 'json_fields.dart';
import 'lesson_card.dart' show LessonRain;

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
    this.ended,
    this.rain,
    String? placeLine,
  }) : placeLine = placeLine ?? locationName;

  final String id;

  /// The class's own title, or "Tennis group class".
  final String title;

  /// Instants (show them through `SgFormat.toSingapore`).
  final DateTime startsAt;
  final DateTime endsAt;
  final String locationName;

  /// The place with its court or meeting point: "Kallang Tennis Centre · Court
  /// 3". The place alone from a server from before it was sent.
  final String placeLine;
  final int capacity;

  /// How many students are in the class.
  final int joined;

  /// "2 of 4 joined".
  final String joinedLine;

  /// One week of a class that repeats every week.
  final bool weekly;

  /// How a class that is over ended, "completed", "stopped_by_weather",
  /// "missed_by_coach" or "cancelled"; null until then.
  final String? ended;

  /// The chance of rain and the rain check, as on a lesson card but with no
  /// message to send (a class has several students). Null when there is
  /// nothing to say.
  final LessonRain? rain;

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
    placeLine: j.containsKey('place_line') ? jsonString(j, 'place_line') : null,
    capacity: jsonInt(j, 'capacity'),
    joined: jsonInt(j, 'joined'),
    joinedLine: jsonString(j, 'joined_line'),
    // Not sent by a server from before weekly classes.
    weekly: j['weekly'] == true,
    // Not sent by a server from before a class card said it was over.
    ended: j.containsKey('ended') ? jsonOptString(j, 'ended') : null,
    // Not sent by a server from before classes showed rain.
    rain: switch (j['rain']) {
      final Map<String, dynamic> rain => LessonRain.fromJson(rain),
      _ => null,
    },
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
