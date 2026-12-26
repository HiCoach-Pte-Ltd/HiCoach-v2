import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/format/sg_format.dart';
import '../../core/api/api_error.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/ink_band.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart' show HcList;
import '../../core/widgets/page_band.dart';
import '../../core/widgets/page_foot.dart';
import '../../core/widgets/page_list.dart';
import '../../core/widgets/phone_back.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/slot_chip.dart';
import '../../core/widgets/typed_text.dart';
import '../../core/widgets/whole_text.dart';
import 'student_models.dart';
import 'student_page.dart';
import 'student_providers.dart';

/// Asking the coach to move lesson [id] (spec, "Student side, 8 Dec 2026"):
/// for a weekly lesson, what to move and until when; then the coach's free
/// times day by day, an optional note, and the API's button. Every word and
/// every time is the API's. Once sent, the lesson's page shows the API's
/// notice and the request.
class StudentMoveScreen extends ConsumerStatefulWidget {
  const StudentMoveScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<StudentMoveScreen> createState() => _StudentMoveScreenState();
}

class _StudentMoveScreenState extends ConsumerState<StudentMoveScreen> {
  String? _scope;
  String? _untilOn;

  /// The `value` of each time picked, in the order picked.
  List<String> _picked = const [];
  final _note = TextEditingController();

  /// The request is on its way: every button is off until it lands.
  bool _sending = false;
  String? _refusal;

  ({String id, String? scope, String? untilOn}) get _key =>
      (id: widget.id, scope: _scope, untilOn: _untilOn);

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _leaveSent() => leaveSaved(context, Routes.studentLesson(widget.id));

  void _leave() => context.canPop()
      ? context.pop()
      : context.go(Routes.studentLesson(widget.id));

  /// Whether Back goes one step back on this screen: from the times to the
  /// weekly lesson's dates or to what to move, with nothing on its way.
  bool get _hasStepBack => _scope != null && !_sending;

  void _back() {
    if (!_hasStepBack) {
      TypedText.of(context)?.leave(
        context,
        _leave,
        when: !_sending && _note.text.trim().isNotEmpty,
      );
      return;
    }
    setState(() {
      _untilOn == null ? _scope = null : _untilOn = null;
      _picked = const [];
      _refusal = null;
    });
  }

  /// The times picked that the screen still offers: after it is read again,
  /// one that went is no longer picked.
  List<String> _live(MoveSheet sheet) {
    final offered = sheet.offered;
    return [
      for (final value in _picked)
        if (offered.contains(value)) value,
    ];
  }

  void _pick(MoveSheet sheet, String value) => setState(() {
    _refusal = null;
    final live = _live(sheet);
    if (sheet.oneTime) {
      _picked = [value];
    } else if (live.contains(value)) {
      _picked = [...live]..remove(value);
    } else {
      // The coach's limit is the API's to say (too_many_times).
      _picked = [...live, value];
    }
  });

