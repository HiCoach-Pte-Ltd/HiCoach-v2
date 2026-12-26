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
import '../../core/auth/session_controller.dart';
import '../../core/models/line_names.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/empty_state_card.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart' show HcList;
import '../../core/widgets/page_band.dart';
import '../../core/widgets/page_list.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/waiting.dart';
import '../holiday/coach_holidays.dart';
import '../holiday/date_range_grid.dart';
import '../holiday/holiday_dates_screen.dart'
    show HolidayRangePill, holidayBand;
import '../holiday/holiday_done_screen.dart' show backToSchedule, leaveOnceSent;
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;
import '../links/link_models.dart';
import '../schedule/week_view.dart' show sgDay;
import 'student_holiday_controller.dart';
import 'student_holiday_models.dart';

/// The coach's students for the picker, matching [query] (any case) when it
/// isn't empty. One row per student, whoever pays, by the student's own name:
/// the API lists them by who pays, which is not the name in large here. With
/// them, the line that says when that isn't everybody.
final _studentsProvider = FutureProvider.autoDispose
    .family<({List<StudentOption> students, String? rest}), String>(
      retry: (_, _) => null,
      (ref, query) async {
        final json = await findStudents(ref.read(apiClientProvider), query);
        final seen = <String>{};
        final students =
            [
              for (final s in StudentOption.listFromJson(json))
                if (seen.add(s.learnerId)) s,
            ]..sort(
              (a, b) => a.learnerName.toLowerCase().compareTo(
                b.learnerName.toLowerCase(),
              ),
            );
        return (
          students: students,
          rest: notEverybodyLine(json, shown: students.length),
        );
      },
    );

const _pagePadding = EdgeInsets.fromLTRB(
  HiCoachShape.space20,
  HiCoachShape.space8,
  HiCoachShape.space20,
  HiCoachShape.space16,
);

/// "Who is away?": the coach, or one student (spec, "A coach's holiday for
/// one student", Joshua, 9 Dec 2026). Below, the holidays the coach set for
/// students, each to change or remove.
class WhoIsAwayScreen extends ConsumerStatefulWidget {
  const WhoIsAwayScreen({super.key});

  @override
  ConsumerState<WhoIsAwayScreen> createState() => _WhoIsAwayScreenState();
}

class _WhoIsAwayScreenState extends ConsumerState<WhoIsAwayScreen> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _pick(StudentOption s) {
    ref
        .read(studentHolidayProvider.notifier)
        .start(learnerId: s.learnerId, learnerName: s.learnerName);
    context.push(Routes.studentHolidayDates);
  }

  @override
  Widget build(BuildContext context) {
    final query = _query.text.trim();
    return HcInnerPage(
      band: holidayBand(
        context,
        title: 'Who is away?',
        about:
            "Your own holiday cancels all your lessons. A student's holiday "
            'cancels only their lessons with you.',
      ),
      children: [
        const _Me(),
        const SizedBox(height: HiCoachShape.space24),
        const HcSectionLabel('A student'),
        const SizedBox(height: HiCoachShape.space8),
        HcTextField(
          label: 'Find a student',
          controller: _query,
          search: true,
          textInputAction: TextInputAction.search,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: HiCoachShape.space8),
        _Students(query: query, onPick: _pick),
        const _SetHolidays(),
      ],
    );
  }
}

