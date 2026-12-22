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
import '../../core/widgets/avatar.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart' show HcList;
import '../../core/widgets/section_label.dart';
import '../holiday/coach_holidays.dart';
import '../holiday/date_range_grid.dart';
import '../holiday/holiday_dates_screen.dart'
    show HolidayHeader, HolidayRangePill;
import '../holiday/holiday_done_screen.dart' show backToSchedule;
import '../links/link_models.dart';
import '../schedule/week_view.dart' show sgDay;
import 'student_holiday_controller.dart';
import 'student_holiday_models.dart';

/// The coach's students for the picker, matching [query] (any case) when it
/// isn't empty. One row per student, whoever pays.
final _studentsProvider = FutureProvider.autoDispose
    .family<List<StudentOption>, String>((ref, query) async {
      final json = await ref
          .read(apiClientProvider)
          .get(
            '/api/v1/coach/students',
            query: query.isEmpty ? null : {'query': query},
          );
      final seen = <String>{};
      return [
        for (final s in StudentOption.listFromJson(json))
          if (seen.add(s.learnerId)) s,
      ];
    });

String _first(String name) => name.split(' ').first;

/// The page padding every student-holiday screen uses.
const _pagePadding = EdgeInsets.fromLTRB(
  HiCoachShape.space20,
  HiCoachShape.space8,
  HiCoachShape.space20,
  HiCoachShape.space16,
);

/// A screen's title and the line under it.
class _Heading extends StatelessWidget {
  const _Heading({required this.title, this.lines = const []});

  final String title;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: HiCoachShape.space4,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: HiCoachText.title1.copyWith(color: c.ink)),
        ),
        for (final line in lines)
          Text(line, style: HiCoachText.label.copyWith(color: c.grey)),
      ],
    );
  }
}

