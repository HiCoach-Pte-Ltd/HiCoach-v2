import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../format/sg_format.dart';
import '../layout/wide_layout.dart';
import '../models/lesson_card.dart';
import 'package_progress.dart';
import 'pressable.dart';
import 'status_chip.dart';

/// The series mark: a repeat icon plus the rule in words ("Every Sat").
/// Grey on light: it can't be tapped, and Emerald words read as a link.
/// Shown on every lesson that is part of a series.
class HcSeriesMark extends StatelessWidget {
  const HcSeriesMark({super.key, required this.weekday});

  final int weekday;

  @override
  Widget build(BuildContext context) {
    final color = context.colors.grey;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Symbols.repeat_rounded, size: 14, color: color),
        const SizedBox(width: HiCoachShape.space4),
        Text(
          SgFormat.everyWeekday(weekday),
          style: HiCoachText.caption.copyWith(color: color),
        ),
      ],
    );
  }
}

/// One lesson at a glance (design/system/project/components/LessonCard):
/// time, who, place, the coach's private note, status and series mark.
/// Taller at larger text sizes; nothing is cut off.
///
/// The time sits in a coloured block (docs/brand.md, "Colour means now or
/// yes"): Emerald 500 for the [next] lesson, Emerald 50 for a confirmed one,
/// Paper 2 for anything still waiting, done or cancelled.
class HcLessonCard extends StatelessWidget {
  const HcLessonCard({
    super.key,
    required this.lesson,
    this.onTap,
    this.onAskAboutRain,
    this.onOfferPackage,
    this.next = false,
    this.quietWhenConfirmed = false,
  });

  final LessonCard lesson;
  final VoidCallback? onTap;

  /// Opens the chat with the student, with the question about the court as
  /// a draft. The button shows only when it has rained near the place in the
  /// hour before the lesson.
  final VoidCallback? onAskAboutRain;

  /// Opens "Send a package" for this lesson's student. The button shows only
  /// on a lesson near the end of a package (LessonCredit.offer).
  final VoidCallback? onOfferPackage;

  /// The coach's next lesson: its time block is solid Emerald 500 with
  /// "Next" above the time.
  final bool next;

  /// Leaves out the "Confirmed" chip, so a list of mostly confirmed lessons
  /// shows a chip only where the status needs a look (as Week view does).
  /// The Emerald 50 time block still marks the lesson as confirmed.
  final bool quietWhenConfirmed;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final start = SgFormat.toSingapore(lesson.startsAt);
    final note = lesson.privateNote?.split('\n').first.trim();
    // The note from the student's previous lesson, when this one has none.
    final previous = lesson.privateNoteFrom != null;
    final place = lesson.locationName;
    final rain = lesson.rain;
    final ask = onAskAboutRain == null ? null : rain?.check?.ask;
    // A lesson weather stopped is still confirmed until its end time, but play
    // is over: it shows its "Stopped by weather" chip and a grey time block.
    final confirmed =
        lesson.status == LessonStatus.confirmed &&
        lesson.reschedule == null &&
        !lesson.weatherStopped;
    final over =
        lesson.weatherStopped ||
        lesson.status == LessonStatus.completed ||
        lesson.status == LessonStatus.cancelled ||
        lesson.status == LessonStatus.declined;
    final (blockFill, timeColor, lengthColor) = next
        ? (c.emerald500, c.ink, c.ink)
        : confirmed
        ? (c.emerald50, c.emerald800, c.emerald800)
        : (c.paper2, over ? c.grey : c.ink, c.grey);
    final large = HcLayout.largeTextOf(context);

