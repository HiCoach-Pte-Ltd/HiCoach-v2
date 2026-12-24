import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../layout/wide_layout.dart';
import 'pressable.dart';
import 'whole_text.dart';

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
          child: LayoutBuilder(
            builder: (context, box) {
              final widths = _widths(context, box.maxWidth);
              return Row(
                children: [
                  for (final (i, tab) in children.indexed)
                    SizedBox(width: widths[i], child: tab),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// Each tab's width: the same for all while the longest label fits, else each
  /// its own label and an equal share of what is left, so that "Messages" stays
  /// whole on a small phone.
  List<double> _widths(BuildContext context, double width) {
    final equal = width / children.length;
    final needed = [
      for (final tab in children) _Tab.labelWidth(context, tab.label),
    ];
    if (needed.every((w) => w <= equal)) {
      return List.filled(children.length, equal);
    }
    final total = needed.reduce((a, b) => a + b);
    // Narrower than every phone: the labels are drawn smaller (HcWholeText).
    if (total > width) return [for (final w in needed) w * width / total];
    final share = (width - total) / children.length;
    return [for (final w in needed) w + share];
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

  static const _side = 2.0;

  /// The label stops growing here, as iOS's own tab bar does.
  static const _maxTextScale = 1.2;

  /// What [label] needs with the padding beside it, in the selected tab's
  /// heavier weight, so nothing moves when another tab is picked.
  static double labelWidth(BuildContext context, String label) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: drawnStyle(
          context,
          DefaultTextStyle.of(context).style
              .merge(HiCoachText.caption.copyWith(fontWeight: FontWeight.w600)),
        ),
      ),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context)
          .clamp(maxScaleFactor: _maxTextScale),
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width.ceilToDouble() + 2 * _side;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = selected ? c.emerald700 : c.grey;
    return HcTapSemantics(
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
                horizontal: _side,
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
                  // The full word is always shown and read out.
                  MediaQuery.withClampedTextScaling(
                    maxScaleFactor: _maxTextScale,
                    child: HcWholeText(
                      label,
                      alignment: Alignment.center,
                      style: HiCoachText.caption.copyWith(
                        color: color,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w500,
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
                        // As the label: bigger, it would cover the icon.
                        child: MediaQuery.withClampedTextScaling(
                          maxScaleFactor: 1.2,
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
              ),
          ],
        ),
      ),
    );
  }
}
