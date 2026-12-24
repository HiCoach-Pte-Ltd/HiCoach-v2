import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../format/sg_format.dart';
import 'whole_text.dart';

/// The room the widest start time ("10:00 pm") takes at the phone's text size,
/// so the times of a list line up whatever hour each one is.
double hcTimeWidth(BuildContext context) {
  var widest = 0.0;
  for (final sample in const ['10:00 pm', '12:00 pm', '10:00 am']) {
    final painter = TextPainter(
      // Merged with the inherited style, as the Text widget draws it.
      text: TextSpan(
        text: sample,
        style: drawnStyle(
          context,
          DefaultTextStyle.of(context).style.merge(HiCoachText.startTime),
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    if (painter.width + 1 > widest) widest = painter.width + 1;
    painter.dispose();
  }
  return widest;
}

/// The coloured start of a lesson or class card: the time over the length, as
/// wide on every card, so the names line up down a day. [above] lays it across
/// the card's top instead, for large text.
class HcTimeBlock extends StatelessWidget {
  const HcTimeBlock({
    super.key,
    required this.startsAt,
    required this.duration,
    required this.fill,
    required this.timeColor,
    required this.lengthColor,
    required this.next,
    required this.underWay,
    required this.above,
  });

  final DateTime startsAt;
  final Duration duration;
  final Color fill;
  final Color timeColor;
  final Color lengthColor;

  /// Says "Next" over the time, or "Now" once it is [underWay].
  final bool next;
  final bool underWay;
  final bool above;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Paper 2 is also the page's colour: without a line of its own the card
    // looks as if a corner were cut out of it.
    final edge = fill == c.paper2 ? BorderSide(color: c.line) : BorderSide.none;
    return Container(
      width: above ? null : hcTimeWidth(context) + 2 * HiCoachShape.space12,
      padding: const EdgeInsets.symmetric(
        horizontal: HiCoachShape.space12,
        vertical: HiCoachShape.space16,
      ),
      decoration: BoxDecoration(
        color: fill,
        border: above ? Border(bottom: edge) : Border(right: edge),
      ),
      child: Wrap(
        direction: above ? Axis.horizontal : Axis.vertical,
        spacing: above ? HiCoachShape.space8 : 0,
        crossAxisAlignment: above
            ? WrapCrossAlignment.center
            : WrapCrossAlignment.start,
        children: [
          if (next)
            Text(
              underWay ? 'Now' : 'Next',
              style: HiCoachText.labelStrong.copyWith(color: c.ink),
            ),
          Text(
            SgFormat.time(SgFormat.toSingapore(startsAt)),
            style: HiCoachText.startTime.copyWith(color: timeColor),
          ),
          const SizedBox(height: 2),
          Text(
            SgFormat.length(duration),
            style: HiCoachText.caption.copyWith(color: lengthColor),
          ),
        ],
      ),
    );
  }
}