    return HcPressable(
      onTap: onTap,
      tapInBuilder: true,
      radius: BorderRadius.circular(HiCoachShape.radiusLg),
      builder: (context, pressed) => Semantics(
        container: true,
        button: onTap != null,
        onTap: onTap,
        child: Container(
          width: double.infinity,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: pressed ? c.emerald50 : c.paper,
            border: Border.all(color: pressed ? c.emerald600 : c.line),
            borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
          ),
          // With large text the time goes above the lesson, not beside it:
          // beside, on a phone, the big time leaves the rest a column too
          // narrow for a word (coach screens audit, finding 1).
          child: IntrinsicHeight(
            child: Flex(
              direction: large ? Axis.vertical : Axis.horizontal,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  key: const ValueKey('lesson-time-block'),
                  constraints: const BoxConstraints(minWidth: 84),
                  padding: const EdgeInsets.symmetric(
                    horizontal: HiCoachShape.space12,
                    vertical: HiCoachShape.space16,
                  ),
                  color: blockFill,
                  child: Wrap(
                    direction: large ? Axis.horizontal : Axis.vertical,
                    spacing: large ? HiCoachShape.space8 : 0,
                    crossAxisAlignment: large
                        ? WrapCrossAlignment.center
                        : WrapCrossAlignment.start,
                    children: [
                      if (next)
                        Text(
                          'Next',
                          style: HiCoachText.labelStrong.copyWith(color: c.ink),
                        ),
                      Text(
                        SgFormat.time(start),
                        style: HiCoachText.startTime.copyWith(color: timeColor),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        SgFormat.length(lesson.duration),
                        style: HiCoachText.caption.copyWith(color: lengthColor),
                      ),
                    ],
                  ),
                ),
                // Flex 0 when stacked: under the time it takes its own height.
                Expanded(
                  flex: large ? 0 : 1,
                  child: Padding(
                    padding: const EdgeInsets.all(HiCoachShape.space16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // The status sits beside the name, so it takes no row
                        // of its own (Joshua, 9 Dec 2026). A long name puts
                        // it on the next line.
                        SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            spacing: HiCoachShape.space8,
                            runSpacing: HiCoachShape.space4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            alignment: WrapAlignment.spaceBetween,
                            children: [
                              Text(
                                lesson.whoLabel,
                                style: HiCoachText.bodyStrong.copyWith(
                                  color: c.ink,
                                ),
                              ),
                              if (!(quietWhenConfirmed && confirmed))
                                HcStatusChip.forLesson(lesson),
                            ],
                          ),
                        ),
                        if (place != null)
                          HcIconLine(
                            icon: Symbols.location_on_rounded,
                            text: place,
                            textColor: c.grey,
                          ),
                        if (note != null && note.isNotEmpty)
                          Semantics(
                            container: true,
                            label: previous
                                ? 'Previous private note: $note'
                                : 'Private note: $note',
                            excludeSemantics: true,
                            child: HcIconLine(
                              icon: previous
                                  ? Symbols.history_rounded
                                  : Symbols.lock_rounded,
                              text: previous
                                  ? 'Your previous note: $note'
                                  : note,
                              textColor: c.ink,
                            ),
                          ),
                        if (lesson.money case final money?)
                          HcIconLine(
                            icon: Symbols.credit_card_rounded,
                            text: money.line,
                            textColor: c.ink,
                          ),
                        if (lesson.cardMissing)
                          HcIconLine(
                            key: const ValueKey('card-missing'),
                            icon: Symbols.credit_card_off_rounded,
                            text:
                                'Card missing. Remind '
                                '${lesson.payerName ?? lesson.learnerName} '
                                'to add one.',
                            textColor: c.ink,
                          ),
                        if (lesson.credit case final credit?)
                          HcPackageProgress(
                            credit: credit,
                            onOffer: onOfferPackage,
                          ),
                        if (rain != null) HcRainLine(rain: rain),
                        if (lesson.series != null) ...[
                          const SizedBox(height: HiCoachShape.space8),
                          HcSeriesMark(weekday: lesson.series!.weekday),
                        ],
                        if (ask != null) ...[
                          const SizedBox(height: HiCoachShape.space12),
                          _AskButton(label: ask.label, onTap: onAskAboutRain!),
                        ],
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

/// "Ask Marcus about the court": a button inside the card. Tapping it does
/// not open the lesson; the words wrap on a narrow card.
class _AskButton extends StatelessWidget {
  const _AskButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: HcPressable(
        onTap: onTap,
        radius: BorderRadius.circular(HiCoachShape.radiusMd),
        builder: (context, pressed) => Container(
          key: const ValueKey('ask-about-rain'),
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(
            horizontal: HiCoachShape.space12,
            vertical: 10,
          ),
          decoration: BoxDecoration(
            color: pressed ? c.emerald50 : c.paper,
            border: Border.all(color: c.emerald600),
            borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
          ),
          child: Row(
            children: [
              Icon(Symbols.chat_bubble_rounded, size: 18, color: c.emerald700),
              const SizedBox(width: HiCoachShape.space8),
              Expanded(
                child: Text(
                  label,
                  style: HiCoachText.bodyStrong.copyWith(color: c.emerald700),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A card's rain, on one line beside a rain cloud (Joshua, 9 Dec 2026: only
/// whether it will rain): "Thundery showers · no rain as of 8:45 am". The
/// text is Ink when it has rained. A screen reader hears the full sentences.
class HcRainLine extends StatelessWidget {
  const HcRainLine({super.key, required this.rain});

  final LessonRain rain;

  @override
  Widget build(BuildContext context) {
    final check = rain.check;
    final text = rain.cardLine ?? rain.line ?? check?.line;
    if (text == null) return const SizedBox.shrink();
    final c = context.colors;
    return Semantics(
      container: true,
      label: [?rain.line, ?check?.line].join('. '),
      excludeSemantics: true,
      child: HcIconLine(
        icon: Symbols.rainy_rounded,
        text: text,
        textColor: check?.rained == true ? c.ink : c.grey,
      ),
    );
  }
}

/// Icon (always Grey) and a line of text, 6px apart: a line of a lesson card
/// or a class card.
class HcIconLine extends StatelessWidget {
  const HcIconLine({
    super.key,
    required this.icon,
    required this.text,
    required this.textColor,
  });

  final IconData icon;
  final String text;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: HiCoachShape.space4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 16, color: context.colors.grey),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: HiCoachText.label.copyWith(color: textColor),
            ),
          ),
        ],
      ),
    );
  }
}