/// "Me", for a holiday of the coach's own, and under it "Your holidays" once
/// the coach has one.
class _Me extends ConsumerWidget {
  const _Me();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final state = ref.watch(coachHolidaysProvider);
    final own = state.value ?? const [];
    final chevron = Icon(Symbols.chevron_right_rounded, color: c.grey);
    final list = HcList(
      children: [
        HcListRow(
          icon: Symbols.beach_access_rounded,
          title: 'Me',
          sub: 'Your hours are blocked and your lessons cancelled',
          trailing: chevron,
          onTap: () => context.push(Routes.holiday),
        ),
        if (own.isNotEmpty)
          HcListRow(
            key: const ValueKey('who-your-holidays'),
            icon: Symbols.event_upcoming_rounded,
            title: 'Your holidays',
            sub: own.length == 1
                ? own.first.dates
                : '${own.length} set · next ${own.first.dates}',
            trailing: chevron,
            onTap: () => context.push(Routes.holidays),
          ),
      ],
    );
    if (state.hasValue || !state.hasError || state.isLoading) return list;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space12,
      children: [
        list,
        _Problem(
          text: "Couldn't load your holidays.",
          onRetry: () => ref.invalidate(coachHolidaysProvider),
        ),
      ],
    );
  }
}

class _Students extends ConsumerWidget {
  const _Students({required this.query, required this.onPick});

  final String query;
  final ValueChanged<StudentOption> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final students = ref.watch(_studentsProvider(query));
    return students.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(HiCoachShape.space16),
        child: Center(child: HcWaiting()),
      ),
      error: (e, _) => _Problem(
        text: e is ApiError ? e.message : "Couldn't load your students.",
        onRetry: () => ref.invalidate(_studentsProvider(query)),
      ),
      data: (found) => found.students.isEmpty
          ? query.isEmpty
                ? const HcEmptyStateCard(
                    title: 'No students yet',
                    text: 'They show here once they book with you.',
                  )
                : Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: HiCoachShape.space8,
                    ),
                    child: Text(
                      noStudentFound,
                      style: HiCoachText.label.copyWith(color: c.grey),
                    ),
                  )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: HiCoachShape.space8,
              children: [
                HcList(
                  children: [
                    for (final s in found.students)
                      HcListRow(
                        lead: HcAvatar(name: s.learnerName, photoUrl: null),
                        title: s.learnerName,
                        sub: s.forChild ? 'Booked by ${s.name}' : s.line,
                        trailing: Icon(
                          Symbols.chevron_right_rounded,
                          color: c.grey,
                        ),
                        onTap: () => onPick(s),
                      ),
                  ],
                ),
                if (found.rest case final rest?)
                  Text(rest, style: HiCoachText.label.copyWith(color: c.grey)),
              ],
            ),
    );
  }
}

/// The holidays the coach set for students, each opening Change dates and
/// Remove holiday. Nothing shows while there are none.
class _SetHolidays extends ConsumerWidget {
  const _SetHolidays();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final holidays = ref.watch(studentHolidaysProvider);
    final Widget body;
    if (holidays.value case final list? when list.isNotEmpty) {
      body = HcList(
        children: [
          for (final h in list)
            HcListRow(
              icon: Symbols.beach_access_rounded,
              title: h.learnerName,
              sub: h.dates,
              onTap: () => _showHolidayActions(context, ref, h),
            ),
        ],
      );
    } else if (holidays.hasError && !holidays.isLoading) {
      body = _Problem(
        text: "Couldn't load the holidays you set.",
        onRetry: () => ref.invalidate(studentHolidaysProvider),
      );
    } else {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: HiCoachShape.space24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space8,
        children: [const HcSectionLabel('Holidays you set for students'), body],
      ),
    );
  }
}

Future<void> _showHolidayActions(
  BuildContext context,
  WidgetRef ref,
  StudentHoliday h,
) => showLessonSheet<void>(context, (sheet) {
  final c = sheet.colors;
  final controller = ref.read(studentHolidayProvider.notifier);
  return SafeArea(
    child: SingleChildScrollView(
      padding: _pagePadding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space8,
        children: [
          const SheetGrabber(),
          Semantics(
            header: true,
            child: Text(
              sentenceCase(
                "${firstNameOf(h.learnerName)}'s holiday, ${h.dates}",
              ),
              style: HiCoachText.title2.copyWith(color: c.ink),
            ),
          ),
          const SizedBox(height: HiCoachShape.space8),
          FilledButton(
            onPressed: () {
              controller.startChange(h);
              Navigator.of(sheet).pop();
              context.push(Routes.studentHolidayDates);
            },
            child: const Text('Change dates'),
          ),
          OutlinedButton(
            onPressed: () {
              controller.startRemove(h);
              Navigator.of(sheet).pop();
              context.push(Routes.studentHolidayReview);
            },
            style: dangerButtonStyle(c),
            child: const Text('Remove holiday', textAlign: TextAlign.center),
          ),
        ],
      ),
    ),
  );
});

