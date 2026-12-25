import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/models/short_name.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/label_and_value.dart';
import '../../core/widgets/segmented_control.dart';
import '../../core/widgets/whole_text.dart';
import 'earnings_models.dart';
import 'earnings_screen.dart';
import 'figure_bar.dart';
import 'hourly_card.dart';
import 'travel_models.dart';

/// "Your top students": by what they brought the coach (as bars or a pie), by
/// how many lessons they cancelled, by how fast they finish a package, and by
/// how far the coach travels to them.
class TopStudentsCard extends ConsumerStatefulWidget {
  const TopStudentsCard({super.key, required this.page});

  final EarningsPage page;

  @override
  ConsumerState<TopStudentsCard> createState() => _TopStudentsCardState();
}

class _TopStudentsCardState extends ConsumerState<TopStudentsCard> {
  int _by = 0;

  @override
  Widget build(BuildContext context) {
    final p = widget.page;
    final pie = ref.watch(topStudentsPieProvider);
    final distance = _by == 3
        ? ref
              .watch(travelLooksProvider)
              .answers[p.head.period]
              ?.figures
              ?.distance
        : null;
    final (:line, :rows, :empty) = switch (_by) {
      0 => (
        line: pie
            ? 'Share of what your students brought you'
            : 'What each student brought you',
        rows: p.earnings,
        empty: 'No student has brought you anything in this time.',
      ),
      1 => (
        line: 'Lessons the student cancelled, weather left out',
        rows: p.cancelled,
        empty: 'No student has had 5 booked lessons in this time.',
      ),
      3 => (
        line: distance == null ? '' : '${distance.line} ${distance.to}',
        rows: distance?.rows ?? const <StudentRow>[],
        // Group classes alone have a total and no student's row.
        empty: distance == null ? '' : '${distance.line} ${distance.to}',
      ),
      _ => (
        line: 'How long a package lasts, quickest first',
        rows: p.packages,
        empty: 'No package was used up in this time.',
      ),
    };
    final grey = HiCoachText.label.copyWith(color: context.colors.grey);
    final most = rows.fold(1, (max, r) => math.max(max, r.size));
    return EarningsCard(
      title: 'Your top students',
      trailing: _by == 0 && rows.isNotEmpty
          ? SizedBox(
              width: 128,
              child: HcSegmentedControl(
                key: const ValueKey('top-students-view'),
                segments: const [HcSegment('Bars'), HcSegment('Pie')],
                selectedIndex: pie ? 1 : 0,
                onChanged: (i) =>
                    ref.read(topStudentsPieProvider.notifier).show(i == 1),
              ),
            )
          : null,
      children: [
        const SizedBox(height: HiCoachShape.space12),
        HcSegmentedControl(
          segments: const [
            HcSegment('Earnings'),
            HcSegment('Cancelled'),
            HcSegment('Packages'),
            HcSegment('Travel'),
          ],
          selectedIndex: _by,
          onChanged: (i) => setState(() => _by = i),
        ),
        const SizedBox(height: HiCoachShape.space12),
        if ((rows.isEmpty ? empty : line) case final words
            when words.isNotEmpty)
          Text(words, style: grey),
        if (_by == 0 && pie && rows.isNotEmpty)
          _Pie([...rows, ?p.everyoneElse])
        else ...[
          for (final row in rows) _Bar(row: row, share: row.size / most),
          if (_by == 0 && p.everyoneElse != null)
            Padding(
              padding: const EdgeInsets.only(top: HiCoachShape.space12),
              child: HcLabelAndValue(
                gap: 0,
                label: Text(p.everyoneElse!.name, style: grey),
                value: Text(p.everyoneElse!.line, style: grey),
              ),
            ),
        ],
        for (final note in [
          if (_by == 1 && rows.isNotEmpty) p.cancelledNote,
          if (_by == 2) ...p.packageLines,
        ])
          Padding(
            padding: const EdgeInsets.only(top: HiCoachShape.space12),
            child: Text(note, style: grey),
          ),
        if (_by == 3)
          TravelFoot(
            period: p.head.period,
            about: 'Which students you drive farthest for.',
          ),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.row, required this.share});

  final StudentRow row;

  /// 0 to 1, beside the longest bar.
  final double share;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final large = HcLayout.largeTextOf(context);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.only(top: HiCoachShape.space12),
        child: Row(
          children: [
            HcAvatar(name: row.name, photoUrl: null),
            const SizedBox(width: HiCoachShape.space12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  HcLabelAndValue(
                    gap: HiCoachShape.space8,
                    label: Text(
                      row.name,
                      maxLines: large ? null : 2,
                      overflow: large ? null : TextOverflow.ellipsis,
                      style: HiCoachText.labelStrong.copyWith(color: c.ink),
                    ),
                    value: EarningsNumber(row.line),
                  ),
                  const SizedBox(height: 6),
                  ShareBar(share: share),
                  if (row.note != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      row.note!,
                      style: HiCoachText.label.copyWith(color: c.grey),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The shares as a pie, initials on the slices, and a list of names and
/// percentages under it.
class _Pie extends StatelessWidget {
  const _Pie(this.rows);

  /// Up to five students, then everyone else.
  final List<StudentRow> rows;

  /// The slice's colour and its initial's.
  static (Color, Color) _colors(HiCoachColors c, int i) => switch (i) {
    0 => (c.emerald900, c.paper),
    1 => (c.emerald700, c.paper),
    2 => (c.emerald500, c.ink),
    3 => (c.emerald300, c.ink),
    4 => (c.emerald200, c.ink),
    _ => (c.greyOnDark, c.ink),
  };

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final large = HcLayout.largeTextOf(context);
    return Column(
      children: [
        const SizedBox(height: HiCoachShape.space16),
        ExcludeSemantics(
          child: CustomPaint(
            key: const ValueKey('top-students-pie'),
            size: const Size.square(176),
            painter: _PiePainter(rows, c),
          ),
        ),
        const SizedBox(height: HiCoachShape.space16),
        LayoutBuilder(
          builder: (context, box) {
            const gap = HiCoachShape.space12;
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final two = box.maxWidth >= 270 * scale;
            final width = two ? (box.maxWidth - gap) / 2 : box.maxWidth;
            return Wrap(
              spacing: gap,
              runSpacing: HiCoachShape.space8,
              children: [
                for (final (i, row) in rows.indexed)
                  SizedBox(
                    width: width.floorToDouble(),
                    child: MergeSemantics(
                      child: Row(
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: chartFill(c, _colors(c, i).$1),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                HcWholeWords(
                                  row.name,
                                  maxLines: large ? null : 2,
                                  style: HiCoachText.label.copyWith(
                                    color: c.ink,
                                  ),
                                ),
                                if (row.note != null)
                                  Text(
                                    row.note!,
                                    style: HiCoachText.caption.copyWith(
                                      color: c.grey,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          EarningsNumber('${row.percent}%'),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _PiePainter extends CustomPainter {
  _PiePainter(this.rows, this.colors);

  final List<StudentRow> rows;
  final HiCoachColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final total = rows.fold(0, (sum, r) => sum + r.size);
    final centre = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final circle = Rect.fromCircle(center: centre, radius: radius);
    final gap = Paint()
      ..color = colors.paper
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    var from = -math.pi / 2;
    for (final (i, row) in rows.indexed) {
      final sweep = row.size / total * 2 * math.pi;
      final (fill, text) = _Pie._colors(colors, i);
      canvas.drawArc(circle, from, sweep, true, Paint()..color = fill);
      if (chartFill(colors, fill).border != null) {
        // The same edge as in the list, inside the slice and clear of the gap.
        final slice = Path()..addArc(circle, from, sweep);
        if (rows.length > 1) {
          slice
            ..lineTo(centre.dx, centre.dy)
            ..close();
        }
        canvas
          ..save()
          ..clipPath(slice)
          ..drawPath(
            slice,
            Paint()
              ..color = colors.emerald700
              ..style = PaintingStyle.stroke
              ..strokeWidth = 4,
          )
          ..restore();
      }
      if (rows.length > 1) canvas.drawArc(circle, from, sweep, true, gap);
      // Too thin a slice has no room for a letter; the list names it.
      if (i < 5 && sweep > 0.35) {
        final middle = from + sweep / 2;
        final at = rows.length == 1
            ? centre
            : centre + Offset.fromDirection(middle, radius * 0.68);
        final initial = TextPainter(
          text: TextSpan(
            text: initialOf(row.name),
            style: HiCoachText.badge.copyWith(fontSize: 14, color: text),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        initial.paint(canvas, at - initial.size.center(Offset.zero));
        initial.dispose();
      }
      from += sweep;
    }
  }

  @override
  bool shouldRepaint(_PiePainter old) =>
      old.rows != rows || old.colors != colors;
}