/// The one button at the foot of a screen.
class _Footer extends StatelessWidget {
  const _Footer({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: _pagePadding,
    child: SizedBox(width: double.infinity, child: child),
  );
}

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
    final c = context.colors;
    final query = _query.text.trim();
    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        child: Column(
          children: [
            const HolidayHeader(),
            Expanded(
              child: ListView(
                padding: _pagePadding,
                children: [
                  const _Heading(
                    title: 'Who is away?',
                    lines: [
                      'Your own holiday cancels all your lessons. A '
                          "student's holiday cancels only their lessons with "
                          'you.',
                    ],
                  ),
                  const SizedBox(height: HiCoachShape.space16),
                  const _Me(),
                  const SizedBox(height: HiCoachShape.space24),
                  const HcSectionLabel('A student'),
                  const SizedBox(height: HiCoachShape.space8),
                  HcTextField(
                    label: 'Find a student',
                    controller: _query,
                    textInputAction: TextInputAction.search,
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: HiCoachShape.space8),
                  _Students(query: query, onPick: _pick),
                  const _SetHolidays(),
                ],
              ),
            ),
          ],
        ),
      ),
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
    final own = ref.watch(coachHolidaysProvider).value ?? const [];
    final chevron = Icon(Symbols.chevron_right_rounded, color: c.grey);
    return HcList(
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
      loading: () => Padding(
        padding: const EdgeInsets.all(HiCoachShape.space16),
        child: Center(child: CircularProgressIndicator(color: c.emerald700)),
      ),
      error: (e, _) => _Problem(
        text: e is ApiError ? e.message : "Couldn't load your students.",
        onRetry: () => ref.invalidate(_studentsProvider(query)),
      ),
      data: (list) => list.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(
                vertical: HiCoachShape.space8,
              ),
              child: Text(
                query.isEmpty
                    ? 'No students yet. They show here once they book with '
                          'you.'
                    : 'No student matches "$query".',
                style: HiCoachText.label.copyWith(color: c.grey),
              ),
            )
          : HcList(
              children: [
                for (final s in list)
                  HcListRow(
                    lead: HcAvatar(name: s.learnerName, photoUrl: null),
                    title: s.learnerName,
                    sub: s.forChild ? 'Booked by ${s.name}' : null,
                    trailing: Icon(
                      Symbols.chevron_right_rounded,
                      color: c.grey,
                    ),
                    onTap: () => onPick(s),
                  ),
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
) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  builder: (sheet) {
    final c = sheet.colors;
    final controller = ref.read(studentHolidayProvider.notifier);
    return SafeArea(
      child: Padding(
        padding: _pagePadding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HiCoachShape.space8,
          children: [
            Text(
              "${_first(h.learnerName)}'s holiday, ${h.dates}",
              style: HiCoachText.title2.copyWith(color: c.ink),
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
              style: OutlinedButton.styleFrom(foregroundColor: c.danger)
                  .copyWith(
                    side: hcButtonSide(
                      c,
                      rest: BorderSide(color: c.danger, width: 1.5),
                    ),
                  ),
              child: const Text('Remove holiday'),
            ),
          ],
        ),
      ),
    );
  },
);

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
    final c = context.colors;
    final draft = ref.watch(studentHolidayProvider);
    if (draft == null) return const _Lost();
    final controller = ref.read(studentHolidayProvider.notifier);
    final today = sgDay(ref.watch(clockProvider)());
    final start = draft.from ?? today;
    final month = _month ?? DateTime.utc(start.year, start.month);
    final name = _first(draft.learnerName);
    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        child: Column(
          children: [
            const HolidayHeader(),
            Expanded(
              child: SingleChildScrollView(
                padding: _pagePadding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: HiCoachShape.space16,
                  children: [
                    _Heading(
                      title: draft.mode == StudentHolidayMode.change
                          ? 'New dates for $name'
                          : "$name's holiday",
                      lines: [
                        draft.firstDayFixed
                            ? 'It has started, so its first day stays. Tap the '
                                  'new last day.'
                            : 'Tap $name\'s first day away, then the last. '
                                  'Only lessons with you are cancelled.',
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
                  ],
                ),
              ),
            ),
            _Footer(
              child: FilledButton(
                onPressed: draft.datesPicked
                    ? () => context.push(Routes.studentHolidayReview)
                    : null,
                child: const Text('Continue'),
              ),
            ),
          ],
        ),
      ),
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
    try {
      await ref.read(studentHolidayProvider.notifier).submit();
      router.push(Routes.studentHolidayDone);
    } on ApiError catch (e) {
      if (e.status == 401) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
      _load();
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
    final value = review?.value;
    return PopScope(
      canPop: !_sending,
      child: Scaffold(
        backgroundColor: c.paper,
        body: SafeArea(
          child: Column(
            children: [
              HolidayHeader(enabled: !_sending),
              Expanded(
                child: value != null && !review!.isLoading
                    ? _Review(review: value, draft: draft)
                    : review == null || review.isLoading
                    ? Center(
                        child: CircularProgressIndicator(color: c.emerald700),
                      )
                    : Padding(
                        padding: _pagePadding,
                        child: _Problem(
                          text: review.error is ApiError
                              ? (review.error! as ApiError).message
                              : "Couldn't check these dates.",
                          onRetry: _load,
                        ),
                      ),
              ),
              if (value != null && !review!.isLoading)
                _Footer(
                  child:
                      draft.mode == StudentHolidayMode.set &&
                          value.lines.isNotEmpty
                      // Cancelling lessons is the destructive way.
                      ? OutlinedButton(
                          onPressed: _sending ? null : _send,
                          style:
                              OutlinedButton.styleFrom(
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
                ),
            ],
          ),
        ),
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
    return ListView(
      padding: _pagePadding,
      children: [
        _Heading(title: review.title, lines: review.introLines),
        HolidayReviewLines(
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
            // Its own Material, so the tap ripple shows on the tinted box.
            final label? => Material(
              color: c.paper2,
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
        ),
      ],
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
              color: c.paper2,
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
        backgroundColor: c.paper,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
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
                      child: _Heading(title: title, lines: [?draft?.notice]),
                    ),
                  ],
                ),
              ),
              _Footer(
                child: FilledButton(
                  onPressed: () => backToSchedule(context),
                  child: const Text('Done'),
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
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        child: Column(
          children: [
            const HolidayHeader(),
            Padding(
              padding: _pagePadding,
              child: _Problem(
                text: 'Start again from Set a holiday.',
                onRetry: null,
              ),
            ),
            _Footer(
              child: FilledButton(
                onPressed: () => context.go(Routes.holidayWho),
                child: const Text('Set a holiday'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
