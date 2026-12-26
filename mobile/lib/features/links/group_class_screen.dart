import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart' show clockProvider;
import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/format/sg_format.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/label_and_value.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/link_line.dart';
import '../../core/widgets/not_loaded.dart';
import '../../core/widgets/page_band.dart';
import '../../core/widgets/singapore_time_line.dart';
import '../../core/widgets/whole_text.dart';
import '../lesson/disagreement.dart';
import '../lesson/student_report.dart' show StudentReportBox;
import '../places/open_in_maps.dart';
import '../rain/rain.dart';
import 'cancel_class_sheet.dart';
import 'class_no_show.dart';
import 'class_weather_sheet.dart';
import 'class_terms_sheet.dart';
import 'class_words_sheet.dart';
import 'group_class_controller.dart';
import 'group_class_models.dart';
import 'late_cancel.dart';
import 'link_form_widgets.dart';
import 'share_link_sheet.dart';
import 'who_can_find.dart';

/// One group class of the coach: when and where, who has joined, what each
/// student pays by how many join, "Share the link" and "Cancel class". Shows
/// what the API returns; the sentences and the prices come ready-made.
class GroupClassScreen extends ConsumerStatefulWidget {
  const GroupClassScreen({super.key, required this.id, this.openShare = false});

  final String id;

  /// Opens "Share the link" once the class loads: the class form's last step.
  final bool openShare;

  @override
  ConsumerState<GroupClassScreen> createState() => _GroupClassScreenState();
}

class _GroupClassScreenState extends ConsumerState<GroupClassScreen> {
  bool _shareOpened = false;

  /// A change is on its way: the buttons are off until it lands.
  bool _sending = false;

  /// The answer about a student's place (a late cancel, a no-show report) on
  /// its way: its button says so.
  ({String place, bool yes})? _onItsWay;

  /// Asks which classes (a week of a weekly class has two answers) and why,
  /// cancels them. The page then says what became of this class; the bar is
  /// for later ones, and for a coach who has left the page.
  Future<void> _cancel(
    GroupClassDetails details, {
    ClassCancelAnswer? again,
    String? changed,
  }) async {
    final answer = await showCancelClassSheet(
      context,
      details,
      again: again,
      changed: changed,
    );
    if (answer == null || !mounted) return;
    await _send(
      (it) => it.cancel(
        answer.scope,
        reason: answer.reason,
        detail: answer.detail,
        shown: answer.shown,
      ),
      pageSays: answer.scope == 'this_class',
      askAgain: (now, changed) => _cancel(now, again: answer, changed: changed),
    );
  }

  /// Asks when weather stopped the class, and reports it.
  Future<void> _reportWeather(GroupClassDetails details) async {
    final stop = await showClassWeatherSheet(context, details);
    if (stop == null || !mounted) return;
    await _send((it) async {
      await it.reportWeather(stop.stoppedAtWire);
      return 'Weather reported. The students are told.';
    });
  }

  /// The choice about a student who cancelled late.
  Future<void> _answerLateCancel(LateCancel cancel, bool counts) =>
      _answer(cancel.id, counts, (it) async {
        await it.answerLateCancel(cancel.id, counts: counts);
        return 'Saved.';
      });

  /// The answer to a student's report: weather, or the coach not showing up.
  Future<void> _answerNoShow(ClassNoShow report, bool agree) =>
      _answer(report.id, agree, (it) async {
        await it.answerNoShow(report, agree: agree);
        return classNoShowSaid(report.kind, agree: agree);
      });

  Future<void> _answer(
    String place,
    bool yes,
    Future<String> Function(GroupClassController it) change,
  ) async {
    if (_sending) return;
    setState(() => _onItsWay = (place: place, yes: yes));
    await _send(change);
    if (mounted) setState(() => _onItsWay = null);
  }

  Future<void> _list(bool listed) => _send((it) async {
    await it.list(listed: listed);
    return listed
        ? 'The class is on your booking page.'
        : 'Only people with the link can find the class.';
  });

  /// Asks which students the class is hidden from, and saves them.
  Future<void> _hide(GroupClassDetails details) async {
    final choice = await showHideClassSheet(context, details);
    if (choice == null || !mounted) return;
    await _send((it) async {
      await it.hideFrom(choice.ids, changed: choice.changed);
      return 'Saved.';
    });
  }