/// Something couldn't load: the reason and "Try again".
class _Problem extends StatelessWidget {
  const _Problem({required this.text, required this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text, style: HiCoachText.bodyStrong.copyWith(color: c.ink)),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}

/// The dates of a student's holiday: tap the first day away, then the last.
/// Changing one that has started picks only the last day.
class StudentHolidayDatesScreen extends ConsumerStatefulWidget {
  const StudentHolidayDatesScreen({super.key});

  @override
  ConsumerState<StudentHolidayDatesScreen> createState() =>
      _StudentHolidayDatesScreenState();
}

class _StudentHolidayDatesScreenState
    extends ConsumerState<StudentHolidayDatesScreen> {
  /// The first day of the month shown; null is the month of the first day,
  /// or this month.
  DateTime? _month;

  @override
  Widget build(BuildContext context) {
    final draft = ref.watch(studentHolidayProvider);
    if (draft == null) return const _Lost();
    leaveOnceSent(context, sent: draft.notice != null);
    final controller = ref.read(studentHolidayProvider.notifier);
    final today = sgDay(ref.watch(clockProvider)());
    final start = draft.from ?? today;
    final month = _month ?? DateTime.utc(start.year, start.month);
    final name = firstNameOf(draft.learnerName);
    return HcInnerPage(
      band: holidayBand(
        context,
        title: draft.mode == StudentHolidayMode.change
            ? 'New dates for $name'
            : sentenceCase("$name's holiday"),
        about: draft.firstDayFixed
            ? 'It has started, so its first day stays. Tap the new last day.'
            : 'Tap $name\'s first day away, then the last. Only lessons with '
                  'you are cancelled.',
      ),
      spacing: HiCoachShape.space16,
      footer: FilledButton(
        onPressed: draft.datesPicked
            ? () => context.push(Routes.studentHolidayReview)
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
      ],
    );
  }
}

/// What setting, changing or removing the holiday does, in the API's words,
/// with the "Waive the late charges" switch when a lesson would be charged.
class StudentHolidayReviewScreen extends ConsumerStatefulWidget {
  const StudentHolidayReviewScreen({super.key});

  @override
  ConsumerState<StudentHolidayReviewScreen> createState() =>
      _StudentHolidayReviewScreenState();
}

class _StudentHolidayReviewScreenState
    extends ConsumerState<StudentHolidayReviewScreen> {
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    // Read as the screen opens: the cancellation window counts from now.
    Future.microtask(_load);
  }

  void _load() {
    if (!mounted || ref.read(studentHolidayProvider) == null) return;
    ref
        .read(studentHolidayProvider.notifier)
        .loadReview()
        .then<void>((_) {}, onError: (Object _) {});
  }

