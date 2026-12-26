import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../offline/last_loaded.dart' show showKeptAfter;

/// The loading circle, and after a while why it takes so long.
class HcWaiting extends StatefulWidget {
  const HcWaiting({super.key});

  @override
  State<HcWaiting> createState() => _HcWaitingState();
}

class _HcWaitingState extends State<HcWaiting> {
  bool _long = false;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(showKeptAfter, () => setState(() => _long = true));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Large text on a small phone takes more than the room there is.
    return SingleChildScrollView(
      primary: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(
            color: c.emerald700,
            semanticsLabel: 'Loading',
          ),
          if (_long) ...[
            const SizedBox(height: HiCoachShape.space16),
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: HiCoachShape.margin,
                ),
                child: Text(
                  'Still trying to reach HiCoach.\nYour signal may be weak.',
                  textAlign: TextAlign.center,
                  style: HiCoachText.bodyText.copyWith(color: c.grey),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