  /// The class as it is now, or null when it can't be read.
  Future<GroupClassDetails?> _readNow() async {
    if (!mounted) return null;
    try {
      return await ref.read(groupClassProvider(widget.id).future);
    } on Object {
      return null;
    }
  }

  /// Sends a change and says what came of it, unless the page, still open,
  /// says it itself ([pageSays]). When what it does had changed, so nothing
  /// was done, [askAgain] opens its question on the class as it is now.
  Future<void> _send(
    Future<String> Function(GroupClassController it) change, {
    bool pageSays = false,
    void Function(GroupClassDetails now, String changed)? askAgain,
  }) async {
    if (_sending) return;
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
    setState(() => _sending = true);
    final provider = groupClassProvider(widget.id);
    final it = ref.read(provider.notifier);
    try {
      final said = await keepUntilDone(context, provider, () => change(it));
      if (!pageSays || !stillOpen(this)) say(said);
    } on Object catch (e) {
      if (_isSignOut(e)) return;
      // The class may have started or been cancelled meanwhile.
      if (mounted) ref.invalidate(provider);
      if (askAgain != null && e is ApiError && e.code == shownChanged) {
        final now = await _readNow();
        if (now != null && mounted) return askAgain(now, e.message);
      }
      say(refusalMessage(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = ref.watch(groupClassProvider(widget.id));
    final details = state.value;
    if (widget.openShare && !_shareOpened && details != null && details.open) {
      _shareOpened = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showShareLinkSheet(context, details.share);
      });
    }
    return HcInnerPage(
      band: HcPageBand(
        onBack: () => leavePage(context, Routes.schedule),
        title: details?.title,
      ),
      fill: details != null
          ? null
          : state.hasError && !_isSignOut(state.error)
          ? Padding(
              padding: const EdgeInsets.all(HiCoachShape.margin),
              child: HcNotLoaded(
                error: state.error,
                failed: "Couldn't load this class.",
                onRetry: () => ref.invalidate(groupClassProvider(widget.id)),
                wayOnLabel: 'Go to your schedule',
                wayOn: Routes.schedule,
              ),
            )
          : CircularProgressIndicator(color: c.emerald700),
      spacing: HiCoachShape.space16,
      children: [
        if (details != null) ?singaporeTimeLine(ref),
        if (details != null)
          _Body(
            details: details,
            now: ref.watch(clockProvider)(),
            sending: _sending,
            onItsWay: _onItsWay,
            onCancel: details.canCancel && !_sending
                ? () => _cancel(details)
                : null,
            onReportWeather: () => _reportWeather(details),
            onAnswerLateCancel: _answerLateCancel,
            onAnswerNoShow: _answerNoShow,
            onList: _list,
            onHide: () => _hide(details),
            onAddToCalendar: switch (details.calendarFileUrl) {
              final url? =>
                () => ref.read(sharingProvider).open(Uri.parse(url)),
              null => null,
            },
          ),
      ],
    );
  }
}

bool _isSignOut(Object? error) => error is ApiError && error.status == 401;

/// "Wed 16 Dec, 8:00 to 9:30 am"; a class of an earlier year than [now] says
/// its year.
String _range(DateTime start, DateTime end, DateTime now) {
  final s = SgFormat.toSingapore(start);
  final e = SgFormat.toSingapore(end);
  return '${SgFormat.pastDay(s, now)}, ${SgFormat.times(s, e)}';
}

class _Body extends StatelessWidget {
  const _Body({
    required this.details,
    required this.now,
    required this.sending,
    required this.onItsWay,
    required this.onCancel,
    required this.onReportWeather,
    required this.onAnswerLateCancel,
    required this.onAnswerNoShow,
    required this.onList,
    required this.onHide,
    required this.onAddToCalendar,
  });

  final GroupClassDetails details;
  final DateTime now;
  final bool sending;

