import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import 'earnings_screen.dart';
import 'figure_bar.dart';
import 'stats_models.dart';

/// "Your booking page": how many opened it, asked to book and booked.
class BookingPageCard extends StatelessWidget {
  const BookingPageCard({super.key, required this.visits});

  final PageVisits visits;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Darker as fewer are left.
    final colors = [c.emerald300, c.emerald500, c.emerald700];
    return EarningsCard(
      title: 'Your booking page',
      children: [
        for (final (i, r) in visits.rows.indexed)
          FigureBar(
            label: r.label,
            aside: r.note,
            line: r.line,
            share: r.percent / 100,
            color: colors[i.clamp(0, 2)],
          ),
        SizedBox(
          height: visits.rows.isEmpty
              ? HiCoachShape.space4
              : HiCoachShape.space12,
        ),
        Text(visits.note, style: HiCoachText.label.copyWith(color: c.grey)),
      ],
    );
  }
}

/// "New and returning students", and how many bought another package.
class StudentMixCard extends StatelessWidget {
  const StudentMixCard({super.key, required this.students});

  final StudentMix students;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = students;
    final parts = [
      ('New', s.fresh, c.emerald700),
      ('Returning', s.returning, c.emerald300),
    ];
    final split = s.fresh + s.returning > 0;
    return EarningsCard(
      title: split ? 'New and returning students' : 'Returning students',
      children: [
        if (split) ...[
          const SizedBox(height: HiCoachShape.space12),
          ExcludeSemantics(
            child: Row(
              spacing: 3,
              children: [
                for (final (_, count, color) in parts)
                  if (count > 0)
                    Expanded(
                      flex: count,
                      child: Container(
                        height: 12,
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
              ],
            ),
          ),
          const SizedBox(height: HiCoachShape.space12),
          Wrap(
            spacing: HiCoachShape.space32,
            runSpacing: HiCoachShape.space8,
            children: [
              for (final (label, count, color) in parts)
                MergeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$count',
                        style: HiCoachText.title2.copyWith(color: c.ink),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: color,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                          Text(
                            label,
                            style: HiCoachText.label.copyWith(color: c.ink),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
        if (s.packages case final again?) ...[
          const SizedBox(height: HiCoachShape.space12),
          if (split) ...[
            Divider(color: c.line),
            const SizedBox(height: HiCoachShape.space12),
          ],
          MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        again.label,
                        style: HiCoachText.label.copyWith(color: c.ink),
                      ),
                    ),
                    const SizedBox(width: HiCoachShape.space12),
                    EarningsNumber(again.line),
                  ],
                ),
                Text(
                  again.note,
                  style: HiCoachText.label.copyWith(color: c.grey),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// "Lost to weather, by time of day".
class WeatherHoursCard extends StatelessWidget {
  const WeatherHoursCard({super.key, required this.weather});

  final WeatherHours weather;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return EarningsCard(
      title: 'Lost to weather, by time of day',
      children: [
        const SizedBox(height: 2),
        Text(weather.note, style: HiCoachText.label.copyWith(color: c.grey)),
        for (final r in weather.rows)
          FigureBar(
            label: r.label,
            aside: r.note,
            line: r.line,
            share: r.percent / 100,
            below: r.lessons,
            color: c.danger,
            lineColor: r.percent > 0 ? c.danger : c.emerald800,
          ),
      ],
    );
  }
}
