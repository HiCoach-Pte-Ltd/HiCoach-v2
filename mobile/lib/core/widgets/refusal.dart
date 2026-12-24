import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';

/// Scrolls to what [find] gives once the next frame has drawn it, unless all
/// of it is on the screen already. At once with reduced motion.
void bringIntoView(BuildContext? Function() find) =>
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = find();
      if (context == null) return;
      final position = Scrollable.maybeOf(context)?.position;
      final box = context.findRenderObject();
      final view = RenderAbstractViewport.maybeOf(box);
      if (position == null || box == null || view == null) return;
      final at = position.pixels;
      final inView =
          view.getOffsetToReveal(box, 0).offset >= at &&
          view.getOffsetToReveal(box, 1).offset <= at;
      if (inView) return;
      Scrollable.ensureVisible(
        context,
        alignment: 0.3,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 250),
      );
    });

/// Why something the person asked for wasn't done: read out as it appears,
/// and scrolled to when it is off the screen, since a page can say it far
/// from the button pressed. It must be built to be found, so the page around
/// it scrolls a Column, not a lazy list.
class HcRefusal extends StatefulWidget {
  const HcRefusal(this.message, {super.key});

  final String message;

  @override
  State<HcRefusal> createState() => _HcRefusalState();
}

class _HcRefusalState extends State<HcRefusal> {
  @override
  void initState() {
    super.initState();
    _show();
  }

  @override
  void didUpdateWidget(HcRefusal old) {
    super.didUpdateWidget(old);
    if (old.message != widget.message) _show();
  }

  /// Moved with the foot of the page to its end ([HcPageFoot]).
  @override
  void activate() {
    super.activate();
    _show();
  }

  void _show() => bringIntoView(() => mounted ? context : null);

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      widget.message,
      style: HiCoachText.labelStrong.copyWith(color: context.colors.danger),
    ),
  );
}

/// A note the coach has rewritten on another phone since this screen showed
/// it: the note there is [now] (empty: none), under the box that still holds
/// what they typed. Saving again puts that in its place.
class HcNoteNow extends StatelessWidget {
  const HcNoteNow(this.now, {super.key});

  final String now;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HcRefusal(
          'You changed this on another phone or computer, after you opened '
          'it. ${now.isEmpty ? 'There is no note now.' : 'The note now:'}',
        ),
        if (now.isNotEmpty)
          SelectableText(
            now,
            style: HiCoachText.bodyText.copyWith(color: c.ink),
          ),
        const SizedBox(height: HiCoachShape.space4),
        Text(
          now.isEmpty
              ? 'What you typed is still in the box. Save keeps it.'
              : 'What you typed is still in the box. Save puts it in place of '
                    'this one.',
          style: HiCoachText.caption.copyWith(color: c.grey),
        ),
      ],
    );
  }
}
