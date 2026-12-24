import 'class_card.dart';
import 'lesson_card.dart';

/// A lesson or a group class on one day's list (Home's Today and Schedule's
/// Day view), so the two can be sorted together and the next one found.
class DayItem {
  DayItem.lesson(LessonCard this.lesson)
    : groupClass = null,
      startsAt = lesson.startsAt,
      endsAt = lesson.endsAt,
      // A lesson weather stopped stays confirmed until its end time, but it
      // won't happen any more, so it is never what is next.
      on =
          (lesson.status == LessonStatus.confirmed && !lesson.weatherStopped) ||
          lesson.status == LessonStatus.waitingForStudent;

  /// A class nobody has joined does not hold the time, and one weather stopped
  /// won't go on, so neither is ever what is next.
  DayItem.groupClass(ClassCard this.groupClass)
    : lesson = null,
      startsAt = groupClass.startsAt,
      endsAt = groupClass.endsAt,
      on = groupClass.held && groupClass.ended == null;

  final LessonCard? lesson;
  final ClassCard? groupClass;
  final DateTime startsAt;
  final DateTime endsAt;

  /// Still planned to happen.
  final bool on;

  /// It has started at [now].
  bool startedBy(DateTime now) => !startsAt.isAfter(now);

  /// [lessons] and [classes] together, by start time.
  static List<DayItem> sorted(
    Iterable<LessonCard> lessons,
    Iterable<ClassCard> classes,
  ) => [
    for (final l in lessons) DayItem.lesson(l),
    for (final g in classes) DayItem.groupClass(g),
  ]..sort((a, b) => a.startsAt.compareTo(b.startsAt));

  /// The index of the first in [items] that has not ended at [now] and is
  /// still on; -1 if none.
  static int nextIndex(List<DayItem> items, DateTime now) =>
      items.indexWhere((i) => i.on && i.endsAt.isAfter(now));
}
