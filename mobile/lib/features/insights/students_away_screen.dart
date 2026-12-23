import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/widgets/page_list.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/whole_text.dart';
import '../payments/wallet_frame.dart';
import 'earnings_screen.dart';
import 'insights_frame.dart';
import 'students_away_calendar.dart';
import 'students_away_models.dart';

/// "Students away" (docs/requirements.md, "Holiday outlook"): the lessons
/// students' holidays take out, by day and week, so the coach can plan their
/// own holiday in a quiet week.
class StudentsAwayScreen extends StatelessWidget {
  const StudentsAwayScreen({super.key, this.period});

  /// The month to open on, "2027-01"; null is this month.
  final String? period;

  @override
  Widget build(BuildContext context) => InsightsFrame<StudentsAway>(
    frame: ({
      required joined,
      required periodKey,
      required period,
      required child,
    }) => _Frame(joined: joined, period: period, child: child),
    period: period,
    page: studentsAwayProvider.call,
    head: (page) => page.head,
    failed: "Couldn't load who is away.",
    builder: (page, {required wide}) => _Month(page: page, wide: wide),
  );
}

/// The title with Back and the month: dark on a phone, on the page itself on a
/// computer.
class _Frame extends StatelessWidget {
  const _Frame({
    required this.joined,
    required this.period,
    required this.child,
  });

  final bool joined;
  final Widget? period;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final wide = HcLayout.wideOf(context);
    final ink = wide ? c.ink : c.paper;
    // The arrow's own space lines it up with the edge.
    final title = Transform.translate(
      offset: const Offset(-HiCoachShape.space12, 0),
      child: Row(
        mainAxisSize: wide ? MainAxisSize.min : MainAxisSize.max,
        children: [
          IconButton(
            tooltip: 'Back',
            onPressed: () =>
                context.canPop() ? context.pop() : context.go(Routes.schedule),
            icon: Icon(Symbols.chevron_left_rounded, color: ink),
          ),
          Flexible(
            child: Semantics(
              header: true,
              child: Text(
                'Students away',
                style: HiCoachText.title1.copyWith(color: ink),
              ),
            ),
          ),
        ],
      ),
    );
    if (wide) {
      return Scaffold(
        backgroundColor: c.paper2,
        body: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: HiCoachShape.space32,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: WalletFrame.maxWidth,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: HiCoachShape.space32),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: HiCoachShape.space16,
                      runSpacing: HiCoachShape.space12,
                      children: [
                        title,
                        if (period != null) SizedBox(width: 280, child: period),
                      ],
                    ),
                    const SizedBox(height: HiCoachShape.space16),
                    Expanded(child: child),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: c.paper2,
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(
              HiCoachShape.space20,
              MediaQuery.paddingOf(context).top + HiCoachShape.space12,
              HiCoachShape.space20,
              HiCoachShape.space16,
            ),
            decoration: BoxDecoration(
              color: c.ink,
              borderRadius: joined
                  ? null
                  : const BorderRadius.vertical(
                      bottom: Radius.circular(HiCoachShape.radiusLg),
                    ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: HiCoachShape.space8,
              children: [title, ?period],
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}

/// One month: the dark area, the calendar, and the day or week picked in it.
class _Month extends ConsumerStatefulWidget {
  const _Month({required this.page, required this.wide});

  final StudentsAway page;
  final bool wide;

  @override
  ConsumerState<_Month> createState() => _MonthState();
}

class _MonthState extends ConsumerState<_Month> {
  /// A week's Monday, or a day.
  late AwayPick _pick = (date: widget.page.selected, day: false);
  final _detail = GlobalKey();

  void _show(AwayPick pick) {
    setState(() => _pick = pick);
    // On a phone the answer is under the calendar: bring it into view.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final shown = _detail.currentContext;
      if (shown == null) return;
      Scrollable.ensureVisible(
        shown,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: MediaQuery.disableAnimationsOf(shown)
            ? Duration.zero
            : const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    });
  }

  AwayDetail get _picked {
    final weeks = widget.page.weeks;
    if (_pick.day) {
      for (final day in weeks.expand((w) => w.days)) {
        if (day.date == _pick.date) return day.detail;
      }
    }
    return weeks
        .firstWhere((w) => w.startsOn == _pick.date, orElse: () => weeks.first)
        .detail;
  }

  Future<void> _takeOff(String from, String to) async {
    await context.push<void>(Routes.holidayOn(from, to));
    // Back here: a holiday may have been set.
    if (mounted) ref.invalidate(studentsAwayProvider);
  }

  @override
  Widget build(BuildContext context) {
    final wide = widget.wide;
    final calendar = StudentsAwayCalendar(
      weeks: widget.page.weeks,
      picked: _pick,
      onPick: _show,
    );
    final detail = KeyedSubtree(
      key: _detail,
      child: _DetailCard(detail: _picked, onTakeOff: _takeOff),
    );
    Widget band({required bool card}) =>
        _Band(page: widget.page, card: card, onWeek: _show);
    if (wide && MediaQuery.sizeOf(context).width >= 860) {
      return HcPageList(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: HiCoachShape.space32),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 5, child: calendar),
              const SizedBox(width: HiCoachShape.space24),
              Expanded(flex: 4, child: CardStack([band(card: true), detail])),
            ],
          ),
        ],
      );
    }
    // Not a ListView: the detail under the fold has to exist to be scrolled to.
    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          band(card: wide),
          Padding(
            padding: EdgeInsets.fromLTRB(
              wide ? 0 : HiCoachShape.space16,
              HiCoachShape.space16,
              wide ? 0 : HiCoachShape.space16,
              HiCoachShape.space32,
            ),
            child: CardStack([calendar, detail]),
          ),
        ],
      ),
    );
  }
}

