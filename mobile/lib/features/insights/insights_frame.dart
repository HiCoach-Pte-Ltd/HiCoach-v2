import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/widgets/focus_ring.dart';
import '../../core/widgets/waiting.dart';
import '../../core/widgets/whole_text.dart';
import '../home/earnings_trend.dart';
import 'earnings_models.dart';

/// The page around the figures: its title and the period picker. [joined]
/// means the child starts with the rest of the dark header.
typedef PeriodPageFrame = Widget Function({
  required bool joined,
  required String? periodKey,
  required Widget? period,
  required Widget child,
});

/// What Earnings, Stats and Students away share: the period picked, loading
/// its figures, and keeping the last ones on screen meanwhile.
class InsightsFrame<T> extends ConsumerStatefulWidget {
  const InsightsFrame({
    super.key,
    required this.frame,
    required this.period,
    required this.page,
    required this.head,
    required this.failed,
    required this.builder,
  });

  final PeriodPageFrame frame;

  /// The period to open on; null is this month.
  final String? period;
  final FutureProvider<T> Function(String? period) page;
  final PeriodHead Function(T page) head;

  /// "Couldn't load your earnings."
  final String failed;
  final Widget Function(T page, {required bool wide}) builder;

  @override
  ConsumerState<InsightsFrame<T>> createState() => _InsightsFrameState<T>();
}

class _InsightsFrameState<T> extends ConsumerState<InsightsFrame<T>> {
  late String? _period = widget.period;

  /// The last page shown, kept on screen while another period loads.
  T? _shown;

  /// A notice about another month, opened while this page is up.
  @override
  void didUpdateWidget(InsightsFrame<T> old) {
    super.didUpdateWidget(old);
    if (widget.period != old.period) _period = widget.period;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final provider = widget.page(_period);
    final state = ref.watch(provider);
    if (state.value != null) _shown = state.value;
    final page = state.value ?? _shown;
    final signedOut =
        state.error is ApiError && (state.error! as ApiError).status == 401;
    final failed = state.hasError && state.value == null && !signedOut;
    final wide = HcLayout.wideOf(context);
    final Widget body;
    if (failed) {
      body = _Failed(
        text: widget.failed,
        onRetry: () => ref.invalidate(provider),
      );
    } else if (page == null) {
      body = const Center(child: HcWaiting());
    } else {
      body = AnimatedOpacity(
        opacity: state.value == null ? 0.5 : 1,
        duration: const Duration(milliseconds: 150),
        child: KeyedSubtree(
          key: ValueKey('earnings-${widget.head(page).period}'),
          child: widget.builder(page, wide: wide),
        ),
      );
    }
    return widget.frame(
      joined: !failed && page != null,
      periodKey: _period,
      period: page == null
          ? null
          : PeriodPicker(
              head: widget.head(page),
              onDark: !wide,
              onPick: (key) => setState(() => _period = key),
            ),
      child: RefreshIndicator(
        color: c.emerald700,
        backgroundColor: c.paper,
        onRefresh: () => ref.refresh(provider.future),
        child: body,
      ),
    );
  }
}

/// "‹ December 2026 ›": the arrows step a month or a year, and the name opens
/// the other periods.
class PeriodPicker extends StatelessWidget {
  const PeriodPicker({
    super.key,
    required this.head,
    required this.onPick,
    required this.onDark,
  });

  final PeriodHead head;
  final ValueChanged<String> onPick;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ink = onDark ? c.paper : c.ink;
    // An arrow with nowhere to go has no name to read out, so it is left out.
    Widget arrow(TrendPeriod? to, IconData icon) => ExcludeSemantics(
      excluding: to == null,
      child: IconButton(
        tooltip: to == null ? null : 'Show ${to.label}',
        onPressed: to == null ? null : () => onPick(to.key),
        icon: Icon(icon),
        color: ink,
        disabledColor: onDark ? c.grey : c.grey2,
        style: ButtonStyle(side: hcButtonSide(c, onDark: onDark)),
      ),
    );
    return Container(
      decoration: BoxDecoration(
        color: onDark ? c.ink2 : c.paper,
        border: Border.all(color: onDark ? c.lineDark : c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      ),
      child: Row(
        children: [
          arrow(head.earlier, Symbols.chevron_left_rounded),
          Expanded(
            child: HcFocusRing(
              radius: BorderRadius.circular(HiCoachShape.radiusMd),
              onDark: onDark,
              child: PopupMenuButton<String>(
                key: const ValueKey('earnings-period'),
                tooltip: 'Choose a period',
                position: PopupMenuPosition.under,
                color: c.paper,
                surfaceTintColor: c.paper,
                shape: RoundedRectangleBorder(
                  side: BorderSide(color: c.line),
                  borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
                ),
                onSelected: onPick,
                itemBuilder: (_) => [
                  for (final choice in head.choices)
                    PopupMenuItem(
                      value: choice.key,
                      child: Semantics(
                        selected: choice.key == head.period,
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                choice.label,
                                style: HiCoachText.label.copyWith(color: c.ink),
                              ),
                            ),
                            if (choice.key == head.period)
                              Icon(
                                Symbols.check_rounded,
                                size: 18,
                                color: c.emerald700,
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        // Said when the arrows change it.
                        child: Semantics(
                          liveRegion: true,
                          child: HcWholeWords(
                            head.title,
                            style: HiCoachText.labelStrong.copyWith(color: ink),
                          ),
                        ),
                      ),
                      const SizedBox(width: HiCoachShape.space4),
                      ExcludeSemantics(
                        child: Icon(
                          Symbols.keyboard_arrow_down_rounded,
                          size: 18,
                          color: ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          arrow(head.later, Symbols.chevron_right_rounded),
        ],
      ),
    );
  }
}

class _Failed extends StatelessWidget {
  const _Failed({required this.text, required this.onRetry});

  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.all(HiCoachShape.space40),
    children: [
      Text(
        text,
        textAlign: TextAlign.center,
        style: HiCoachText.bodyStrong.copyWith(color: context.colors.ink),
      ),
      const SizedBox(height: HiCoachShape.space16),
      Center(
        child: OutlinedButton(
          onPressed: onRetry,
          child: const Text('Try again'),
        ),
      ),
    ],
  );
}
