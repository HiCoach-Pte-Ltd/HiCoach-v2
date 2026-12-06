import 'package:material_ui/material_ui.dart';

/// Tap handling with a pressed flag, for the Emerald 50 / Emerald 600 pressed
/// look shared by cards, segments and tabs. Not tappable when [onTap] is null.
class HcPressable extends StatefulWidget {
  const HcPressable({super.key, required this.onTap, required this.builder});

  final VoidCallback? onTap;
  final Widget Function(BuildContext context, bool pressed) builder;

  @override
  State<HcPressable> createState() => _HcPressableState();
}

class _HcPressableState extends State<HcPressable> {
  bool _pressed = false;

  void _set(bool v) {
    if (_pressed != v) setState(() => _pressed = v);
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.builder(context, _pressed);
    if (widget.onTap == null) return child;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      onTap: widget.onTap,
      child: child,
    );
  }
}
