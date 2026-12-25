import 'package:material_ui/material_ui.dart';

/// [IntrinsicHeight] for words in any writing. In a browser the letters for a
/// Chinese or Tamil name arrive after the first drawing, and Flutter then
/// lays the words out again but keeps the height it measured before: a name
/// that now takes two lines cut the card's last line off. The words are built
/// afresh each time letters arrive.
class HcOneHeight extends StatefulWidget {
  const HcOneHeight({super.key, required this.child});

  final Widget child;

  @override
  State<HcOneHeight> createState() => _HcOneHeightState();
}

class _HcOneHeightState extends State<HcOneHeight> {
  final _fonts = PaintingBinding.instance.systemFonts;
  var _arrivals = 0;

  @override
  void initState() {
    super.initState();
    _fonts.addListener(_arrived);
  }

  @override
  void dispose() {
    _fonts.removeListener(_arrived);
    super.dispose();
  }

  // In the next frame, as Flutter's own text does: a browser may bring the
  // letters in the middle of this one.
  void _arrived() => WidgetsBinding.instance.scheduleFrameCallback((_) {
    if (mounted) setState(() => _arrivals++);
  });

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: KeyedSubtree(key: ValueKey(_arrivals), child: widget.child),
  );
}
