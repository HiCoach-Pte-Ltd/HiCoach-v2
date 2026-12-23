import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_theme.dart';

/// "New lesson", in the dark top of Home and Schedule on a phone, where it
/// covers nothing (docs/requirements.md, "New lesson button, 8 Dec 2026"). It
/// opens New lesson, which ends on "Share the link" (WhatsApp, other apps, or
/// Copy). On a computer the side menu carries the button.
class NewLessonButton extends StatelessWidget {
  const NewLessonButton({super.key, required this.tabIndex});

  /// The tab New lesson goes back to when closed.
  final int tabIndex;

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    onPressed: () => context.go(Routes.lessonLinkFrom(tabIndex)),
    style: ButtonStyle(side: hcButtonSide(context.colors, onDark: true)),
    icon: const Icon(Symbols.add_rounded, size: 20),
    label: const Text('New lesson'),
  );
}
