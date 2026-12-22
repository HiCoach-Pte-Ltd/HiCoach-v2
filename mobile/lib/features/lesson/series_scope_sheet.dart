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
/// and Edit details two (a period is a holiday for one student, a later
/// slice).
enum SeriesSheetKind { reschedule, cancel, edit }

/// "Reschedule which lessons?" / "Cancel which lessons?" for a lesson of a
/// series (design/canvas/project/Series-edit-sheet). Answers the scope chosen,
/// or null for "Go back" (or a tap outside, or a drag down). The safest choice
/// is the primary button.
Future<SeriesScope?> showSeriesScopeSheet(
  BuildContext context, {
  required SeriesSheetKind kind,
  required LessonDetails details,
}) {
  return showLessonSheet<SeriesScope>(
    context,
    (_) => _SeriesScopeSheet(kind: kind, details: details),
  );
}

/// A bottom sheet in the app's one style (Paper, a line border, round top).
/// It appears without sliding when the phone asks for less motion.
Future<T?> showLessonSheet<T>(BuildContext context, WidgetBuilder builder) {
  final c = context.colors;
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: c.paper,
    barrierColor: c.ink.withValues(alpha: 0.45),
    shape: RoundedRectangleBorder(
      side: BorderSide(color: c.line),
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(HiCoachShape.radiusLg),
      ),
    ),
    sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : null,
    builder: builder,
  );
}

/// Closes the sheet [context] is in, answering [result], if it is still open.
/// The coach can close a sheet by hand while its call is on its way; a plain
/// `pop` when the answer lands would then close the page under it.
void closeLessonSheet<T>(BuildContext context, [T? result]) {
  final sheet = ModalRoute.of(context);
  if (sheet == null || !sheet.isActive) return;
  final navigator = Navigator.of(context);
  sheet.isCurrent
      ? navigator.pop(result)
      : navigator.removeRoute(sheet, result);
}

/// The small bar at the top of a sheet.
class SheetGrabber extends StatelessWidget {
  const SheetGrabber({super.key});

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: 36,
      height: 4,
      margin: const EdgeInsets.only(bottom: HiCoachShape.space8),
      decoration: BoxDecoration(
        color: context.colors.line,
        borderRadius: BorderRadius.circular(HiCoachShape.radiusPill),
      ),
    ),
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
      SeriesSheetKind.edit => 'Change which lessons?',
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
            const SheetGrabber(),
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
                  child: const Text('This and all future lessons'),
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
