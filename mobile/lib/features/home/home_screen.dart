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
import '../../core/format/sg_format.dart';
import '../../core/models/line_names.dart';
import '../../core/widgets/whole_text.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/class_card.dart';
import '../../core/widgets/empty_state_card.dart';
import '../../core/widgets/focus_ring.dart';
import '../../core/widgets/ink_band.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/lesson_card.dart';
import '../../core/widgets/new_lesson_button.dart';
import '../../core/widgets/page_list.dart';
import '../../core/widgets/page_top.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/label_and_value.dart';
import '../../core/widgets/tab_bar.dart';
import '../../core/models/class_card.dart';
import '../../core/models/day_item.dart';
import '../../core/models/lesson_card.dart';
import '../../core/offline/last_loaded.dart';
import '../../core/widgets/last_updated_strip.dart';
import '../../core/widgets/settling.dart';
import '../../core/widgets/told.dart';
import '../../core/widgets/waiting.dart';
import '../notices/notice_bell.dart';
import '../rain/rain.dart';
import '../schedule/requests_view.dart';
import '../schedule/schedule_controller.dart';
import '../schedule/schedule_models.dart';
import '../setup/setup_controller.dart';
import '../setup/setup_models.dart';
import '../setup/setup_steps_card.dart';
import 'earnings_trend.dart';
import 'home_controller.dart';
import 'home_summary.dart';
import 'ranked_avatar.dart';

const _weekdayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
const _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// "Morning" before 12:00, "Afternoon" before 18:00, else "Evening", by the
/// Singapore hour of [now] (any instant).
String homeGreeting(DateTime now) {
  final hour = SgFormat.toSingapore(now).hour;
  if (hour < 12) return 'Morning';
  if (hour < 18) return 'Afternoon';
  return 'Evening';
}

/// "Saturday 12 December" for a date (or Singapore wall-clock time) read as
/// is, with no zone shift.
String _longDate(DateTime d) =>
    '${_weekdayNames[d.weekday - 1]} ${d.day} ${_monthNames[d.month - 1]}';

/// The coach's Home: the requests waiting, today's lessons, money coming in,
/// and how the month is going (design/canvas/project/Home.dc.html).
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final now = ref.watch(clockProvider)();
    final state = ref.watch(homeControllerProvider);
    final summary = state.value;
    final offlineSince = ref.watch(homeOfflineSinceProvider);
    final lastUpdated = offlineSince != null && summary != null
        ? LastUpdatedStrip(savedAt: offlineSince, now: now)
        : null;

    final shown = (
      offlineSince == null,
      ref.watch(requestsWaitingProvider) > 0 &&
          ref.watch(requestsProvider).hasValue,
    );

    Future<void> reload() async {
      try {
        ref
          ..invalidate(homeControllerProvider)
          ..invalidate(requestsProvider)
          ..invalidate(earningsTrendProvider);
        await ref.read(homeControllerProvider.future);
      } on Object {
        // The screen shows the failure (or keeps what it had).
      }
    }

    // On a computer (docs/requirements.md, "Coach in the browser"): today's
    // lessons and the month's money side by side, under a plain greeting.
    if (HcLayout.wideOf(context)) {
      return Scaffold(
        backgroundColor: c.paper2,
        body: Column(
          children: [
            ?lastUpdated,
            Expanded(
              child: RefreshIndicator(
                color: c.emerald700,
                backgroundColor: c.paper,
                onRefresh: reload,
                child: HcSettling(
                  shown: shown,
                  child: _WideHome(
                    summary: summary,
                    now: now,
                    failed:
                        summary == null &&
                        state.hasError &&
                        !_isSignOut(state.error),
                    onRetry: () => ref.invalidate(homeControllerProvider),
                  ),
                ),
              ),
            ),
          ],
        ),
        bottomNavigationBar: const SizedBox.shrink(),
      );
    }

    final Widget body;
    if (summary != null) {
      body = _HomeBody(summary: summary, now: now);
    } else if (state.hasError && !_isSignOut(state.error)) {
      body = _LoadFailed(onRetry: () => ref.invalidate(homeControllerProvider));
    } else {
      // Loading, or a 401 that the session is already acting on.
      body = const Center(child: HcWaiting());
    }

    return Scaffold(
      backgroundColor: c.paper2,
      body: HcPageTop(
        top: Column(
          children: [
            _Header(
              summary: summary,
              now: now,
              joined: summary != null && _MoneyBand.shows(summary),
            ),
            ?lastUpdated,
          ],
        ),
        page: RefreshIndicator(
          color: c.emerald700,
          backgroundColor: c.paper,
          onRefresh: reload,
          child: HcSettling(shown: shown, child: body),
        ),
      ),
      bottomNavigationBar: HcTabBar(
        currentIndex: 0,
        requestsWaiting: ref.watch(requestsWaitingProvider),
        unreadMessages: ref.watch(unreadMessagesProvider),
        onSelected: (i) => context.go(Routes.forTab(i)),
      ),
    );
  }
}

bool _isSignOut(Object? error) => error is ApiError && error.status == 401;

class _Header extends StatelessWidget {
  const _Header({
    required this.summary,
    required this.now,
    required this.joined,
  });

