import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/widgets/empty_state_card.dart';
import '../home/earnings_trend.dart';
import 'earnings_models.dart';
import 'lost_card.dart';
import 'top_students_card.dart';

/// "Earnings" (docs/requirements.md, "The Earnings screen"), opened from
/// Home's money: one month, the last 3 or 12, a year or all time.
class EarningsScreen extends ConsumerStatefulWidget {
  const EarningsScreen({super.key, this.showStudents = false});

  /// Opens at "Your top students", as from Home's students.
  final bool showStudents;

  @override
  ConsumerState<EarningsScreen> createState() => _EarningsScreenState();
}

class _EarningsScreenState extends ConsumerState<EarningsScreen> {
  /// Null is this month.
  String? _period;

  /// The last page shown, kept on screen while another period loads.
  EarningsPage? _shown;

  /// On the top students until they have been shown.
  late GlobalKey? _students = widget.showStudents ? GlobalKey() : null;

  void _showStudents(Duration _) {
    final card = _students?.currentContext;
    if (card == null) return;
    _students = null;
    Scrollable.ensureVisible(card, alignment: 0.02);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final provider = earningsPageProvider(_period);
    final state = ref.watch(provider);
    if (state.value != null) _shown = state.value;
    final page = state.value ?? _shown;
    final signedOut =
        state.error is ApiError && (state.error! as ApiError).status == 401;
    final failed = state.hasError && state.value == null && !signedOut;
    final wide = HcLayout.wideOf(context);

    final period = page == null
        ? null
        : _PeriodPicker(
            page: page,
            onDark: !wide,
            onPick: (key) => setState(() => _period = key),
          );

    if (_students != null) {
      WidgetsBinding.instance.addPostFrameCallback(_showStudents);
    }
    final Widget body;
    if (failed) {
      body = _Failed(onRetry: () => ref.invalidate(provider));
    } else if (page == null) {
      body = Center(child: CircularProgressIndicator(color: c.emerald500));
    } else {
      body = AnimatedOpacity(
        opacity: state.value == null ? 0.5 : 1,
        duration: const Duration(milliseconds: 150),
        child: _Money(
          key: ValueKey('earnings-${page.period}'),
          page: page,
          wide: wide,
          students: _students,
        ),
      );
    }
    final list = RefreshIndicator(
      color: c.emerald700,
      backgroundColor: c.paper,
      onRefresh: () => ref.refresh(provider.future),
      child: body,
    );

    if (!wide) {
      final joined = !failed && page != null;
      return Scaffold(
        backgroundColor: c.paper2,
        body: Column(
          children: [
            Container(
              width: double.infinity,
              padding: EdgeInsets.fromLTRB(
                HiCoachShape.space8,
                MediaQuery.paddingOf(context).top + HiCoachShape.space8,
                HiCoachShape.space20,
                HiCoachShape.space16,
              ),
              decoration: BoxDecoration(
                color: c.ink,
                // The amounts carry on below, so the bottom is square.
                borderRadius: joined
                    ? null
                    : const BorderRadius.vertical(
                        bottom: Radius.circular(HiCoachShape.radiusLg),
                      ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Title(color: c.paper),
                  if (period != null)
                    Padding(
                      padding: const EdgeInsets.only(
                        left: HiCoachShape.space12,
                        top: HiCoachShape.space8,
                      ),
                      child: period,
                    ),
                ],
              ),
            ),
            Expanded(child: list),
          ],
        ),
      );
    }
    return Scaffold(
      backgroundColor: c.paper2,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                HiCoachShape.space32,
                HiCoachShape.space32,
                HiCoachShape.space32,
                HiCoachShape.space16,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: _Money.maxWidth),
                  child: Row(
                    children: [
                      Expanded(child: _Title(color: c.ink)),
                      if (period != null) SizedBox(width: 320, child: period),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(child: list),
          ],
        ),
      ),
    );
  }
}

/// Back, and "Earnings".
class _Title extends StatelessWidget {
  const _Title({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(
        tooltip: 'Back',
        onPressed: () =>
            context.canPop() ? context.pop() : context.go(Routes.home),
        icon: Icon(Symbols.chevron_left_rounded, color: color),
      ),
      Expanded(
        child: Semantics(
          header: true,
          child: Text(
            'Earnings',
            style: HiCoachText.title1.copyWith(color: color),
          ),
        ),
      ),
    ],
  );
}

/// "‹ December 2026 ›": the arrows step a month or a year, and the name opens
/// the other periods.
class _PeriodPicker extends StatelessWidget {
  const _PeriodPicker({
    required this.page,
    required this.onPick,
    required this.onDark,
  });

