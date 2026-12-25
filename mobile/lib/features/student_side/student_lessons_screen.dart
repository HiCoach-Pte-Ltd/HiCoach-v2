import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/format/sg_format.dart';
import '../../core/api/api_error.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/widgets/empty_state_card.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/segmented_control.dart';
import '../../core/widgets/whole_text.dart';
import 'agenda_card.dart';
import 'booking_steps.dart';
import 'calendar_offer_card.dart';
import 'student_models.dart';
import 'student_page.dart';
import 'student_providers.dart';

const _listPadding = EdgeInsets.fromLTRB(
  HiCoachShape.space20,
  HiCoachShape.space16,
  HiCoachShape.space20,
  HiCoachShape.space32,
);

/// The student's lessons (design/student, Lessons and Lessons-history): what
/// is coming up, and what has been.
class StudentLessonsScreen extends ConsumerStatefulWidget {
  const StudentLessonsScreen({super.key, this.history = false});

  /// Opens on History (hicoach.app/home/history's link).
  final bool history;

  @override
  ConsumerState<StudentLessonsScreen> createState() =>
      _StudentLessonsScreenState();
}

class _StudentLessonsScreenState extends ConsumerState<StudentLessonsScreen>
    with TakesAfterBooking {
  late int _shown = widget.history ? 1 : 0;

  /// The link to History opened while this screen is already open.
  @override
  void didUpdateWidget(StudentLessonsScreen old) {
    super.didUpdateWidget(old);
    if (widget.history && !old.history) _shown = 1;
  }

  void _pick(int index) {
    setState(() => _shown = index);
    // Leaves the address that asks for History, so the next link to it is
    // heard.
    if (widget.history && index == 0) context.go(Routes.studentLessons);
  }

  @override
  String get landsAt => Routes.studentLessons;

  @override
  Widget build(BuildContext context) {
    final top = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: HiCoachShape.space12,
      children: [
        Semantics(
          header: true,
          child: HcWholeText(
            'Lessons',
            style: HiCoachText.title1.copyWith(color: context.colors.ink),
          ),
        ),
        HcSegmentedControl(
          segments: const [HcSegment('Coming up'), HcSegment('History')],
          selectedIndex: _shown,
          onChanged: _pick,
        ),
      ],
    );
    // It scrolls away with the lessons where it would leave them little room.
    final low = HcLayout.lowOf(context);
    return Scaffold(
      backgroundColor: context.colors.paper2,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            if (!low)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  HiCoachShape.space20,
                  HiCoachShape.space20,
                  HiCoachShape.space20,
                  0,
                ),
                child: top,
              ),
            Expanded(
              child: _shown == 0
                  ? _ComingUp(
                      top: low ? top : null,
                      afterBooking: [
                        if (bookingSent case final sent?) BookingSentCard(sent),
                        if (calendarOffer case final words?)
                          CalendarOfferCard(words, onPressed: openCalendar),
                      ],
                    )
                  : _History(top: low ? top : null),
            ),
          ],
        ),
      ),
      bottomNavigationBar: const StudentTabBar(1),
    );
  }
}

/// [top], when it scrolls with the lessons, over them.
List<Widget> _over(Widget? top) => [
  if (top != null) ...[
    const SizedBox(height: HiCoachShape.space4),
    top,
    const SizedBox(height: HiCoachShape.space16),
  ],
];

/// What needs an answer first, then everything else by date.
class _ComingUp extends ConsumerWidget {
  const _ComingUp({this.top, this.afterBooking = const []});

  final Widget? top;

  /// The green tick and the calendar card after a booking, above the lessons.
  final List<Widget> afterBooking;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(comingUpProvider);
    final cards = state.value;
    final List<Widget> children;
    if (cards == null) {
      children = [
        StudentNotLoaded(
          state: state,
          failed: "Couldn't load your lessons.",
          onRetry: () => ref.invalidate(comingUpProvider),
        ),
      ];
    } else if (cards.isEmpty) {
      // With no coach at all, the way to find one, as on Home.
      final find = ref.watch(studentHomeProvider).value?.findCoach;
      children = [
        HcEmptyStateCard(
          title: 'Nothing coming up',
          text:
              find?.line ??
              "To book a lesson, tap Book on your coach's card on Home, or "
                  "open your coach's link.",
          actionLabel: find?.button,
          onAction: () => context.push(Routes.studentFind),
        ),
      ];
    } else {
      bool asks(AgendaCard card) => card.state == CardState.waitingForYou;
      final first = cards.where(asks).toList();
      final rest = cards.where((card) => !asks(card)).toList();
      children = [
        if (first.isNotEmpty) ...[
          WaitingForYou(first),
          const SizedBox(height: HiCoachShape.space24),
        ],
        if (rest.isNotEmpty)
          AgendaSection(
            first.isEmpty ? null : 'By date',
            cards: [
              for (final card in rest)
                AgendaCardView(
                  card,
                  // Only when it is surely the next lesson. One before it that
                  // somebody asked to move is booked too, and the card doesn't
                  // say so.
                  next: card == cards.first && card.state == CardState.booked,
                ),
            ],
          ),
      ];
    }
    return StudentList(
      onRefresh: () => ref.refresh(comingUpProvider.future),
      padding: _listPadding,
      children: [
        ..._over(top),
        for (final card in afterBooking) ...[
          card,
          const SizedBox(height: HiCoachShape.space24),
        ],
        ...children,
      ],
    );
  }
}

