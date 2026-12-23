import 'package:flutter/services.dart' show SystemUiOverlayStyle;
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
import '../../core/widgets/ink_band.dart' show lightStatusBar;
import '../../core/widgets/section_label.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/refusal.dart';
import '../../core/widgets/whole_text.dart';
import '../links/group_class_models.dart' show studentsLabel;
import '../setup/setup_controller.dart';
import '../setup/setup_models.dart';
import '../setup/sport_changes.dart';
import '../student_side/student_lesson_screen.dart' show StudentPageBand;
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

/// Settings' "Sports and rates" (Joshua, 11 Dec 2026: one page, not two):
/// each sport the coach teaches with what it costs, in a private lesson and
/// in a group class, and a way to stop teaching it; then adding another
/// sport. The planned rises show once there is one, and each can be called
/// off (spec, "New prices, Joshua's answers of 8 Dec 2026").
class RatesScreen extends ConsumerStatefulWidget {
  const RatesScreen({super.key});

  @override
  ConsumerState<RatesScreen> createState() => _RatesScreenState();
}

class _RatesScreenState extends ConsumerState<RatesScreen> {
  /// What the last new rate did, from the API.
  List<String>? _done;

  /// The sport being removed, or whose removal was refused, and why.
  String? _stopping;
  String? _refusal;

  Future<void> _change(CoachSport sport) async {
    if (sport.hourlyRateCents == null) {
      await context.push(Routes.fromSettings(Routes.setupRate));
      return;
    }
    final lines = await context.push<List<String>>(
      Routes.priceChange(sport.id),
    );
    if (lines != null && mounted) setState(() => _done = lines);
  }

  Future<void> _stop(CoachSport sport, {required bool only}) async {
    if (!await confirmStopTeaching(context, sport, only: only) || !mounted) {
      return;
    }
    setState(() {
      _stopping = sport.id;
      _refusal = null;
    });
    final refusal = await stopTeaching(this, sport);
    if (!mounted) return;
    setState(() {
      _refusal = refusal;
      if (refusal == null) _stopping = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final sports = ref.watch(sportsProvider);
    final value = sports.value;
    final done = _done;
    final removing = _stopping != null && _refusal == null;
    return SettingsPage(
      title: 'Sports and rates',
      line: 'What you teach, and what an hour of it costs.',
      children: [
        if (done != null) ...[
          _DoneBox(lines: done),
          const SizedBox(height: HiCoachShape.space16),
        ],
        if (value == null)
          _LoadingOrRetry(
            error: sports.error,
            what: 'your sports and rates',
            onRetry: () => ref.invalidate(sportsProvider),
          )
        else ...[
          for (final s in value.sports) ...[
            _SportRates(
              sport: s,
              refusal: s.id == _stopping ? _refusal : null,
              onRate: removing ? null : () => _change(s),
              onStop: removing
                  ? null
                  : () => _stop(s, only: value.sports.length == 1),
            ),
            const SizedBox(height: HiCoachShape.space24),
          ],
          const _PlannedRises(),
          AddSport(sports: value),
        ],
      ],
    );
  }
}

/// One sport: its name with the button that stops teaching it, then a row for
/// each kind of rate. Group class rates wait for the hourly rate.
class _SportRates extends StatelessWidget {
  const _SportRates({
    required this.sport,
    required this.refusal,
    required this.onRate,
    required this.onStop,
  });

  final CoachSport sport;

  /// Why the coach can't stop teaching it, from the API.
  final String? refusal;
  final VoidCallback? onRate;
  final VoidCallback? onStop;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final refusal = this.refusal;
    final opens = ExcludeSemantics(
      child: Icon(Symbols.chevron_right_rounded, color: c.grey),
    );
    return Column(
      key: ValueKey('sport-${sport.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  sport.name,
                  style: HiCoachText.title2.copyWith(color: c.ink),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Stop teaching ${sport.name}',
              onPressed: onStop,
              icon: Icon(Symbols.delete_rounded, color: c.grey),
            ),
          ],
        ),
        const SizedBox(height: HiCoachShape.space4),
        HcList(
          children: [
            HcListRow(
              key: ValueKey('rate-${sport.id}'),
              icon: Symbols.person_rounded,
              title: 'Private lesson',
              sub: sport.rateLabel ?? 'Rate not set yet',
              onTap: onRate,
              trailing: opens,
            ),
            if (sport.hourlyRateCents != null)
              HcListRow(
                key: ValueKey('class-rates-${sport.id}'),
                icon: Symbols.groups_rounded,
                title: 'Group class',
                sub: classRatesLine(sport.classRates),
                onTap: () => context.push(Routes.classRates(sport.id)),
                trailing: opens,
              ),
          ],
        ),
        if (refusal != null) ...[
          const SizedBox(height: HiCoachShape.space8),
          HcRefusal(refusal),
        ],
      ],
    );
  }
}

/// The rises students have been told about that haven't started; nothing at
/// all while there are none.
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
          '${rise.line} Its students are told it is off, and their lessons '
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
    final state = ref.watch(plannedRisesProvider);
    final rises = state.value;
    if (rises == null ? !state.hasError : rises.isEmpty) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const HcSectionLabel('Planned rises'),
        const SizedBox(height: HiCoachShape.space8),
        if (rises == null)
          _LoadingOrRetry(
            error: state.error,
            what: 'the planned rises',
            onRetry: () => ref.invalidate(plannedRisesProvider),
          )
        else
          _list(context, ref, rises),
        const SizedBox(height: HiCoachShape.space24),
      ],
    );
  }

  Widget _list(BuildContext context, WidgetRef ref, List<PlannedRise> rises) {
    final c = context.colors;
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
        child: Center(child: CircularProgressIndicator(color: c.emerald700)),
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
/// optional [action] fixed at the bottom. [back] is where Back goes when the
/// page was opened by its address: Settings, unless the page is also opened
/// from somewhere else. With [student], the page is one of the student's
/// Account pages and has their Ink band on a grey page.
class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.title,
    this.line,
    required this.children,
    this.action,
    this.back = Routes.settings,
    this.student = false,
  });

  final String title;
  final String? line;
  final List<Widget> children;
  final Widget? action;
  final String back;
  final bool student;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final action = switch (this.action) {
      null => null,
      final action => Padding(
        padding: const EdgeInsets.fromLTRB(
          HiCoachShape.space20,
          HiCoachShape.space8,
          HiCoachShape.space20,
          HiCoachShape.space16,
        ),
        child: SizedBox(width: double.infinity, child: action),
      ),
    };
    if (student) {
      return Scaffold(
        backgroundColor: c.paper2,
        body: Column(
          children: [
            AnnotatedRegion<SystemUiOverlayStyle>(
              value: lightStatusBar,
              child: Container(
                height: MediaQuery.paddingOf(context).top,
                color: c.ink,
              ),
            ),
            Expanded(
              child: SafeArea(
                top: false,
                child: Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            StudentPageBand(
                              when: title,
                              about: line,
                              back: back,
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                HiCoachShape.space20,
                                HiCoachShape.space20,
                                HiCoachShape.space20,
                                HiCoachShape.space32,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: children,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    ?action,
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }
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
                  onPressed: () =>
                      context.canPop() ? context.pop() : context.go(back),
                  icon: Icon(Symbols.chevron_left_rounded, color: c.ink),
                ),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  HiCoachShape.space20,
                  HiCoachShape.space8,
                  HiCoachShape.space20,
                  HiCoachShape.space32,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Semantics(
                      header: true,
                      child: HcWholeWords(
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
            ),
            ?action,
          ],
        ),
      ),
    );
  }
}
