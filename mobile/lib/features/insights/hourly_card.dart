import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/widgets/segmented_control.dart';
import '../settings/settings_sheets.dart';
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
    final travel = ref
        .watch(travelLooksProvider)
        .answers[widget.period]
        ?.figures;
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
      // No student rows when only group classes were taught.
      final best = rows.firstOrNull?.size ?? 0;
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
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: HiCoachShape.space12),
            child: Text(
              'Only group classes in this time. See them by place.',
              style: grey,
            ),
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
          about:
              'What an hour brings in once the drive to the lesson counts too.',
        ),
      ],
    );
  }
}

/// What both cards on travel end with: the button that asks for the figures,
/// once a month, or the lessons left out and where the distances come from.
class TravelFoot extends ConsumerWidget {
  const TravelFoot({super.key, required this.period, required this.about});

  final String period;

  /// What the card will show, said until it does.
  final String about;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final grey = HiCoachText.label.copyWith(color: c.grey);
    final looks = ref.watch(travelLooksProvider);
    final answer = looks.answers[period];
    if (answer?.figures case final travel?) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: HiCoachShape.space4,
        children: [
          if (travel.hourly != null)
            const SizedBox(height: HiCoachShape.space8),
          if (travel.note != null) Text(travel.note!, style: grey),
          Text(answer!.line, style: grey),
          if (travel.hourly != null)
            Text(
              travel.credit,
              style: HiCoachText.caption.copyWith(color: c.grey),
            ),
        ],
      );
    }
    final provider = travelProvider(period);
    final state = ref.watch(provider);
    final status = state.value;
    if (status == null) {
      if (!state.hasError || state.isLoading) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: HiCoachShape.space16),
          child: Center(
            child: CircularProgressIndicator(
              color: c.emerald700,
              semanticsLabel: 'Loading',
            ),
          ),
        );
      }
      final error = state.error;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            error is ApiError ? error.message : "Couldn't load your travel.",
            style: grey,
          ),
          TextButton(
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            onPressed: () => ref.invalidate(provider),
            child: const Text('Try again'),
          ),
        ],
      );
    }
    final asking = looks.asking != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(about, style: grey),
        if (status.ready) ...[
          const SizedBox(height: HiCoachShape.space12),
          OutlinedButton(
            onPressed: asking
                ? null
                : () => ref.read(travelLooksProvider.notifier).ask(period),
            child: Text(
              asking ? 'Working it out' : 'Work out my travel',
              textAlign: TextAlign.center,
            ),
          ),
        ],
        if (looks.problem != null) ...[
          const SizedBox(height: HiCoachShape.space8),
          Semantics(
            liveRegion: true,
            child: Text(
              looks.problem!,
              style: HiCoachText.label.copyWith(color: c.danger),
            ),
          ),
        ],
        const SizedBox(height: HiCoachShape.space8),
        Text(status.line, style: grey),
        if (status.pickStart)
          Align(
            alignment: Alignment.centerLeft,
            child: PickTripsStart(onClosed: () => ref.invalidate(provider)),
          ),
      ],
    );
  }
}
