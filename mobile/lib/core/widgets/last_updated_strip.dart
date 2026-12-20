import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../format/sg_format.dart';

/// Says a screen shows the copy kept from its last load, because there is no
/// signal (docs/requirements.md, "No signal"): "Last updated 8:45 am", with
/// the day in front when it was loaded on another day. Plain, not amber:
/// nothing here waits on the coach.
class LastUpdatedStrip extends StatelessWidget {
  const LastUpdatedStrip({super.key, required this.savedAt, required this.now});

  /// When the copy was loaded, and the time now (instants).
  final DateTime savedAt;
  final DateTime now;

  static String words(DateTime savedAt, DateTime now) {
    final saved = SgFormat.toSingapore(savedAt);
    final today = SgFormat.toSingapore(now);
    final sameDay =
        saved.year == today.year &&
        saved.month == today.month &&
        saved.day == today.day;
    final time = SgFormat.time(saved);
    return sameDay
        ? 'Last updated $time'
        : 'Last updated ${SgFormat.day(saved)}, $time';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final line = words(savedAt, now);
    return Semantics(
      container: true,
      liveRegion: true,
      label: 'No connection. $line',
      excludeSemantics: true,
      child: Container(
        key: const ValueKey('last-updated'),
        width: double.infinity,
        color: c.paper,
        padding: const EdgeInsets.symmetric(
          horizontal: HiCoachShape.margin,
          vertical: HiCoachShape.space8,
        ),
        child: Row(
          children: [
            Icon(Symbols.cloud_off_rounded, size: 18, color: c.grey),
            const SizedBox(width: HiCoachShape.space8),
            Expanded(
              child: Text(
                line,
                style: HiCoachText.label.copyWith(color: c.ink2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
