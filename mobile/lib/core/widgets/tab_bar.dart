import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import 'pressable.dart';

/// The coach app's main navigation: Home, Schedule, Students, Messages and
/// Wallet, always in that order.
class HcTabBar extends StatelessWidget {
  const HcTabBar({
    super.key,
    required this.currentIndex,
    required this.onSelected,
    this.unreadMessages = 0,
  });

  static const _tabs = [
    ('Home', Icons.home_outlined),
    ('Schedule', Icons.calendar_today_outlined),
    ('Students', Icons.people_outline),
    ('Messages', Icons.chat_bubble_outline),
    ('Wallet', Icons.account_balance_wallet_outlined),
  ];
  static const messagesIndex = 3;

  final int currentIndex;
  final ValueChanged<int> onSelected;

  /// Unread count on Messages; hidden at zero.
  final int unreadMessages;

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
        child: Row(
          children: [
            for (var i = 0; i < _tabs.length; i++)
              Expanded(
                child: _Tab(
                  label: _tabs[i].$1,
                  icon: _tabs[i].$2,
                  selected: i == currentIndex,
                  badge: i == messagesIndex ? unreadMessages : 0,
                  onTap: () => onSelected(i),
                ),
              ),
          ],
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
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final int badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = selected ? c.emerald700 : c.grey;
    return Semantics(
      button: true,
      selected: selected,
      label: badge > 0 ? '$label, $badge unread' : label,
      excludeSemantics: true,
      onTap: onTap,
      child: HcPressable(
        onTap: onTap,
        builder: (context, pressed) => Container(
          constraints: const BoxConstraints(minHeight: HiCoachShape.tapTarget),
          padding: const EdgeInsets.symmetric(vertical: HiCoachShape.space8),
          decoration: BoxDecoration(
            color: pressed ? c.emerald50 : null,
            border: Border(
              top: BorderSide(
                color: selected ? c.emerald700 : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(icon, size: 24, color: color),
                  if (badge > 0)
                    Positioned(
                      left: 14,
                      top: -6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: HiCoachShape.space4 + 1,
                        ),
                        constraints: const BoxConstraints(minWidth: 16),
                        decoration: BoxDecoration(
                          color: c.emerald500,
                          borderRadius: BorderRadius.circular(
                            HiCoachShape.radiusPill,
                          ),
                        ),
                        child: Text(
                          '$badge',
                          textAlign: TextAlign.center,
                          style: HiCoachText.caption.copyWith(color: c.ink),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: HiCoachShape.space4),
              Text(
                label,
                maxLines: 1,
                style: HiCoachText.caption.copyWith(
                  color: color,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
