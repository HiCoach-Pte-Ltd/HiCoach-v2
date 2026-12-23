import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../layout/wide_layout.dart';
import 'pressable.dart';

/// The coach app's main navigation: Home, Schedule, Students, Messages and
/// Wallet, always in that order (design/system/project/components/TabBar).
class HcTabBar extends StatelessWidget {
  const HcTabBar({
    super.key,
    required this.currentIndex,
    required this.onSelected,
    this.requestsWaiting = 0,
    this.unreadMessages = 0,
  });

  static const scheduleIndex = 1;
  static const studentsIndex = 2;
  static const messagesIndex = 3;
  static const walletIndex = 4;

  /// Each tab's label and icon, in order; the side menu shows the same.
  static const tabs = [
    ('Home', Symbols.home_rounded),
    ('Schedule', Symbols.calendar_today_rounded),
    ('Students', Symbols.group_rounded),
    ('Messages', Symbols.chat_bubble_rounded),
    ('Wallet', Symbols.account_balance_wallet_rounded),
  ];

  final int currentIndex;
  final ValueChanged<int> onSelected;

  /// Requests waiting for the coach, badge on Schedule; hidden at zero.
  final int requestsWaiting;

  /// Unread count, badge on Messages; hidden at zero.
  final int unreadMessages;

  @override
  Widget build(BuildContext context) {
    // On a computer the side menu takes the tabs' place.
    if (HcLayout.wideOf(context)) return const SizedBox.shrink();
    return _Bar(
      children: [
        for (var i = 0; i < tabs.length; i++)
          _Tab(
            label: tabs[i].$1,
            icon: tabs[i].$2,
            selected: i == currentIndex,
            badge: switch (i) {
              scheduleIndex => requestsWaiting,
              messagesIndex => unreadMessages,
              _ => 0,
            },
            badgeNoun: i == scheduleIndex
                ? waitingNoun(requestsWaiting)
                : 'unread',
            onTap: () => onSelected(i),
          ),
      ],
    );
  }

  /// What a screen reader says after the number on Schedule.
  static String waitingNoun(int count) =>
      count == 1 ? 'request waiting' : 'requests waiting';
}

/// The student side's main navigation: Home, Lessons, Messages and Account,
/// always in that order (design/student, Home).
class HcStudentTabBar extends StatelessWidget {
  const HcStudentTabBar({
    super.key,
    required this.currentIndex,
    required this.onSelected,
    this.unreadMessages = 0,
  });

  static const messagesIndex = 2;

  static const _tabs = [
    ('Home', Symbols.home_rounded),
    ('Lessons', Symbols.calendar_today_rounded),
    ('Messages', Symbols.chat_bubble_rounded),
    ('Account', Symbols.person_rounded),
  ];

  final int currentIndex;
  final ValueChanged<int> onSelected;

  /// Unread count, badge on Messages; hidden at zero.
  final int unreadMessages;

  @override
  Widget build(BuildContext context) => _Bar(
    children: [
      for (final (i, (label, icon)) in _tabs.indexed)
        _Tab(
          label: label,
          icon: icon,
          selected: i == currentIndex,
          badge: i == messagesIndex ? unreadMessages : 0,
          badgeNoun: 'unread',
          onTap: () => onSelected(i),
        ),
    ],
  );
}

class _Bar extends StatelessWidget {
  const _Bar({required this.children});

  final List<_Tab> children;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.paper,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            HiCoachShape.space4,
            HiCoachShape.space8,
            HiCoachShape.space4,
            HiCoachShape.space12,
          ),
          child: Row(
            children: [for (final tab in children) Expanded(child: tab)],
          ),
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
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
    final color = selected ? c.emerald700 : c.grey;
    return Semantics(
      button: true,
      selected: selected,
      label: badge > 0 ? '$label, $badge $badgeNoun' : label,
      excludeSemantics: true,
      onTap: onTap,
      child: HcPressable(
        onTap: onTap,
        builder: (context, pressed) => Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              // The whole width of the tab, so the icon and label are centred
              // under the indicator and beside the badge (both centred on the
              // tab), and a tap anywhere in it counts.
              width: double.infinity,
              constraints: const BoxConstraints(minHeight: 52),
              padding: const EdgeInsets.symmetric(
                vertical: HiCoachShape.space4,
                horizontal: 2,
              ),
              decoration: BoxDecoration(
                color: pressed ? c.emerald50 : null,
                borderRadius: BorderRadius.circular(HiCoachShape.radiusSm),
              ),
              child: Column(
                // Hug the icon and label: with the default max size the bar
                // fills the whole screen in a Scaffold's bottom slot.
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 24, color: color),
                  const SizedBox(height: 2),
                  // Five tabs share 390px, so the label stops growing at 120%
                  // (as iOS's own tab bar does); the full word is always
                  // shown and read out.
                  MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.2,
                    // On a 320px phone "Messages" is a letter too wide: a little
                    // smaller, rather than "Message".
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label,
                        maxLines: 1,
                        style: HiCoachText.caption.copyWith(
                          color: color,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (selected)
              Positioned(
                // Under its own label. On the bar's top edge it read as a
                // line under whatever scrolled behind the bar.
                bottom: -5,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    key: const ValueKey('hc-tab-indicator'),
                    width: 28,
                    height: 3,
                    decoration: BoxDecoration(
                      color: c.emerald700,
                      borderRadius: BorderRadius.circular(
                        HiCoachShape.radiusPill,
                      ),
                    ),
                  ),
                ),
              ),
            if (badge > 0)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Center(
                  child: Transform.translate(
                    offset: const Offset(22, 0),
                    child: Container(
                      key: const ValueKey('hc-tab-badge'),
                      constraints: const BoxConstraints(
                        minWidth: 20,
                        minHeight: 20,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color: c.emerald500,
                        border: Border.all(color: c.paper, width: 2),
                        borderRadius: BorderRadius.circular(
                          HiCoachShape.radiusPill,
                        ),
                      ),
                      // Width and height factors keep the pill to its number:
                      // a Container's own alignment would stretch it to the
                      // whole tab.
                      child: Center(
                        widthFactor: 1,
                        heightFactor: 1,
                        child: Text(
                          '$badge',
                          textAlign: TextAlign.center,
                          style: HiCoachText.badge.copyWith(color: c.ink),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
