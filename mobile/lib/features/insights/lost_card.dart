import 'dart:math' as math;

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/format/sg_format.dart';
import '../../core/widgets/label_and_value.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/whole_text.dart';
import 'earnings_screen.dart';
import 'figure_bar.dart';
import 'earnings_models.dart';

/// "Lost this month: S$419": a bar for each month with one reason picked out
/// in dark, the reasons to pick from, and the lessons behind the amount.
class LostCard extends StatefulWidget {
  const LostCard({super.key, required this.lost});

  final LostEarnings lost;

  @override
  State<LostCard> createState() => _LostCardState();
}

class _LostCardState extends State<LostCard> {
  late String? _reason = widget.lost.reasons.firstOrNull?.key;

  /// The month touched; null adds them all up.
  int? _month;
  bool _lessonsOpen = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lost = widget.lost;
    final count = lost.lessons.length;
    final lessons = count == 1 ? '1 lesson' : '$count lessons';
    final reason = lost.reasons.where((r) => r.key == _reason).firstOrNull;
    final grey = HiCoachText.label.copyWith(color: c.grey);
    if (reason == null) {
      return EarningsCard(
        title: lost.title,
        children: [
          const SizedBox(height: HiCoachShape.space4),
          Text(
            [
              'Lessons you missed out on show here, such as those stopped by '
                  'weather or cancelled in time.',
              ?lost.classesLine,
            ].join(' '),
            style: grey,
          ),
        ],
      );
    }
    final months = _month == null ? lost.months : [lost.months[_month!]];
    final picked = months.fold(0, (sum, m) => sum + (m.byReason[_reason] ?? 0));
    final all = months.fold(0, (sum, m) => sum + m.cents);
    return EarningsCard(
      title: lost.title,
      children: [
        const SizedBox(height: HiCoachShape.space4),
        Text(
          [
            if (count > 0) '$lessons.',
            'Pick a reason to see it month by month.',
            ?lost.classesLine,
          ].join(' '),
          style: grey,
        ),
        const SizedBox(height: HiCoachShape.space16),
        _Bars(
          months: lost.months,
          reason: reason,
          picked: _month,
          onPick: (i) => setState(() => _month = _month == i ? null : i),
        ),
        const SizedBox(height: HiCoachShape.space12),
        Text(
          _month != null || months.length == 1
              ? months.single.longLabel
              : 'All ${months.length} months',
          key: const ValueKey('lost-readout'),
          style: HiCoachText.labelStrong.copyWith(color: c.ink),
        ),
        const SizedBox(height: 2),
        Wrap(
          spacing: HiCoachShape.space16,
          runSpacing: 2,
          children: [
            _Key(c.emerald800, '${reason.label}: ${SgFormat.money(picked)}'),
            _Key(c.emerald200, 'All reasons: ${SgFormat.money(all)}'),
          ],
        ),
        if (reason.note case final note?) ...[
          const SizedBox(height: HiCoachShape.space4),
          Text(note, style: grey),
        ],
        const SizedBox(height: HiCoachShape.space12),
        for (final r in lost.reasons)
          _ReasonRow(
            reason: r,
            picked: r.key == _reason,
            onTap: () => setState(() => _reason = r.key),
          ),
        if (count > 0) ...[
          const SizedBox(height: HiCoachShape.space4),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('lost-lessons'),
              onPressed: () => setState(() => _lessonsOpen = !_lessonsOpen),
              child: Text(
                _lessonsOpen
                    ? (count == 1 ? 'Hide the lesson' : 'Hide the lessons')
                    : 'See the $lessons',
              ),
            ),
          ),
          if (_lessonsOpen)
            for (final lesson in lost.lessons) _LessonRow(lesson: lesson),
        ],
      ],
    );
  }
}

/// A colour used in the bars, and what it stands for.
class _Key extends StatelessWidget {
  const _Key(this.color, this.text);

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 6,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: chartFill(context.colors, color),
      ),
      Flexible(
        child: Text(
          text,
          style: HiCoachText.label.copyWith(color: context.colors.grey),
        ),
      ),
    ],
  );
}

/// One bar a month: everything lost in light, the picked reason in dark.
class _Bars extends StatelessWidget {
  const _Bars({
    required this.months,
    required this.reason,
    required this.picked,
    required this.onPick,
  });

  final List<LostMonth> months;
  final LostReason reason;
  final int? picked;
  final ValueChanged<int> onPick;

