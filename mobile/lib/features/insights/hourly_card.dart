import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/widgets/segmented_control.dart';
import 'earnings_screen.dart';
import 'figure_bar.dart';
import 'travel_models.dart';

/// "What an hour really earns" (docs/requirements.md, "Earnings dashboard"):
/// the hourly earnings with the time to get there, by student and by place.
class HourlyCard extends ConsumerStatefulWidget {
  const HourlyCard({super.key, required this.period});

  final String period;

  @override
  ConsumerState<HourlyCard> createState() => _HourlyCardState();
}

class _HourlyCardState extends ConsumerState<HourlyCard> {
  /// Shown until the coach asks for the rest.
  static const _first = 5;
  bool _places = false;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final travel = ref.watch(travelProvider(widget.period)).value;
    final grey = HiCoachText.label.copyWith(color: c.grey);
    Widget figure(String value, String label, TextStyle style) =>
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(value, style: style),
              Text(label, style: grey),
            ],
          ),
        );
    List<Widget> figures(HourlyEarnings hourly) {
      final rows = _places ? hourly.places : hourly.students;
      final best = rows.first.size;
      return [
        Wrap(
          spacing: HiCoachShape.space24,
          runSpacing: HiCoachShape.space8,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            figure(
              hourly.withTravel,
              'an hour with travel',
              HiCoachText.title1.copyWith(color: c.emerald800),
            ),
            figure(
              hourly.teaching,
              'teaching only',
              HiCoachText.title2.copyWith(color: c.ink),
            ),
          ],
        ),
        const SizedBox(height: HiCoachShape.space16),
        HcSegmentedControl(
          key: const ValueKey('hourly-by'),
          segments: const [HcSegment('By student'), HcSegment('By place')],
          selectedIndex: _places ? 1 : 0,
          onChanged: (i) => setState(() {
            _places = i == 1;
            _all = false;
          }),
        ),
        for (final r in _all ? rows : rows.take(_first))
          FigureBar(
            label: r.name,
            line: r.line,
            share: best == 0 ? 0 : r.size / best,
            below: r.note,
          ),
        if (!_all && rows.length > _first)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => _all = true),
              child: Text('See all ${rows.length}'),
            ),
          ),
      ];
    }

    return EarningsCard(
      title: 'What an hour really earns',
      children: [
        const SizedBox(height: HiCoachShape.space8),
        if (travel?.hourly case final hourly?) ...figures(hourly),
        TravelFoot(
          period: widget.period,
          failed: "Couldn't work out your travel.",
        ),
      ],
    );
  }
}

/// What both cards on travel end with: loading, what went wrong with a way to
/// try again, or the lessons left out and where the distances come from.
class TravelFoot extends ConsumerWidget {
  const TravelFoot({super.key, required this.period, required this.failed});

  final String period;

  /// Said when the server gave no words of its own.
  final String failed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final grey = HiCoachText.label.copyWith(color: c.grey);
    final provider = travelProvider(period);
    final state = ref.watch(provider);
    if (state.isLoading) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: HiCoachShape.space16),
        child: Center(child: CircularProgressIndicator(color: c.emerald500)),
      );
    }
    final travel = state.value;
    if (travel == null) {
      final error = state.error;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(error is ApiError ? error.message : failed, style: grey),
          TextButton(
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            onPressed: () => ref.invalidate(provider),
            child: const Text('Try again'),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (travel.hourly != null) const SizedBox(height: HiCoachShape.space12),
        if (travel.note != null) Text(travel.note!, style: grey),
        if (travel.hourly != null)
          Text(
            travel.credit,
            style: HiCoachText.caption.copyWith(color: c.grey),
          ),
      ],
    );
  }
}
