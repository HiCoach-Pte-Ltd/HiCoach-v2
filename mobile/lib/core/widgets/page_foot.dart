import 'package:material_ui/material_ui.dart';

/// A page that scrolls and what stays at its foot (a bar with the page's
/// button). When the foot would cover more than half of the room, as with very
/// large text or a phone on its side with the keyboard up, it goes to the end
/// of the page instead, so the page keeps room to be read and typed in
/// (docs/requirements.md, "Large text in the student app"). It sits under the
/// strip behind the phone's clock, so the page adds no room for that.
class HcPageFoot extends StatefulWidget {
  const HcPageFoot({
    super.key,
    required this.page,
    required this.foot,
    this.kept,
  });

  /// The page, which puts what it is given at its end. It must build that end
  /// at once, not when it scrolls near.
  final Widget Function(Widget? end) page;
  final Widget? foot;

  /// Always at the bottom, with [foot] under it while there is room: it is
  /// told whether the foot follows ([joined]).
  final Widget Function(bool joined)? kept;

  @override
  State<HcPageFoot> createState() => _HcPageFootState();
}

class _HcPageFootState extends State<HcPageFoot> {
  // The keys keep what the foot holds (a button's focus, a refusal) as it
  // moves.
  final _foot = GlobalKey();
  final _kept = GlobalKey();
  bool _atEnd = false;

  double? _height(GlobalKey key) =>
      (key.currentContext?.findRenderObject() as RenderBox?)?.size.height;

  void _measure(double room) {
    if (!mounted || widget.foot == null) return;
    final foot = _height(_foot);
    if (foot == null) return;
    final atEnd = foot + (_height(_kept) ?? 0) > room / 2;
    if (atEnd != _atEnd) setState(() => _atEnd = atEnd);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _measure(box.maxHeight),
      );
      final foot = switch (widget.foot) {
        final foot? => KeyedSubtree(key: _foot, child: foot),
        null => null,
      };
      return MediaQuery.removePadding(
        context: context,
        removeTop: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: widget.page(_atEnd ? foot : null)),
            if (widget.kept != null || (foot != null && !_atEnd))
              // Never taller than the room, before it is measured too.
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: box.maxHeight),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.kept case final kept?)
                        KeyedSubtree(
                          key: _kept,
                          child: kept(foot != null && !_atEnd),
                        ),
                      if (!_atEnd) ?foot,
                    ],
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}
