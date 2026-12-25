import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/format/sg_format.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/widgets/whole_text.dart';
import '../../core/widgets/label_and_value.dart';
import '../../core/widgets/empty_state_card.dart';
import '../../core/widgets/page_list.dart';
import '../home/earnings_trend.dart';
import '../payments/wallet_frame.dart';
import 'earnings_models.dart';
import 'hourly_card.dart';
import 'income_card.dart';
import 'insights_frame.dart';
import 'lost_card.dart';
import 'top_students_card.dart';

/// "Earnings" in the Wallet tab (docs/requirements.md, "Earnings dashboard"),
/// also opened from Home's money: one month, the last 3 or 12, a year or all
/// time.
class EarningsScreen extends StatefulWidget {
  const EarningsScreen({super.key, this.period, this.showStudents = false});

  /// The period to open on; null is this month.
  final String? period;

  /// Opens at "Your top students", as from Home's students.
  final bool showStudents;

  @override
  State<EarningsScreen> createState() => _EarningsScreenState();
}

class _EarningsScreenState extends State<EarningsScreen> {
  /// On the top students until they have been shown.
  late GlobalKey? _students = widget.showStudents ? GlobalKey() : null;

  void _showStudents(Duration _) {
    final card = _students?.currentContext;
    if (card == null) return;
    _students = null;
    Scrollable.ensureVisible(card, alignment: 0.02);
  }

  @override
  Widget build(BuildContext context) => InsightsFrame<EarningsPage>(
    frame: WalletFrame.around(WalletPart.earnings),
    period: widget.period,
    page: earningsPageProvider.call,
    head: (page) => page.head,
    failed: "Couldn't load your earnings.",
    builder: (page, {required wide}) {
      if (_students != null) {
        WidgetsBinding.instance.addPostFrameCallback(_showStudents);
      }
      return _Money(page: page, wide: wide, students: _students);
    },
  );
}

class _Money extends StatelessWidget {
  const _Money({required this.page, required this.wide, this.students});

  final EarningsPage page;
  final bool wide;

  /// Goes on the top students, to scroll to them.
  final Key? students;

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
    final hourly = nothingYet ? null : HourlyCard(period: p.head.period);
    final income = nothingYet ? null : const IncomeCard();
    final note = Text(
      nothingYet
          ? "Amounts are after HiCoach's fee."
          : "Amounts are after HiCoach's fee, except what students paid.",
      textAlign: TextAlign.center,
      style: HiCoachText.caption.copyWith(color: c.grey),
    );
    // Two columns beside the menu, unless the window is squeezed to a
    // phone's width, as during a change of screen.
    if (wide && MediaQuery.sizeOf(context).width >= 860) {
      return HcPageList(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: HiCoachShape.space32),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: CardStack([
                  _Band(page: p, card: true),
                  months,
                  ?next,
                  ?income,
                ]),
              ),
              const SizedBox(width: HiCoachShape.space24),
              Expanded(
                child: CardStack([
                  if (!nothingYet) students,
                  ?hourly,
                  LostCard(lost: p.lost),
                ]),
              ),
            ],
          ),
          const SizedBox(height: HiCoachShape.space24),
          note,
        ],
      );
    }
    return HcPageList(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      children: [
        _Band(page: p, card: wide),
        Padding(
          padding: EdgeInsets.fromLTRB(
            wide ? 0 : HiCoachShape.margin,
            HiCoachShape.space16,
            wide ? 0 : HiCoachShape.margin,
            HiCoachShape.space32,
          ),
          child: CardStack([
            months,
            LostCard(lost: p.lost),
            if (!nothingYet) students,
            ?hourly,
            ?next,
            ?income,
            note,
          ]),
        ),
      ],
    );
  }
}

