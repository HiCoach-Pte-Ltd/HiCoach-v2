import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/format/sg_format.dart';
import '../../core/widgets/page_band.dart';
import '../../core/widgets/whole_text.dart';
import '../../core/layout/wide_layout.dart';
import '../schedule/week_view.dart' show dayRange, sgDay;
import 'date_range_grid.dart';
import 'holiday_controller.dart';
import 'holiday_done_screen.dart' show leaveOnceSent;
import 'holiday_preview.dart';

/// The top of every holiday screen: Back, off while a call is on its way
/// ([enabled] false), and what the screen is.
HcPageBand holidayBand(
  BuildContext context, {
  String? title,
  String? about,
  bool enabled = true,
}) => HcPageBand(
  onBack: enabled ? () => leavePage(context, Routes.schedule) : null,
  title: title,
  about: about,
);

/// "Set a holiday": tap the first day away, then the last
/// (design/canvas/project/Holiday-dates). How many lessons fall in the dates
/// comes from the API's preview, read as soon as both days are picked.
class HolidayDatesScreen extends ConsumerStatefulWidget {
  const HolidayDatesScreen({super.key, this.from, this.to});

  /// Dates to open with (midnight UTC), picked as if the coach tapped them.
  final DateTime? from;
  final DateTime? to;

  @override
  ConsumerState<HolidayDatesScreen> createState() => _HolidayDatesScreenState();
}

class _HolidayDatesScreenState extends ConsumerState<HolidayDatesScreen> {
  /// The first day of the month shown; null is this month.
  DateTime? _month;

  @override
  void initState() {
    super.initState();
    final from = widget.from;
    final to = widget.to;
    if (from == null || to == null) return;
    _month = DateTime.utc(from.year, from.month);
    // A provider can't be changed while the screen is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final controller = ref.read(holidayControllerProvider.notifier);
      if (controller.pick(from)) controller.pick(to);
    });
  }

  @override
  Widget build(BuildContext context) {
    final today = sgDay(ref.watch(clockProvider)());
    final draft = ref.watch(holidayControllerProvider);
    leaveOnceSent(context, sent: draft.done != null);
    final controller = ref.read(holidayControllerProvider.notifier);
    final month = _month ?? DateTime.utc(today.year, today.month);
    final preview = draft.preview;
    return HcInnerPage(
      band: holidayBand(
        context,
        title: 'Set a holiday',
        about: 'Tap your first day away, then your last.',
      ),
      spacing: HiCoachShape.space16,
      footer: FilledButton(
        onPressed: preview?.hasValue == true && !preview!.isLoading
            ? () => context.push(Routes.holidayReview)
            : null,
        child: const Text('Continue'),
      ),
      children: [
        if (draft.from != null)
          HolidayRangePill(from: draft.from!, to: draft.to),
        DateRangeGrid(
          month: month,
          today: today,
          from: draft.from,
          to: draft.to,
          unavailable: controller.unavailable,
          onPick: controller.pick,
          onMonth: (delta) => setState(
            () => _month = DateTime.utc(month.year, month.month + delta),
          ),
        ),
        if (preview != null)
          _Status(
            preview: preview,
            onRetry: () =>
                controller.preview().then<void>((_) {}, onError: (Object _) {}),
          ),
      ],
    );
  }
}

/// The dates picked so far, ringed in Ink. Also on a student's holiday dates.
class HolidayRangePill extends StatelessWidget {
  const HolidayRangePill({super.key, required this.from, required this.to});

  final DateTime from;
  final DateTime? to;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final end = to;
    final days = end == null ? null : end.difference(from).inDays + 1;
    final large = HcLayout.largeTextOf(context);
    final dates = HcWholeWords(
      end == null ? SgFormat.day(from) : dayRange(from, end),
      style: HiCoachText.bodyStrong.copyWith(color: c.ink),
    );
    final count = days == null
        ? null
        : Text(
            '${large ? '' : '· '}${days == 1 ? '1 day' : '$days days'}',
            style: HiCoachText.label.copyWith(color: c.grey),
          );
    return Semantics(
      container: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: HiCoachShape.space16,
          vertical: 10,
        ),
        decoration: BoxDecoration(
          color: c.paper,
          border: Border.all(color: c.ink, width: 2),
          borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
        ),
        child: Row(
          spacing: HiCoachShape.space8,
          children: [
            ExcludeSemantics(
              child: Icon(
                Symbols.beach_access_rounded,
                size: 20,
                color: c.grey,
              ),
            ),
            // With large text the count goes under the dates, whose words had
            // room for two letters a line beside it.
            Flexible(
              child: large
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [dates, ?count],
                    )
                  : dates,
            ),
            if (!large) ?count,
          ],
        ),
      ),
    );
  }
}

/// How many lessons and classes fall in the dates, from the API's preview; or
/// that it is loading; or why it can't say, in the API's words.
class _Status extends StatelessWidget {
  const _Status({required this.preview, required this.onRetry});

  final AsyncValue<HolidayPreview> preview;
  final VoidCallback onRetry;

  static String _count(int lessons, int classes) => switch (lessons + classes) {
    0 => 'No lessons fall in these dates',
    1 => '${lessonsAndClasses(lessons, classes)} falls in these dates',
    _ => '${lessonsAndClasses(lessons, classes)} fall in these dates',
  };

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final value = preview.value;
    final Widget body;
    if (preview.isLoading) {
      body = const SizedBox.square(
        dimension: 20,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          semanticsLabel: 'Loading',
        ),
      );
    } else if (value != null) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          Text(
            _count(value.lessons.length, value.classes.length),
            style: HiCoachText.bodyStrong.copyWith(color: c.ink),
          ),
          if (value.lessons.isNotEmpty || value.classes.isNotEmpty)
            HcWholeWords(
              'You see each one before anything is cancelled.',
              style: HiCoachText.label.copyWith(color: c.grey),
            ),
        ],
      );
    } else {
      final error = preview.error;
      // The API refusing the dates themselves is not cured by asking again.
      final refused =
          error is ApiError && error.status >= 400 && error.status < 500;
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            error is ApiError ? error.message : "Couldn't check these dates.",
            style: HiCoachText.bodyStrong.copyWith(color: c.ink),
          ),
          if (!refused)
            TextButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      );
    }
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: HiCoachShape.space16,
          vertical: HiCoachShape.space12,
        ),
        decoration: BoxDecoration(
          color: c.paper,
          border: Border.all(color: c.line),
          borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: HiCoachShape.space12,
          children: [
            ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  Symbols.event_busy_rounded,
                  size: 20,
                  color: c.grey,
                ),
              ),
            ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}