  Future<void> _send() async {
    if (_sending) return;
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final container = ProviderScope.containerOf(context);
    final asked = container.read(studentHolidayProvider)?.asks;
    String? signedIn() => switch (container.read(sessionControllerProvider)) {
      SignedIn(:final user) => user.id,
      _ => null,
    };
    final coach = signedIn();
    try {
      final notice = await container
          .read(studentHolidayProvider.notifier)
          .submit();
      // Signed out since: not for whoever has the phone now.
      if (signedIn() != coach) return;
      if (mounted && stillOpen(this)) {
        replacePage(context, Routes.studentHolidayDone);
      } else if (container.read(studentHolidayProvider)?.asks != asked) {
        // The coach is at another holiday by now: its page stays.
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(notice)));
      } else {
        router.push(Routes.studentHolidayDone);
      }
    } on ApiError catch (e) {
      if (e.status == 401 || signedIn() != coach) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
      // Done perhaps, its answer lost: pressing again finds out.
      if (!answerLost(e)) {
        container.invalidate(studentHolidaysProvider);
        _load();
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final draft = ref.watch(studentHolidayProvider);
    if (draft == null) return const _Lost();
    final review = draft.review;
    final loading = review == null || review.isLoading;
    // The last answer goes while the dates are checked again.
    final value = loading ? null : review.value;
    return PopScope(
      canPop: !_sending,
      child: HcInnerPage(
        band: holidayBand(
          context,
          title: value?.title,
          about: value == null || value.introLines.isEmpty
              ? null
              : value.introLines.join('\n'),
          enabled: !_sending,
        ),
        fill: loading ? const HcWaiting() : null,
        footer: value == null
            ? null
            : draft.mode == StudentHolidayMode.set && value.lines.isNotEmpty
            // Cancelling lessons is the destructive way.
            ? OutlinedButton(
                onPressed: _sending ? null : _send,
                style:
                    OutlinedButton.styleFrom(
                      backgroundColor: c.paper,
                      foregroundColor: c.danger,
                      disabledForegroundColor: c.grey,
                    ).copyWith(
                      side: hcButtonSide(
                        c,
                        rest: BorderSide(
                          color: _sending ? c.line : c.danger,
                          width: 1.5,
                        ),
                      ),
                    ),
                child: Text(value.button),
              )
            : FilledButton(
                onPressed: _sending ? null : _send,
                child: Text(value.button),
              ),
        children: [
          if (value != null)
            _Review(review: value, draft: draft)
          else
            _Problem(
              text: review?.error is ApiError
                  ? (review!.error! as ApiError).message
                  : "Couldn't check these dates.",
              onRetry: _load,
            ),
        ],
      ),
    );
  }
}

class _Review extends ConsumerWidget {
  const _Review({required this.review, required this.draft});

  final StudentHolidayReview review;
  final StudentHolidayDraft draft;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final small = HiCoachText.label.copyWith(color: c.grey);
    return HolidayReviewLines(
      warning: review.warning,
      lines: review.lines,
      notes: [
        for (final line in [
          ?review.nothingLine,
          ...review.rejoinLines,
          ...review.resumeLines,
        ])
          HolidayNote(line),
      ],
      extra: switch (review.waiveLabel) {
        // Its own Material, so the tap ripple shows on the box.
        final label? => Material(
          color: c.paper,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: c.line),
            borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
          ),
          child: SwitchListTile.adaptive(
            value: draft.waive,
            onChanged: (on) =>
                ref.read(studentHolidayProvider.notifier).setWaive(on),
            title: Text(
              label,
              style: HiCoachText.bodyStrong.copyWith(color: c.ink),
            ),
            subtitle: review.waiveDetail == null
                ? null
                : Text(review.waiveDetail!, style: small),
          ),
        ),
        null => null,
      },
      toldLine: review.toldLine,
    );
  }
}

/// What a student's holiday does, in the API's words: the warning for long
/// dates, each lesson with what happens to it (a late charge in the warning
/// colour), then [notes], [extra] and who is told. The coach's review of a
/// student's holiday shows it, and so does the student's own (Account,
/// Holidays).
class HolidayReviewLines extends StatelessWidget {
  const HolidayReviewLines({
    super.key,
    required this.warning,
    required this.lines,
    this.notes = const [],
    this.extra,
    this.toldLine,
  });

  final String? warning;
  final List<StudentHolidayLine> lines;

  /// What else it does ("Chloe's weekly lesson starts again on Sat 16 Jan."),
  /// one under the other.
  final List<Widget> notes;

