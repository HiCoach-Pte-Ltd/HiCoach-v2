import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../layout/wide_layout.dart';

/// "New lesson", always in reach on a phone (docs/requirements.md, "New
/// lesson button, 8 Dec 2026"): it floats above the tabs on Home and
/// Schedule and opens New lesson, which ends on "Share the link" (WhatsApp,
/// other apps, or Copy). On a computer the side menu carries the button, so
/// this draws nothing there.
class NewLessonButton extends StatelessWidget {
  const NewLessonButton({super.key, required this.tabIndex});

  /// The tab New lesson goes back to when closed.
  final int tabIndex;

  /// Room to leave under a list so its last row can scroll clear of the
  /// button.
  static const clearance = 72.0;

  @override
  Widget build(BuildContext context) {
    if (HcLayout.wideOf(context)) return const SizedBox.shrink();
    final c = context.colors;
    return FloatingActionButton.extended(
      // Home and Schedule each have one; no flight between them.
      heroTag: null,
      onPressed: () => context.go(Routes.lessonLinkFrom(tabIndex)),
      backgroundColor: c.emerald500,
      foregroundColor: c.ink,
      elevation: 2,
      focusElevation: 2,
      hoverElevation: 3,
      highlightElevation: 2,
      shape: const StadiumBorder(),
      extendedPadding: const EdgeInsets.symmetric(
        horizontal: HiCoachShape.space20,
      ),
      icon: const Icon(Symbols.add_rounded, size: 20),
      label: const Text('New lesson', style: HiCoachText.bodyStrong),
    );
  }
}
