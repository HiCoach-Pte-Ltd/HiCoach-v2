import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart' show HcList;
import '../schedule/week_view.dart' show dayRange;
import 'holiday_controller.dart';

/// Leaves the holiday screens, back to Schedule exactly as it was left (its
/// Week view and sub-tab stay). An address typed or kept as a bookmark has no
/// Schedule behind it, so that opens Schedule.
void backToSchedule(BuildContext context) {
  var onHoliday = false;
  Navigator.of(context).popUntil((route) {
    onHoliday = route.settings.name?.startsWith('/holiday') == true;
    return !onHoliday || route.isFirst;
  });
  if (onHoliday) GoRouter.of(context).go(Routes.schedule);
}

/// Leaves the holiday screens for "Your holidays", over Schedule. It opens
/// once the screens have gone, so Back from it is Schedule.
void seeYourHolidays(BuildContext context) {
  final router = GoRouter.of(context);
  backToSchedule(context);
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => router.push(Routes.holidays),
  );
}

/// "Holiday set": what was cancelled, who was told, when series resume
/// (design/canvas/project/Holiday-done). The words come from the API's `done`.
class HolidayDoneScreen extends ConsumerWidget {
  const HolidayDoneScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final draft = ref.watch(holidayControllerProvider);
    final set = draft.done;
    final done = set?.done;
    final range = set == null ? null : dayRange(set.startsOn, set.endsOn);
    return PopScope(
      // Back from here is "Back to schedule": the review it came from would
      // only offer to set the same holiday again.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) backToSchedule(context);
      },
      child: Scaffold(
        backgroundColor: c.paper2,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    HiCoachShape.space20,
                    HiCoachShape.space40,
                    HiCoachShape.space20,
                    HiCoachShape.space16,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: HiCoachShape.space24,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: HiCoachShape.space12,
                        children: [
                          Container(
                            width: 56,
                            height: 56,
                            decoration: BoxDecoration(
                              color: c.emerald50,
                              border: Border.all(color: c.emerald100),
                              borderRadius: BorderRadius.circular(
                                HiCoachShape.radiusLg,
                              ),
                            ),
                            child: ExcludeSemantics(
                              child: Icon(
                                Symbols.check_rounded,
                                size: 28,
                                color: c.emerald700,
                              ),
                            ),
                          ),
                          Semantics(
                            liveRegion: true,
                            container: true,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: HiCoachShape.space4,
                              children: [
                                Text(
                                  'Holiday set',
                                  style: HiCoachText.title1.copyWith(
                                    color: c.ink,
                                  ),
                                ),
                                if (range != null)
                                  Text(
                                    range,
                                    style: HiCoachText.bodyStrong.copyWith(
                                      color: c.ink,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (done != null && range != null)
                        HcList(
                          children: [
                            HcListRow(
                              icon: Symbols.event_busy_rounded,
                              title: done.title,
                              sub: done.lines.isEmpty
                                  ? null
                                  : done.lines.join(' '),
                            ),
                            if (done.told != null)
                              HcListRow(
                                icon: Symbols.notifications_rounded,
                                title: done.told!,
                                sub:
                                    'With your dates and when their lessons '
                                    'resume.',
                              ),
                            if (done.resume != null)
                              HcListRow(
                                icon: Symbols.repeat_rounded,
                                title: 'Series resume after your holiday',
                                sub: done.resume,
                              ),
                            HcListRow(
                              icon: Symbols.block_rounded,
                              title: 'Your hours are blocked',
                              sub: 'No one can book $range.',
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  HiCoachShape.space20,
                  HiCoachShape.space8,
                  HiCoachShape.space20,
                  HiCoachShape.space16,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: HiCoachShape.space8,
                  children: [
                    FilledButton(
                      onPressed: () => backToSchedule(context),
                      child: const Text('Back to schedule'),
                    ),
                    OutlinedButton(
                      onPressed: () => seeYourHolidays(context),
                      child: const Text('See your holidays'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