  final EarningsPage page;
  final ValueChanged<String> onPick;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ink = onDark ? c.paper : c.ink;
    Widget arrow(TrendPeriod? to, IconData icon) => IconButton(
      tooltip: to == null ? null : 'Show ${to.label}',
      onPressed: to == null ? null : () => onPick(to.key),
      icon: Icon(icon),
      color: ink,
      disabledColor: onDark ? c.grey : c.grey2,
    );
    return Container(
      decoration: BoxDecoration(
        color: onDark ? c.ink2 : c.paper,
        border: Border.all(color: onDark ? c.lineDark : c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      ),
      child: Row(
        children: [
          arrow(page.earlier, Symbols.chevron_left_rounded),
          Expanded(
            child: PopupMenuButton<String>(
              key: const ValueKey('earnings-period'),
              tooltip: 'Choose a period',
              position: PopupMenuPosition.under,
              color: c.paper,
              surfaceTintColor: c.paper,
              shape: RoundedRectangleBorder(
                side: BorderSide(color: c.line),
                borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
              ),
              onSelected: onPick,
              itemBuilder: (_) => [
                for (final choice in page.choices)
                  PopupMenuItem(
                    value: choice.key,
                    child: Semantics(
                      selected: choice.key == page.period,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              choice.label,
                              style: HiCoachText.label.copyWith(color: c.ink),
                            ),
                          ),
                          if (choice.key == page.period)
                            Icon(
                              Symbols.check_rounded,
                              size: 18,
                              color: c.emerald700,
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        page.title,
                        style: HiCoachText.labelStrong.copyWith(color: ink),
                      ),
                    ),
                    const SizedBox(width: HiCoachShape.space4),
                    ExcludeSemantics(
                      child: Icon(
                        Symbols.keyboard_arrow_down_rounded,
                        size: 18,
                        color: ink,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          arrow(page.later, Symbols.chevron_right_rounded),
        ],
      ),
    );
  }
}

class _Money extends StatelessWidget {
  const _Money({
    super.key,
    required this.page,
    required this.wide,
    this.students,
  });

  final EarningsPage page;
  final bool wide;

  /// Goes on the top students, to scroll to them.
  final Key? students;

  static const maxWidth = 1120.0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final p = page;
    final nothingYet = p.trend.points.isEmpty && p.average == null;
    final students = KeyedSubtree(
      key: this.students,
      child: TopStudentsCard(page: p),
    );
    final months = nothingYet
        ? const HcEmptyStateCard(
            icon: Symbols.payments_rounded,
            title: 'No earnings yet',
            text: 'What you earn from each lesson shows here, month by month.',
          )
        : _MonthsCard(trend: p.trend, average: p.average);
    final next = p.nextMonth == null
        ? null
        : _NextMonthCard(next: p.nextMonth!);
    final note = Text(
      "Amounts are after HiCoach's fee.",
      textAlign: TextAlign.center,
      style: HiCoachText.caption.copyWith(color: c.grey),
    );
    // Two columns beside the menu, unless the window is squeezed to a
    // phone's width, as during a change of screen.
    if (wide && MediaQuery.sizeOf(context).width >= 860) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          HiCoachShape.space32,
          0,
          HiCoachShape.space32,
          HiCoachShape.space32,
        ),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: maxWidth),
              child: Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _Stack([
                          _Band(page: p, card: true),
                          months,
                          ?next,
                        ]),
                      ),
                      const SizedBox(width: HiCoachShape.space24),
                      Expanded(
                        child: _Stack([
                          if (!nothingYet) students,
                          LostCard(lost: p.lost),
                        ]),
                      ),
                    ],
                  ),
                  const SizedBox(height: HiCoachShape.space24),
                  note,
                ],
              ),
            ),
          ),
        ],
      );
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      children: [
        _Band(page: p, card: false),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            HiCoachShape.space16,
            HiCoachShape.space16,
            HiCoachShape.space16,
            HiCoachShape.space32,
          ),
          child: _Stack([
            months,
            LostCard(lost: p.lost),
            if (!nothingYet) students,
            ?next,
            note,
          ]),
        ),
      ],
    );
  }
}

class _Stack extends StatelessWidget {
  const _Stack(this.children);

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: HiCoachShape.space16,
    children: children,
  );
}

/// A white card with its title: every part of "Earnings" but the dark band.
class EarningsCard extends StatelessWidget {
  const EarningsCard({
    super.key,
    required this.title,
    required this.children,
    this.trailing,
  });

  final String title;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(HiCoachShape.space16),
      decoration: BoxDecoration(
        color: c.paper,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // With large text, what trails goes under the title.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: HiCoachShape.space8,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: HiCoachText.title2.copyWith(color: c.ink),
                ),
              ),
              ?trailing,
            ],
          ),
          ...children,
        ],
      ),
    );
  }
}

