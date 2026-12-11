import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/format/sg_format.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart';
import '../links/group_class_models.dart' show studentsLabel;
import '../setup/setup_controller.dart';
import 'price_controller.dart';
import 'price_models.dart';

/// "2 to 4 students, S$50 to S$60 each", or "Not set yet".
String classRatesLine(Map<int, int> rates) {
  if (rates.isEmpty) return 'Not set yet';
  final sizes = rates.keys.toList()..sort();
  final cents = rates.values.toList()..sort();
  final students = sizes.length == 1
      ? studentsLabel(sizes.single)
      : '${sizes.first} to ${studentsLabel(sizes.last)}';
  final low = SgFormat.money(cents.first);
  final high = SgFormat.money(cents.last);
  return '$students, ${low == high ? low : '$low to $high'} each';
}

/// Settings' Rates: each sport's rate, opening the price sheet to change it,
/// its usual rates by group class size, and the planned rises, each of which can be called off (spec, "New
/// prices, Joshua's answers of 8 Dec 2026").
class RatesScreen extends ConsumerStatefulWidget {
  const RatesScreen({super.key});

  @override
  ConsumerState<RatesScreen> createState() => _RatesScreenState();
}

class _RatesScreenState extends ConsumerState<RatesScreen> {
  /// What the last new rate did, from the API.
  List<String>? _done;

  Future<void> _change(String sportId) async {
    final lines = await context.push<List<String>>(Routes.priceChange(sportId));
    if (lines != null && mounted) setState(() => _done = lines);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final sports = ref.watch(sportsProvider);
    final value = sports.value;
    final done = _done;
    return SettingsPage(
      title: 'Rates',
      line: 'What one hour of a private lesson costs.',
      children: [
        if (done != null) ...[
          _DoneBox(lines: done),
          const SizedBox(height: HiCoachShape.space16),
        ],
        if (value == null)
          _LoadingOrRetry(
            error: sports.error,
            what: 'your rates',
            onRetry: () => ref.invalidate(sportsProvider),
          )
        else if (value.sports.isEmpty)
          Text(
            'Add the sport you teach first, then set its rate.',
            style: HiCoachText.bodyText.copyWith(color: c.ink),
          )
        else
          HcList(
            children: [
              for (final s in value.sports)
                HcListRow(
                  key: ValueKey('rate-${s.id}'),
                  icon: Symbols.sell_rounded,
                  title: s.name,
                  sub: s.rateLabel ?? 'Rate not set yet',
                  onTap: s.hourlyRateCents == null
                      ? () =>
                            context.push(Routes.fromSettings(Routes.setupRate))
                      : () => _change(s.id),
                ),
            ],
          ),
        if (value != null &&
            value.sports.any((s) => s.hourlyRateCents != null)) ...[
          const SizedBox(height: HiCoachShape.space24),
          const HcSectionLabel('Group classes'),
          const SizedBox(height: HiCoachShape.space4),
          Text(
            'What each student pays an hour, by how many are in the class.',
            style: HiCoachText.label.copyWith(color: c.grey),
          ),
          const SizedBox(height: HiCoachShape.space8),
          HcList(
            children: [
              for (final s in value.sports)
                if (s.hourlyRateCents != null)
                  HcListRow(
                    key: ValueKey('class-rates-${s.id}'),
                    icon: Symbols.groups_rounded,
                    title: s.name,
                    sub: classRatesLine(s.classRates),
                    onTap: () => context.push(Routes.classRates(s.id)),
                  ),
            ],
          ),
        ],
        const SizedBox(height: HiCoachShape.space24),
        const HcSectionLabel('Planned rises'),
        const SizedBox(height: HiCoachShape.space8),
        const _PlannedRises(),
      ],
    );
  }
}

/// The rises students have been told about that haven't started.
class _PlannedRises extends ConsumerWidget {
  const _PlannedRises();

