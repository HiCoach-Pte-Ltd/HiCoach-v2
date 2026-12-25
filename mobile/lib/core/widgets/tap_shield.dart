import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:material_ui/material_ui.dart';

/// Keeps the second tap of a double tap from what the first one just opened in
/// [overlay], a sheet or a window: it would close it again, or answer in it.
void shieldFromDoubleTap(OverlayState overlay) {
  late final OverlayEntry shield;
  shield = OverlayEntry(
    builder: (_) => _TapShield(
      onDone: () => shield
        ..remove()
        ..dispose(),
    ),
  );
  overlay.insert(shield);
}

/// Takes every tap for the time a double tap lasts, also with less motion.
class _TapShield extends StatefulWidget {
  const _TapShield({required this.onDone});

  final VoidCallback onDone;

  @override
  State<_TapShield> createState() => _TapShieldState();
}

class _TapShieldState extends State<_TapShield>
    with SingleTickerProviderStateMixin {
  late final _time = AnimationController(
    vsync: this,
    duration: kDoubleTapTimeout,
    animationBehavior: AnimationBehavior.preserve,
  );

  @override
  void initState() {
    super.initState();
    _time.forward().whenComplete(widget.onDone);
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const AbsorbPointer();
}
