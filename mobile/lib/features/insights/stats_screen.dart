import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/widgets/label_and_value.dart';
import '../../core/widgets/page_list.dart';
import '../../core/widgets/whole_text.dart';
import '../chat/chat_controller.dart';
import '../payments/wallet_frame.dart';
import 'busy_hours_card.dart';
import 'earnings_screen.dart';
import 'insights_frame.dart';
import 'stats_models.dart';
import 'stats_people_cards.dart';

/// "Stats" in the Wallet tab (docs/requirements.md, "Earnings dashboard"): how
/// the coach's open hours were used, when they are busy, how lessons went and
/// who to get in touch with.
class StatsScreen extends StatelessWidget {
  const StatsScreen({super.key, this.period});

  /// The period to open on; null is this month.
  final String? period;

  @override
  Widget build(BuildContext context) => InsightsFrame<StatsPage>(
    frame: WalletFrame.around(WalletPart.stats),
    period: period,
    page: statsPageProvider.call,
    head: (page) => page.head,
    failed: "Couldn't load your stats.",
    builder: (page, {required wide}) => _Stats(page: page, wide: wide),
  );
}

class _Stats extends StatelessWidget {
  const _Stats({required this.page, required this.wide});

  final StatsPage page;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final busy = page.busyHours == null
        ? null
        : BusyHoursCard(busy: page.busyHours!);
    final lessons = _LessonsCard(page: page);
    final contacts = _ContactsCard(contacts: page.contacts);
    final visits = BookingPageCard(visits: page.bookingPage);
    final students = page.students == null
        ? null
        : StudentMixCard(students: page.students!);
    final weather = page.weather == null
        ? null
        : WeatherHoursCard(weather: page.weather!);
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
                  _Band(page: page, card: true),
                  lessons,
                  visits,
                  ?weather,
                ]),
              ),
              const SizedBox(width: HiCoachShape.space24),
              Expanded(child: CardStack([?busy, contacts, ?students])),
            ],
          ),
        ],
      );
    }
    return HcPageList(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      children: [
        _Band(page: page, card: wide),
        Padding(
          padding: EdgeInsets.fromLTRB(
            wide ? 0 : HiCoachShape.margin,
            HiCoachShape.space16,
            wide ? 0 : HiCoachShape.margin,
            HiCoachShape.space32,
          ),
          child: CardStack([
            ?busy,
            lessons,
            contacts,
            visits,
            ?students,
            ?weather,
          ]),
        ),
      ],
    );
  }
}

/// The dark area: how the open hours were used, and the rest of this month.
class _Band extends ConsumerWidget {
  const _Band({required this.page, required this.card});

  final StatsPage page;

  /// A card of its own (on a computer) rather than the header's lower half.
  final bool card;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final hours = page.hours;
    final title = HiCoachText.labelStrong.copyWith(color: c.paper);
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
          Text(hours.title, style: title),
          if (hours.line != null) ...[
            const SizedBox(height: 2),
            HcWholeWords(
              hours.line!,
              style: HiCoachText.displayLarge.copyWith(color: c.emerald400),
            ),
            _HoursSplit(hours.parts),
          ],
          if (hours.note != null) ...[
            const SizedBox(height: HiCoachShape.space12),
            Text(
              hours.note!,
              style: HiCoachText.label.copyWith(color: c.greyOnDark),
            ),
          ],
          if (hours.setHours)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: c.emerald400,
                  padding: EdgeInsets.zero,
                ),
                onPressed: () async {
                  await context.push(Routes.fromSettings(Routes.setupHours));
                  ref.invalidate(statsPageProvider);
                },
                child: const Text('Set your weekly hours'),
              ),
            ),
          if (page.rest case final rest?) ...[
            Container(
              height: 1,
              color: c.lineDark,
              margin: const EdgeInsets.symmetric(
                vertical: HiCoachShape.space16,
              ),
            ),
            Text(rest.title, style: title),
            _HoursSplit(rest.parts),
          ],
        ],
      ),
    );
  }
}

/// One bar split into lessons, travel and free, with the hours of each.
class _HoursSplit extends StatelessWidget {
  const _HoursSplit(this.parts);