  Future<void> _callOff(
    BuildContext context,
    WidgetRef ref,
    PlannedRise rise,
  ) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Call off this rise?'),
        content: Text(
          '${rise.line} Its students are told it is off, and their classes '
          'keep their rate. Your rate for new bookings stays as it is.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep it'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Call it off'),
          ),
        ],
      ),
    );
    if (sure != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(plannedRisesProvider.notifier).callOff(rise.id);
      messenger.showSnackBar(
        const SnackBar(content: Text('Rise called off. Students are told.')),
      );
    } on ApiError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } on FormatException {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'The server sent something the app does not understand.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final state = ref.watch(plannedRisesProvider);
    final rises = state.value;
    if (rises == null) {
      return _LoadingOrRetry(
        error: state.error,
        what: 'the planned rises',
        onRetry: () => ref.invalidate(plannedRisesProvider),
      );
    }
    if (rises.isEmpty) {
      return Text(
        'No rises planned.',
        style: HiCoachText.bodyText.copyWith(color: c.grey),
      );
    }
    return HcList(
      children: [
        for (final rise in rises)
          Padding(
            key: ValueKey('rise-${rise.id}'),
            padding: const EdgeInsets.fromLTRB(
              HiCoachShape.space16,
              HiCoachShape.space12,
              HiCoachShape.space8,
              HiCoachShape.space12,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: HiCoachShape.space8,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: HiCoachShape.space4,
                    children: [
                      Text(
                        rise.sport,
                        style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                      ),
                      Text(
                        rise.line,
                        style: HiCoachText.bodyText.copyWith(color: c.ink),
                      ),
                      for (final s in rise.series)
                        Text(
                          s,
                          style: HiCoachText.label.copyWith(color: c.grey),
                        ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => _callOff(context, ref, rise),
                  child: const Text('Call off'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// What a new rate changed, in the API's sentences.
class _DoneBox extends StatelessWidget {
  const _DoneBox({required this.lines});

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      key: const ValueKey('rate-done'),
      padding: const EdgeInsets.all(HiCoachShape.space16),
      decoration: BoxDecoration(
        color: c.emerald50,
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: HiCoachShape.space8,
        children: [
          for (final line in lines)
            Text(line, style: HiCoachText.bodyText.copyWith(color: c.ink)),
        ],
      ),
    );
  }
}

/// A spinner while [what] loads, or "Couldn't load …" with Try again.
class _LoadingOrRetry extends StatelessWidget {
  const _LoadingOrRetry({
    required this.error,
    required this.what,
    required this.onRetry,
  });

  final Object? error;
  final String what;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (error == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: HiCoachShape.space24),
        child: Center(child: CircularProgressIndicator(color: c.emerald500)),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: HiCoachShape.space8,
      children: [
        Text(
          "Couldn't load $what.",
          style: HiCoachText.bodyStrong.copyWith(color: c.ink),
        ),
        OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
      ],
    );
  }
}

/// A page under Settings: Back, a [title] and [line], its [children], and an
/// optional [action] fixed at the bottom.
class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.title,
    this.line,
    required this.children,
    this.action,
  });

  final String title;
  final String? line;
  final List<Widget> children;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final action = this.action;
    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                HiCoachShape.space8,
                HiCoachShape.space4,
                HiCoachShape.space8,
                0,
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: IconButton(
                  tooltip: 'Back',
                  onPressed: () => context.canPop()
                      ? context.pop()
                      : context.go(Routes.settings),
                  icon: Icon(Symbols.chevron_left_rounded, color: c.ink),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  HiCoachShape.space20,
                  HiCoachShape.space8,
                  HiCoachShape.space20,
                  HiCoachShape.space32,
                ),
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: HiCoachText.title1.copyWith(color: c.ink),
                    ),
                  ),
                  if (line != null) ...[
                    const SizedBox(height: HiCoachShape.space8),
                    Text(
                      line!,
                      style: HiCoachText.bodyText.copyWith(color: c.grey),
                    ),
                  ],
                  const SizedBox(height: HiCoachShape.space20),
                  ...children,
                ],
              ),
            ),
            if (action != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  HiCoachShape.space20,
                  HiCoachShape.space8,
                  HiCoachShape.space20,
                  HiCoachShape.space16,
                ),
                child: SizedBox(width: double.infinity, child: action),
              ),
          ],
        ),
      ),
    );
  }
}