  final HomeSummary? summary;
  final DateTime now;

  /// The money band carries on below it, so the bottom is square and the
  /// band rounds off the dark area instead.
  final bool joined;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = summary;
    // "Sat 12 Dec", as every other date: beside the bell and Invite the whole
    // words broke over two lines on a phone.
    final date = SgFormat.day(s?.date ?? SgFormat.toSingapore(now));
    final greeting = homeGreeting(now);
    final profile = Tooltip(
      message: 'Your profile and settings',
      child: Semantics(
        button: true,
        child: HcFocusRing(
          radius: BorderRadius.circular(HiCoachShape.radiusPill),
          onDark: true,
          child: InkResponse(
            key: const ValueKey('home-profile'),
            onTap: () => context.push(Routes.settings),
            radius: 26,
            child: SizedBox.square(
              dimension: 48,
              child: Center(
                child: HcAvatar(
                  name: s?.firstName,
                  photoUrl: s?.photoUrl,
                  onDark: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(date, style: HiCoachText.caption.copyWith(color: c.greyOnDark)),
        Semantics(
          header: true,
          child: HcWholeWords(
            s == null ? greeting : '$greeting, ${s.firstName}',
            style: HiCoachText.title2.copyWith(color: c.paper),
          ),
        ),
      ],
    );
    const bell = NoticeBell(route: Routes.notices);
    // With large text the greeting would be squeezed to a word a line
    // between the photo and the bell, so it goes under them, and Invite goes
    // under New lesson.
    final large = HcLayout.largeTextOf(context);
    return HcInkBand(
      padding: const EdgeInsets.symmetric(
        horizontal: HiCoachShape.space20,
        vertical: HiCoachShape.space16,
      ),
      joined: joined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space12,
        children: [
          if (large) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [profile, bell],
            ),
            words,
            const NewLessonButton(tabIndex: 0),
            const _InviteButton(),
          ] else ...[
            Row(
              children: [
                profile,
                const SizedBox(width: HiCoachShape.space8),
                Expanded(child: words),
                const SizedBox(width: HiCoachShape.space4),
                bell,
              ],
            ),
            const Row(
              spacing: HiCoachShape.space8,
              children: [
                Expanded(child: NewLessonButton(tabIndex: 0)),
                _InviteButton(),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// "Invite" beside New lesson, quiet so that New lesson is the main button.
class _InviteButton extends StatelessWidget {
  const _InviteButton();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return OutlinedButton.icon(
      onPressed: () => context.go(Routes.inviteFrom(0)),
      style: ButtonStyle(
        backgroundColor: WidgetStatePropertyAll(c.ink2),
        foregroundColor: WidgetStatePropertyAll(c.paper),
        side: hcButtonSide(c, rest: BorderSide(color: c.grey2), onDark: true),
      ),
      icon: const Icon(Symbols.person_add_rounded, size: 20),
      label: const Text('Invite'),
    );
  }
}

class _LoadFailed extends StatelessWidget {
  const _LoadFailed({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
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
                HcTold(
                  child: Text(
                    "Couldn't load your day.",
                    textAlign: TextAlign.center,
                    style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                  ),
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
}

class _HomeBody extends StatelessWidget {
  const _HomeBody({required this.summary, required this.now});

  final HomeSummary summary;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final neverEarned = s.earnedCents == null;
    return HcPageList(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      children: [
        if (_MoneyBand.shows(s)) _MoneyBand(summary: s, now: now),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            HiCoachShape.space20,
            HiCoachShape.space20,
            HiCoachShape.space20,
            HiCoachShape.space20,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!s.setup.complete) _SetupCard(progress: s.setup),
              const _Requests(),
              _Today(
                lessons: s.lessons,
                groupClasses: s.groupClasses,
                nextLesson: s.nextLesson,
                nextClass: s.nextClass,
                now: now,
                setup: s.setup,
              ),
              if (neverEarned) ...[
                const SizedBox(height: HiCoachShape.space20),
                _FirstMoney(summary: s),
              ],
              if (s.students != null) ...[
                const SizedBox(height: HiCoachShape.space24),
                _StudentsCard(students: s.students!),
              ],
              if (!neverEarned) ...[
                const SizedBox(height: HiCoachShape.space24),
                const _TrendSection(),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Home on a computer: the greeting, then today's lessons on the left and the
/// month's money, with "Your students" under it, on the right. Invite is in
/// the side menu.
class _WideHome extends StatelessWidget {
  const _WideHome({
    required this.summary,
    required this.now,
    required this.failed,
    required this.onRetry,
  });

  final HomeSummary? summary;
  final DateTime now;
  final bool failed;
  final VoidCallback onRetry;

  static const maxWidth = 1120.0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = summary;
    final date = s != null
        ? _longDate(s.date)
        : _longDate(SgFormat.toSingapore(now));
    final greeting = homeGreeting(now);
    final Widget content;
    // Side by side when there is room (not while squeezed beside the menu at
    // a phone's width, as during a change of screen).
    final twoColumns = MediaQuery.sizeOf(context).width >= 860;
    if (s != null && !twoColumns) {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_MoneyBand.shows(s)) ...[
            _MoneyBand(summary: s, now: now, card: true),
            const SizedBox(height: HiCoachShape.space24),
          ],
          if (!s.setup.complete) _SetupCard(progress: s.setup),
          const _Requests(),
          _Today(
            lessons: s.lessons,
            groupClasses: s.groupClasses,
            nextLesson: s.nextLesson,
            nextClass: s.nextClass,
            now: now,
            setup: s.setup,
          ),
          if (s.students != null) ...[
            const SizedBox(height: HiCoachShape.space24),
            _StudentsCard(students: s.students!),
          ],
          if (s.earnedCents != null) ...[
            const SizedBox(height: HiCoachShape.space24),
            const _TrendSection(),
          ],
        ],
      );
    } else if (s != null) {
      // Each column is its own Tab group, so Tab finishes the day on the left
      // before the money on the right instead of zigzagging between them.
      content = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 13,
            child: FocusTraversalGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!s.setup.complete) _SetupCard(progress: s.setup),
                  const _Requests(),
                  _Today(
                    lessons: s.lessons,
                    groupClasses: s.groupClasses,
                    nextLesson: s.nextLesson,
                    nextClass: s.nextClass,
                    now: now,
                    setup: s.setup,
                  ),
                  if (s.earnedCents == null) ...[
                    const SizedBox(height: HiCoachShape.space24),
                    _FirstMoney(summary: s),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: HiCoachShape.space24),
          Expanded(
            flex: 10,
            child: FocusTraversalGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_MoneyBand.shows(s))
                    _MoneyBand(summary: s, now: now, card: true),
                  if (_MoneyBand.shows(s) && s.students != null)
                    const SizedBox(height: HiCoachShape.space24),
                  if (s.students != null) _StudentsCard(students: s.students!),
                  if (s.earnedCents != null) ...[
                    if (_MoneyBand.shows(s) || s.students != null)
                      const SizedBox(height: HiCoachShape.space24),
                    const _TrendSection(),
                  ],
                ],
              ),
            ),
          ),
        ],
      );
    } else if (failed) {
      content = Padding(
        padding: const EdgeInsets.only(top: HiCoachShape.space40),
        child: Center(
          child: Column(
            children: [
              HcTold(
                child: Text(
                  "Couldn't load your day.",
                  style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                ),
              ),
              const SizedBox(height: HiCoachShape.space16),
              OutlinedButton(
                onPressed: onRetry,
                child: const Text('Try again'),
              ),
            ],
          ),
        ),
      );
    } else {
      content = Padding(
        padding: const EdgeInsets.only(top: HiCoachShape.space40),
        child: const Center(child: HcWaiting()),
      );
    }
    return HcPageList(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(HiCoachShape.space32),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: maxWidth),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            date,
                            style: HiCoachText.label.copyWith(color: c.grey),
                          ),
                          Semantics(
                            header: true,
                            child: Text(
                              s == null
                                  ? greeting
                                  : '$greeting, ${s.firstName}',
                              style: HiCoachText.title1.copyWith(color: c.ink),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const NoticeBell(route: Routes.notices, onDark: false),
                  ],
                ),
                const SizedBox(height: HiCoachShape.space24),
                content,
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The requests waiting for the coach, at the top of Home's day
/// (docs/requirements.md, Coach Home, 8 Dec 2026): one row with how many wait
/// and who asked, so the day stays in view. Tapping it opens the oldest two
/// with Accept and Decline, as on Requests, and the rest a tap away. Nothing
/// shows when none wait.
class _Requests extends ConsumerStatefulWidget {
  const _Requests();

  static const shown = 2;

  @override
  ConsumerState<_Requests> createState() => _RequestsState();
}

class _RequestsState extends ConsumerState<_Requests> {
  /// Closed until the coach opens it.
  bool _open = false;

  /// "James Wu", "James Wu and Sarah Koh", "James Wu, Sarah Koh and 2 more".
  static String _names(List<CoachRequest> requests) {
    final names = [for (final r in requests) r.learnerName];
    return switch (names.length) {
      1 => names.first,
      2 => '${names[0]} and ${names[1]}',
      _ => '${names[0]}, ${names[1]} and ${names.length - 2} more',
    };
  }

  @override
  Widget build(BuildContext context) {
    const shown = _Requests.shown;
    final c = context.colors;
    if (ref.watch(requestsWaitingProvider) == 0) return const SizedBox.shrink();
    final state = ref.watch(requestsProvider);
    final requests = state.value;
    if (requests == null && state.hasError) {
      return Padding(
        padding: const EdgeInsets.only(bottom: HiCoachShape.space24),
        child: Row(
          children: [
            Expanded(
              child: HcTold(
                child: Text(
                  "Couldn't load your requests.",
                  style: HiCoachText.label.copyWith(color: c.danger),
                ),
              ),
            ),
            TextButton(
              onPressed: () => ref.invalidate(requestsProvider),
              child: const Text('Try again'),
            ),
          ],
        ),
      );
    }
    if (requests == null || requests.isEmpty) return const SizedBox.shrink();
    final count = requests.length;
    final title = count == 1 ? 'Request waiting' : 'Requests waiting';
    final names = _names(requests);
    return Padding(
      padding: const EdgeInsets.only(bottom: HiCoachShape.space24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HcTapSemantics(
            button: true,
            expanded: _open,
            label: '$count ${title.toLowerCase()}, $names',
            excludeSemantics: true,
            onTap: () => setState(() => _open = !_open),
            child: HcPressable(
              radius: BorderRadius.circular(HiCoachShape.radiusLg),
              onTap: () => setState(() => _open = !_open),
              builder: (context, pressed) => Container(
                key: const ValueKey('home-requests-row'),
                constraints: const BoxConstraints(minHeight: 64),
                padding: const EdgeInsets.symmetric(
                  horizontal: HiCoachShape.space16,
                  vertical: HiCoachShape.space12,
                ),
                decoration: BoxDecoration(
                  color: pressed ? c.emerald100 : c.emerald50,
                  border: Border.all(color: c.emerald100),
                  borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
                ),
                child: Row(
                  children: [
                    Container(
                      key: const ValueKey('home-requests-count'),
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: HiCoachShape.space8,
                      ),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: c.emerald700,
                        borderRadius: BorderRadius.circular(
                          HiCoachShape.radiusPill,
                        ),
                      ),
                      child: Text(
                        '$count',
                        style: HiCoachText.badge.copyWith(
                          color: c.paper,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    const SizedBox(width: HiCoachShape.space12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          HcWholeWords(
                            title,
                            style: HiCoachText.bodyStrong.copyWith(
                              color: c.ink,
                            ),
                          ),
                          if (!_open) ...[
                            const SizedBox(height: 2),
                            Text(
                              names,
                              style: HiCoachText.label.copyWith(
                                color: c.emerald800,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: HiCoachShape.space8),
                    Icon(
                      _open
                          ? Symbols.keyboard_arrow_up_rounded
                          : Symbols.keyboard_arrow_down_rounded,
                      size: 24,
                      color: c.emerald800,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_open) ...[
            const SizedBox(height: HiCoachShape.space12),
            RequestCardList(requests: requests, limit: shown),
            if (count > shown)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => context.go(Routes.scheduleRequests),
                  child: Text('See all $count requests'),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// The line under the top place: how far ahead it is of the next student,
/// or that the top spot is shared; null with one student.
String? _leaderNote(List<TopStudent> top, List<int> places) {
  if (top.length < 2) return null;
  if (places[1] == 1) return 'Tied for the top spot';
  final next = firstNameOf(top[1].name);
  final gap = SgFormat.money(top[0].earnedCents - top[1].earnedCents);
  return '$gap ahead of $next';
}

/// "Your students" on Home (docs/requirements.md, "Coach Home, lesson cards
/// and earnings data, 8 Dec 2026"): the month's top students as a
/// leaderboard, each bar drawn against the first, then the lines the coach
/// can act on.
class _StudentsCard extends StatelessWidget {
  const _StudentsCard({required this.students});

  final HomeStudents students;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final top = students.top;
    final most = top.isEmpty ? 0 : top.first.earnedCents;
    final places = _places(top);
    final lines = students.lines;
    return _Section(
      title: 'Your students',
      child: HcPressable(
        key: const ValueKey('home-students'),
        radius: BorderRadius.circular(HiCoachShape.radiusLg),
        onTap: () => context.go(Routes.earningsStudents),
        tapInBuilder: true,
        // Each line where it stands; the last one carries the tap.
        builder: (context, pressed) => Semantics(
          explicitChildNodes: true,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(HiCoachShape.space16),
            decoration: BoxDecoration(
              color: c.paper,
              border: Border.all(color: pressed ? c.emerald600 : c.line),
              borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (top.isNotEmpty) ...[
                  Row(
                    children: [
                      ExcludeSemantics(
                        child: Icon(
                          Symbols.emoji_events_rounded,
                          size: 18,
                          color: c.emerald700,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: HcWholeWords(
                          students.heading,
                          style: HiCoachText.labelStrong.copyWith(
                            color: c.grey,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: HiCoachShape.space4),
                  for (var i = 0; i < top.length; i++) ...[
                    const SizedBox(height: HiCoachShape.space4),
                    _StudentBar(
                      rank: i + 1,
                      place: places[i],
                      joint: places.where((p) => p == places[i]).length > 1,
                      student: top[i],
                      share: most > 0 ? top[i].earnedCents / most : 0.0,
                      note: i == 0 ? _leaderNote(top, places) : null,
                    ),
                  ],
                  if (lines.isNotEmpty) ...[
                    const SizedBox(height: HiCoachShape.space16),
                    Divider(color: c.line, height: 1),
                    const SizedBox(height: HiCoachShape.space12),
                  ],
                ],
                for (var i = 0; i < lines.length; i++) ...[
                  if (i > 0) const SizedBox(height: HiCoachShape.space8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 7),
                        child: Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: c.gold,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                      const SizedBox(width: HiCoachShape.space8),
                      Expanded(
                        child: Text(
                          lines[i],
                          style: HiCoachText.label.copyWith(color: c.ink),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: HiCoachShape.space16),
                HcTapSemantics(
                  inBuilder: true,
                  button: true,
                  onTap: () => context.go(Routes.earningsStudents),
                  child: _SeeMore('See all rankings', color: c.emerald700),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The words at the end of a card that opens "Earnings"; the whole card is
/// the button.
class _SeeMore extends StatelessWidget {
  const _SeeMore(this.text, {required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Flexible(
        child: Text(
          text,
          style: HiCoachText.labelStrong.copyWith(color: color),
        ),
      ),
      ExcludeSemantics(
        child: Icon(Symbols.chevron_right_rounded, size: 18, color: color),
      ),
    ],
  );
}

/// The place a student holds: students with the same amount share it, and
/// the next one counts everyone above ("1st, 1st, 3rd").
List<int> _places(List<TopStudent> top) {
  final places = <int>[];
  for (var i = 0; i < top.length; i++) {
    final tied = i > 0 && top[i].earnedCents == top[i - 1].earnedCents;
    places.add(tied ? places[i - 1] : i + 1);
  }
  return places;
}

String _ordinal(int place) => switch (place) {
  1 => '1st',
  2 => '2nd',
  3 => '3rd',
  _ => '${place}th',
};

/// One row of the leaderboard: the student's initial wearing the crown of
/// the row (gold, silver, bronze, then iron circlets), the name and
/// amount, and a bar as long as the student's share of the first student's
/// amount. The top place sits on an Emerald 50 row with a line saying how far
/// ahead it is; the bar grows in once, unless motion is turned off.
class _StudentBar extends StatelessWidget {
  const _StudentBar({
    required this.rank,
    required this.place,
    required this.joint,
    required this.student,
    required this.share,
    required this.note,
  });

  /// 1 to 5: the row's position, which keys its bar and picks its crown.
  final int rank;

  /// The place shown: tied students share one.
  final int place;

  /// Another student has the same place.
  final bool joint;
  final TopStudent student;

  /// 0 to 1: this student's amount over the first student's.
  final double share;

  /// Under the name of the top place: "S$76.28 ahead of Priya", "Tied for
  /// the top spot"; null on the other rows.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final amount = SgFormat.money(student.earnedCents);
    // The first row alone, as its crown, also when two students tie for it.
    final top = rank == 1;
    final placeWords = joint ? 'Joint ${_ordinal(place)}' : _ordinal(place);
    final large = HcLayout.crowdedOf(context);
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      container: true,
      label: [
        placeWords,
        student.name,
        ?student.note,
        amount,
        ?note,
      ].join(', '),
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: HiCoachShape.space8,
          vertical: HiCoachShape.space8,
        ),
        decoration: BoxDecoration(
          color: top ? c.emerald50 : null,
          borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            RankedAvatar(
              key: ValueKey('student-crown-$rank'),
              name: student.name,
              rank: rank,
            ),
            const SizedBox(width: HiCoachShape.space12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // With large text the amount goes under the name, which was
                  // cut to a letter or two beside it.
                  HcLabelAndValue(
                    label: HcWholeWords(
                      student.name,
                      maxLines: large ? null : 2,
                      style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                    ),
                    value: HcWholeWords(
                      amount,
                      style: (top ? HiCoachText.bodyStrong : HiCoachText.label)
                          .copyWith(color: c.ink),
                    ),
                  ),
                  if (student.note != null)
                    Text(
                      student.note!,
                      style: HiCoachText.caption.copyWith(color: c.grey),
                    ),
                  if (note != null)
                    Text(
                      note!,
                      style: HiCoachText.caption.copyWith(
                        color: c.emerald800,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(
                      HiCoachShape.radiusPill,
                    ),
                    child: Container(
                      height: 8,
                      color: top ? c.emerald100 : c.paper2,
                      alignment: Alignment.centerLeft,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: share.clamp(0.0, 1.0)),
                        duration: still
                            ? Duration.zero
                            : const Duration(milliseconds: 700),
                        curve: Curves.easeOutCubic,
                        builder: (context, width, _) => FractionallySizedBox(
                          key: ValueKey('student-bar-fill-$rank'),
                          widthFactor: width,
                          child: Container(
                            decoration: BoxDecoration(
                              color: top ? c.emerald500 : c.emerald400,
                              borderRadius: BorderRadius.circular(
                                HiCoachShape.radiusPill,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Money coming in", until the coach has earned something: what this month's
/// booked lessons would pay, or "Invite a student" while there is none.
class _FirstMoney extends StatelessWidget {
  const _FirstMoney({required this.summary});

  final HomeSummary summary;

  @override
  Widget build(BuildContext context) {
    final booked = summary.bookedCents;
    return _Section(
      title: 'Money coming in',
      child: booked > 0
          ? HcEmptyStateCard(
              row: true,
              title: '${SgFormat.money(booked)} expected',
              text: 'From booked lessons in ${summary.monthName}.',
              actionLabel: 'Earnings',
              onAction: () => context.go(Routes.earnings),
            )
          : HcEmptyStateCard(
              row: true,
              title: 'Invite a student',
              text: 'Money from lessons shows here.',
              actionLabel: 'Invite',
              onAction: () => context.go(Routes.inviteFrom(0)),
            ),
    );
  }
}

/// "Your earnings": the trend graph, under "Your students" so the students
/// and rankings come first (docs/requirements.md, 8 Dec 2026).
class _TrendSection extends StatelessWidget {
  const _TrendSection();

  @override
  Widget build(BuildContext context) =>
      const _Section(title: 'Your earnings', child: EarningsTrendCard());
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      HcSectionLabel(title),
      const SizedBox(height: HiCoachShape.space8),
      child,
    ],
  );
}

/// "Get set up" on Home while the set-up path isn't complete (design
/// Home-new-coach): the count, the bar and the next step to tap.
class _SetupCard extends ConsumerWidget {
  const _SetupCard({required this.progress});

  final SetupProgress progress;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.only(bottom: HiCoachShape.space20),
    child: SetupStepsCard(
      progress: progress,
      nextOnly: true,
      next: progress.nextAfter(ref.watch(skippedStepsProvider)),
      onSkipped: ref.read(skippedStepsProvider.notifier).add,
    ),
  );
}

class _Today extends ConsumerWidget {
  const _Today({
    required this.lessons,
    required this.groupClasses,
    required this.nextLesson,
    required this.nextClass,
    required this.now,
    required this.setup,
  });

  final List<LessonCard> lessons;
  final List<ClassCard> groupClasses;
  final LessonCard? nextLesson;

  /// A class on a later day that comes before [nextLesson].
  final ClassCard? nextClass;
  final DateTime now;

  /// [SetupProgress.toBook] is what is missing before students can book:
  /// weekly hours, a rate or a sport. Null once they can.
  final SetupProgress setup;

  /// Whether [day], from [SgFormat.toSingapore], is the day after [now].
  bool _isTomorrow(DateTime day) {
    final tomorrow = SgFormat.toSingapore(now).add(const Duration(days: 1));
    return day.year == tomorrow.year &&
        day.month == tomorrow.month &&
        day.day == tomorrow.day;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final nextLesson = this.nextLesson;
    final nextClass = this.nextClass;
    // What is over goes below what is on or still to come, so on a full day the
    // lesson being taught is at the top.
    final day = DayItem.sorted(lessons, groupClasses);
    final ahead = day.where((i) => i.endsAt.isAfter(now)).toList();
    final items = [...ahead, ...day.where((i) => !i.endsAt.isAfter(now))];
    final nextIndex = DayItem.nextIndex(items, now);
    final count = lessonsAndClasses(lessons.length, groupClasses.length);
    final later = nextClass?.startsAt ?? nextLesson?.startsAt;
    // A free day shows the next lesson or class under its own day, never
    // under "Today" (Joshua, 12 Dec 2026): "Tomorrow" with its date in small
    // type beside it, else the date ("Mon 14 Dec").
    final showsLater = items.isEmpty && later != null;
    final toBook = setup.toBook;
    // The set-up card above already asks for the same step.
    if (items.isEmpty &&
        !showsLater &&
        toBook != null &&
        toBook.step == setup.nextAfter(ref.watch(skippedStepsProvider))?.key) {
      return const SizedBox.shrink();
    }
    final laterDay = showsLater ? SgFormat.toSingapore(later) : null;
    final tomorrow = laterDay != null && _isTomorrow(laterDay);
    final heading = switch (laterDay) {
      null => 'Today',
      final day => tomorrow ? 'Tomorrow' : SgFormat.day(day),
    };
    // A card below shows a forecast or a rain check: its sources are named.
    final showsRain = items.isEmpty
        ? (nextClass != null ? nextClass.rain : nextLesson?.rain) != null
        : lessons.any((l) => l.rain != null) ||
              groupClasses.any((g) => g.rain != null);
    final head = [
      HcSectionLabel(heading),
      if (tomorrow)
        Text(
          SgFormat.day(laterDay),
          style: HiCoachText.caption.copyWith(color: c.grey),
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HcLabelAndValue(
          oneStop: false,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          label: HcLayout.largeTextOf(context)
              ? Wrap(spacing: HiCoachShape.space8, children: head)
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  spacing: HiCoachShape.space8,
                  children: head,
                ),
          value: count == null
              ? const SizedBox.shrink()
              : Text(count, style: HiCoachText.caption.copyWith(color: c.grey)),
        ),
        const SizedBox(height: HiCoachShape.space8),
        if (showsLater) ...[
          if (nextClass != null)
            HcClassCard(
              groupClass: nextClass,
              next: true,
              onTap: () => context.push(Routes.groupClass(nextClass.id)),
            )
          else if (nextLesson != null)
            HcLessonCard(
              lesson: nextLesson,
              next: true,
              onTap: () => context.push(Routes.lesson(nextLesson.id)),
              onAskAboutRain: () => askAboutRain(context, nextLesson),
              onOfferPackage: switch (nextLesson.credit?.offer) {
                final offer? => () => context.push(
                  Routes.packageSendTo(offer.learnerId, offer.payerId),
                ),
                null => null,
              },
            ),
        ] else if (toBook != null && items.isEmpty)
          HcEmptyStateCard(
            title: toBook.title,
            text: '',
            actionLabel: setupStepAction(toBook.step),
            onAction: () => openSetupStep(
              context,
              toBook.step,
              onSkipped: ref.read(skippedStepsProvider.notifier).add,
            ),
          )
        else if (items.isEmpty)
          HcEmptyStateCard(
            title: 'Fill your week',
            text:
                'Send a lesson link on WhatsApp. Your student accepts and '
                'pays in HiCoach.',
            actionLabel: 'Send a lesson link',
            onAction: () => context.go(Routes.lessonLinkFrom(0)),
          )
        else
          for (final (i, item) in items.indexed) ...[
            if (i > 0 && i == ahead.length) ...[
              const SizedBox(height: HiCoachShape.space20),
              const HcSectionLabel('Earlier today'),
            ],
            if (i > 0) const SizedBox(height: HiCoachShape.space8),
            if (item.lesson case final lesson?)
              HcLessonCard(
                lesson: lesson,
                next: i == nextIndex,
                underWay: items[i].startedBy(now),
                onTap: () => context.push(Routes.lesson(lesson.id)),
                onAskAboutRain: () => askAboutRain(context, lesson),
                onOfferPackage: switch (lesson.credit?.offer) {
                  final offer? => () => context.push(
                    Routes.packageSendTo(offer.learnerId, offer.payerId),
                  ),
                  null => null,
                },
              )
            else if (item.groupClass case final groupClass?)
              HcClassCard(
                groupClass: groupClass,
                next: i == nextIndex,
                underWay: items[i].startedBy(now),
                over: !groupClass.endsAt.isAfter(now),
                onTap: () => context.push(Routes.groupClass(groupClass.id)),
              ),
          ],
        if (showsRain) const RainCredit(),
      ],
    );
  }
}

/// The month's money on Ink, carrying on from the header (docs/brand.md,
/// "One dark area per screen"): month to date in big Emerald 400 numbers, the
/// wallet, how the month compares with the best one, and when to withdraw.
class _MoneyBand extends StatelessWidget {
  const _MoneyBand({
    required this.summary,
    required this.now,
    this.card = false,
  });

  final HomeSummary summary;
  final DateTime now;

  /// A card of its own (on a computer) rather than the header's lower half.
  final bool card;

  /// Shown once the coach has earned something or has money in the wallet;
  /// before that, Home shows "Invite a student" instead.
  static bool shows(HomeSummary s) =>
      s.earnedCents != null || s.walletCents != 0 || s.pendingCents != 0;

  /// "S$76.12 pending" under the wallet, so Home's figure reads as the
  /// Wallet tab's available amount; null with nothing pending.
  String? get _pendingLine => summary.pendingCents != 0
      ? '${SgFormat.signedMoney(summary.pendingCents)} pending'
      : null;

  /// The Wallet's words, "Withdraw by Sat 19 Dec, 11:59 pm to be paid on Sun
  /// 20 Dec.", with "11:59 pm tonight" when it is today.
  String get _withdrawLine {
    final by = SgFormat.toSingapore(summary.withdrawBy);
    final today = SgFormat.toSingapore(now);
    final tonight =
        by.year == today.year && by.month == today.month && by.day == today.day;
    final when = tonight
        ? '${SgFormat.time(by)} tonight'
        : '${SgFormat.day(by)}, ${SgFormat.time(by)}';
    return 'Withdraw by $when to be paid on ${SgFormat.day(summary.paidOn)}.';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final earned = summary.earnedCents;
    final best = summary.bestMonthCents;
    final showMonth = earned != null && earned >= 0 && best != null && best > 0;
    final since = summary.bestSinceMoving ? ' in the new app' : '';
    final wallet = SgFormat.signedMoney(summary.walletCents);
    final large = HcLayout.largeTextOf(context);
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        card ? HiCoachShape.space20 : HiCoachShape.space4,
        HiCoachShape.space20,
        HiCoachShape.space20,
      ),
      decoration: BoxDecoration(
        color: c.ink,
        borderRadius: card
            ? BorderRadius.circular(HiCoachShape.radiusLg)
            : const BorderRadius.vertical(
                bottom: Radius.circular(HiCoachShape.radiusLg),
              ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // With something earned, the month opens "Earnings".
          if (earned == null)
            _Figure(
              label: 'Wallet',
              amount: wallet,
              big: true,
              caption: _pendingLine,
            )
          else
            Semantics(
              button: true,
              child: HcPressable(
                key: const ValueKey('home-earnings'),
                onDark: true,
                radius: BorderRadius.circular(HiCoachShape.radiusSm),
                onTap: () => context.go(Routes.earnings),
                builder: (context, pressed) => Opacity(
                  opacity: pressed ? 0.7 : 1,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // With large text the wallet goes under the month,
                      // which no longer leaves it room beside.
                      _besideOrUnder(
                        under: large,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        first: _Figure(
                          label: 'Month to date',
                          amount: SgFormat.signedMoney(earned),
                          big: true,
                          caption: summary.bookedCents > 0
                              ? '${SgFormat.money(summary.bookedCents)} expected from booked lessons'
                              : null,
                        ),
                        second: _Figure(
                          label: 'Wallet',
                          amount: wallet,
                          caption: _pendingLine,
                          alignEnd: !large,
                        ),
                      ),
                      if (summary.oldAppLine case final line?) ...[
                        const SizedBox(height: HiCoachShape.space8),
                        Text(
                          line,
                          style: HiCoachText.caption.copyWith(
                            color: c.greyOnDark,
                          ),
                        ),
                      ],
                      if (showMonth) ...[
                        const SizedBox(height: HiCoachShape.space16),
                        _MonthBar(
                          title: '${summary.monthName} to date',
                          sub: earned > best
                              ? 'Your best month$since so far. The best before '
                                    'it was ${SgFormat.money(best)}'
                              : '${SgFormat.money(earned)} of your best '
                                    'month$since, ${SgFormat.money(best)}',
                          progress: earned / best,
                        ),
                      ],
                      const SizedBox(height: HiCoachShape.space12),
                      _SeeMore(
                        'See your earnings and insights',
                        color: c.emerald400,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (summary.failedLine case final line?)
            _WalletPrompt(line, button: 'Check'),
          // Only with something to withdraw; the Wallet tab says when
          // pending money becomes available. Not while the bank account above
          // has to be put right first.
          if (summary.canWithdraw && summary.failedLine == null)
            _WalletPrompt(_withdrawLine, button: 'Withdraw'),
        ],
      ),
    );
  }
}

/// A line about the wallet in a box on Ink, with a button to the Wallet tab,
/// where the withdrawal is made and the bank account changed.
class _WalletPrompt extends StatelessWidget {
  const _WalletPrompt(this.line, {required this.button});

  final String line;
  final String button;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final large = HcLayout.largeTextOf(context);
    return Container(
      margin: const EdgeInsets.only(top: HiCoachShape.space16),
      padding: const EdgeInsets.only(
        left: HiCoachShape.space16,
        right: HiCoachShape.space4,
      ),
      decoration: BoxDecoration(
        color: c.ink2,
        border: Border.all(color: c.lineDark),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      ),
      // With large text the button goes under the line.
      child: _besideOrUnder(
        under: large,
        crossAxisAlignment: CrossAxisAlignment.center,
        gap: HiCoachShape.space8,
        first: Padding(
          // Three lines on a small phone stay clear of the edge.
          padding: large
              ? const EdgeInsets.only(top: HiCoachShape.space12)
              : const EdgeInsets.symmetric(vertical: 6),
          child: Text(
            line,
            style: HiCoachText.caption.copyWith(color: c.greyOnDark),
          ),
        ),
        second: TextButton(
          onPressed: () => context.go(Routes.wallet),
          style: TextButton.styleFrom(
            foregroundColor: c.emerald400,
            // Under the line, it starts where the line does.
            padding: EdgeInsets.symmetric(
              horizontal: large ? 0 : HiCoachShape.space12,
              vertical: 10,
            ),
            minimumSize: const Size(44, 44),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ).copyWith(side: hcButtonSide(c, onDark: true)),
          child: Text(button),
        ),
      ),
    );
  }
}

/// [first] filling the row with [second] beside it, or, [under], [second]
/// below [first].
Widget _besideOrUnder({
  required bool under,
  required CrossAxisAlignment crossAxisAlignment,
  required Widget first,
  required Widget second,
  double gap = HiCoachShape.space16,
}) => under
    ? Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: HiCoachShape.space8,
        children: [first, second],
      )
    : Row(
        crossAxisAlignment: crossAxisAlignment,
        children: [
          Expanded(child: first),
          SizedBox(width: gap),
          second,
        ],
      );

/// A label and an amount on Ink. [big] is the screen's lead number: Sora 34
/// in Emerald 400.
class _Figure extends StatelessWidget {
  const _Figure({
    required this.label,
    required this.amount,
    this.caption,
    this.big = false,
    this.alignEnd = false,
  });

  final String label;
  final String amount;
  final String? caption;
  final bool big;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: alignEnd
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Text(label, style: HiCoachText.label.copyWith(color: c.greyOnDark)),
        const SizedBox(height: 2),
        HcWholeText(
          amount,
          alignment: alignEnd
              ? AlignmentDirectional.centerEnd
              : AlignmentDirectional.centerStart,
          style: big
              ? HiCoachText.displayLarge.copyWith(color: c.emerald400)
              : HiCoachText.price.copyWith(color: c.paper),
        ),
        if (caption != null) ...[
          const SizedBox(height: 2),
          Text(
            caption!,
            semanticsLabel: SgFormat.spoken(caption!),
            style: HiCoachText.caption.copyWith(color: c.greyOnDark),
          ),
        ],
      ],
    );
  }
}

/// "December to date" against the best month, as words and a bar on Ink.
/// Only built when both figures exist and the best month is more than zero.
class _MonthBar extends StatelessWidget {
  const _MonthBar({
    required this.title,
    required this.sub,
    required this.progress,
  });

  final String title;
  final String sub;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: HiCoachText.label.copyWith(color: c.paper)),
        const SizedBox(height: 2),
        Text(sub, style: HiCoachText.caption.copyWith(color: c.greyOnDark)),
        const SizedBox(height: HiCoachShape.space8),
        ExcludeSemantics(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(HiCoachShape.radiusPill),
            child: Container(
              height: 6,
              color: c.lineDark,
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                key: const ValueKey('milestone-bar-fill'),
                widthFactor: progress.clamp(0.0, 1.0),
                child: Container(
                  decoration: BoxDecoration(
                    color: c.emerald500,
                    borderRadius: BorderRadius.circular(
                      HiCoachShape.radiusPill,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