class _History extends ConsumerWidget {
  const _History({this.top});

  final Widget? top;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(pastLessonsProvider);
    final past = state.value;
    return StudentList(
      onRefresh: () => ref.refresh(pastLessonsProvider.future),
      padding: _listPadding,
      children: [
        ..._over(top),
        if (past == null)
          StudentNotLoaded(
            state: state,
            failed: "Couldn't load your history.",
            onRetry: () => ref.invalidate(pastLessonsProvider),
          )
        else if (past.months.isEmpty)
          const HcEmptyStateCard(
            title: 'No past lessons',
            text: 'A lesson moves here once it is over.',
          )
        else
          for (final month in past.months)
            Padding(
              padding: const EdgeInsets.only(bottom: HiCoachShape.space24),
              child: AgendaSection(
                month.name,
                cards: [
                  HcList(children: [for (final l in month.lessons) _Past(l)]),
                ],
              ),
            ),
        if (past?.nextPage != null) const _ShowMore(),
      ],
    );
  }
}

/// A lesson that is over: when, what, whose, and what it cost at the right, or
/// under them with large text or when it is a sentence.
class _Past extends StatelessWidget {
  const _Past(this.lesson);

  final PastLesson lesson;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final page = switch ((lesson.id, lesson.classId)) {
      (final id?, _) => Routes.studentLesson(id),
      (_, final id?) => Routes.studentClass(id),
      _ => null,
    };
    final label = HiCoachText.label.copyWith(color: c.ink);
    final VoidCallback? open = page == null ? null : () => context.push(page);
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        Text(
          SgFormat.wholeTimes(lesson.when),
          style: HiCoachText.startTime.copyWith(color: c.ink),
        ),
        Text(lesson.title, style: label),
        if (lesson.who case final who?)
          Text(who, style: label.copyWith(color: c.grey)),
      ],
    );
    // Large text puts the cost under the lesson: beside it, a word would split
    // ("Cancell / ed"). So does what credit paid ("1 credit used, 9 left",
    // "Cancelled. 1 credit refunded, 10 left"), which would be two or three
    // short lines there.
    final under =
        HcLayout.largeTextOf(context) ||
        (lesson.cost ?? '').contains(RegExp(r'credit|\. '));
    final cost = switch (lesson.cost) {
      null => null,
      final cost => Text(
        cost,
        textAlign: under ? TextAlign.start : TextAlign.end,
        style: label,
      ),
    };
    return HcPressable(
      onTap: open,
      tapInBuilder: true,
      builder: (context, pressed) => HcTapSemantics(
        inBuilder: true,
        container: true,
        button: page != null,
        onTap: open,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: HiCoachShape.space16,
            vertical: HiCoachShape.space12,
          ),
          color: pressed ? c.emerald50 : c.paper,
          child: under
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [words, ?cost],
                )
              : Row(
                  spacing: HiCoachShape.space12,
                  children: [
                    Expanded(child: words),
                    if (cost != null)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 128),
                        child: cost,
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _ShowMore extends ConsumerStatefulWidget {
  const _ShowMore();

  @override
  ConsumerState<_ShowMore> createState() => _ShowMoreState();
}

class _ShowMoreState extends ConsumerState<_ShowMore> {
  bool _loading = false;

  Future<void> _more() async {
    setState(() => _loading = true);
    try {
      await ref.read(pastLessonsProvider.notifier).showMore();
    } on Object catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              e is ApiError ? e.message : "Couldn't load your history.",
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Center(
    child: OutlinedButton(
      onPressed: _loading ? null : _more,
      child: const Text('Show more'),
    ),
  );
}
