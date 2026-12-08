import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;
import 'group_class_models.dart';

/// "Cancel this class?" for a one-off class, "Cancel which classes?" for a
/// week of a weekly class (just this one, or this and all later ones). The
/// choices and the line about who is told come from the API. Answers the
/// `scope` chosen, or null when the coach keeps the class (or taps outside, or
/// drags the sheet down).
Future<String?> showCancelClassSheet(
  BuildContext context,
  GroupClassDetails details,
) => showLessonSheet<String>(
  context,
  (_) => _CancelClassSheet(details: details),
);

class _CancelClassSheet extends StatelessWidget {
  const _CancelClassSheet({required this.details});

  final GroupClassDetails details;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final choices = details.cancelChoices;
    final weekly = choices.length > 1;
    final repeats = details.repeatsLine;
    final line = details.cancelLine;
    void answer(CancelChoice choice) => Navigator.of(context).pop(choice.scope);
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
                weekly ? 'Cancel which classes?' : 'Cancel this class?',
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: HiCoachShape.space4,
              children: [
                if (weekly && repeats != null)
                  Text(
                    '${details.title}, ${_lowerFirst(repeats)}',
                    style: HiCoachText.bodyText.copyWith(color: c.grey),
                  ),
                if (line != null)
                  Text(
                    line,
                    style: HiCoachText.bodyText.copyWith(color: c.ink),
                  ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: HiCoachShape.space12,
              children: [
                for (final (i, choice) in choices.indexed)
                  // The smaller change is the primary button.
                  if (weekly && i == 0)
                    FilledButton(
                      onPressed: () => answer(choice),
                      child: Text(choice.label),
                    )
                  else
                    OutlinedButton(
                      onPressed: () => answer(choice),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: c.danger,
                        side: BorderSide(color: c.danger),
                      ),
                      child: Text(choice.label),
                    ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(
                    'Keep the class',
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

/// "Every Wednesday" inside a sentence: "every Wednesday".
String _lowerFirst(String text) =>
    text.isEmpty ? text : text[0].toLowerCase() + text.substring(1);