/// The period's earnings on Ink, what is still expected, and the figures
/// under them.
class _Band extends StatelessWidget {
  const _Band({required this.page, required this.card});

  final EarningsPage page;

  /// A card of its own (on a computer) rather than the header's lower half.
  final bool card;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final h = page.headline;
    return Container(
      padding: EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        card ? HiCoachShape.space20 : HiCoachShape.space4,
        HiCoachShape.space20,
        HiCoachShape.space20,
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
          Text(h.label, style: HiCoachText.label.copyWith(color: c.greyOnDark)),
          const SizedBox(height: 2),
          Text(
            h.line,
            style: HiCoachText.displayLarge.copyWith(color: c.emerald400),
          ),
          if (h.moreLine != null) ...[
            const SizedBox(height: 2),
            Text(
              h.moreLine!,
              style: HiCoachText.label.copyWith(color: c.paper),
            ),
          ],
          Container(
            height: 1,
            color: c.lineDark,
            margin: const EdgeInsets.symmetric(vertical: HiCoachShape.space16),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: HiCoachShape.space12,
            children: [
              for (final f in page.figures)
                Expanded(
                  child: MergeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          f.value,
                          style: HiCoachText.title2.copyWith(
                            color: c.paper,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          f.label,
                          style: HiCoachText.caption.copyWith(
                            color: c.greyOnDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The line of monthly earnings, and what an average month looks like.
class _MonthsCard extends StatelessWidget {
  const _MonthsCard({required this.trend, required this.average});

  final EarningsTrend trend;
  final AverageMonth? average;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final grey = HiCoachText.label.copyWith(color: c.grey);
    final a = average;
    Widget cell(Widget child, {bool first = false}) => Padding(
      padding: EdgeInsets.only(
        top: HiCoachShape.space8,
        left: first ? 0 : HiCoachShape.space16,
      ),
      child: child,
    );
    return EarningsCard(
      title: 'Month by month',
      children: [
        const SizedBox(height: HiCoachShape.space4),
        EarningsTrendGraph(trend: trend),
        if (a != null) ...[
          const SizedBox(height: HiCoachShape.space8),
          Divider(color: c.line),
          Table(
            key: const ValueKey('average-month'),
            columnWidths: const {0: FlexColumnWidth()},
            defaultColumnWidth: const IntrinsicColumnWidth(),
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            children: [
              TableRow(
                children: [
                  cell(Text('Average month', style: grey), first: true),
                  for (final column in a.columns)
                    cell(Text(column, style: grey, textAlign: TextAlign.right)),
                ],
              ),
              for (final row in a.rows)
                TableRow(
                  children: [
                    cell(
                      Text(
                        row.label,
                        style: HiCoachText.label.copyWith(color: c.ink),
                      ),
                      first: true,
                    ),
                    for (final value in row.values) cell(EarningsNumber(value)),
                  ],
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// A figure at the end of a row, in Sora.
class EarningsNumber extends StatelessWidget {
  const EarningsNumber(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    textAlign: TextAlign.right,
    style: HiCoachText.badge.copyWith(
      fontSize: 14,
      height: 20 / 14,
      color: context.colors.ink,
    ),
  );
}

class _NextMonthCard extends StatelessWidget {
  const _NextMonthCard({required this.next});

  final NextMonth next;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return EarningsCard(
      title: next.title,
      children: [
        const SizedBox(height: HiCoachShape.space4),
        for (final row in next.rows)
          Padding(
            padding: const EdgeInsets.only(top: HiCoachShape.space8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    row.label,
                    style: HiCoachText.label.copyWith(color: c.ink),
                  ),
                ),
                const SizedBox(width: HiCoachShape.space12),
                EarningsNumber(row.line),
              ],
            ),
          ),
        if (next.note != null) ...[
          const SizedBox(height: HiCoachShape.space12),
          Divider(color: c.line),
          const SizedBox(height: HiCoachShape.space12),
          Text(next.note!, style: HiCoachText.label.copyWith(color: c.grey)),
        ],
      ],
    );
  }
}

class _Failed extends StatelessWidget {
  const _Failed({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.all(HiCoachShape.space40),
    children: [
      Text(
        "Couldn't load your earnings.",
        textAlign: TextAlign.center,
        style: HiCoachText.bodyStrong.copyWith(color: context.colors.ink),
      ),
      const SizedBox(height: HiCoachShape.space16),
      Center(
        child: OutlinedButton(
          onPressed: onRetry,
          child: const Text('Try again'),
        ),
      ),
    ],
  );
}
