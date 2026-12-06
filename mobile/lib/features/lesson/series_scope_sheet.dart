import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import 'lesson_details.dart';

/// Which lessons of a series a change covers.
enum SeriesScope {
  thisLesson('this_lesson'),
  until('until'),
  allLater('all_later');

  const SeriesScope(this.wire);

  /// The API's `scope`.
  final String wire;
}

/// What the sheet is asking about: Reschedule offers three options, Cancel
/// two (a period is a holiday for one student, a later slice).
enum SeriesSheetKind { reschedule, cancel }

/// "Reschedule which lessons?" / "Cancel which lessons?" for a lesson of a
/// series (design/canvas/project/Series-edit-sheet). Answers the scope chosen,
/// or null for "Go back" (or a tap outside, or a drag down). The safest choice
/// is the primary button.
Future<SeriesScope?> showSeriesScopeSheet(
  BuildContext context, {
  required SeriesSheetKind kind,
  required LessonDetails details,
}) {
  final c = context.colors;
  return showModalBottomSheet<SeriesScope>(
    context: context,
    isScrollControlled: true,
    backgroundColor: c.paper,
    barrierColor: c.ink.withValues(alpha: 0.45),
    shape: RoundedRectangleBorder(
      side: BorderSide(color: c.line),
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(HiCoachShape.radiusLg),
      ),
    ),
    builder: (_) => _SeriesScopeSheet(kind: kind, details: details),
  );
}

class _SeriesScopeSheet extends StatelessWidget {
  const _SeriesScopeSheet({required this.kind, required this.details});

  final SeriesSheetKind kind;
  final LessonDetails details;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final title = switch (kind) {
      SeriesSheetKind.reschedule => 'Reschedule which lessons?',
      SeriesSheetKind.cancel => 'Cancel which lessons?',
    };
    void answer(SeriesScope scope) => Navigator.of(context).pop(scope);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          HiCoachShape.space20,
          HiCoachShape.space8,
          HiCoachShape.space20,
          HiCoachShape.space24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HiCoachShape.space16,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: HiCoachShape.space8),
                decoration: BoxDecoration(
                  color: c.line,
                  borderRadius: BorderRadius.circular(HiCoachShape.radiusPill),
                ),
              ),
            ),
            Semantics(
              header: true,
              child: Text(
                title,
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            if (details.series != null)
              Text(
                details.series!.repeatsLine,
                style: HiCoachText.bodyText.copyWith(color: c.grey),
              ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: HiCoachShape.space12,
              children: [
                FilledButton(
                  onPressed: () => answer(SeriesScope.thisLesson),
                  child: const Text('This lesson only'),
                ),
                if (kind == SeriesSheetKind.reschedule)
                  OutlinedButton(
                    onPressed: () => answer(SeriesScope.until),
                    child: const Text('From this lesson until…'),
                  ),
                OutlinedButton(
                  onPressed: () => answer(SeriesScope.allLater),
                  child: const Text('This and all later lessons'),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(
                    'Go back',
                    style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
