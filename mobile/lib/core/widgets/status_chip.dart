import 'dart:ui' show PathMetric;

import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../models/class_card.dart';
import '../models/lesson_card.dart';
import 'whole_text.dart';

/// The chips of the StatusChip component. The wording is fixed so coaches
/// learn it (design/system/project/components/StatusChip/README.md).
enum StatusChipKind {
  requested('Requested', Symbols.inbox_rounded),
  confirmed('Confirmed', Symbols.check_circle_rounded),
  waitingForConfirmation(
    'Waiting for confirmation',
    Symbols.hourglass_empty_rounded,
  ),

  /// The student side: the coach asked, and this person has to answer.
  waitingForYou('Waiting for you', Symbols.hourglass_empty_rounded),

  /// The student asked to move the lesson: the coach has to answer, so it is
  /// amber (docs/brand.md, "Amber").
  rescheduleRequested('Reschedule requested', Symbols.edit_calendar_rounded),

  /// The coach asked to move the lesson: it waits for the student.
  rescheduleSent('Reschedule requested', Symbols.edit_calendar_rounded),
  cancelled('Cancelled', Symbols.cancel_rounded),
  cancelledLate('Cancelled late', Symbols.schedule_rounded),

  /// Nobody answered the request, or the lesson link, in time: it was never
  /// booked, so it wasn't cancelled either.
  expired('Expired', Symbols.timer_off_rounded),
  completed('Completed', Symbols.done_all_rounded),

  /// A group class that is over, with a report that the coach didn't show up
  /// still waiting for the coach.
  waitingForAnswer('Waiting for your answer', Symbols.hourglass_empty_rounded),

  /// Weather stopped play: shown from the stop on, also once the lesson is
  /// charged and completed, so its history says what happened. Grey: play is
  /// over, and it was no one's doing; the cloud matches the "Weather stop"
  /// button.
  stoppedByWeather('Stopped by weather', Symbols.cloud_rounded),

  /// A group class the coach missed: nobody pays for it. Looks like Cancelled.
  missedByCoach("You didn't show up", Symbols.person_off_rounded),

  /// Not in the design system yet; looks like Cancelled.
  declined('Declined', Symbols.block_rounded);

  const StatusChipKind(this.label, this.icon);
  final String label;
  final IconData icon;

  /// A waiting reschedule request shows on the card whatever the status.
  static StatusChipKind forLesson(LessonCard lesson) {
    final reschedule = lesson.reschedule;
    if (reschedule != null) {
      return reschedule.byCoach ? rescheduleSent : rescheduleRequested;
    }
    switch (lesson.status) {
      case LessonStatus.waitingForCoach:
        return requested;
      case LessonStatus.waitingForStudent:
        return waitingForConfirmation;
      case LessonStatus.confirmed:
        return lesson.weatherStopped ? stoppedByWeather : confirmed;
      case LessonStatus.completed:
        return lesson.weatherStopped ? stoppedByWeather : completed;
      case LessonStatus.cancelled:
        if (lesson.expired) return expired;
        return lesson.lateCancellation ? cancelledLate : cancelled;
      case LessonStatus.declined:
        return declined;
    }
  }

  /// How a group class ended, or null for one still to come or under way.
  static StatusChipKind? forClass(ClassCard groupClass) =>
      switch (groupClass.ended) {
        null => null,
        'stopped_by_weather' => stoppedByWeather,
        'missed_by_coach' => missedByCoach,
        'cancelled' => cancelled,
        'waiting_for_answer' => waitingForAnswer,
        _ => completed,
      };
}

/// A word plus an icon, never colour alone. Wraps rather than cutting its word.
class HcStatusChip extends StatelessWidget {
  const HcStatusChip({super.key, required this.kind, this.label});

  factory HcStatusChip.forLesson(LessonCard lesson, {Key? key}) =>
      HcStatusChip(key: key, kind: StatusChipKind.forLesson(lesson));

  final StatusChipKind kind;

  /// The student side's own words ("Waiting for Daniel"); null is the kind's.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // (fill, text, border, dashed border, icon) as in bundle.css .hc-chip--*
    final (fill, textColor, border, dashed, iconColor) = switch (kind) {
      StatusChipKind.confirmed => (
        c.emerald100,
        c.emerald800,
        c.emerald200,
        false,
        c.emerald800,
      ),
      StatusChipKind.waitingForConfirmation => (
        c.paper,
        c.grey,
        c.grey2,
        true,
        c.grey,
      ),
      // The reader has to answer.
      StatusChipKind.requested ||
      StatusChipKind.waitingForYou ||
      StatusChipKind.waitingForAnswer ||
      StatusChipKind.rescheduleRequested => (
        c.amberSoft,
        c.amberDeep,
        c.amber,
        false,
        c.amberDeep,
      ),
      StatusChipKind.rescheduleSent => (
        c.emerald50,
        c.emerald800,
        c.emerald700,
        true,
        c.emerald800,
      ),
      StatusChipKind.cancelled ||
      StatusChipKind.cancelledLate ||
      StatusChipKind.expired ||
      StatusChipKind.missedByCoach ||
      StatusChipKind.declined => (c.paper, c.danger, c.danger, false, c.danger),
      // How a lesson ended is outlined, in the colour of the ending: green for
      // done, red for cancelled (Joshua, 21 Dec 2026: Completed read as one
      // more grey label). Filled chips are for lessons still to come.
      StatusChipKind.completed => (
        c.paper,
        c.emerald700,
        c.emerald700,
        false,
        c.emerald700,
      ),
      StatusChipKind.stoppedByWeather => (
        c.paper2,
        c.grey,
        c.line,
        false,
        c.grey,
      ),
    };
    final radius = BorderRadius.circular(HiCoachShape.radiusSm);

    final content = Container(
      constraints: const BoxConstraints(minHeight: 26),
      padding: const EdgeInsets.fromLTRB(8, 3, 10, 3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(kind.icon, size: 14, color: iconColor),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: HcWholeWords(
              label ?? kind.label,
              style: HiCoachText.caption.copyWith(
                color: textColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: radius,
        border: dashed ? null : Border.all(color: border),
      ),
      child: dashed
          ? CustomPaint(
              foregroundPainter: HcDashedBorderPainter(
                color: border,
                radius: radius,
              ),
              child: content,
            )
          : content,
    );
  }
}

/// A 1px dashed border (3 on, 3 off) with rounded corners.
class HcDashedBorderPainter extends CustomPainter {
  HcDashedBorderPainter({required this.color, required this.radius});

  final Color color;
  final BorderRadius radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final rrect = radius.toRRect(Offset.zero & size).deflate(0.5);
    final path = Path()..addRRect(rrect);
    for (final PathMetric m in path.computeMetrics()) {
      for (double d = 0; d < m.length; d += 6) {
        canvas.drawPath(m.extractPath(d, (d + 3).clamp(0, m.length)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(HcDashedBorderPainter old) =>
      old.color != color || old.radius != radius;
}
