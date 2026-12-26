import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/format/sg_format.dart';
import '../../core/widgets/radio_row.dart';
import '../../core/widgets/whole_text.dart';
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;
import 'booking_details.dart' show BookingRowHead;
import 'booking_models.dart';
import 'student_page.dart';

/// Which of the custom time's three lists a pick is from.
enum CustomPick { day, starts, minutes }

/// The custom time (design/student, Book-custom and Book-custom-clash): the
/// day, the start and the end as three rows, each opening its list, then
/// whether the coach is free then. Every word is the API's [custom]; the rows
/// show [asked], the time being asked about, so a pick shows at once.
class BookingCustomStep extends StatelessWidget {
  const BookingCustomStep({
    super.key,
    required this.custom,
    required this.asked,
    required this.failed,
    required this.refusal,
    required this.enabled,
    required this.onPick,
    required this.onRetry,
  });

  final BookingCustom custom;
  final CustomTime asked;

  /// The last change couldn't be checked.
  final bool failed;
  final String? refusal;
  final bool enabled;
  final void Function(CustomPick pick, String value) onPick;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final rows = [
      (pick: CustomPick.day, name: custom.dayLabel, list: custom.days),
      (pick: CustomPick.starts, name: custom.startsLabel, list: custom.starts),
      (pick: CustomPick.minutes, name: custom.endsLabel, list: custom.ends),
    ];
    String valueOf(CustomPick pick) => switch (pick) {
      CustomPick.day => asked.day,
      CustomPick.starts => asked.starts,
      CustomPick.minutes => asked.minutes,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space16,
      children: [
        Container(
          decoration: BoxDecoration(
            color: c.paper,
            border: Border.all(color: c.line),
            borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, r) in rows.indexed) ...[
                if (i > 0) Divider(height: 1, thickness: 1, color: c.line),
                BookingRowHead(
                  key: Key('custom-row-${r.pick.name}'),
                  name: r.name,
                  value: _labelOf(r.list, valueOf(r.pick)),
                  set: true,
                  open: false,
                  onTap: () async {
                    if (!enabled) return;
                    final value = await _choose(
                      context,
                      r.name,
                      r.list,
                      valueOf(r.pick),
                    );
                    if (value != null && value != valueOf(r.pick)) {
                      onPick(r.pick, value);
                    }
                  },
                ),
              ],
            ],
          ),
        ),
        if (failed)
          Row(
            spacing: HiCoachShape.space8,
            children: [
              Expanded(
                child: Text(
                  "Couldn't check this time.",
                  style: HiCoachText.labelStrong.copyWith(color: c.danger),
                ),
              ),
              TextButton(onPressed: onRetry, child: const Text('Try again')),
            ],
          )
        else
          _Said(line: custom.saidLine, free: custom.free),
        if (refusal case final refusal?) StudentRefusal(refusal),
      ],
    );
  }
}

/// The words for [value] in [list]; the one the API marks current when the
/// value isn't listed (an end a later start can't have).
String _labelOf(List<CustomChoice> list, String value) =>
    (list.where((c) => c.value == value).firstOrNull ??
            list.where((c) => c.current).firstOrNull)
        ?.label ??
    '';

/// The list of a row in a sheet, scrolled to the one picked now.
Future<String?> _choose(
  BuildContext context,
  String name,
  List<CustomChoice> list,
  String value,
) {
  final picked = GlobalKey();
  return showLessonSheet<String>(context, (sheet) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (picked.currentContext case final row?) {
        Scrollable.ensureVisible(row, alignment: 0.4);
      }
    });
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheet).height * 0.7,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            HiCoachShape.space20,
            HiCoachShape.space12,
            HiCoachShape.space20,
            HiCoachShape.space20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: HiCoachShape.space8,
            children: [
              const SheetGrabber(),
              Semantics(
                header: true,
                child: HcWholeWords(
                  name,
                  style: HiCoachText.title2.copyWith(color: sheet.colors.ink),
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  child: HcRadioList(
                    children: [
                      for (final choice in list)
                        HcRadioRow(
                          key: choice.value == value ? picked : null,
                          label: choice.label,
                          selected: choice.value == value,
                          onTap: () => Navigator.of(sheet).pop(choice.value),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  });
}

/// Whether the coach is free then: green when free, Danger otherwise, read
/// out as it changes.
class _Said extends StatelessWidget {
  const _Said({required this.line, required this.free});

  final String line;
  final bool free;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = free ? c.emerald800 : c.danger;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: HiCoachShape.space16,
          vertical: HiCoachShape.space12,
        ),
        decoration: BoxDecoration(
          color: free ? c.emerald50 : c.paper,
          border: Border.all(color: free ? c.emerald600 : c.danger),
          borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
        ),
        child: Row(
          spacing: HiCoachShape.space8,
          children: [
            Icon(
              free ? Symbols.check_circle_rounded : Symbols.error_rounded,
              size: 20,
              color: color,
            ),
            Expanded(
              child: Text(
                SgFormat.wholeTimes(line),
                style: HiCoachText.labelStrong.copyWith(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
