import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/widgets/whole_text.dart';
import 'booking_models.dart';
import 'student_page.dart' show refusalMessage;
import 'student_providers.dart';

/// The heart that keeps coach [slug] in "Your favourites" (slice 11, pieces 7
/// and 8), as hicoach.app draws it: 48 round, outlined in Grey while the
/// coach isn't a favourite and filled in Emerald once they are. A screen
/// reader hears the server's name for it, which says what pressing it does
/// ("Add Daniel Reyes to your favourites"). Pressing it sends PUT or DELETE
/// and shows the server's answer, on every heart of that coach; until then
/// it shows [on] and [label] as the screen was read.
class FavouriteHeart extends ConsumerStatefulWidget {
  const FavouriteHeart({
    super.key,
    required this.slug,
    required this.on,
    required this.label,
    this.onDark = false,
  });

  final String slug;
  final bool on;
  final String label;

  /// On the Ink band: Grey on dark, and Emerald 400 once a favourite.
  final bool onDark;

  @override
  ConsumerState<FavouriteHeart> createState() => _FavouriteHeartState();
}

class _FavouriteHeartState extends ConsumerState<FavouriteHeart> {
  /// A press is on its way: another waits for its answer.
  bool _sending = false;

  Future<void> _press(bool on) async {
    if (_sending) return;
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(favouriteHeartsProvider.notifier).set(widget.slug, on: on);
    } on Object catch (e) {
      if (e is ApiError && e.status == 401) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(refusalMessage(e))));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final answer = ref.watch(
      favouriteHeartsProvider.select((hearts) => hearts[widget.slug]),
    );
    final on = answer?.on ?? widget.on;
    final label = answer?.label ?? widget.label;
    final ring = widget.onDark ? c.emerald400 : c.emerald700;
    return IconButton(
      tooltip: label,
      onPressed: () => _press(!on),
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
        shape: const WidgetStatePropertyAll(CircleBorder()),
        side: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.focused)
              ? BorderSide(color: ring, width: 2)
              : null,
        ),
      ),
      icon: Icon(
        Symbols.favorite_rounded,
        fill: on ? 1 : 0,
        size: 24,
        color: on
            ? ring
            : widget.onDark
            ? c.greyOnDark
            : c.grey,
      ),
    );
  }
}

/// The 2px focus ring for a button on Ink: Emerald 400, as the theme's
/// Emerald 700 barely shows there. [rest] is the edge without focus.
ButtonStyle inkFocusRing(HiCoachColors c, {BorderSide? rest}) => ButtonStyle(
  side: WidgetStateProperty.resolveWith(
    (states) => states.contains(WidgetState.focused)
        ? BorderSide(color: c.emerald400, width: 2)
        : rest,
  ),
);

/// The badge's seal: the Emerald 500 circle of a verified coach, or its
/// outline in the words' [color] for one whose ID alone was checked.
class BadgeSeal extends StatelessWidget {
  const BadgeSeal({
    super.key,
    required this.filled,
    required this.size,
    required this.color,
  });

  final bool filled;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: filled ? c.emerald500 : null,
        border: filled ? null : Border.all(color: color, width: 2),
        shape: BoxShape.circle,
      ),
      child: Icon(
        Symbols.check_rounded,
        size: size * (filled ? 0.7 : 0.6),
        weight: 700,
        color: filled ? c.ink : color,
      ),
    );
  }
}

/// The badge on the Ink band (docs/brand.md: a 26px seal and "Verified
/// Coach" or "ID checked"). A tap shows or hides the API's line under it;
/// a screen reader hears the spoken label and the line together.
class CoachBadgeButton extends StatefulWidget {
  const CoachBadgeButton({super.key, required this.badge});

  final CoachBadge badge;

  @override
  State<CoachBadgeButton> createState() => _CoachBadgeButtonState();
}

class _CoachBadgeButtonState extends State<CoachBadgeButton> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final badge = widget.badge;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Out by its padding, so the seal lines up with the price lines.
        Transform.translate(
          offset: const Offset(-HiCoachShape.space4, 0),
          child: TextButton(
            onPressed: () => setState(() => _open = !_open),
            style: inkFocusRing(c).copyWith(
              minimumSize: const WidgetStatePropertyAll(Size(44, 44)),
              padding: const WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: HiCoachShape.space4),
              ),
              shape: const WidgetStatePropertyAll(
                RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(
                    Radius.circular(HiCoachShape.radiusSm),
                  ),
                ),
              ),
              foregroundColor: WidgetStatePropertyAll(c.emerald400),
              overlayColor: const WidgetStatePropertyAll(Colors.transparent),
              backgroundColor: WidgetStateProperty.resolveWith(
                (states) =>
                    states.contains(WidgetState.pressed) ? c.ink2 : null,
              ),
            ),
            child: Semantics(
              label: '${badge.spoken}. ${badge.line}',
              expanded: _open,
              child: ExcludeSemantics(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    BadgeSeal(
                      filled: badge.seal,
                      size: 26,
                      color: c.emerald400,
                    ),
                    Flexible(
                      child: HcWholeWords(
                        badge.label,
                        style: HiCoachText.labelStrong.copyWith(
                          color: c.emerald400,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        // Already in the button's label for a screen reader.
        if (_open)
          ExcludeSemantics(
            child: Text(
              badge.line,
              style: HiCoachText.label.copyWith(color: c.paper),
            ),
          ),
      ],
    );
  }
}

/// The coach's tags as small chips, as on the Find a coach card.
class CoachTagChips extends StatelessWidget {
  const CoachTagChips({super.key, required this.tags});

  final List<String> tags;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: HiCoachShape.space4),
      child: Wrap(
        spacing: HiCoachShape.space4,
        runSpacing: HiCoachShape.space4,
        children: [
          for (final tag in tags)
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: HiCoachShape.space8,
                vertical: 2,
              ),
              decoration: BoxDecoration(
                color: c.paper2,
                border: Border.all(color: c.line),
                borderRadius: BorderRadius.circular(HiCoachShape.radiusSm),
              ),
              // A tag is a name: whole, smaller at large text if need be.
              child: HcWholeText(
                tag,
                style: HiCoachText.caption.copyWith(color: c.ink),
              ),
            ),
        ],
      ),
    );
  }
}
