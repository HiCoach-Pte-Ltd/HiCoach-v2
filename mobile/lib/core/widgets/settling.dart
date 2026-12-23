import 'dart:async';

import 'package:flutter/gestures.dart' show GestureBinding;
import 'package:material_ui/material_ui.dart';

import '../offline/last_loaded.dart' show showKeptAfter;

/// Keeps a press from landing on the wrong lesson when an answer comes late
/// and moves what is on the screen: when [shown] changes on a screen that has
/// been open a while, a press under way is dropped, and for a moment nothing
/// takes one.
class HcSettling extends StatefulWidget {
  const HcSettling({super.key, required this.shown, required this.child});

  /// What decides where things stand: another value means they moved.
  final Object shown;
  final Widget child;

  @override
  State<HcSettling> createState() => _HcSettlingState();
}

class _HcSettlingState extends State<HcSettling> {
  static const _moment = Duration(milliseconds: 600);

  /// The fingers on the screen now.
  final _fingers = <int>{};

  /// Runs while the screen has only just opened, when nobody aims yet.
  late final Timer _opening;
  Timer? _settled;

  @override
  void initState() {
    super.initState();
    _opening = Timer(showKeptAfter, () {});
  }

  @override
  void didUpdateWidget(HcSettling old) {
    super.didUpdateWidget(old);
    if (widget.shown == old.shown || _opening.isActive) return;
    _fingers.forEach(GestureBinding.instance.cancelPointer);
    _fingers.clear();
    _settled?.cancel();
    _settled = Timer(_moment, () => setState(() {}));
  }

  @override
  void dispose() {
    _opening.cancel();
    _settled?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (e) => _fingers.add(e.pointer),
    onPointerUp: (e) => _fingers.remove(e.pointer),
    onPointerCancel: (e) => _fingers.remove(e.pointer),
    child: AbsorbPointer(
      absorbing: _settled?.isActive ?? false,
      child: widget.child,
    ),
  );
}
