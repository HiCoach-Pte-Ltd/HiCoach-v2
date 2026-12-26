import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/format/sg_format.dart';
import '../../core/models/day_item.dart';
import '../../core/widgets/class_card.dart';
import '../../core/widgets/empty_state_card.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/lesson_card.dart';
import '../../core/widgets/told.dart';
import '../rain/rain.dart';
import 'schedule_controller.dart';
import 'week_view.dart';

/// A paged list of lessons and group classes (Completed or Cancelled), grouped
/// by day, newest first, with "Show more lessons" for the next page.
class LessonListView extends StatelessWidget {
  const LessonListView({
    super.key,
    required this.kind,
    required this.state,
    required this.now,
    required this.onMore,
  });

  final LessonListKind kind;
  final LessonListState state;
  final DateTime now;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lessons = state.page.lessons;
    final items = DayItem.sorted(
      lessons,
      state.page.groupClasses,
    ).reversed.toList();
    final children = <Widget>[];
    DateTime? lastDay;
    for (final item in items) {
      final day = sgDay(item.startsAt);
      if (day != lastDay) {
        if (lastDay != null) {
          children.add(const SizedBox(height: HiCoachShape.space12));
        }
        children.add(HcSectionLabel(SgFormat.pastDay(day, now)));
        children.add(const SizedBox(height: HiCoachShape.space8));
        lastDay = day;
      } else {
        children.add(const SizedBox(height: HiCoachShape.space8));
      }
      if (item.lesson case final lesson?) {
        children.add(
          HcLessonCard(
            lesson: lesson,
            onTap: () => context.push(Routes.lesson(lesson.id)),
            onAskAboutRain: () => askAboutRain(context, lesson),
            onOfferPackage: switch (lesson.credit?.offer) {
              final offer? => () => context.push(
                Routes.packageSendTo(offer.learnerId, offer.payerId),
              ),
              null => null,
            },
          ),
        );
      } else if (item.groupClass case final groupClass?) {
        children.add(
          HcClassCard(
            groupClass: groupClass,
            over: true,
            onTap: () => context.push(Routes.groupClass(groupClass.id)),
          ),
        );
      }
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        HiCoachShape.space16,
        HiCoachShape.space20,
        HiCoachShape.space20,
      ),
      children: [
        if (items.isEmpty)
          if (kind == LessonListKind.completed)
            HcEmptyStateCard(
              title: 'Lessons you teach show here',
              text: 'Each one keeps its notes and payment.',
              actionLabel: 'Send a lesson link',
              onAction: () => context.go(Routes.lessonLinkFrom(1)),
            )
          else
            const HcEmptyStateCard(title: 'No cancellations.', text: '')
        else
          ...children,
        if (lessons.any((l) => l.rain != null)) const RainCredit(),
        if (state.moreFailed)
          Padding(
            padding: const EdgeInsets.only(top: HiCoachShape.space12),
            child: HcTold(
              child: Text(
                "Couldn't load more lessons.",
                textAlign: TextAlign.center,
                style: HiCoachText.caption.copyWith(color: c.grey),
              ),
            ),
          ),
        if (state.page.nextPage != null)
          Padding(
            padding: const EdgeInsets.only(top: HiCoachShape.space8),
            child: state.loadingMore
                ? Center(
                    child: CircularProgressIndicator(
                      color: c.emerald700,
                      semanticsLabel: 'Loading',
                    ),
                  )
                : OutlinedButton(
                    onPressed: onMore,
                    child: Text(
                      state.moreFailed ? 'Try again' : 'Show more lessons',
                    ),
                  ),
          ),
      ],
    );
  }
}
