import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/format/sg_format.dart';
import '../../core/widgets/empty_state_card.dart';
import '../../core/widgets/eyebrow.dart';
import '../../core/widgets/lesson_card.dart';
import 'schedule_controller.dart';
import 'week_view.dart';

/// A paged list of lessons (Completed or Cancelled), grouped by day, newest
/// first as the API sends them, with "Show more lessons" for the next page.
class LessonListView extends StatelessWidget {
  const LessonListView({
    super.key,
    required this.kind,
    required this.state,
    required this.onMore,
  });

  final LessonListKind kind;
  final LessonListState state;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lessons = state.page.lessons;
    final children = <Widget>[];
    DateTime? lastDay;
    for (final lesson in lessons) {
      final day = sgDay(lesson.startsAt);
      if (day != lastDay) {
        if (lastDay != null) {
          children.add(const SizedBox(height: HiCoachShape.space12));
        }
        children.add(HcEyebrow(SgFormat.day(day)));
        children.add(const SizedBox(height: HiCoachShape.space8));
        lastDay = day;
      } else {
        children.add(const SizedBox(height: HiCoachShape.space8));
      }
      children.add(HcLessonCard(lesson: lesson));
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        0,
        HiCoachShape.space20,
        HiCoachShape.space20,
      ),
      children: [
        if (lessons.isEmpty)
          HcEmptyStateCard(
            icon: kind == LessonListKind.completed
                ? Icons.done_all
                : Icons.cancel_outlined,
            title: kind == LessonListKind.completed
                ? 'No completed lessons yet'
                : 'No cancelled lessons',
            text: kind == LessonListKind.completed
                ? 'Lessons you have given show here.'
                : 'Cancelled and declined lessons show here.',
          )
        else
          ...children,
        if (state.moreFailed)
          Padding(
            padding: const EdgeInsets.only(top: HiCoachShape.space12),
            child: Text(
              "Couldn't load more lessons.",
              textAlign: TextAlign.center,
              style: HiCoachText.caption.copyWith(color: c.grey),
            ),
          ),
        if (state.page.nextPage != null)
          Padding(
            padding: const EdgeInsets.only(top: HiCoachShape.space8),
            child: state.loadingMore
                ? Center(child: CircularProgressIndicator(color: c.emerald500))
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
