import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart' show HcList;
import 'lesson_details.dart';
import 'series_scope_sheet.dart';

/// "Until which lesson?": the series' own next dates, from the lesson's
/// `series.until_choices`, for "From this lesson until…". Answers the date
/// chosen (midnight UTC of the Singapore date), or null for "Go back" (or a
/// tap outside, or a drag down).
Future<DateTime?> showUntilPicker(
  BuildContext context,
  LessonDetails details,
) => showLessonSheet<DateTime>(
  context,
  (_) => _UntilSheet(choices: details.series?.untilChoices ?? const []),
);

class _UntilSheet extends StatelessWidget {
  const _UntilSheet({required this.choices});

  final List<UntilChoice> choices;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // The API words what follows each date. When every date reads the same it
    // is said once under the list; otherwise each row carries its own.
    final same =
        choices.isNotEmpty &&
        choices.every((x) => x.caption == choices.first.caption);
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
                'Until which lesson?',
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                child: HcList(
                  children: [
                    for (final choice in choices)
                      HcListRow(
                        icon: Symbols.calendar_today_rounded,
                        title: choice.label,
                        sub: same ? null : choice.caption,
                        onTap: () => Navigator.of(context).pop(choice.date),
                      ),
                  ],
                ),
              ),
            ),
            if (same)
              Text(
                choices.first.caption,
                style: HiCoachText.label.copyWith(color: c.grey),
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
      ),
    );
  }
}