  /// Between the notes and who is told: the coach's waive switch.
  final Widget? extra;
  final String? toldLine;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final small = HiCoachText.label.copyWith(color: c.grey);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (warning case final warning?) ...[
          const SizedBox(height: HiCoachShape.space16),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: HiCoachShape.space16,
              vertical: HiCoachShape.space12,
            ),
            decoration: BoxDecoration(
              color: c.paper,
              border: Border.all(color: c.danger),
              borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
            ),
            child: Text(
              warning,
              style: HiCoachText.label.copyWith(color: c.ink),
            ),
          ),
        ],
        if (lines.isNotEmpty) ...[
          const SizedBox(height: HiCoachShape.space20),
          HcList(
            children: [
              for (final line in lines)
                Semantics(
                  container: true,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: HiCoachShape.space16,
                      vertical: HiCoachShape.space12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text(
                          line.title,
                          style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                        ),
                        Text(
                          line.detail,
                          style: HiCoachText.label.copyWith(
                            // A late cancellation, in the warning colour.
                            color: line.charged ? c.danger : c.grey,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
        for (final note in notes) ...[
          const SizedBox(height: HiCoachShape.space12),
          note,
        ],
        if (extra case final extra?) ...[
          const SizedBox(height: HiCoachShape.space16),
          extra,
        ],
        if (toldLine case final told?) ...[
          const SizedBox(height: HiCoachShape.space16),
          Row(
            spacing: HiCoachShape.space8,
            children: [
              ExcludeSemantics(
                child: Icon(
                  Symbols.notifications_rounded,
                  size: 20,
                  color: c.grey,
                ),
              ),
              Expanded(child: Text(told, style: small)),
            ],
          ),
        ],
      ],
    );
  }
}

/// One of a holiday review's own sentences.
class HolidayNote extends StatelessWidget {
  const HolidayNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: HiCoachText.bodyText.copyWith(color: context.colors.ink),
  );
}

/// Done: the API's notice, and the way back to where the coach started.
class StudentHolidayDoneScreen extends ConsumerWidget {
  const StudentHolidayDoneScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final draft = ref.watch(studentHolidayProvider);
    final title = switch (draft?.mode) {
      StudentHolidayMode.change => 'Holiday changed',
      StudentHolidayMode.remove => 'Holiday removed',
      _ => 'Holiday set',
    };
    return PopScope(
      // Back from here would only offer to do it again.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) backToSchedule(context);
      },
      child: Scaffold(
        backgroundColor: c.paper2,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: HcPageList(
                  padding: const EdgeInsets.fromLTRB(
                    HiCoachShape.space20,
                    HiCoachShape.space40,
                    HiCoachShape.space20,
                    HiCoachShape.space16,
                  ),
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: c.emerald50,
                          border: Border.all(color: c.emerald100),
                          borderRadius: BorderRadius.circular(
                            HiCoachShape.radiusLg,
                          ),
                        ),
                        child: ExcludeSemantics(
                          child: Icon(
                            Symbols.check_rounded,
                            size: 28,
                            color: c.emerald700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: HiCoachShape.space12),
                    Semantics(
                      liveRegion: true,
                      container: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: HiCoachShape.space4,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              title,
                              style: HiCoachText.title1.copyWith(color: c.ink),
                            ),
                          ),
                          if (draft?.notice case final notice?)
                            Text(
                              notice,
                              style: HiCoachText.label.copyWith(color: c.grey),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: _pagePadding,
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => backToSchedule(context),
                    child: const Text('Done'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opened with no holiday under way (the app was restarted on this screen).
class _Lost extends StatelessWidget {
  const _Lost();

  @override
  Widget build(BuildContext context) => HcInnerPage(
    band: holidayBand(context),
    spacing: HiCoachShape.space16,
    children: [
      const _Problem(text: 'Start again from Set a holiday.', onRetry: null),
      FilledButton(
        onPressed: () => context.go(Routes.holidayWho),
        child: const Text('Set a holiday'),
      ),
    ],
  );
}