  static const _height = 96.0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final most = months.fold(1, (max, m) => math.max(max, m.cents));
    // About six labels at most, three with large text, always the last.
    final labels = HcLayout.largeTextOf(context) ? 3 : 6;
    final step = math.max(1, (months.length / labels).ceil());
    final labelHeight = 16 * HcLayout.textSizeOf(context);

    Widget bar(int cents, Color color) => FractionallySizedBox(
      heightFactor: cents / most,
      widthFactor: 0.65,
      child: DecoratedBox(decoration: chartFill(c, color)),
    );

    return Row(
      key: const ValueKey('lost-bars'),
      children: [
        for (final (i, m) in months.indexed)
          Expanded(
            child: HcTapSemantics(
              container: true,
              button: true,
              selected: picked == i,
              label:
                  '${m.longLabel}: ${SgFormat.money(m.cents)} lost, '
                  '${SgFormat.money(m.byReason[reason.key] ?? 0)} to '
                  '${reason.label}',
              excludeSemantics: true,
              onTap: () => onPick(i),
              child: HcPressable(
                key: ValueKey('lost-bar-$i'),
                radius: BorderRadius.circular(HiCoachShape.space4),
                onTap: () => onPick(i),
                builder: (context, pressed) => Column(
                  children: [
                    Container(
                      height: _height,
                      alignment: Alignment.bottomCenter,
                      decoration: BoxDecoration(
                        color: picked == i || pressed ? c.paper2 : null,
                        border: Border(bottom: BorderSide(color: c.line)),
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 40),
                        child: Stack(
                          alignment: Alignment.bottomCenter,
                          children: [
                            bar(m.cents, c.emerald200),
                            bar(m.byReason[reason.key] ?? 0, c.emerald800),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: HiCoachShape.space4),
                    SizedBox(
                      height: labelHeight,
                      child: (months.length - 1 - i) % step != 0
                          ? null
                          : OverflowBox(
                              maxWidth: 64,
                              child: HcWholeText(
                                m.label,
                                alignment: Alignment.center,
                                style: HiCoachText.caption.copyWith(
                                  color: picked == i ? c.ink : c.grey,
                                ),
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _ReasonRow extends StatelessWidget {
  const _ReasonRow({
    required this.reason,
    required this.picked,
    required this.onTap,
  });

  final LostReason reason;
  final bool picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final radius = BorderRadius.circular(HiCoachShape.radiusSm);
    return Semantics(
      button: true,
      selected: picked,
      child: HcPressable(
        key: ValueKey('lost-reason-${reason.key}'),
        radius: radius,
        onTap: onTap,
        builder: (context, pressed) => Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(
            horizontal: HiCoachShape.space12,
            vertical: HiCoachShape.space8,
          ),
          decoration: BoxDecoration(
            color: picked || pressed ? c.emerald50 : null,
            borderRadius: radius,
          ),
          child: HcLabelAndValue(
            oneStop: false,
            label: Text(
              reason.label,
              style: (picked ? HiCoachText.labelStrong : HiCoachText.label)
                  .copyWith(color: c.ink),
            ),
            value: EarningsNumber(reason.line),
          ),
        ),
      ),
    );
  }
}

/// A lost lesson; it opens the lesson, when there is one.
class _LessonRow extends StatelessWidget {
  const _LessonRow({required this.lesson});

  final LostLesson lesson;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final id = lesson.lessonId;
    return Semantics(
      button: id != null,
      child: HcPressable(
        onTap: id == null ? null : () => context.push(Routes.lesson(id)),
        builder: (context, pressed) => Container(
          constraints: const BoxConstraints(minHeight: HiCoachShape.tapTarget),
          padding: const EdgeInsets.symmetric(
            horizontal: HiCoachShape.space12,
            vertical: HiCoachShape.space8,
          ),
          decoration: BoxDecoration(
            color: pressed ? c.emerald50 : null,
            border: Border(top: BorderSide(color: c.line)),
          ),
          child: HcLabelAndValue(
            oneStop: false,
            label: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  lesson.learnerName,
                  style: HiCoachText.labelStrong.copyWith(color: c.ink),
                ),
                Text(
                  '${lesson.when} · ${lesson.reason}',
                  style: HiCoachText.caption.copyWith(color: c.grey),
                ),
              ],
            ),
            value: EarningsNumber(lesson.line),
          ),
        ),
      ),
    );
  }
}
