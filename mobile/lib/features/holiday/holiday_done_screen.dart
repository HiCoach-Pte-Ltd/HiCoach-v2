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
import '../../core/widgets/page_band.dart';
import '../schedule/week_view.dart' show dayRange;
import 'holiday_controller.dart';
import 'long_list_row.dart';

/// Leaves the holiday screens, back to Schedule exactly as it was left (its
/// Week view and sub-tab stay). An address typed or kept as a bookmark has no
/// Schedule behind it, so that opens Schedule. They leave the browser's
/// history with it.
Future<void> backToSchedule(BuildContext context) => moveOn(context, () {
  var onHoliday = false;
  Navigator.of(context).popUntil((route) {
    onHoliday = _isHoliday(route.settings.name);
    return !onHoliday || route.isFirst;
  });
  if (onHoliday) GoRouter.of(context).go(Routes.schedule);
}, over: _isHoliday);

bool _isHoliday(String? page) => page?.startsWith('/holiday') == true;

/// Leaves the holiday screens for "Your holidays", over Schedule. It opens
/// once the screens have gone, so Back from it is Schedule.
Future<void> seeYourHolidays(BuildContext context) async {
  final router = GoRouter.of(context);
  final gone = backToSchedule(context);
  await WidgetsBinding.instance.endOfFrame;
  await gone;
  router.push(Routes.holidays).ignore();
}

/// For the page the dates were picked on: once the holiday is [sent], a
/// browser's Back from the done page comes here, where it could be sent again,
/// so this goes on to Schedule.
void leaveOnceSent(BuildContext context, {required bool sent}) {
  if (!sent || ModalRoute.isCurrentOf(context) != true) return;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (context.mounted) backToSchedule(context);
  });
}

const _toldSub = 'With your dates and when their lessons resume.';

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
                            if (done.longLessons case final list?)
                              LongListRow(
                                icon: Symbols.event_busy_rounded,
                                title: done.title,
                                list: list,
                              )
                            else
                              HcListRow(
                                icon: Symbols.event_busy_rounded,
                                title: done.title,
                                sub: done.lines.isEmpty
                                    ? null
                                    : done.lines.join(' '),
                              ),
                            if (done.longTold case final list?)
                              LongListRow(
                                icon: Symbols.notifications_rounded,
                                sub: _toldSub,
                                list: list,
                              )
                            else if (done.told != null)
                              HcListRow(
                                icon: Symbols.notifications_rounded,
                                title: done.told!,
                                sub: _toldSub,
                              ),
                            if (done.longResume case final list?)
                              LongListRow(
                                icon: Symbols.repeat_rounded,
                                title:
                                    'Weekly lessons resume after your holiday',
                                list: list,
                              )
                            else if (done.resume != null)
                              HcListRow(
                                icon: Symbols.repeat_rounded,
                                title:
                                    'Weekly lessons resume after your holiday',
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
