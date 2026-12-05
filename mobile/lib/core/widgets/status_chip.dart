import 'dart:ui' show PathMetric;

import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../models/lesson_card.dart';

/// The chips of the StatusChip component. The wording is fixed so coaches
/// learn it (design/system/project/components/StatusChip/README.md).
enum StatusChipKind {
  requested('Requested', Icons.inbox_outlined),
  confirmed('Confirmed', Icons.check_circle_outline),
  waitingForConfirmation('Waiting for confirmation', Icons.hourglass_empty),
  rescheduleRequested('Reschedule requested', Icons.edit_calendar_outlined),
  cancelled('Cancelled', Icons.cancel_outlined),
  cancelledLate('Cancelled late', Icons.schedule),
  completed('Completed', Icons.done_all),

  /// Not in the design system yet; looks like Cancelled.
  declined('Declined', Icons.block);

  const StatusChipKind(this.label, this.icon);
  final String label;
  final IconData icon;

  /// A waiting reschedule request shows on the card whatever the status.
  static StatusChipKind forLesson(LessonCard lesson) {
    if (lesson.reschedule != null) return rescheduleRequested;
    switch (lesson.status) {
      case LessonStatus.waitingForCoach:
        return requested;
      case LessonStatus.waitingForStudent:
        return waitingForConfirmation;
      case LessonStatus.confirmed:
        return confirmed;
      case LessonStatus.completed:
        return completed;
      case LessonStatus.cancelled:
        return lesson.lateCancellation ? cancelledLate : cancelled;
      case LessonStatus.declined:
        return declined;
    }
  }
}

/// A word plus an icon, never colour alone. Wraps rather than cutting its word.
class HcStatusChip extends StatelessWidget {
  const HcStatusChip({super.key, required this.kind});

  factory HcStatusChip.forLesson(LessonCard lesson, {Key? key}) =>
      HcStatusChip(key: key, kind: StatusChipKind.forLesson(lesson));

  final StatusChipKind kind;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (fill, textColor, border, dashed) = switch (kind) {
      StatusChipKind.requested => (c.ink, c.paper, null, false),
      StatusChipKind.confirmed => (c.emerald100, c.emerald800, null, false),
      StatusChipKind.waitingForConfirmation => (null, c.grey, c.grey, true),
      StatusChipKind.rescheduleRequested => (
        c.emerald50,
        c.emerald700,
        c.emerald700,
        true,
      ),
      StatusChipKind.cancelled ||
      StatusChipKind.cancelledLate ||
      StatusChipKind.declined => (null, c.danger, c.danger, false),
      StatusChipKind.completed => (c.paper2, c.grey, null, false),
    };
    final radius = BorderRadius.circular(HiCoachShape.radiusPill);

    final content = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: HiCoachShape.space12,
        vertical: HiCoachShape.space4,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(kind.icon, size: 14, color: textColor),
          ),
          const SizedBox(width: HiCoachShape.space4),
          Flexible(
            child: Text(
              kind.label,
              style: HiCoachText.caption.copyWith(color: textColor),
            ),
          ),
        ],
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(color: fill, borderRadius: radius),
      child: border == null
          ? content
          : CustomPaint(
              foregroundPainter: _BorderPainter(
                color: border,
                dashed: dashed,
                radius: radius,
              ),
              child: content,
            ),
    );
  }
}

class _BorderPainter extends CustomPainter {
  _BorderPainter({
    required this.color,
    required this.dashed,
    required this.radius,
  });

  final Color color;
  final bool dashed;
  final BorderRadius radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final rrect = radius.toRRect(Offset.zero & size).deflate(0.5);
    final path = Path()..addRRect(rrect);
    if (!dashed) {
      canvas.drawPath(path, paint);
      return;
    }
    for (final PathMetric m in path.computeMetrics()) {
      for (double d = 0; d < m.length; d += 6) {
        canvas.drawPath(m.extractPath(d, (d + 3).clamp(0, m.length)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_BorderPainter old) =>
      old.color != color || old.dashed != dashed || old.radius != radius;
}