  final List<HoursPart> parts;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final large = HcLayout.crowdedOf(context);
    BoxDecoration paint(String key, double radius) => BoxDecoration(
      color: switch (key) {
        'lessons' => c.emerald400,
        'travel' => c.emerald700,
        _ => null,
      },
      border: key == 'free' ? Border.all(color: c.greyOnDark) : null,
      borderRadius: BorderRadius.circular(radius),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: HiCoachShape.space12),
        Row(
          spacing: 3,
          children: [
            for (final p in parts)
              if (p.percent > 0)
                Expanded(
                  flex: p.percent,
                  child: Container(height: 12, decoration: paint(p.key, 4)),
                ),
          ],
        ),
        const SizedBox(height: HiCoachShape.space12),
        // With large text the parts go one under another: side by side,
        // "Lessons" had no room.
        Flex(
          direction: large ? Axis.vertical : Axis.horizontal,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: HiCoachShape.space12,
          children: [
            for (final p in parts)
              Expanded(
                flex: large ? 0 : 1,
                child: MergeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      HcWholeWords(
                        p.line,
                        style: HiCoachText.title2.copyWith(
                          color: c.paper,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Row(
                        spacing: large ? HiCoachShape.space4 : 6,
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: paint(p.key, 3),
                          ),
                          Expanded(
                            child: Text(
                              p.label,
                              style: HiCoachText.label.copyWith(color: c.paper),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        '${p.percent}%',
                        style: HiCoachText.label.copyWith(color: c.greyOnDark),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _LessonsCard extends StatelessWidget {
  const _LessonsCard({required this.page});

  final StatsPage page;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return EarningsCard(
      title: 'How lessons went',
      children: [
        const SizedBox(height: HiCoachShape.space4),
        for (final row in page.lessons)
          Padding(
            padding: const EdgeInsets.only(top: HiCoachShape.space8),
            child: MergeSemantics(
              child: HcLabelAndValue(
                label: Text(
                  row.label,
                  style: HiCoachText.label.copyWith(color: c.ink),
                ),
                value: EarningsNumber(row.line),
              ),
            ),
          ),
        if (page.lessonsNote != null) ...[
          const SizedBox(height: HiCoachShape.space12),
          Text(
            page.lessonsNote!,
            style: HiCoachText.caption.copyWith(color: c.grey),
          ),
        ],
      ],
    );
  }
}

class _ContactsCard extends ConsumerStatefulWidget {
  const _ContactsCard({required this.contacts});

  final List<StudentContact> contacts;

  @override
  ConsumerState<_ContactsCard> createState() => _ContactsCardState();
}

class _ContactsCardState extends ConsumerState<_ContactsCard> {
  /// Shown until the coach asks for the rest.
  static const _first = 5;
  bool _all = false;
  bool _opening = false;

  Future<void> _open(StudentContact student) async {
    if (student.sendPackage && student.learnerId != null) {
      await context.push(
        Routes.packageSendTo(student.learnerId!, student.payerId),
      );
      return;
    }
    if (_opening) return;
    _opening = true;
    try {
      final id = await openChat(
        ref.read(apiClientProvider),
        personId: student.payerId,
      );
      if (mounted) context.push(Routes.chat(id)).ignore();
    } on ApiError catch (e) {
      _say(e.message);
    } on FormatException {
      _say(unreadableAnswer);
    } finally {
      _opening = false;
    }
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final contacts = widget.contacts;
    final shown = _all ? contacts : contacts.take(_first);
    return EarningsCard(
      title: 'Students to get in touch with',
      children: [
        if (contacts.isEmpty) ...[
          const SizedBox(height: HiCoachShape.space4),
          Text(
            "No one right now. Students who haven't booked in 30 days, or "
            'whose package or credit is running out, show here.',
            style: HiCoachText.label.copyWith(color: c.grey),
          ),
        ] else
          const SizedBox(height: HiCoachShape.space12),
        for (final (i, s) in shown.indexed)
          _ContactRow(
            student: s,
            last: i == contacts.length - 1,
            onPressed: () => _open(s),
          ),
        if (!_all && contacts.length > _first)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => _all = true),
              child: Text('See all ${contacts.length}'),
            ),
          ),
      ],
    );
  }
}

/// A student, why to get in touch, and the button that does it. The buttons
/// are all the same width, so they line up.
class _ContactRow extends StatelessWidget {
  const _ContactRow({
    required this.student,
    required this.last,
    required this.onPressed,
  });

  final StudentContact student;

  /// The card's own edge is the space under it.
  final bool last;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = student;
    final words = MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(s.name, style: HiCoachText.bodyStrong.copyWith(color: c.ink)),
          Text(s.line, style: HiCoachText.label.copyWith(color: c.grey)),
        ],
      ),
    );
    final button = OutlinedButton(
      key: ValueKey('contact-${s.learnerId ?? s.payerId}'),
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: HiCoachShape.space8),
        minimumSize: const Size(0, 44),
        textStyle: HiCoachText.labelStrong,
      ),
      child: Text(
        s.sendPackage ? 'Send package' : 'Message',
        semanticsLabel: s.sendPackage
            ? 'Send ${s.name} a package'
            : 'Message ${s.name}',
      ),
    );
    return Container(
      padding: EdgeInsets.only(
        top: HiCoachShape.space12,
        bottom: last ? 0 : HiCoachShape.space12,
      ),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.line)),
      ),
      // With large text the button goes under the words.
      child: MediaQuery.textScalerOf(context).scale(1) > 1.2
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: HiCoachShape.space8,
              children: [words, button],
            )
          : Row(
              spacing: HiCoachShape.space12,
              children: [
                Expanded(child: words),
                SizedBox(width: 116, child: button),
              ],
            ),
    );
  }
}
