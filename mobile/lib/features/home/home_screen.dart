import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/format/sg_format.dart';
import '../../core/widgets/empty_state_card.dart';
import '../../core/widgets/lesson_card.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/tab_bar.dart';
import '../../core/models/lesson_card.dart';
import 'home_controller.dart';
import 'home_summary.dart';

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

/// The coach's Home: today's lessons, money coming in, and how the month is
/// going (design/canvas/project/Home.dc.html).
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final now = ref.watch(clockProvider)();
    final state = ref.watch(homeControllerProvider);
    final summary = state.value;

    Future<void> reload() async {
      try {
        ref.invalidate(homeControllerProvider);
        await ref.read(homeControllerProvider.future);
      } on Object {
        // The screen shows the failure (or keeps what it had).
      }
    }

    final Widget body;
    if (summary != null) {
      body = _HomeBody(summary: summary, now: now);
    } else if (state.hasError && !_isSignOut(state.error)) {
      body = _LoadFailed(onRetry: () => ref.invalidate(homeControllerProvider));
    } else {
      // Loading, or a 401 that the session is already acting on.
      body = Center(child: CircularProgressIndicator(color: c.emerald500));
    }

    return Scaffold(
      backgroundColor: c.paper,
      body: Column(
        children: [
          _Header(summary: summary, now: now),
          Expanded(
            child: RefreshIndicator(
              color: c.emerald700,
              backgroundColor: c.paper,
              onRefresh: reload,
              child: body,
            ),
          ),
        ],
      ),
      bottomNavigationBar: HcTabBar(
        currentIndex: 0,
        requestsWaiting: summary?.requestsWaiting ?? 0,
        onSelected: (i) => context.go(Routes.forTab(i)),
      ),
    );
  }
}

bool _isSignOut(Object? error) => error is ApiError && error.status == 401;

class _Header extends StatelessWidget {
  const _Header({required this.summary, required this.now});

  final HomeSummary? summary;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = summary;
    final date = s != null
        ? _longDate(s.date)
        : _longDate(SgFormat.toSingapore(now));
    final greeting = homeGreeting(now);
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
      child: Row(
        children: [
          _Avatar(name: s?.firstName, photoUrl: s?.photoUrl),
          const SizedBox(width: HiCoachShape.space12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  date,
                  style: HiCoachText.caption.copyWith(color: c.greyOnDark),
                ),
                Semantics(
                  header: true,
                  child: Text(
                    s == null ? greeting : '$greeting, ${s.firstName}',
                    style: HiCoachText.title2.copyWith(color: c.paper),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: HiCoachShape.space12),
          const _InvitePill(),
        ],
      ),
    );
  }
}

/// The coach's photo, or their initial on Emerald 100 when there is none (or
/// it will not load). Decorative: the name sits beside it.
class _Avatar extends StatelessWidget {
  const _Avatar({required this.name, required this.photoUrl});

  final String? name;
  final String? photoUrl;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final initial = (name == null || name!.isEmpty)
        ? ''
        : name!.substring(0, 1).toUpperCase();
    final fallback = Center(
      child: Text(
        initial,
        style: HiCoachText.startTime.copyWith(color: c.emerald800),
      ),
    );
    return ExcludeSemantics(
      child: Container(
        width: 40,
        height: 40,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: c.emerald100,
          shape: BoxShape.circle,
          border: Border.all(color: c.lineDark),
        ),
        child: photoUrl == null
            ? fallback
            : Image.network(
                photoUrl!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback,
              ),
      ),
    );
  }
}

/// "Invite" in the header (the compact pill). Does nothing yet: inviting
/// students is built in a later slice.
class _InvitePill extends StatelessWidget {
  const _InvitePill();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HcPressable(
      onTap: () {},
      builder: (context, pressed) => Semantics(
        button: true,
        label: 'Invite',
        excludeSemantics: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          child: Center(
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 7, 14, 7),
              decoration: BoxDecoration(
                color: pressed ? c.emerald600 : c.emerald500,
                borderRadius: BorderRadius.circular(HiCoachShape.radiusPill),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.person_add_alt_outlined, size: 18, color: c.ink),
                  const SizedBox(width: 6),
                  Text(
                    'Invite',
                    style: HiCoachText.label.copyWith(
                      color: c.ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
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
                Text(
                  "Couldn't load your day.",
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
}

class _HomeBody extends StatelessWidget {
  const _HomeBody({required this.summary, required this.now});

  final HomeSummary summary;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final showMoney = s.earnedCents != null || s.walletCents > 0;
    final best = s.bestMonthCents;
    final showMonth = s.earnedCents != null && best != null && best > 0;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        HiCoachShape.space12,
        HiCoachShape.space20,
        HiCoachShape.space20,
      ),
      children: [
        _Today(lessons: s.lessons),
        if (showMoney) ...[
          const SizedBox(height: HiCoachShape.space12),
          _Section(
            title: 'Money coming in',
            child: _Money(summary: s, now: now),
          ),
        ],
        if (showMonth) ...[
          const SizedBox(height: HiCoachShape.space12),
          _Section(
            title: 'On your way',
            child: HcList(children: [_MonthMilestone(summary: s)]),
          ),
        ],
      ],
    );
  }
}

class _Eyebrow extends StatelessWidget {
  const _Eyebrow(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    label: title,
    excludeSemantics: true,
    child: Text(
      title.toUpperCase(),
      style: HiCoachText.eyebrow.copyWith(color: context.colors.grey),
    ),
  );
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _Eyebrow(title),
      const SizedBox(height: HiCoachShape.space8),
      child,
    ],
  );
}

