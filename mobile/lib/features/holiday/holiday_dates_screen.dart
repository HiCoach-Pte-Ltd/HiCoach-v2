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
import '../schedule/week_view.dart' show dayRange, sgDay;
import 'date_range_grid.dart';
import 'holiday_controller.dart';
import 'holiday_preview.dart';

/// The top of every holiday screen: Back and a grey "Holiday".
class HolidayHeader extends StatelessWidget {
  const HolidayHeader({super.key, this.enabled = true});

  /// False while a call is on its way: Back does nothing.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space8,
        HiCoachShape.space4,
        HiCoachShape.space8,
        0,
      ),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            child: IconButton(
              tooltip: 'Back',
              onPressed: !enabled
                  ? null
                  : () => context.canPop()
                        ? context.pop()
                        : context.go(Routes.schedule),
              icon: Icon(Symbols.chevron_left_rounded, color: c.ink),
            ),
          ),
          Expanded(
            child: Text(
              'Holiday',
              textAlign: TextAlign.center,
              style: HiCoachText.label.copyWith(color: c.grey),
            ),
          ),
          const SizedBox(width: 48),
        ],
      ),
    );
  }
}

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
    final c = context.colors;
    final today = sgDay(ref.watch(clockProvider)());
    final draft = ref.watch(holidayControllerProvider);
    final controller = ref.read(holidayControllerProvider.notifier);
    final month = _month ?? DateTime.utc(today.year, today.month);
    final preview = draft.preview;
    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        child: Column(
          children: [
            const HolidayHeader(),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  HiCoachShape.space20,
                  HiCoachShape.space8,
                  HiCoachShape.space20,
                  HiCoachShape.space16,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: HiCoachShape.space16,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: HiCoachShape.space4,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            'Set a holiday',
                            style: HiCoachText.title1.copyWith(color: c.ink),
                          ),
                        ),
                        Text(
                          'Tap your first day away, then your last.',
                          style: HiCoachText.label.copyWith(color: c.grey),
                        ),
                      ],
                    ),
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
                        () => _month = DateTime.utc(
                          month.year,
                          month.month + delta,
                        ),
                      ),
                    ),
                    if (preview != null)
                      _Status(
                        preview: preview,
                        onRetry: () => controller.preview().then<void>(
                          (_) {},
                          onError: (Object _) {},
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                HiCoachShape.space20,
                HiCoachShape.space8,
                HiCoachShape.space20,
                HiCoachShape.space16,
              ),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: preview?.hasValue == true && !preview!.isLoading
                      ? () => context.push(Routes.holidayReview)
                      : null,
                  child: const Text('Continue'),
                ),
              ),
            ),
          ],
        ),
      ),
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
            Flexible(
              child: Text(
                end == null ? SgFormat.day(from) : dayRange(from, end),
                style: HiCoachText.bodyStrong.copyWith(color: c.ink),
              ),
            ),
            if (days != null)
              Text(
                days == 1 ? '· 1 day' : '· $days days',
                style: HiCoachText.label.copyWith(color: c.grey),
              ),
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
        child: CircularProgressIndicator(strokeWidth: 2),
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
            Text(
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
          color: c.paper2,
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