  /// The answer about a student's place on its way, null when none is.
  final ({String place, bool yes})? onItsWay;
  final VoidCallback onReportWeather;
  final void Function(LateCancel cancel, bool counts) onAnswerLateCancel;
  final void Function(ClassNoShow report, bool agree) onAnswerNoShow;
  final ValueChanged<bool> onList;
  final VoidCallback onHide;

  /// Null while a change is being sent, and for a class that can't be
  /// cancelled any more.
  final VoidCallback? onCancel;

  /// Opens the class's calendar file; null when the API offers none.
  final VoidCallback? onAddToCalendar;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final description = details.description;
    final prerequisite = details.prerequisite;
    final settled = [
      for (final report in details.noShowReports)
        if (report.answerByLine == null) report,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space20,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: HiCoachShape.space8,
          children: [
            _Fact(
              icon: Symbols.schedule_rounded,
              text: _range(details.startsAt, details.endsAt, now),
            ),
            if (details.repeatsLine != null)
              _Fact(icon: Symbols.repeat_rounded, text: details.repeatsLine!),
            _Fact(
              icon: Symbols.location_on_rounded,
              text: [details.locationName, ?details.place.detail].join(' · '),
            ),
            if (details.place.mapsUrl != null)
              OpenInMapsLink(mapsUrl: details.place.mapsUrl!),
            if (details.rain case final rain?) ...[
              if (rain.line case final line?)
                _Fact(icon: Symbols.rainy_rounded, text: line),
              if (rain.check case final check?)
                _Fact(icon: Symbols.umbrella_rounded, text: check.line),
              const RainCredit(),
            ],
            // The file holds one class: a weekly class says so.
            if (onAddToCalendar != null)
              HcLinkLine(
                icon: Symbols.calendar_add_on_rounded,
                label: details.repeatsLine == null
                    ? 'Add to calendar'
                    : 'Add just this class to calendar',
                onTap: onAddToCalendar!,
              ),
            if (details.editChoices.isNotEmpty)
              TextButton.icon(
                onPressed: () => showClassWordsSheet(context, details),
                // In line with the rows above it.
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                icon: const Icon(Symbols.edit_rounded, size: 18),
                label: const HcWholeWords('Edit title and description'),
              ),
            if (details.changeTerms != null)
              TextButton.icon(
                onPressed: () => showClassTermsSheet(context, details),
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                icon: const Icon(Symbols.edit_calendar_rounded, size: 18),
                label: const HcWholeWords('Change price or place'),
              ),
          ],
        ),
        if (details.open)
          _Joined(
            details: details,
            onShare: () => showShareLinkSheet(context, details.share),
          )
        else
          Semantics(
            liveRegion: true,
            child: LinkNotice(
              text: details.status == 'taken'
                  ? 'A student booked this time before anyone joined, so '
                        'the class link is closed.'
                  : details.cancelledLine ?? 'This class was cancelled.',
            ),
          ),
        // First of what is asked: it is about the class that is on now.
        for (final report in [
          ?details.studentWeather,
          ...details.noShowReports,
        ])
          if (report.answerByLine case final answerBy?)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: HiCoachShape.space8,
              children: [
                StudentReportBox(
                  kind: report.kind,
                  line: report.line,
                  answerByLine: answerBy,
                ),
                ClassNoShowAnswer(
                  kind: report.kind,
                  who: report.learnerName,
                  sending: sending,
                  onItsWay: onItsWay?.place == report.id ? onItsWay?.yes : null,
                  onAnswer: (agree) => onAnswerNoShow(report, agree),
                ),
              ],
            ),
        if (settled.isNotEmpty)
          LinkSection(
            // Also what a student reported after the class, which can be about
            // anything.
            title: 'Reports',
            children: [
              for (final report in settled) ...[
                Text(
                  report.line,
                  style: HiCoachText.bodyText.copyWith(color: c.ink),
                ),
                // As on a lesson, about this student's place.
                if (report.disagreement case final disagreement?)
                  DisagreementSection(
                    key: ValueKey('disagreement-${report.id}'),
                    about: classDisagreedAbout(details.id, report.id),
                    disagreement: disagreement,
                    form: report.disagree,
                  )
                else if (report.disagree case final form?)
                  OutlinedButton.icon(
                    onPressed: () => showDisagreeSheet(
                      context,
                      classDisagreedAbout(details.id, report.id),
                      form,
                    ),
                    icon: const Icon(disagreementIcon),
                    // Several students' reports can each have one.
                    label: Text(
                      form.label,
                      semanticsLabel: '${form.label}, ${report.learnerName}',
                    ),
                  ),
              ],
            ],
          ),
        if (details.weatherLine case final line?) LinkNotice(text: line),
        if (details.canReportWeather)
          OutlinedButton(
            onPressed: sending ? null : onReportWeather,
            child: const Text('Weather stop'),
          ),
        if (details.lateCancels.isNotEmpty)
          LinkSection(
            title: 'Cancelled late',
            children: [
              for (final cancel in details.lateCancels) ...[
                Text(
                  cancel.line,
                  style: HiCoachText.bodyText.copyWith(color: c.ink),
                ),
                if (cancel.question != null)
                  LateCancelQuestion(
                    cancel: cancel,
                    who: cancel.learnerName,
                    sending: sending,
                    onItsWay: onItsWay?.place == cancel.id
                        ? onItsWay?.yes
                        : null,
                    onAnswer: (counts) => onAnswerLateCancel(cancel, counts),
                  ),
              ],
            ],
          ),
        if (details.students.isNotEmpty)
          LinkSection(
            title: "Who's in it",
            children: [_StudentList(students: details.students)],
          ),
        if (details.waitingList.isNotEmpty)
          LinkSection(
            title: 'Waiting list',
            children: [
              _StudentList(students: details.waitingList),
              if (details.waitingLine case final line?)
                Text(line, style: HiCoachText.caption.copyWith(color: c.grey)),
            ],
          ),
        // Until it starts: then the lines at the top say the one price it came to.
        // A cancelled class has no price to show.
        if (details.rates.isNotEmpty && details.status != 'cancelled')
          LinkSection(
            title: 'What each student pays',
            children: [
              Container(
                decoration: BoxDecoration(
                  color: c.paper,
                  border: Border.all(color: c.line),
                  borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
                ),
                child: Column(
                  children: [
                    for (final (i, rate) in details.rates.indexed)
                      _RateRow(rate: rate, first: i == 0),
                  ],
                ),
              ),
              Text(
                details.repeatsLine != null
                    ? 'Each week, a student pays the rate for how many are '
                          "in that week's class when it starts."
                    : 'Each student pays the rate for how many have joined '
                          'when the class starts.',
                style: HiCoachText.caption.copyWith(color: c.grey),
              ),
            ],
          ),
        if (description != null)
          LinkSection(
            title: 'What the class covers',
            children: [
              Text(
                description,
                style: HiCoachText.bodyText.copyWith(color: c.ink),
              ),
            ],
          ),
        if (prerequisite != null)
          LinkSection(
            title: 'What students need first',
            children: [
              Text(
                prerequisite,
                style: HiCoachText.bodyText.copyWith(color: c.ink),
              ),
            ],
          ),
        // Still to come, so students can still find it.
        if (details.listed case final listed? when details.canCancel)
          LinkSection(
            title: 'Who can find it',
            children: [
              WhoCanFind(listed: listed, onChanged: sending ? null : onList),
              if (details.hiddenFrom.isNotEmpty)
                Text(
                  'Hidden from ${details.hiddenFrom.join(', ')}.',
                  style: HiCoachText.bodyText.copyWith(color: c.ink),
                ),
              OutlinedButton(
                onPressed: sending ? null : onHide,
                child: const Text('Hide from students'),
              ),
            ],
          ),
        if (details.canCancel)
          OutlinedButton(
            onPressed: onCancel,
            style: dangerButtonStyle(c),
            child: const Text('Cancel class'),
          ),
      ],
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: HiCoachShape.space8,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 18, color: c.grey),
        ),
        Expanded(
          child: HcWholeWords(
            text,
            style: HiCoachText.bodyText.copyWith(color: c.ink),
          ),
        ),
      ],
    );
  }
}

