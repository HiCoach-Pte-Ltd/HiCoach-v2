import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/format/sg_format.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/pressable.dart';
import 'find_coach_models.dart';
import 'student_page.dart';

/// A class anyone can join, on Find a coach and on the coach's booking screen:
/// when, what, with whom, where and how far (on Find a coach), the places left and the price. A tap opens the class, where it can
/// be joined; a screen reader hears the row as one button.
class ClassRowView extends ConsumerWidget {
  const ClassRowView(this.row, {super.key});

  final ClassRow row;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final radius = BorderRadius.circular(HiCoachShape.radiusLg);
    void open() => openPage(context, ref.read(sharingProvider), row.webUrl);

    Text line(String text, {Color? color}) =>
        Text(text, style: HiCoachText.label.copyWith(color: color ?? c.grey));
    return MergeSemantics(
      child: Semantics(
        button: true,
        onTap: open,
        child: HcPressable(
          onTap: open,
          radius: radius,
          builder: (context, pressed) => Container(
            padding: const EdgeInsets.all(HiCoachShape.space16),
            decoration: BoxDecoration(
              color: pressed ? c.emerald50 : c.paper,
              border: Border.all(color: pressed ? c.emerald600 : c.line),
              borderRadius: radius,
            ),
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                // The time leads, in Sora, as on hicoach.app and on every
                // lesson card.
                Text(
                  SgFormat.wholeTimes(row.whenLine),
                  style: HiCoachText.startTime.copyWith(color: c.ink),
                ),
                line(row.title, color: c.ink),
                if (row.coachLine case final coach?) line(coach),
                line(row.locationName),
                if (row.distanceLine case final distance?) line(distance),
                Text(
                  row.placesLine,
                  style: HiCoachText.labelStrong.copyWith(color: c.ink),
                ),
                line(row.priceLine),
                if (row.firstLine case final first?) line(first),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