/// Cards one under the other.
class CardStack extends StatelessWidget {
  const CardStack(this.children, {super.key});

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
                child: HcWholeWords(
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
          HcWholeText(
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
          // With large text the figures go one under another: three across
          // left too little room for "64%".
          Flex(
            direction: HcLayout.largeTextOf(context)
                ? Axis.vertical
                : Axis.horizontal,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: HiCoachShape.space12,
            children: [
              for (final f in page.figures)
                Expanded(
                  flex: HcLayout.largeTextOf(context) ? 0 : 1,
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

  static const _averageTitle = 'Average of full months';

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final grey = HiCoachText.label.copyWith(color: c.grey);
    final a = average;
    // With large text the figures sit closer, so the labels keep whole words.
    final gap = MediaQuery.textScalerOf(context).scale(1) > 1.2
        ? HiCoachShape.space8
        : HiCoachShape.space16;
    Widget cell(Widget child, {bool first = false}) => Padding(
      padding: EdgeInsets.only(top: HiCoachShape.space8, left: first ? 0 : gap),
      child: child,
    );
    String spoken(({String label, List<String> values}) row, int i) =>
        '${row.label}, ${a!.columns[i]}: ${SgFormat.spoken(row.values[i])}';
    return EarningsCard(
      title: 'Month by month',
      children: [
        const SizedBox(height: HiCoachShape.space4),
        EarningsTrendGraph(trend: trend),
        if (a != null) ...[
          const SizedBox(height: HiCoachShape.space8),
          Divider(color: c.line),
          // With large text a table's figures leave the labels a column too
          // narrow for a word: each figure gets a line of its own under the
          // row's label, with the months it counts beside it.
          if (HcLayout.largeTextOf(context))
            Column(
              key: const ValueKey('average-month'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: HiCoachShape.space8),
                Text(_averageTitle, style: grey),
                for (final row in a.rows) ...[
                  const SizedBox(height: HiCoachShape.space12),
                  // Said with each of its figures instead.
                  ExcludeSemantics(
                    child: Text(
                      row.label,
                      style: HiCoachText.label.copyWith(color: c.ink),
                    ),
                  ),
                  for (final (i, value) in row.values.indexed)
                    Semantics(
                      container: true,
                      label: spoken(row, i),
                      excludeSemantics: true,
                      child: HcLabelAndValue(
                        label: Text(a.columns[i], style: grey),
                        value: EarningsNumber(value),
                      ),
                    ),
                ],
              ],
            )
          else
            Table(
              key: const ValueKey('average-month'),
              columnWidths: const {0: FlexColumnWidth()},
              defaultColumnWidth: const IntrinsicColumnWidth(),
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              children: [
                TableRow(
                  children: [
                    cell(Text(_averageTitle, style: grey), first: true),
                    for (final column in a.columns)
                      cell(
                        Text(column, style: grey, textAlign: TextAlign.right),
                      ),
                  ],
                ),
                for (final row in a.rows)
                  TableRow(
                    children: [
                      // Said with each of its figures instead.
                      cell(
                        ExcludeSemantics(
                          child: Text(
                            row.label,
                            style: HiCoachText.label.copyWith(color: c.ink),
                          ),
                        ),
                        first: true,
                      ),
                      for (final (i, value) in row.values.indexed)
                        cell(
                          Semantics(
                            container: true,
                            label: spoken(row, i),
                            excludeSemantics: true,
                            child: EarningsNumber(value),
                          ),
                        ),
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
  const EarningsNumber(this.text, {super.key, this.color});

  final String text;

  /// Null is Ink.
  final Color? color;

  @override
  Widget build(BuildContext context) => HcWholeWords(
    text,
    semanticsLabel: SgFormat.spoken(text),
    textAlign: TextAlign.right,
    style: HiCoachText.badge.copyWith(
      fontSize: 14,
      height: 20 / 14,
      color: color ?? context.colors.ink,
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
            child: HcLabelAndValue(
              label: Text(
                row.label,
                style: HiCoachText.label.copyWith(color: c.ink),
              ),
              value: EarningsNumber(row.line),
            ),
          ),
        if (next.note != null) ...[
          const SizedBox(height: HiCoachShape.space12),
          Divider(color: c.line),
          const SizedBox(height: HiCoachShape.space12),
          Text(next.note!, style: HiCoachText.label.copyWith(color: c.grey)),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              onPressed: () => context.push(Routes.studentsAwayIn(next.month)),
              child: const Text('See who is away'),
            ),
          ),
        ],
      ],
    );
  }
}