/// How the class is filling, or that it has ended, on Emerald 50, with "Share
/// the link" while someone can still join through it.
class _Joined extends StatelessWidget {
  const _Joined({required this.details, required this.onShare});

  final GroupClassDetails details;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(HiCoachShape.space16),
      decoration: BoxDecoration(
        color: c.emerald50,
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space8,
        children: [
          Row(
            spacing: HiCoachShape.space8,
            children: [
              Icon(Symbols.groups_rounded, size: 20, color: c.emerald800),
              Expanded(
                child: Text(
                  details.joinedLine,
                  style: HiCoachText.bodyStrong.copyWith(color: c.emerald800),
                ),
              ),
            ],
          ),
          if (details.lines.isNotEmpty)
            Text(
              details.lines.join(' '),
              style: HiCoachText.label.copyWith(color: c.emerald800),
            ),
          if (details.canShare) ...[
            const SizedBox(height: HiCoachShape.space4),
            FilledButton.icon(
              onPressed: onShare,
              icon: const Icon(Symbols.ios_share_rounded, size: 18),
              label: const Text('Share the link'),
            ),
          ],
        ],
      ),
    );
  }
}

/// Students in a box, one to a row.
class _StudentList extends StatelessWidget {
  const _StudentList({required this.students});

  final List<ClassStudent> students;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: context.colors.paper,
      border: Border.all(color: context.colors.line),
      borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
    ),
    child: Column(
      children: [
        for (final (i, student) in students.indexed)
          _StudentRow(student: student, first: i == 0),
      ],
    ),
  );
}

