import 'package:material_ui/material_ui.dart';

/// Words a screen reader says by itself when they appear or change, such as
/// "Couldn't load your day." where a spinner was.
class HcTold extends StatelessWidget {
  const HcTold({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Semantics(container: true, liveRegion: true, child: child);
}
