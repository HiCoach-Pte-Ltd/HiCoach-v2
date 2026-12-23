import 'dart:math' as math;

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
import '../../core/layout/wide_layout.dart';
import '../../core/offline/last_loaded.dart';
import '../../core/widgets/whole_text.dart';
import '../../core/widgets/last_updated_strip.dart';
import '../../core/widgets/new_lesson_button.dart';
import '../../core/widgets/segmented_control.dart';
import '../../core/widgets/tab_bar.dart';
import '../../core/widgets/settling.dart';
import '../../core/widgets/waiting.dart';
import 'day_view.dart';
import 'lesson_list_view.dart';
import 'requests_view.dart';
import 'schedule_controller.dart';
import 'week_view.dart';

enum _Show { requests, upcoming, completed, cancelled }

/// The coach's Schedule: Day or Week of upcoming lessons, the requests
/// waiting, and the Completed and Cancelled lists
/// (design/canvas/project/Schedule-week, Schedule-day and Requests).
class ScheduleScreen extends ConsumerStatefulWidget {
  const ScheduleScreen({super.key, this.showRequests = false});

  /// Open on Requests instead of the upcoming lessons.
  final bool showRequests;

  @override
  ConsumerState<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends ConsumerState<ScheduleScreen> {
  bool _dayView = false;
  late _Show _show = widget.showRequests ? _Show.requests : _Show.upcoming;

  /// The day Day view shows; null means today.
  DateTime? _picked;

  /// A tapped notice asks for Requests while this screen is already open.
  @override
  void didUpdateWidget(ScheduleScreen old) {
    super.didUpdateWidget(old);
    if (widget.showRequests && !old.showRequests) _show = _Show.requests;
  }

  void _pick(int index) {
    setState(() => _show = _Show.values[index]);
    // Leaves the address that asks for Requests, so the next notice that
    // asks for it is heard.
    if (widget.showRequests && _show != _Show.requests) {
      context.go(Routes.schedule);
    }
  }

  void _openDay(DateTime day) => setState(() {
    _picked = day;
    _dayView = true;
    _show = _Show.upcoming;
  });

  Future<void> _reload() async {
    try {
      switch (_show) {
        case _Show.requests:
          ref.invalidate(requestsProvider);
          await ref.read(requestsProvider.future);
        case _Show.upcoming:
          ref.invalidate(scheduleProvider);
          await ref.read(scheduleProvider.future);
        case _Show.completed:
          await _reloadList(LessonListKind.completed);
        case _Show.cancelled:
          await _reloadList(LessonListKind.cancelled);
      }
    } on Object {
      // The screen shows the failure (or keeps what it had).
    }
  }

  Future<void> _reloadList(LessonListKind kind) {
    ref.invalidate(lessonListProvider(kind));
    return ref.read(lessonListProvider(kind).future);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final today = sgDay(ref.watch(clockProvider)());
    final waiting = ref.watch(requestsWaitingProvider);
    final schedule = ref.watch(scheduleProvider);
    return Scaffold(
      backgroundColor: c.paper2,
      body: LayoutBuilder(
        builder: (context, box) => Column(
          children: [
            // With large text on a small phone the header alone could fill
            // the screen: it keeps to three fifths, which holds all of it at
            // the usual text size, and scrolls inside that.
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: box.maxHeight * 0.6),
              child: SingleChildScrollView(
                primary: false,
                child: _Header(
                  calendarLabel: schedule.value?.calendarLabel,
                  dayView: _dayView,
                  show: _show.index,
                  requestsWaiting: waiting,
                  onView: (day) => setState(() => _dayView = day),
                  onShow: _pick,
                ),
              ),
            ),
            if (_show == _Show.upcoming && schedule.value != null)
              if (ref.watch(scheduleOfflineSinceProvider) case final since?)
                LastUpdatedStrip(
                  savedAt: since,
                  now: ref.watch(clockProvider)(),
                ),
            Expanded(
              child: RefreshIndicator(
                color: c.emerald700,
                backgroundColor: c.paper,
                onRefresh: _reload,
                child: HcSettling(
                  shown: ref.watch(scheduleOfflineSinceProvider) != null,
                  child: _body(today),
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: HcTabBar(
        currentIndex: HcTabBar.scheduleIndex,
        requestsWaiting: waiting,
        unreadMessages: ref.watch(unreadMessagesProvider),
        onSelected: (i) => context.go(Routes.forTab(i)),
      ),
    );
  }

  Widget _body(DateTime today) {
    final body = _content(today);
    final weekGrid = _show == _Show.upcoming && !_dayView;
    // The computer's Week view lays out its own two columns.
    if (HcLayout.wideOf(context) && weekGrid) return body;
    // Elsewhere, on a tablet or a computer, everything reads at a column's
    // width instead of stretching.
    return _column(body);
  }

  Widget _content(DateTime today) {
    switch (_show) {
      case _Show.upcoming:
        return _Loaded(
          value: ref.watch(scheduleProvider),
          failure: "Couldn't load your schedule.",
          onRetry: () => ref.invalidate(scheduleProvider),
          builder: (data) => _dayView
              ? DayView(
                  data: data,
                  day: _picked ?? today,
                  today: today,
                  now: ref.watch(clockProvider)(),
                  onPickDay: (d) => setState(() => _picked = d),
                )
              : WeekView(data: data, today: today, onPickDay: _openDay),
        );
      case _Show.requests:
        return _Loaded(
          value: ref.watch(requestsProvider),
          failure: "Couldn't load your requests.",
          onRetry: () => ref.invalidate(requestsProvider),
          builder: (requests) => RequestsView(requests: requests),
        );
      case _Show.completed:
        return _list(LessonListKind.completed);
      case _Show.cancelled:
        return _list(LessonListKind.cancelled);
    }
  }

  Widget _list(LessonListKind kind) => _Loaded(
    value: ref.watch(lessonListProvider(kind)),
    failure: "Couldn't load your lessons.",
    onRetry: () => ref.invalidate(lessonListProvider(kind)),
    builder: (state) => LessonListView(
      kind: kind,
      state: state,
      now: ref.watch(clockProvider)(),
      onMore: () => ref.read(lessonListProvider(kind).notifier).loadMore(),
    ),
  );
}

/// Holds [child] to 720 wide, centred, on a screen wider than that.
Widget _column(Widget child) => Align(
  alignment: Alignment.topCenter,
  child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 720),
    child: child,
  ),
);

bool _isSignOut(Object? error) => error is ApiError && error.status == 401;

/// Shows [builder] once there is data; a spinner while loading (or while a 401
/// is being handled by the session); a message and Try again on a failure.
class _Loaded<T> extends StatelessWidget {
  const _Loaded({
    required this.value,
    required this.failure,
    required this.onRetry,
    required this.builder,
  });

  final AsyncValue<T> value;
  final String failure;
  final VoidCallback onRetry;
  final Widget Function(T data) builder;

  @override
  Widget build(BuildContext context) {
    final data = value.value;
    if (data != null) return builder(data);
    if (value.hasError && !_isSignOut(value.error)) {
      final c = context.colors;
      return LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: Padding(
              padding: const EdgeInsets.all(HiCoachShape.margin),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    failure,
                    textAlign: TextAlign.center,
                    style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                  ),
                  const SizedBox(height: HiCoachShape.space16),
                  OutlinedButton(
                    onPressed: onRetry,
                    child: const Text('Try again'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return const Center(child: HcWaiting());
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.calendarLabel,
    required this.dayView,
    required this.show,
    required this.requestsWaiting,
    required this.onView,
    required this.onShow,
  });

  /// The server's label for the calendar connected; null for none.
  final String? calendarLabel;
  final bool dayView;
  final int show;
  final int requestsWaiting;
  final ValueChanged<bool> onView;
  final ValueChanged<int> onShow;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // The screen's dark area (docs/brand.md, "One dark area per screen").
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        MediaQuery.paddingOf(context).top + HiCoachShape.space16,
        HiCoachShape.space20,
        HiCoachShape.space16,
      ),
      decoration: BoxDecoration(
        color: c.ink,
        borderRadius: const BorderRadius.vertical(
          bottom: Radius.circular(HiCoachShape.radiusLg),
        ),
      ),
      child: HcLayout.wideOf(context)
          ? _wide(context)
          : _column(
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: HiCoachShape.space12,
                children: [
                  // With large text Day and Week go under the title, which
                  // beside them had too little room for its words.
                  if (HcLayout.largeTextOf(context))
                    SizedBox(
                      width: double.infinity,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: HiCoachShape.space12,
                        children: [
                          _title(context),
                          SizedBox(width: 144, child: _views()),
                        ],
                      ),
                    )
                  else
                    Row(
                      children: [
                        Expanded(child: _title(context)),
                        const SizedBox(width: HiCoachShape.space12),
                        SizedBox(width: 144, child: _views()),
                      ],
                    ),
                  const NewLessonButton(tabIndex: HcTabBar.scheduleIndex),
                  HcSegmentedControl(
                    segments: [
                      HcSegment(
                        'Requests',
                        count: requestsWaiting > 0 ? requestsWaiting : null,
                      ),
                      const HcSegment('Upcoming'),
                      const HcSegment('Completed'),
                      const HcSegment('Cancelled'),
                    ],
                    selectedIndex: show,
                    onChanged: onShow,
                    onDark: true,
                  ),
                ],
              ),
            ),
    );
  }

