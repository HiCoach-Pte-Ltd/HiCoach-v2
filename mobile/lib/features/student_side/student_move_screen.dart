import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/ink_band.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart' show HcList;
import '../../core/widgets/section_label.dart';
import '../../core/widgets/slot_chip.dart';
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

  /// The refusal said in the list, scrolled into view when it shows.
  final _refusalKey = GlobalKey();

  ({String id, String? scope, String? untilOn}) get _key =>
      (id: widget.id, scope: _scope, untilOn: _untilOn);

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _leave() => context.canPop()
      ? context.pop()
      : context.go(Routes.studentLesson(widget.id));

  void _pick(MoveSheet sheet, String value) => setState(() {
    _refusal = null;
    if (sheet.oneTime) {
      _picked = [value];
    } else if (_picked.contains(value)) {
      _picked = [..._picked]..remove(value);
    } else {
      // The coach's limit is the API's to say (too_many_times).
      _picked = [..._picked, value];
    }
  });

  Future<void> _send(MoveSheet sheet) async {
    if (_sending || _picked.isEmpty) return;
    setState(() {
      _sending = true;
      _refusal = null;
    });
    final note = _note.text.trim();
    try {
      await ref
          .read(studentLessonProvider(widget.id).notifier)
          .change(
            'move',
            body: {
              'times': _picked,
              'scope': ?sheet.scope,
              'until_on': ?sheet.untilOn,
              if (note.isNotEmpty) 'note': note,
            },
          );
      if (mounted) _leave();
    } on Object catch (e) {
      if (!mounted || (e is ApiError && e.status == 401)) return;
      if (e is ApiError && e.status == 404) {
        return leaveGoneLesson(context, e.message);
      }
      setState(() {
        _sending = false;
        _refusal = refusalMessage(e);
        // A time that went meanwhile: the times are read again.
        if (e is ApiError && e.code == 'slot_not_offered') {
          _picked = const [];
          ref.invalidate(moveSheetProvider(_key));
        }
      });
      _showRefusal();
    }
  }

  /// Brings the refusal into view, at once with reduced motion.
  void _showRefusal() {
    final still = MediaQuery.disableAnimationsOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _refusalKey.currentContext;
      if (target == null || !target.mounted) return;
      Scrollable.ensureVisible(
        target,
        alignment: 0.3,
        duration: still ? Duration.zero : const Duration(milliseconds: 250),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    ref.listen(moveSheetProvider(_key), (_, next) {
      if (next.error case ApiError(status: 404, :final message)) {
        leaveGoneLesson(context, message);
      }
    });
    final state = ref.watch(moveSheetProvider(_key));
    // A re-read after "no longer free" keeps the times shown, so the refusal
    // can be scrolled to; only the first read and a failed one have none.
    final sheet = state.hasError ? null : state.value;
    final picking = sheet != null && sheet.button != null;
    return Scaffold(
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
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              // The band scrolls away with the rest, so large text keeps
              // room for the times.
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  _Band(title: sheet?.title, onBack: _leave),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      HiCoachShape.space20,
                      HiCoachShape.space16,
                      HiCoachShape.space20,
                      HiCoachShape.space32,
                    ),
                    child: sheet == null
                        ? StudentNotLoaded(
                            state: state,
                            failed: refusalMessage(state.error ?? ''),
                            onRetry: () =>
                                ref.invalidate(moveSheetProvider(_key)),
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
          if (sheet != null)
            MoveFooter(
              keepLabel: sheet.keepLabel,
              button: sheet.button,
              onKeep: _sending ? null : _leave,
              onSend: picking && _picked.isNotEmpty && !_sending
                  ? () => _send(sheet)
                  : null,
            ),
        ],
      ),
    );
  }

  List<Widget> _steps(BuildContext context, MoveSheet sheet) {
    final c = context.colors;
    // What to move: "This lesson only", "Until a date", "This and all later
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
        Text(line, style: HiCoachText.bodyText.copyWith(color: c.ink)),
      if (sheet.noneLine case final none?)
        Text(none, style: HiCoachText.bodyStrong.copyWith(color: c.ink)),
      for (final day in sheet.days)
        MoveTimesDay(
          day: day,
          picked: _picked,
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
      if (_refusal case final refusal?)
        KeyedSubtree(key: _refusalKey, child: StudentRefusal(refusal)),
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
            Semantics(
              header: true,
              child: Text(
                title,
                style: HiCoachText.title2.copyWith(color: c.paper),
              ),
            ),
        ],
      ),
    );
  }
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
  });

  final MoveDay day;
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
            // Room for "Chosen" under a time: three to a row on a phone.
            final least = MediaQuery.textScalerOf(context).scale(96);
            final columns = ((box.maxWidth + gap) / (least + gap))
                .floor()
                .clamp(1, 3);
            final width = (box.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final slot in day.slots)
                  SizedBox(
                    width: width,
                    child: HcSlotChip(
                      time: slot.label,
                      state: picked.contains(slot.value)
                          ? SlotChipState.chosen
                          : full
                          ? SlotChipState.off
                          : SlotChipState.free,
                      semanticLabel: picked.contains(slot.value)
                          ? '${day.label}, ${slot.label}, chosen'
                          : '${day.label}, ${slot.label}',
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

/// The API's button, and the way out without asking. Also a skipped week's,
/// with a [refusal] that belongs to no field above the button.
class MoveFooter extends StatelessWidget {
  const MoveFooter({
    super.key,
    required this.keepLabel,
    required this.button,
    required this.onKeep,
    required this.onSend,
    this.refusal,
  });

  final String keepLabel;
  final String? button;
  final VoidCallback? onKeep;
  final VoidCallback? onSend;
  final String? refusal;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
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
              if (refusal case final refusal?)
                // A long sentence at large text scrolls inside this much, so
                // it never crowds the times out.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * 0.15,
                  ),
                  child: SingleChildScrollView(
                    child: Padding(
                      padding: const EdgeInsets.only(
                        bottom: HiCoachShape.space4,
                      ),
                      child: StudentRefusal(refusal),
                    ),
                  ),
                ),
              if (button case final button?)
                FilledButton(onPressed: onSend, child: Text(button)),
              TextButton(
                onPressed: onKeep,
                style: TextButton.styleFrom(foregroundColor: c.ink),
                child: Text(keepLabel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
