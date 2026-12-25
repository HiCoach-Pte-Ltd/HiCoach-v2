import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/format/sg_format.dart';
import 'booking_models.dart';

/// How far a booking has got (Joshua, 23 Dec 2026: "theres no stages of
/// completion"), as hicoach.app's `_booking_steps`: a bar over each name, and
/// a tick on each one done. [at] is the step the person is on, or the number
/// of steps once all are done. Shows nothing without [steps].
class BookingSteps extends StatelessWidget {
  const BookingSteps({super.key, required this.steps, required this.at});

  final List<String> steps;
  final int at;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: HiCoachShape.space8,
      children: [
        for (final (i, step) in steps.indexed)
          Expanded(
            child: Semantics(
              container: true,
              label: i < at
                  ? '$step, done'
                  : i == at
                  ? '$step, current step'
                  : step,
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: HiCoachShape.space8,
                children: [
                  ColoredBox(
                    color: i < at
                        ? c.emerald700
                        : i == at
                        ? c.emerald500
                        : c.line,
                    child: const SizedBox(height: 4),
                  ),
                  Text.rich(
                    TextSpan(
                      children: [
                        if (i < at)
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Icon(
                              Symbols.check_rounded,
                              size: 16,
                              color: c.emerald700,
                            ),
                          ),
                        TextSpan(text: i < at ? ' $step' : step),
                      ],
                    ),
                    style:
                        (i <= at ? HiCoachText.labelStrong : HiCoachText.label)
                            .copyWith(
                              color: i < at
                                  ? c.emerald700
                                  : i == at
                                  ? c.ink
                                  : c.grey,
                            ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// The end of a booking, on the screen it opens, shown once: the steps all
/// ticked, a green tick, and the server's words. It says sent, never booked:
/// the coach hasn't answered.
class BookingSentCard extends StatelessWidget {
  const BookingSentCard(this.sent, {super.key});

  final BookingSentWords sent;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Container(
        key: const ValueKey('booking-sent'),
        padding: const EdgeInsets.fromLTRB(
          HiCoachShape.space16,
          HiCoachShape.space16,
          HiCoachShape.space16,
          HiCoachShape.space24,
        ),
        decoration: BoxDecoration(
          color: c.emerald50,
          border: Border.all(color: c.emerald200),
          borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
        ),
        child: Column(
          spacing: HiCoachShape.space8,
          children: [
            BookingSteps(steps: sent.steps, at: sent.steps.length),
            const SizedBox(height: HiCoachShape.space8),
            // The one thing to see first, so it is the one thing that moves.
            TweenAnimationBuilder<double>(
              tween: Tween(begin: still ? 1 : 0.6, end: 1),
              duration: still
                  ? Duration.zero
                  : const Duration(milliseconds: 350),
              curve: Curves.easeOut,
              builder: (_, scale, child) =>
                  Transform.scale(scale: scale, child: child),
              child: Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: c.emerald500,
                  shape: BoxShape.circle,
                ),
                child: Icon(Symbols.check_rounded, size: 44, color: c.ink),
              ),
            ),
            // Said as they appear, the title alone as the heading.
            Semantics(
              header: true,
              liveRegion: true,
              child: Text(
                SgFormat.wholeTimes(sent.title),
                textAlign: TextAlign.center,
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            Semantics(
              liveRegion: true,
              child: Text(
                SgFormat.wholeTimes(sent.line),
                textAlign: TextAlign.center,
                style: HiCoachText.bodyText.copyWith(color: c.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
