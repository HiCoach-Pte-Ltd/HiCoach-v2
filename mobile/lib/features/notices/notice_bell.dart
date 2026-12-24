import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/widgets/pressable.dart';
import 'notices.dart';

/// The bell on Home, with how many notices are unread (slice 8, piece 12),
/// opening the list at [route]. The number is the server's; it asks again
/// each time a Home opens. [onDark]: drawn on the Ink header or band.
class NoticeBell extends ConsumerStatefulWidget {
  const NoticeBell({super.key, required this.route, this.onDark = true});

  final String route;
  final bool onDark;

  @override
  ConsumerState<NoticeBell> createState() => _NoticeBellState();
}

class _NoticeBellState extends ConsumerState<NoticeBell> {
  @override
  void initState() {
    super.initState();
    // Not while building: the number is set when the answer comes.
    Future(() {
      if (mounted) ref.read(unreadNoticesProvider.notifier).refresh();
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final unread = ref.watch(unreadNoticesProvider);
    void open() {
      // A list still open under this Home (a notice can open Home over it)
      // is read again too.
      ref.invalidate(noticesProvider);
      context.push(widget.route);
    }

    final large = HcLayout.largeTextOf(context);
    final bell = Icon(
      Symbols.notifications_rounded,
      size: 24,
      color: widget.onDark ? c.paper : c.ink,
    );
    final count = unread == 0
        ? null
        : Container(
            key: const ValueKey('notice-bell-count'),
            constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              color: c.emerald500,
              // Cut out of the bell by the colour behind it.
              border: Border.all(
                color: widget.onDark ? c.ink : c.paper2,
                width: 2,
              ),
              borderRadius: BorderRadius.circular(HiCoachShape.radiusPill),
            ),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Text(
                unread > 99 ? '99+' : '$unread',
                textAlign: TextAlign.center,
                style: HiCoachText.badge.copyWith(color: c.ink),
              ),
            ),
          );

    return HcTapSemantics(
      // Its own node: beside the date it would otherwise merge with it.
      container: true,
      button: true,
      label: unread > 0 ? 'Notifications, $unread unread' : 'Notifications',
      excludeSemantics: true,
      onTap: open,
      child: Tooltip(
        message: 'Notifications',
        excludeFromSemantics: true,
        child: HcPressable(
          key: const ValueKey('notice-bell'),
          onTap: open,
          onDark: widget.onDark,
          radius: BorderRadius.circular(HiCoachShape.radiusPill),
          builder: (context, pressed) => large
              // Beside the bell: on it, the grown number would cover it.
              ? ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: HiCoachShape.space4,
                    children: [bell, ?count],
                  ),
                )
              : SizedBox.square(
                  dimension: 48,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      bell,
                      if (count != null)
                        Positioned(top: 6, left: 24, child: count),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}