class _Today extends StatelessWidget {
  const _Today({required this.lessons});

  final List<LessonCard> lessons;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const _Eyebrow('Today'),
            if (lessons.isNotEmpty)
              Text(
                lessons.length == 1 ? '1 lesson' : '${lessons.length} lessons',
                style: HiCoachText.caption.copyWith(color: c.grey),
              ),
          ],
        ),
        const SizedBox(height: HiCoachShape.space8),
        if (lessons.isEmpty)
          const HcEmptyStateCard(
            icon: Icons.event_available_outlined,
            title: 'No lessons today',
            text: 'A quiet day. New lessons show here.',
          )
        else
          for (var i = 0; i < lessons.length; i++) ...[
            if (i > 0) const SizedBox(height: HiCoachShape.space8),
            HcLessonCard(lesson: lessons[i]),
          ],
      ],
    );
  }
}

class _Money extends StatelessWidget {
  const _Money({required this.summary, required this.now});

  final HomeSummary summary;
  final DateTime now;

  /// "Withdraw by 11:59 pm tonight to be paid Sun 13 Dec", or with the day
  /// ("... 11:59 pm Sat 19 Dec to be paid Sun 20 Dec") when it is not today.
  String get _withdrawLine {
    final by = SgFormat.toSingapore(summary.withdrawBy);
    final today = SgFormat.toSingapore(now);
    final tonight =
        by.year == today.year && by.month == today.month && by.day == today.day;
    final when = tonight ? 'tonight' : SgFormat.day(by);
    return 'Withdraw by ${SgFormat.time(by)} $when to be paid '
        '${SgFormat.day(summary.paidOn)}';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final earned = summary.earnedCents;
    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.paper,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
      ),
      child: Column(
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (earned != null)
                  Expanded(
                    child: _Figure(
                      label: 'Earned so far',
                      cents: earned,
                      caption: summary.bookedCents > 0
                          ? '${SgFormat.money(summary.bookedCents)} more booked'
                          : null,
                    ),
                  ),
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: earned == null
                          ? null
                          : Border(left: BorderSide(color: c.line)),
                    ),
                    child: _Figure(label: 'Wallet', cents: summary.walletCents),
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.only(
              left: HiCoachShape.space16,
              right: HiCoachShape.space4,
            ),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.line)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _withdrawLine,
                    style: HiCoachText.caption.copyWith(color: c.grey),
                  ),
                ),
                const SizedBox(width: HiCoachShape.space8),
                // Does nothing yet: withdrawing is built in a later area.
                TextButton(
                  onPressed: () {},
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: HiCoachShape.space12,
                      vertical: 10,
                    ),
                    minimumSize: const Size(44, 44),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('Withdraw'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.cents, this.caption});

  final String label;
  final int cents;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: HiCoachShape.space16,
        vertical: HiCoachShape.space12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: HiCoachText.label.copyWith(color: c.grey)),
          const SizedBox(height: 2),
          Text(
            SgFormat.money(cents),
            style: HiCoachText.title1.copyWith(color: c.ink),
          ),
          if (caption != null)
            Text(caption!, style: HiCoachText.caption.copyWith(color: c.grey)),
        ],
      ),
    );
  }
}

/// "December so far", against the best month. Only built when both figures
/// exist and the best month is more than zero.
class _MonthMilestone extends StatelessWidget {
  const _MonthMilestone({required this.summary});

  final HomeSummary summary;

  @override
  Widget build(BuildContext context) {
    final earned = summary.earnedCents!;
    final best = summary.bestMonthCents!;
    return HcMilestoneRow(
      icon: Icons.trending_up,
      title: '${summary.monthName} so far',
      sub:
          '${SgFormat.money(earned)} of your best month, '
          '${SgFormat.money(best)}',
      progress: earned / best,
    );
  }
}
