import 'package:material_ui/material_ui.dart';

import 'typed_text.dart';

/// Whether no page lies under this one: it was opened by its address, by a
/// notice, or by a button that takes the last page's place (New lesson).
bool nothingUnder(BuildContext context) =>
    ModalRoute.of(context)?.isFirst ?? false;

/// [theme] for pages kept under something that covers the whole app (the
/// coach's alarm, the lock screen's cover). Android's swipe back goes to every
/// page that is the top one of its own navigator, seen or not; without the
/// page's own swipe it is an ordinary Back, which whatever covers it answers.
ThemeData withoutSwipeBack(ThemeData theme) => theme.copyWith(
  pageTransitionsTheme: PageTransitionsTheme(
    builders: {
      ...theme.pageTransitionsTheme.builders,
      TargetPlatform.android: const FadeForwardsPageTransitionsBuilder(),
    },
  ),
);

/// The page's own Back ([builder]'s button, which gets what to call), and the
/// phone's. Over typed text both ask first (TypedText). With nothing under the
/// page Android's Back does what [onBack] does; without that it leaves the
/// app, and what was typed goes with it.
class HcPhoneBack extends StatefulWidget {
  const HcPhoneBack({super.key, required this.onBack, required this.builder});

  /// Null while leaving is off (something is being sent): Back then waits.
  final VoidCallback? onBack;
  final Widget Function(VoidCallback? back) builder;

  @override
  State<HcPhoneBack> createState() => _HcPhoneBackState();
}

class _HcPhoneBackState extends State<HcPhoneBack>
    with AutomaticKeepAliveClientMixin {
  /// A long page drops its top once it has scrolled away, and Back with it.
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final first = nothingUnder(context);
    final typed = TypedText.of(context);
    if (typed == null) return widget.builder(widget.onBack);
    final back = switch (widget.onBack) {
      final onBack? => () {
        typed.leave(context, onBack);
      },
      null => null,
    };
    return ListenableBuilder(
      listenable: typed,
      child: widget.builder(back),
      builder: (context, child) {
        final asks = first || typed.any;
        return PopScope(
          canPop: !asks,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && asks) back?.call();
          },
          child: child!,
        );
      },
    );
  }
}