/// "Chloe", with "Lisa Moh pays" under it when a parent pays, and "Pays
/// monthly" or "Lisa Moh pays monthly" for someone whose month, paid before
/// monthly payments were taken out, covers this class. On the waiting list,
/// "Joins automatically" or "Asked to be told". "Not paid yet" stands beside the
/// name of someone whose place is still owed for, and what the bank did with a
/// disputed payment under it.
class _StudentRow extends StatelessWidget {
  const _StudentRow({required this.student, required this.first});

  final ClassStudent student;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final payer = student.payerName;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: HiCoachShape.space16,
        vertical: HiCoachShape.space12,
      ),
      decoration: BoxDecoration(
        border: first ? null : Border(top: BorderSide(color: c.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          if (student.unpaidLine case final line?)
            HcLabelAndValue(
              label: HcWholeWords(
                student.label,
                style: HiCoachText.bodyStrong.copyWith(color: c.ink),
              ),
              value: Text(
                line,
                style: HiCoachText.label.copyWith(color: c.grey),
              ),
            )
          else
            HcWholeWords(
              student.label,
              style: HiCoachText.bodyStrong.copyWith(color: c.ink),
            ),
          if (payer != null || student.paysMonthly)
            Text(
              '${payer == null ? 'Pays' : '$payer pays'}'
              '${student.paysMonthly ? ' monthly' : ''}',
              style: HiCoachText.caption.copyWith(color: c.grey),
            ),
          for (final line in [?student.wayLine, ?student.disputeLine])
            Text(line, style: HiCoachText.caption.copyWith(color: c.grey)),
        ],
      ),
    );
  }
}

/// "2 students" on the left; "S$90 each" and "S$60 an hour" on the right. In a
/// class of 1 hour they are the same, and only the first is said.
class _RateRow extends StatelessWidget {
  const _RateRow({required this.rate, required this.first});

  final ClassRate rate;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: HiCoachShape.space16,
        vertical: HiCoachShape.space12,
      ),
      decoration: BoxDecoration(
        border: first ? null : Border(top: BorderSide(color: c.line)),
      ),
      child: HcLabelAndValue(
        label: Text(
          rate.label,
          style: HiCoachText.bodyStrong.copyWith(color: c.ink),
        ),
        value: Column(
          // With large text it goes under the label, in line with it.
          crossAxisAlignment: HcLayout.largeTextOf(context)
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.end,
          spacing: 2,
          children: [
            Text(
              rate.students == 1 ? rate.price : '${rate.price} each',
              style: HiCoachText.bodyStrong.copyWith(color: c.ink),
            ),
            if (rate.hourlyRate != rate.price)
              Text(
                '${rate.hourlyRate} an hour',
                style: HiCoachText.caption.copyWith(color: c.grey),
              ),
          ],
        ),
      ),
    );
  }
}