  Future<void> _send(MoveSheet sheet) async {
    final times = _live(sheet);
    if (_sending || times.isEmpty) return;
    setState(() {
      _sending = true;
      _refusal = null;
    });
    final note = _note.text.trim();
    final messenger = ScaffoldMessenger.of(context);
    try {
      final open = await changeLesson(
        this,
        studentLessonProvider(widget.id),
        Routes.studentLesson(widget.id),
        (lesson) => lesson.change(
          'move',
          body: {
            'times': times,
            'scope': ?sheet.scope,
            'until_on': ?sheet.untilOn,
            'shown': ?sheet.shown,
            if (note.isNotEmpty) 'note': note,
          },
        ),
      );
      if (open) _leaveSent();
    } on Object catch (e) {
      if (!mounted || (e is ApiError && e.status == 401)) return;
      if (e is ApiError && e.status == 404) {
        return leaveGoneLesson(context, e.message);
      }
      // A lost answer may have been a yes, and a second tap is then refused:
      // the lesson's page shows the request.
      if (answerLost(e) || (e is ApiError && e.status == 409)) {
        final now = await ref
            .read(studentLessonProvider(widget.id).notifier)
            .readAgain();
        if (now != null && now.buttons.move == null) {
          if (now.ownRequest == null) sayNotice(messenger, refusalMessage(e));
          if (stillOpen(this)) _leaveSent();
          return;
        }
        if (saidOnceClosed(this, messenger, e)) return;
      }
      setState(() {
        _sending = false;
        _refusal = refusalMessage(e);
        // A time that went meanwhile, or the lesson was moved: the sheet is
        // read again.
        if (e is ApiError &&
            (e.code == 'slot_not_offered' || e.code == shownChanged)) {
          ref.invalidate(moveSheetProvider(_key));
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    ref.listen(moveSheetProvider(_key), (_, next) {
      if (next.error case ApiError(status: 404, :final message)) {
        leaveGoneLesson(context, message);
      } else if (refused(next.error)) {
        // Cancelled or started since: the lesson's page under this one is as
        // old, and is read again.
        ref.read(studentLessonProvider(widget.id).notifier).readAgain();
      }
    });
    final state = ref.watch(moveSheetProvider(_key));
    // A re-read after "no longer free" keeps the times shown, so the refusal
    // can be scrolled to; only the first read and a failed one have none.
    final sheet = state.hasError ? null : state.value;
    return ListenableBuilder(
      listenable: _note,
      builder: (context, child) => PopScope(
        canPop:
            !_hasStepBack &&
            _note.text.trim().isEmpty &&
            !nothingUnder(context),
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
        },
        child: child!,
      ),
      child: Scaffold(
        backgroundColor: c.paper2,
        body: Column(
          children: [
            AnnotatedRegion<SystemUiOverlayStyle>(
              value: lightStatusBar,
              child: Container(
                height: MediaQuery.paddingOf(context).top,
                color: c.ink,
              ),
            ),
            Expanded(
              child: HcPageFoot(
                foot: sheet == null ? null : _foot(context, sheet),
                // The band scrolls away with the rest, so large text keeps
                // room for the times.
                page: (end) => HcPageList(
                  padding: EdgeInsets.zero,
                  end: end,
                  children: [
                    _Band(title: sheet?.title, onBack: _back),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        HiCoachShape.space20,
                        HiCoachShape.space16,
                        HiCoachShape.space20,
                        HiCoachShape.space32,
                      ),
                      child: sheet == null
                          ? StudentNotLoaded.ofLesson(
                              state: state,
                              failed: refusalMessage(state.error ?? ''),
                              onRetry: () =>
                                  ref.invalidate(moveSheetProvider(_key)),
                              onWayOn: _leave,
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: HiCoachShape.space20,
                              children: _steps(context, sheet),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _foot(BuildContext context, MoveSheet sheet) => MoveFooter(
    keepLabel: sheet.keepLabel,
    button:
        sheet.button ?? (sheet.coachSlug == null ? null : sheet.messageLabel),
    sending: _sending,
    chosen: chosenTimes(sheet.days, _live(sheet)),
    onKeep: _sending
        ? null
        : () =>
              TypedText.of(context)
                  ?.leave(context, _leave, when: _note.text.trim().isNotEmpty),
    onSend: _sending
        ? null
        : sheet.button != null
        ? (_live(sheet).isEmpty ? null : () => _send(sheet))
        : () => context.push(Routes.studentChat(sheet.coachSlug!)),
  );

  List<Widget> _steps(BuildContext context, MoveSheet sheet) {
    final c = context.colors;
    // What to move: "This lesson only", "Until a date", "This and all future
    // lessons", each with what it means.
    if (sheet.scopeChoices.isNotEmpty) {
      return [
        HcList(
          children: [
            for (final choice in sheet.scopeChoices)
              HcListRow(
                icon: switch (choice.scope) {
                  'until' => Symbols.date_range_rounded,
                  'all_later' => Symbols.repeat_rounded,
                  _ => Symbols.event_rounded,
                },
                title: choice.label,
                sub: choice.hint,
                onTap: () => setState(() => _scope = choice.scope),
              ),
          ],
        ),
      ];
    }
    // Until when: the weekly lesson's next dates.
    if (sheet.untilChoices.isNotEmpty) {
      return [
        if (sheet.untilHint case final hint?)
          Text(hint, style: HiCoachText.bodyText.copyWith(color: c.ink)),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HiCoachShape.space8,
          children: [
            if (sheet.untilLabel case final label?) HcSectionLabel(label),
            HcList(
              children: [
                for (final choice in sheet.untilChoices)
                  HcListRow(
                    icon: Symbols.calendar_today_rounded,
                    title: choice.label,
                    onTap: () => setState(() => _untilOn = choice.value),
                  ),
              ],
            ),
          ],
        ),
      ];
    }
    return [
      for (final line in sheet.introLines)
        Text(
          SgFormat.wholeTimes(line),
          style: HiCoachText.bodyText.copyWith(color: c.ink),
        ),
      if (sheet.noneLine case final none?)
        Text(
          SgFormat.wholeTimes(none),
          style: HiCoachText.bodyStrong.copyWith(color: c.ink),
        ),
      if (sheet.busyLine case final line?)
        Text(
          SgFormat.wholeTimes(line),
          style: HiCoachText.label.copyWith(color: c.grey),
        ),
      if (sheet.suggested case final suggested?)
        MoveTimesDay(
          day: suggested,
          dated: true,
          picked: _live(sheet),
          onPick: _sending ? null : (value) => _pick(sheet, value),
        ),
      if (sheet.days.isNotEmpty)
        MoveDays(
          days: sheet.days,
          fold: sheet.fold,
          picked: _live(sheet),
          onPick: _sending ? null : (value) => _pick(sheet, value),
        ),
      if (sheet.noteLabel case final label?)
        HcTextField(
          label: label,
          controller: _note,
          enabled: !_sending,
          maxLength: sheet.noteMax,
          maxLines: 4,
          keyboardType: TextInputType.multiline,
          textCapitalization: TextCapitalization.sentences,
        ),
      if (_refusal case final refusal?) StudentRefusal(refusal),
    ];
  }
}

/// The dark top: Back, and what is being asked.
class _Band extends StatelessWidget {
  const _Band({required this.title, required this.onBack});

  final String? title;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HcInkBand(
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        HiCoachShape.space12,
        HiCoachShape.space20,
        HiCoachShape.space20,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: HiCoachShape.space8,
        children: [
          Transform.translate(
            offset: const Offset(-HiCoachShape.space12, 0),
            child: IconButton(
              tooltip: 'Back',
              onPressed: onBack,
              icon: Icon(Symbols.chevron_left_rounded, color: c.paper),
            ),
          ),
          if (title case final title?)
            HcPageName(
              child: HcWholeWords(
                SgFormat.wholeTimes(title),
                style: HiCoachText.title2.copyWith(color: c.paper),
              ),
            ),
        ],
      ),
    );
  }
}

/// The times picked in words, earliest first ("Sun 13 Dec, 9:00 am; Wed 16 Dec,
/// 7:00 am"), for beside the button: the times themselves can be scrolled or
/// folded away. A [suggested] time's label has its day in it already. Null with
/// none picked.
String? chosenTimes(
  List<MoveDay> days,
  List<String> picked, {
  MoveDay? suggested,
}) {
  final words = {
    for (final slot in [...?suggested?.slots]) slot.value: slot.label,
    for (final day in days)
      for (final slot in day.slots) slot.value: '${day.label}, ${slot.label}',
  };
  final said = [
    for (final value in [...picked]..sort()) ?words[value],
  ];
  return said.isEmpty ? null : said.join('; ');
}

/// The coach's days with their free times. A long list shows the days around
/// the lesson, with a button above that opens the earlier ones in place and one
/// below for the later ones, as on hicoach.app, so the note under them stays
/// near. Also a skipped week's, which starts at its first day.
class MoveDays extends StatefulWidget {
  const MoveDays({
    super.key,
    required this.days,
    required this.fold,
    required this.picked,
    required this.onPick,
    this.full = false,
  });

  final List<MoveDay> days;
  final DayFold? fold;
  final List<String> picked;
  final ValueChanged<String>? onPick;
  final bool full;

  @override
  State<MoveDays> createState() => _MoveDaysState();
}

class _MoveDaysState extends State<MoveDays> {
  bool _earlierOpen = false;
  bool _laterOpen = false;

  @override
  Widget build(BuildContext context) {
    final fold = widget.fold;
    final days = widget.days;
    final first = fold?.firstShown ?? 0;
    final last = first + (fold?.firstDays ?? days.length);
    Widget day(MoveDay day) => MoveTimesDay(
      day: day,
      picked: widget.picked,
      full: widget.full,
      onPick: widget.onPick,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space20,
      children: [
        if (fold?.earlier case final label?) ...[
          _DaysButton(
            label: _earlierOpen ? fold!.fewer : label,
            open: _earlierOpen,
            onPressed: () => setState(() => _earlierOpen = !_earlierOpen),
          ),
          if (_earlierOpen)
            for (final d in days.take(first)) day(d),
        ],
        for (final d in days.take(last).skip(first)) day(d),
        if (fold?.more case final label?) ...[
          _DaysButton(
            label: _laterOpen ? fold!.fewer : label,
            open: _laterOpen,
            onPressed: () => setState(() => _laterOpen = !_laterOpen),
          ),
          if (_laterOpen)
            for (final d in days.skip(last)) day(d),
        ],
      ],
    );
  }
}

/// Opens and closes the days before or after the ones that show.
class _DaysButton extends StatelessWidget {
  const _DaysButton({
    required this.label,
    required this.open,
    required this.onPressed,
  });

  final String label;
  final bool open;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: onPressed,
    icon: Icon(
      open
          ? Symbols.keyboard_arrow_up_rounded
          : Symbols.keyboard_arrow_down_rounded,
    ),
    iconAlignment: IconAlignment.end,
    // Inside the button, so it is read out with the button's words.
    label: Semantics(expanded: open, child: Text(label)),
  );
}

/// "Sun 13 Dec" and its free times, three to a row (fewer with larger text).
/// A time's note (the weeks a change to the weekly lesson leaves out) shows
/// under the day once that time is picked, before anything is sent. Also the
/// times of a skipped week.
class MoveTimesDay extends StatelessWidget {
  const MoveTimesDay({
    super.key,
    required this.day,
    required this.picked,
    required this.onPick,
    this.full = false,
    this.dated = false,
  });

  final MoveDay day;

  /// The suggested times: each says its day, so it needs more room.
  final bool dated;
  final List<String> picked;
  final ValueChanged<String>? onPick;

  /// As many times are picked as the API takes: the others are off until one
  /// is dropped.
  final bool full;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final notes = [
      for (final slot in day.slots)
        if (slot.note != null && picked.contains(slot.value)) slot.note!,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space8,
      children: [
        HcSectionLabel(day.label),
        LayoutBuilder(
          builder: (context, box) {
            const gap = HiCoachShape.space8;
            // Room for "Chosen" or "Busy for you" under a time: three to a
            // row on a phone. With their day they stay two to a row on an
            // iPad, where a third split "8:00 am" over two lines.
            final least = (dated ? 152 : 96) * HcLayout.textSizeOf(context);
            final columns = ((box.maxWidth + gap) / (least + gap))
                .floor()
                .clamp(1, dated ? 2 : 3);
            final width = (box.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final slot in day.slots)
                  SizedBox(
                    width: width,
                    child: HcSlotChip(
                      time: SgFormat.wholeTimes(slot.label),
                      state: picked.contains(slot.value)
                          ? SlotChipState.chosen
                          : full
                          ? SlotChipState.off
                          : SlotChipState.free,
                      freeNote: slot.busy,
                      semanticLabel: [
                        day.label,
                        slot.label,
                        if (picked.contains(slot.value))
                          'chosen'
                        else
                          ?slot.busy,
                      ].join(', '),
                      onTap: onPick == null ? null : () => onPick!(slot.value),
                    ),
                  ),
              ],
            );
          },
        ),
        for (final note in notes)
          Text(note, style: HiCoachText.label.copyWith(color: c.ink)),
      ],
    );
  }
}

/// The [chosen] times, the API's button, and the way out without asking. Also a
/// skipped week's, with what the times cost ([moneyLine]) and a [refusal] that
/// belongs to no field above the button.
class MoveFooter extends StatelessWidget {
  const MoveFooter({
    super.key,
    required this.keepLabel,
    required this.button,
    required this.onKeep,
    required this.onSend,
    this.sending = false,
    this.chosen,
    this.moneyLine,
    this.refusal,
  });

  final String keepLabel;
  final String? button;
  final VoidCallback? onKeep;
  final VoidCallback? onSend;

  /// The button's request is on its way.
  final bool sending;
  final String? chosen;
  final String? moneyLine;
  final String? refusal;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final said = Padding(
      padding: const EdgeInsets.only(bottom: HiCoachShape.space4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space4,
        children: [
          if (refusal case final refusal?) StudentRefusal(refusal),
          if (moneyLine case final line?)
            Semantics(
              liveRegion: true,
              child: Text(
                SgFormat.wholeTimes(line),
                style: HiCoachText.label.copyWith(color: c.grey),
              ),
            ),
          if (chosen case final chosen?)
            Text(
              SgFormat.wholeTimes(chosen),
              style: HiCoachText.labelStrong.copyWith(color: c.ink),
            ),
        ],
      ),
    );
    return Container(
      decoration: BoxDecoration(
        color: c.paper,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            HiCoachShape.space20,
            HiCoachShape.space12,
            HiCoachShape.space20,
            HiCoachShape.space12,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: HiCoachShape.space4,
            children: [
              // Large text shows them whole: a bar too tall for that goes to
              // the end of the page (HcPageFoot).
              if (chosen != null || moneyLine != null || refusal != null)
                if (HcLayout.largeTextOf(context))
                  said
                else
                  // A long list scrolls inside this much, so it never crowds
                  // the times out. The refusal and the money are first, so it
                  // doesn't hide them.
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(context).height * 0.15,
                    ),
                    child: SingleChildScrollView(child: said),
                  ),
              if (button case final button?)
                FilledButton(
                  onPressed: onSend,
                  child: sending
                      ? StudentSending(label: button)
                      : Text(button, textAlign: TextAlign.center),
                ),
              TextButton(
                onPressed: onKeep,
                child: Text(keepLabel, textAlign: TextAlign.center),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
