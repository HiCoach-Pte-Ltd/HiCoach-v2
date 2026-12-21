import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/widgets/lesson_card.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/status_chip.dart';
import 'student_models.dart';
import 'student_page.dart';

/// A lesson on the student's Home and Lessons (design/student, Home and
/// Lessons): the day and time in a block, then what it is and whose. The block
/// is Emerald 500 for the [next] lesson, amber for one that waits for the
/// student, Emerald 50 for any other booked one, and Paper 2 for the rest.
class AgendaCardView extends StatelessWidget {
  const AgendaCardView(
    this.card, {
    super.key,
    this.next = false,
    this.showStatus = true,
  });

  final AgendaCard card;
  final bool next;

  /// False where the section's name already says it.
  final bool showStatus;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final asks = card.state == CardState.waitingForYou;
    final (fill, ink, soft) = switch (card.state) {
      _ when next => (c.emerald500, c.ink, c.ink),
      CardState.waitingForYou => (c.amberSoft, c.amberDeep, c.amberDeep),
      CardState.booked => (c.emerald50, c.emerald800, c.emerald800),
      _ => (c.paper2, c.ink, c.grey),
    };
    final radius = BorderRadius.circular(HiCoachShape.radiusLg);
    final large = HcLayout.largeTextOf(context);
    final VoidCallback? open = card.opensPage
        ? () => context.push(
            card.isWeeklyRequest
                ? Routes.studentWeeklyRequest(card.id)
                : card.isLink
                ? Routes.studentLink(card.id)
                : card.isGroupClass
                ? Routes.studentClass(card.id)
                : card.isSkippedWeek
                ? Routes.studentSkippedWeek(card.id)
                : Routes.studentLesson(card.id),
          )
        : null;
    return HcPressable(
      onTap: open,
      tapInBuilder: true,
      radius: radius,
      builder: (context, pressed) => Semantics(
        container: true,
        button: card.opensPage,
        onTap: open,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: pressed ? c.emerald50 : c.paper,
            borderRadius: radius,
          ),
          // Over the time block, which would hide it at the corners.
          foregroundDecoration: BoxDecoration(
            border: Border.all(
              color: pressed
                  ? c.emerald600
                  : asks
                  ? c.amber
                  : c.line,
            ),
            borderRadius: radius,
          ),
          // With large text the day and time go above the lesson, on one
          // line: beside it, on a phone, "11:00 am" broke after "11:00".
          child: IntrinsicHeight(
            child: Flex(
              direction: large ? Axis.vertical : Axis.horizontal,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  key: const ValueKey('agenda-time-block'),
                  // Wider with larger text, so the day and time keep to one line.
                  width: large
                      ? null
                      : MediaQuery.textScalerOf(context)
                            .scale(108)
                            .clamp(108, 145),
                  padding: const EdgeInsets.symmetric(
                    horizontal: HiCoachShape.space12,
                    vertical: HiCoachShape.space16,
                  ),
                  color: fill,
                  child: Wrap(
                    direction: large ? Axis.horizontal : Axis.vertical,
                    spacing: large ? HiCoachShape.space8 : 2,
                    crossAxisAlignment: large
                        ? WrapCrossAlignment.center
                        : WrapCrossAlignment.start,
                    children: [
                      Text(
                        card.day,
                        style: HiCoachText.labelStrong.copyWith(color: ink),
                      ),
                      Text(
                        card.time,
                        style: HiCoachText.startTime.copyWith(color: ink),
                      ),
                      Text(
                        card.length,
                        style: HiCoachText.caption.copyWith(color: soft),
                      ),
                    ],
                  ),
                ),
                // Flex 0 when stacked: under the time it takes its own height.
                Expanded(
                  flex: large ? 0 : 1,
                  child: Padding(
                    // 12 at the sides: "Move to Mon 14 Dec, 5:00 pm?" fits.
                    padding: const EdgeInsets.symmetric(
                      horizontal: HiCoachShape.space12,
                      vertical: HiCoachShape.space16,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          card.title,
                          style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                        ),
                        if (card.who case final who?)
                          HcIconLine(
                            icon: Symbols.person_rounded,
                            text: who,
                            textColor: c.grey,
                          ),
                        if (card.line case final line?)
                          Padding(
                            padding: const EdgeInsets.only(
                              top: HiCoachShape.space4,
                            ),
                            child: Text(
                              line,
                              style: HiCoachText.label.copyWith(
                                color: asks ? c.ink : c.grey,
                              ),
                            ),
                          )
                        else if (card.place case final place?)
                          HcIconLine(
                            icon: Symbols.location_on_rounded,
                            text: place,
                            textColor: c.grey,
                          ),
                        if (card.status case final status? when showStatus)
                          Padding(
                            padding: const EdgeInsets.only(
                              top: HiCoachShape.space8,
                            ),
                            child: HcStatusChip(
                              kind: StatusChipKind.waitingForConfirmation,
                              label: status,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A named part of a student screen, with its cards 8 apart.
class AgendaSection extends StatelessWidget {
  const AgendaSection(this.title, {super.key, this.note, required this.cards});

  /// Null when the cards need no name.
  final String? title;

  /// One line under the name.
  final String? note;
  final List<Widget> cards;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: HiCoachShape.space8,
    children: [
      if (title case final title?) HcSectionLabel(title),
      if (note case final note?)
        Text(
          note,
          style: HiCoachText.label.copyWith(color: context.colors.grey),
        ),
      ...cards,
    ],
  );
}

/// What needs the student's answer, above the rest however far off its date
/// is, so it is never at the bottom of a long list. The coach's request to
/// move a lesson is answered on its page, and a lesson the coach sent on its
/// link's page. A card that opens nothing yet would say hicoach.app under the
/// name.
class WaitingForYou extends StatelessWidget {
  const WaitingForYou(this.cards, {super.key});

  final List<AgendaCard> cards;

  @override
  Widget build(BuildContext context) => AgendaSection(
    'Waiting for you',
    note: cards.every((c) => c.opensPage) ? null : answerOnTheWebsite,
    cards: [for (final card in cards) AgendaCardView(card)],
  );
}