/// The dark area: what the month loses, and its quietest week.
class _Band extends StatelessWidget {
  const _Band({required this.page, required this.card, required this.onWeek});

  final StudentsAway page;

  /// A card of its own (on a computer) rather than the header's lower half.
  final bool card;
  final ValueChanged<AwayPick> onWeek;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final soft = HiCoachText.label.copyWith(color: c.greyOnDark);
    final color = page.lost ? c.dangerOnDark : c.emerald400;
    final lineStyle = HiCoachText.displayLarge.copyWith(color: color);
    return Container(
      padding: EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        card ? HiCoachShape.space20 : HiCoachShape.space4,
        HiCoachShape.space20,
        page.quietest == null ? HiCoachShape.space20 : HiCoachShape.space8,
      ),
      decoration: BoxDecoration(
        color: c.ink,
        borderRadius: card
            ? BorderRadius.circular(HiCoachShape.radiusLg)
            : const BorderRadius.vertical(
                bottom: Radius.circular(HiCoachShape.radiusLg),
              ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(page.label, style: soft),
          const SizedBox(height: 2),
          Row(
            spacing: HiCoachShape.space8,
            children: [
              if (!page.lost)
                ExcludeSemantics(
                  child: Icon(
                    Symbols.check_circle_rounded,
                    size: 28,
                    color: color,
                  ),
                ),
              Flexible(
                // The amount stays whole; "Nothing lost" wraps.
                child: page.lost
                    ? HcWholeText(page.line, style: lineStyle)
                    : Text(page.line, style: lineStyle),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(page.note, style: soft),
          if (page.quietest case final quietest?) ...[
            Container(
              height: 1,
              color: c.lineDark,
              margin: const EdgeInsets.only(top: HiCoachShape.space16),
            ),
            Semantics(
              button: true,
              child: HcPressable(
                key: const ValueKey('away-quietest'),
                onTap: () => onWeek((date: quietest.startsOn, day: false)),
                onDark: true,
                builder: (context, pressed) => Container(
                  color: pressed ? c.ink2 : null,
                  padding: const EdgeInsets.symmetric(
                    vertical: HiCoachShape.space12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(quietest.label, style: soft),
                            Text(
                              quietest.line,
                              style: HiCoachText.bodyStrong.copyWith(
                                color: c.paper,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(Symbols.chevron_right_rounded, color: c.paper),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The day or week picked: who misses lessons, what is still on, and a way to
/// take the time off.
class _DetailCard extends StatelessWidget {
  const _DetailCard({required this.detail, required this.onTakeOff});

  final AwayDetail detail;
  final void Function(String from, String to) onTakeOff;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final d = detail;
    final lost = d.students.isNotEmpty;
    final color = lost ? c.danger : c.emerald800;
    return EarningsCard(
      title: d.title,
      children: [
        const SizedBox(height: 2),
        Semantics(
          liveRegion: true,
          child: Row(
            spacing: HiCoachShape.space4,
            children: [
              if (!lost)
                ExcludeSemantics(
                  child: Icon(
                    Symbols.check_circle_rounded,
                    size: 18,
                    color: color,
                  ),
                ),
              Flexible(
                child: Text(
                  d.line,
                  key: const ValueKey('away-line'),
                  style: HiCoachText.labelStrong.copyWith(color: color),
                ),
              ),
            ],
          ),
        ),
        if (d.note != null) ...[
          const SizedBox(height: HiCoachShape.space4),
          Text(d.note!, style: HiCoachText.label.copyWith(color: c.grey)),
        ],
        const SizedBox(height: HiCoachShape.space4),
        for (final s in d.students)
          _Line(
            title: s.name,
            sub: s.dates,
            amount: s.line,
            count: s.lessons,
            color: c.danger,
          ),
        if (d.stillOn case final on?)
          _Line(
            title: 'Still on',
            sub: null,
            amount: on.line,
            count: on.lessons,
            color: c.emerald800,
          ),
        if (d.takeOff case final off?) ...[
          const SizedBox(height: HiCoachShape.space12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey('away-take-off'),
              onPressed: () => onTakeOff(off.from, off.to),
              child: Text(off.label, textAlign: TextAlign.center),
            ),
          ),
        ],
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({
    required this.title,
    required this.sub,
    required this.amount,
    required this.count,
    required this.color,
  });

  final String title;
  final String? sub;
  final String amount;
  final String? count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final small = HiCoachText.label.copyWith(color: c.grey);
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: HiCoachShape.space12),
        margin: const EdgeInsets.only(top: HiCoachShape.space4),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: c.line)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: HiCoachShape.space12,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: HiCoachText.bodyText.copyWith(color: c.ink),
                  ),
                  if (sub != null) Text(sub!, style: small),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  amount,
                  style: HiCoachText.bodyStrong.copyWith(color: color),
                ),
                if (count != null) Text(count!, style: small),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
