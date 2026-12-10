import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/widgets/segmented_control.dart';
import '../../core/widgets/tab_bar.dart';
import '../insights/insights_frame.dart';

/// The parts of the Wallet tab (docs/requirements.md, "The Wallet tab"), in
/// the order of its switch, and where each one is.
enum WalletPart {
  balance('Balance', Routes.wallet),
  earnings('Earnings', Routes.earnings),
  stats('Stats', Routes.stats);

  const WalletPart(this.label, this.route);

  final String label;
  final String route;
}

/// What every part of the Wallet tab sits in: the title, the switch between
/// the parts and the tabs. On a phone the top is the screen's dark area
/// (docs/brand.md, "One dark area per screen"); on a computer it is plain.
class WalletFrame extends ConsumerWidget {
  const WalletFrame({
    super.key,
    required this.part,
    required this.joined,
    required this.child,
    this.period,
    this.periodKey,
  });

  final WalletPart part;

  /// The amounts carry on below the dark area, so its bottom is square and
  /// they round it off instead.
  final bool joined;

  /// The period shown, under the switch, or beside it on a computer.
  final Widget? period;

  /// The period picked, which Earnings and Stats keep between them; null is
  /// this month.
  final String? periodKey;
  final Widget child;

  /// The widest the tab is laid out on a computer.
  static const maxWidth = 1120.0;

  /// The frame of one part, for its figures (InsightsFrame).
  static PeriodPageFrame around(WalletPart part) =>
      ({
        required joined,
        required periodKey,
        required period,
        required child,
      }) => WalletFrame(
        part: part,
        joined: joined,
        periodKey: periodKey,
        period: period,
        child: child,
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final wide = HcLayout.wideOf(context);
    final title = Semantics(
      header: true,
      child: Text(
        'Wallet',
        style: HiCoachText.title1.copyWith(color: wide ? c.ink : c.paper),
      ),
    );
    final parts = HcSegmentedControl(
      key: const ValueKey('wallet-parts'),
      onDark: !wide,
      segments: [for (final p in WalletPart.values) HcSegment(p.label)],
      selectedIndex: part.index,
      onChanged: (i) {
        final to = WalletPart.values[i];
        context.go(
          to == WalletPart.balance || periodKey == null
              ? to.route
              : '${to.route}&period=$periodKey',
        );
      },
    );
    return Scaffold(
      backgroundColor: c.paper2,
      body: wide
          ? SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: HiCoachShape.space32,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: maxWidth),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: HiCoachShape.space32),
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: HiCoachShape.space16,
                          runSpacing: HiCoachShape.space12,
                          children: [
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: HiCoachShape.space24,
                              runSpacing: HiCoachShape.space12,
                              children: [
                                title,
                                SizedBox(width: 300, child: parts),
                              ],
                            ),
                            if (period != null)
                              SizedBox(width: 280, child: period),
                          ],
                        ),
                        const SizedBox(height: HiCoachShape.space16),
                        Expanded(child: child),
                      ],
                    ),
                  ),
                ),
              ),
            )
          : Column(
              children: [
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.fromLTRB(
                    HiCoachShape.space20,
                    MediaQuery.paddingOf(context).top + HiCoachShape.space16,
                    HiCoachShape.space20,
                    HiCoachShape.space16,
                  ),
                  decoration: BoxDecoration(
                    color: c.ink,
                    borderRadius: joined
                        ? null
                        : const BorderRadius.vertical(
                            bottom: Radius.circular(HiCoachShape.radiusLg),
                          ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: HiCoachShape.space12,
                    children: [title, parts, ?period],
                  ),
                ),
                Expanded(child: child),
              ],
            ),
      bottomNavigationBar: HcTabBar(
        currentIndex: HcTabBar.walletIndex,
        requestsWaiting: ref.watch(requestsWaitingProvider),
        unreadMessages: ref.watch(unreadMessagesProvider),
        onSelected: (i) => context.go(Routes.forTab(i)),
      ),
    );
  }
}
