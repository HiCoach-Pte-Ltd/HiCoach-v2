import 'package:material_ui/material_ui.dart';

/// Whether no page lies under this one: it was opened by its address, by a
/// notice, or by a button that takes the last page's place (New lesson).
bool nothingUnder(BuildContext context) =>
    ModalRoute.of(context)?.isFirst ?? false;

/// Makes Android's Back do what the page's own Back does ([onBack]) when
/// nothing lies under the page. Without it Android leaves the app, and what
/// was typed goes with it. Put it around the page's own Back. With a page
/// under this one it does nothing.
class HcPhoneBack extends StatefulWidget {
  const HcPhoneBack({super.key, required this.onBack, required this.child});

  /// Null while leaving is off (something is being sent): Back then waits.
  final VoidCallback? onBack;
  final Widget child;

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
    return PopScope(
      canPop: !first,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && first) widget.onBack?.call();
      },
      child: widget.child,
    );
  }
}