  /// On a computer: the title, then both switches, on one line. Beside the
  /// menu on an upright 13-inch iPad the filters take half, or the title had
  /// no room for its words.
  Widget _wide(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          Expanded(child: _title(context)),
          const SizedBox(width: HiCoachShape.space16),
          SizedBox(
            width: math.min(480, constraints.maxWidth / 2),
            child: _filters(),
          ),
          const SizedBox(width: HiCoachShape.space12),
          SizedBox(width: 144, child: _views()),
        ],
      ),
    );
  }

  Widget _title(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        Semantics(
          header: true,
          child: HcWholeText(
            'Schedule',
            style: HiCoachText.title1.copyWith(color: c.paper),
          ),
        ),
        if (calendarLabel case final label?)
          Row(
            children: [
              Icon(
                Symbols.event_available_rounded,
                size: 16,
                color: c.emerald400,
              ),
              const SizedBox(width: HiCoachShape.space4),
              Flexible(
                child: Text(
                  label,
                  style: HiCoachText.caption.copyWith(color: c.greyOnDark),
                ),
              ),
            ],
          ),
      ],
    );
  }

  /// Day or Week, shown only on Upcoming: the other lists have no days to
  /// switch. Its space is kept so the header does not jump when the filter
  /// changes.
  Widget _views() {
    final upcoming = show == _Show.upcoming.index;
    return Visibility(
      visible: upcoming,
      maintainSize: true,
      maintainAnimation: true,
      maintainState: true,
      // Hidden, it is out of reach of Tab too.
      child: ExcludeFocus(
        excluding: !upcoming,
        child: HcSegmentedControl(
          segments: const [HcSegment('Day'), HcSegment('Week')],
          selectedIndex: dayView ? 0 : 1,
          onChanged: (i) => onView(i == 0),
          onDark: true,
        ),
      ),
    );
  }

  Widget _filters() => HcSegmentedControl(
    segments: [
      HcSegment(
        'Requests',
        count: requestsWaiting > 0 ? requestsWaiting : null,
      ),
      const HcSegment('Upcoming'),
      const HcSegment('Completed'),
      const HcSegment('Cancelled'),
    ],
    selectedIndex: show,
    onChanged: onShow,
    onDark: true,
  );
}
