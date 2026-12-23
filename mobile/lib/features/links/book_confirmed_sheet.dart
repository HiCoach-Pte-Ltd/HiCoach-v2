import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/widgets/sheet_answers.dart';
import '../lesson/series_scope_sheet.dart';
import 'link_models.dart';

/// Asks before a lesson is booked as confirmed, since the student isn't asked
/// to accept (docs/requirements.md, "Lessons the coach confirms"). The
/// question, its lines and the button are the API's ([offer]). Answers true
/// for the button; "Not now", a tap outside or a drag down answer null.
Future<bool?> showBookConfirmedSheet(BuildContext context, ConfirmOffer offer) {
  return showLessonSheet<bool>(context, (context) {
    final c = context.colors;
    return SafeArea(
      child: SingleChildScrollView(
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
                offer.question ?? '',
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            for (final line in offer.lines)
              Text(line, style: HiCoachText.bodyText.copyWith(color: c.ink)),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: HiCoachShape.space12,
              children: [
                FilledButton(
                  // A double tap must not close New lesson under it.
                  onPressed: () => closeLessonSheet(context, true),
                  child: Text(offer.button ?? ''),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(
                    'Not now',
                    style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  });
}
