import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/format/sg_format.dart';
import '../../core/widgets/focus_ring.dart';
import '../../core/widgets/pressable.dart';
import 'students_away_models.dart';

/// What is picked in the calendar: a day, or the week that starts on [date].
typedef AwayPick = ({String date, bool day});

/// The month as days and weeks: red where lessons are lost, with how many
/// students miss one and the week's money beside it; green where nothing is.
class StudentsAwayCalendar extends StatelessWidget {
  const StudentsAwayCalendar({
    super.key,
    required this.weeks,
    required this.picked,
    required this.onPick,
  });

  final List<AwayWeek> weeks;
  final AwayPick picked;
  final ValueChanged<AwayPick> onPick;

  static const _gap = 3.0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Seven days and the money share a phone's width, so the grid's text
    // grows only a little; what a day or week says is read under it in full.
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.15);
    final moneyWidth = 62 * scale;
    final small = HiCoachText.caption.copyWith(color: c.grey);
    Widget row(List<Widget> days, Widget money) =>
        MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.15,
          child: Row(
            spacing: _gap,
            children: [
              for (final d in days) Expanded(child: d),
              Padding(
                padding: const EdgeInsets.only(left: _gap),
                child: SizedBox(width: moneyWidth, child: money),
              ),
            ],
          ),
        );
    final holiday = weeks
        .expand((w) => w.days)
        .any((d) => d.tone == AwayTone.holiday);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: HiCoachShape.space12,
        vertical: HiCoachShape.space16,
      ),
      decoration: BoxDecoration(
        color: c.paper,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: row([
                for (final n in ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                  Text(n, textAlign: TextAlign.center, style: small),
              ], Text('Lost', textAlign: TextAlign.center, style: small)),
            ),
          ),
          const SizedBox(height: HiCoachShape.space4),
          for (final week in weeks)
            DecoratedBox(
              // The ring sits around the whole week, money included.
              decoration: BoxDecoration(
                border: Border.all(
                  width: 2,
                  color: !picked.day && picked.date == week.startsOn
                      ? c.ink
                      : Colors.transparent,
                ),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: row(
                  [
                    for (final day in week.days)
                      _Day(
                        day: day,
                        picked: picked.day && picked.date == day.date,
                        onTap: () => onPick((date: day.date, day: true)),
                      ),
                  ],
                  _Money(
                    week: week,
                    picked: !picked.day && picked.date == week.startsOn,
                    onTap: () => onPick((date: week.startsOn, day: false)),
                  ),
                ),
              ),
            ),
          const SizedBox(height: HiCoachShape.space8),
          ExcludeSemantics(
            child: Wrap(
              spacing: HiCoachShape.space12,
              runSpacing: HiCoachShape.space4,
              alignment: WrapAlignment.center,
              children: [
                _Key(colors: [c.emerald100], label: 'Nothing lost'),
                _Key(
                  colors: [c.dangerSoft, c.danger],
                  label: 'Lost, darker is more',
                ),
                _Key(
                  icon: Symbols.person_rounded,
                  filled: true,
                  label: 'Students missing a lesson',
                ),
                if (holiday)
                  _Key(
                    icon: Symbols.beach_access_rounded,
                    label: 'Your holiday',
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The fill and text of a day or week.
({Color fill, Color text}) _colors(
  HiCoachColors c,
  AwayTone tone, {
  int level = 1,
  bool faded = false,
}) {
  final (fill, text) = switch (tone) {
    AwayTone.lost when level > 1 => (c.danger, c.paper),
    AwayTone.lost => (c.dangerSoft, c.dangerDeep),
    AwayTone.none => (c.emerald100, c.emerald800),
    AwayTone.holiday => (c.paper2, c.grey),
  };
  if (!faded) return (fill: fill, text: text);
  return (
    fill: Color.lerp(fill, c.paper, 0.6)!,
    text: tone == AwayTone.lost ? c.dangerDeep : c.grey,
  );
}

class _Day extends StatelessWidget {
  const _Day({required this.day, required this.picked, required this.onTap});

  final AwayDay day;
  final bool picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final paint = _colors(c, day.tone, level: day.level, faded: day.faded);
    final small = HiCoachText.caption.copyWith(color: paint.text, height: 1.2);
    final missing = switch (day.students) {
      0 => null,
      1 => '1 student misses a lesson',
      final n => '$n students miss a lesson',
    };
    return _Cell(
      key: ValueKey('away-${day.date}'),
      label: [
        day.detail.title,
        if (day.today) 'today',
        ?missing,
        day.detail.line,
        ?day.detail.note,
      ].join(', '),
      fill: paint.fill,
      picked: picked,
      ring: picked,
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${day.day}',
            style: HiCoachText.label.copyWith(
              color: paint.text,
              height: 1.2,
              fontWeight: FontWeight.w600,
              decoration: day.today ? TextDecoration.underline : null,
              decorationColor: paint.text,
              decorationThickness: 2,
            ),
          ),
          if (day.students > 0)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Symbols.person_rounded,
                  size: 13,
                  fill: 1,
                  color: paint.text,
                ),
                Text('${day.students}', style: small),
              ],
            )
          else if (day.tone == AwayTone.holiday)
            Icon(Symbols.beach_access_rounded, size: 14, color: paint.text),
        ],
      ),
    );
  }
}

class _Money extends StatelessWidget {
  const _Money({required this.week, required this.picked, required this.onTap});

  final AwayWeek week;
  final bool picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final paint = _colors(c, week.tone);
    return _Cell(
      key: ValueKey('away-week-${week.startsOn}'),
      label: 'Week ${week.detail.title}, ${week.detail.line}',
      fill: paint.fill,
      picked: picked,
      ring: false,
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 2,
        children: [
          if (week.tone == AwayTone.none)
            Icon(Symbols.check_rounded, size: 14, color: paint.text),
          Text(
            week.line,
            style: HiCoachText.caption.copyWith(
              color: paint.text,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({
    super.key,
    required this.label,
    required this.fill,
    required this.picked,
    required this.ring,
    required this.onTap,
    required this.child,
  });

  final String label;
  final Color fill;
  final bool picked;

  /// Whether the cell draws its own ring (a week's is around the row).
  final bool ring;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HcTapSemantics(
      button: true,
      selected: picked,
      label: SgFormat.spoken(label),
      onTap: onTap,
      excludeSemantics: true,
      child: HcFocusRing(
        radius: BorderRadius.circular(7),
        child: Material(
          color: fill,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(7),
            side: ring ? BorderSide(color: c.ink, width: 2) : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: 48,
              child: Center(
                child: FittedBox(fit: BoxFit.scaleDown, child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({
    required this.label,
    this.colors = const [],
    this.icon,
    this.filled = false,
  });

  final String label;
  final List<Color> colors;
  final IconData? icon;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: HiCoachShape.space4,
      children: [
        for (final color in colors)
          Container(
            width: 16,
            height: 16,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        if (icon != null)
          Icon(icon, size: 16, fill: filled ? 1 : 0, color: c.grey),
        Flexible(
          child: Text(
            label,
            style: HiCoachText.caption.copyWith(color: c.grey),
          ),
        ),
      ],
    );
  }
}
