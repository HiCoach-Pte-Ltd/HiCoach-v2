import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/widgets/whole_text.dart';
import 'series_scope_sheet.dart' show SheetGrabber, showLessonSheet;

/// Slides [sheet] up over the page. True only for its button: "Keep it", a tap
/// outside and a drag down are all no.
Future<bool> askSure(BuildContext context, SureSheet sheet) async =>
    await showLessonSheet<bool>(context, (_) => sheet) ?? false;

/// Asked once before a change that can't be undone: "[label]?" (or [title]),
/// [line] under it when there is one, [label] as the Danger button, and
/// [keepLabel]. Pops true for the button. With [danger] false the button is
/// the primary one, for a change that is wanted but costs (a package bought).
class SureSheet extends StatelessWidget {
  const SureSheet({
    super.key,
    required this.label,
    this.title,
    this.line,
    this.danger = true,
    this.keepLabel = 'Keep it',
    this.sureKey,
  });

  final String label;
  final String? title;
  final String? line;
  final bool danger;
  final String keepLabel;

  /// For the button that says yes.
  final Key? sureKey;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final line = this.line;
    return SafeArea(
      // Large text can make it taller than the phone.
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
              child: HcWholeWords(
                title ?? '$label?',
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            if (line != null)
              HcWholeWords(
                line,
                style: HiCoachText.bodyText.copyWith(color: c.ink),
              ),
            if (danger)
              OutlinedButton(
                key: sureKey,
                onPressed: () => Navigator.of(context).pop(true),
                style: dangerButtonStyle(c),
                child: HcWholeWords(label, textAlign: TextAlign.center),
              )
            else
              FilledButton(
                key: sureKey,
                onPressed: () => Navigator.of(context).pop(true),
                child: HcWholeWords(label, textAlign: TextAlign.center),
              ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(keepLabel),
            ),
          ],
        ),
      ),
    );
  }
}
