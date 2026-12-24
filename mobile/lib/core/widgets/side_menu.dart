import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import 'hicoach_logo.dart';
import 'pressable.dart';
import 'tab_bar.dart';
import 'whole_text.dart';

/// The coach app's main navigation on a computer: the bottom tabs as a dark
/// menu down the left side, with New lesson and Invite at the bottom, and
/// "Profile and settings" below them when [onSettings] is given
/// (docs/requirements.md, "Coach in the browser" and "Coach set-up").
class HcSideMenu extends StatelessWidget {
  const HcSideMenu({
    super.key,
    required this.currentIndex,
    required this.onSelected,
    required this.onNewLesson,
    required this.onInvite,
    this.requestsWaiting = 0,
    this.unreadMessages = 0,
    this.onSettings,
    this.settingsSelected = false,
  });

  static const width = 232.0;

  /// The tab shown as current; null when none is.
  final int? currentIndex;
  final ValueChanged<int> onSelected;
  final VoidCallback onNewLesson;
  final VoidCallback onInvite;
  final int requestsWaiting;
  final int unreadMessages;
  final VoidCallback? onSettings;

  /// "Profile and settings" is the screen shown.
  final bool settingsSelected;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Its own Material: the menu sits outside every screen's Scaffold, so it
    // needs its own text style and ink for presses.
    return Material(
      color: c.ink,
      child: SizedBox(
        width: width,
        child: SafeArea(
          right: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              HiCoachShape.space12,
              HiCoachShape.space24,
              HiCoachShape.space12,
              HiCoachShape.space20,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: HiCoachShape.space12,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    // Never wider than the menu, at any text size.
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: HiCoachLockup(reversed: true, wordmarkSize: 22),
                    ),
                  ),
                ),
                const SizedBox(height: HiCoachShape.space32),
                for (var i = 0; i < HcTabBar.tabs.length; i++) ...[
                  if (i > 0) const SizedBox(height: HiCoachShape.space4),
                  _Item(
                    key: ValueKey('side-menu-$i'),
                    label: HcTabBar.tabs[i].$1,
                    icon: HcTabBar.tabs[i].$2,
                    selected: i == currentIndex,
                    badge: switch (i) {
                      HcTabBar.scheduleIndex => requestsWaiting,
                      HcTabBar.messagesIndex => unreadMessages,
                      _ => 0,
                    },
                    badgeNoun: i == HcTabBar.scheduleIndex
                        ? HcTabBar.waitingNoun(requestsWaiting)
                        : 'unread',
                    onTap: () => onSelected(i),
                  ),
                ],
                const Spacer(),
                FilledButton.icon(
                  key: const ValueKey('side-menu-new-lesson'),
                  onPressed: onNewLesson,
                  icon: const _Plus(key: ValueKey('side-menu-new-lesson-icon')),
                  label: const Text('New lesson'),
                  style: FilledButton.styleFrom(
                    shape: const StadiumBorder(),
                    textStyle: HiCoachText.label.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: HiCoachShape.space8),
                OutlinedButton.icon(
                  key: const ValueKey('side-menu-invite'),
                  onPressed: onInvite,
                  icon: const Icon(Symbols.person_add_rounded, size: 18),
                  // One line, the height of New lesson: with large text it
                  // shrinks to fit rather than wrap.
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Invite students'),
                  ),
                  style:
                      OutlinedButton.styleFrom(
                        shape: const StadiumBorder(),
                        // The app's secondary button is light, made for Paper
                        // screens. On the dark menu it has to be dark as well,
                        // or its light text sits on a light fill.
                        backgroundColor: c.ink2,
                        foregroundColor: c.paper,
                        textStyle: HiCoachText.label.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ).copyWith(
                        side: hcButtonSide(
                          c,
                          onDark: true,
                          rest: BorderSide(color: c.lineDark),
                        ),
                      ),
                ),
                if (onSettings != null) ...[
                  const SizedBox(height: HiCoachShape.space12),
                  _Item(
                    key: const ValueKey('side-menu-settings'),
                    label: 'Profile and settings',
                    icon: Symbols.account_circle_rounded,
                    selected: settingsSelected,
                    badge: 0,
                    badgeNoun: '',
                    onTap: onSettings!,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The 18px plus of New lesson, in a box only as wide as what it draws.
/// The rounded plus is drawn in the middle 13.6 of its 24 units, leaving about
/// 4px of empty box on each side. In a full box "+ New lesson" looks pushed
/// right of centre, with a wide gap before "New", next to Invite, whose person
/// icon all but fills its box.
class _Plus extends StatelessWidget {
  const _Plus({super.key});

  static const size = 18.0;

  /// What the plus draws: 13.6 of its 24 units.
  static const width = size * 13.6 / 24;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: size,
    child: OverflowBox(
      maxWidth: size,
      child: Icon(Symbols.add_rounded, size: size),
    ),
  );
}

class _Item extends StatelessWidget {
  const _Item({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.badge,
    required this.badgeNoun,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final int badge;
  final String badgeNoun;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fg = selected ? c.paper : c.greyOnDark;
    final style = HiCoachText.label.copyWith(
      color: fg,
      fontWeight: FontWeight.w600,
    );
    final radius = BorderRadius.circular(HiCoachShape.radiusMd);
    return HcTapSemantics(
      button: true,
      selected: selected,
      label: badge > 0 ? '$label, $badge $badgeNoun' : label,
      excludeSemantics: true,
      onTap: onTap,
      child: HcPressable(
        onTap: onTap,
        radius: radius,
        onDark: true,
        builder: (context, pressed) => Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: HiCoachShape.space12),
          decoration: BoxDecoration(
            color: selected || pressed ? c.ink2 : null,
            borderRadius: radius,
          ),
          foregroundDecoration: selected
              ? BoxDecoration(
                  borderRadius: radius,
                  border: Border(
                    left: BorderSide(color: c.emerald500, width: 3),
                  ),
                )
              : null,
          child: Row(
            children: [
              Icon(icon, size: 22, color: selected ? c.emerald400 : fg),
              const SizedBox(width: HiCoachShape.space12),
              Expanded(
                // A tab's one word shrinks to fit beside its number rather than
                // break; "Profile and settings" wraps between its words.
                child: label.contains(' ')
                    ? Text(label, style: style)
                    : HcWholeText(label, style: style),
              ),
              if (badge > 0)
                Container(
                  key: const ValueKey('hc-side-badge'),
                  constraints: const BoxConstraints(
                    minWidth: 20,
                    minHeight: 20,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: c.emerald500,
                    borderRadius: BorderRadius.circular(
                      HiCoachShape.radiusPill,
                    ),
                  ),
                  child: Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: Text(
                      '$badge',
                      style: HiCoachText.badge.copyWith(
                        color: c.ink,
                        height: 1,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
