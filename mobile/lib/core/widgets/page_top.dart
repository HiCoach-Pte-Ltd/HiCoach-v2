import 'package:material_ui/material_ui.dart';

import '../layout/wide_layout.dart';
import 'ink_band.dart';

/// A tab's dark top over what scrolls under it. It stays in place while there
/// is room. With large text, or on a phone on its side, it left the page a
/// strip of a few lines, so there it scrolls away with it (docs/requirements.md,
/// "Large text in the coach app").
///
/// [page] is one list, or anything else that scrolls and has no controller of
/// its own.
class HcPageTop extends StatefulWidget {
  const HcPageTop({super.key, required this.top, required this.page});

  final Widget top;
  final Widget page;

  @override
  State<HcPageTop> createState() => _HcPageTopState();
}

class _HcPageTopState extends State<HcPageTop> {
  // The keys keep what the two hold (a name being typed in a search) when the
  // phone is turned.
  final _top = GlobalKey();
  final _page = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final top = KeyedSubtree(key: _top, child: widget.top);
    final page = KeyedSubtree(key: _page, child: widget.page);
    if (!HcLayout.lowOf(context) || HcLayout.wideOf(context)) {
      return Column(
        children: [
          top,
          Expanded(child: page),
        ],
      );
    }
    return Column(
      children: [
        const HcClockStrip(),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: NestedScrollView(
              headerSliverBuilder: (_, _) => [SliverToBoxAdapter(child: top)],
              body: page,
            ),
          ),
        ),
      ],
    );
  }
}
