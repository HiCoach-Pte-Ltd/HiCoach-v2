import 'dart:async';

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
import '../../core/widgets/refusal.dart';
import '../../core/widgets/class_card.dart';
import '../../core/widgets/leave_unsaved.dart';
import '../../core/widgets/lesson_card.dart';
import '../../core/widgets/not_loaded.dart';
import '../../core/widgets/page_band.dart';
import '../../core/widgets/phone_back.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/section_label.dart';
import 'student_card.dart';
import 'student_page_controller.dart';
import 'student_page_models.dart';

/// One student's page (docs/superpowers/specs/2026-12-10-student-page-design.md):
/// their card as on Students, the coach's private note, the lessons coming up
/// and the lessons before, 20 at a time.
class StudentScreen extends ConsumerWidget {
  const StudentScreen({super.key, required this.learnerId});

  final String learnerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final provider = studentPageProvider(learnerId);
    final state = ref.watch(provider);
    final page = state.value;
    return HcInnerPage(
      onRefresh: () => ref.refresh(provider.future),
      band: HcPageBand(
        onBack: () => leavePage(context, Routes.students),
        title: page?.student.name,
        about: page?.student.whoLine,
      ),
      fill: page != null
          ? null
          : state.hasError
          ? Padding(
              padding: const EdgeInsets.all(HiCoachShape.margin),
              child: HcNotLoaded(
                error: state.error,
                failed: "Couldn't load this student.",
                onRetry: () => ref.invalidate(provider),
                wayOnLabel: 'Go to your students',
                wayOn: Routes.students,
              ),
            )
          : CircularProgressIndicator(color: c.emerald700),
      children: [
        if (page != null)
          ..._page(context, ref, page, ref.watch(clockProvider)()),
      ],
    );
  }

  List<Widget> _page(
    BuildContext context,
    WidgetRef ref,
    StudentPage page,
    DateTime now,
  ) {
    final c = context.colors;
    final empty = HiCoachText.label.copyWith(color: c.grey);
    // The lesson or class may be changed there (moved, cancelled, its charge
    // waived), so the page is read again on the way back.
    Future<void> open(String route) async {
      await context.push(route);
      if (context.mounted) ref.invalidate(studentPageProvider(learnerId));
    }

    final comingUp = <(DateTime, Widget)>[
      for (final lesson in page.comingUp)
        (
          lesson.startsAt,
          HcLessonCard(
            lesson: lesson,
            onTap: () => open(Routes.lesson(lesson.id)),
          ),
        ),
      for (final groupClass in page.classesComingUp)
        (
          groupClass.startsAt,
          HcClassCard(
            groupClass: groupClass,
            onTap: () => open(Routes.groupClass(groupClass.id)),
          ),
        ),
    ]..sort((a, b) => a.$1.compareTo(b.$1));

    return [
      StudentCard(student: page.student, packagesOnOffer: page.packagesOnOffer),
      const SizedBox(height: HiCoachShape.space24),
      const HcSectionLabel('Your note'),
      const SizedBox(height: HiCoachShape.space8),
      _NoteBox(learnerId: learnerId, name: page.student.name, note: page.note),
      const SizedBox(height: HiCoachShape.space24),
      const HcSectionLabel('Coming up'),
      const SizedBox(height: HiCoachShape.space8),
      if (comingUp.isEmpty) Text('Nothing booked', style: empty),
      // A card shows the time, not the day, so the day goes above.
      for (final (startsAt, card) in comingUp) ...[
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: HiCoachShape.space4),
          child: Text(
            SgFormat.day(SgFormat.toSingapore(startsAt)),
            style: HiCoachText.labelStrong.copyWith(color: c.ink),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: HiCoachShape.space12),
          child: card,
        ),
      ],
      const SizedBox(height: HiCoachShape.space12),
      const HcSectionLabel('History'),
      const SizedBox(height: HiCoachShape.space8),
      if (page.history.isEmpty)
        Text('No lessons yet', style: empty)
      else
        _History(
          rows: page.history,
          now: now,
          onOpen: (row) => open(
            row.classTitle == null
                ? Routes.lesson(row.id)
                : Routes.groupClass(row.id),
          ),
        ),
      if (page.nextPage != null) ...[
        const SizedBox(height: HiCoachShape.space12),
        _ShowMore(learnerId: learnerId),
      ],
    ];
  }
}

void _say(BuildContext context, String message) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(message)));

/// Whether the student's page may close, however the coach leaves it (Back,
/// the menu on a computer, a notice): with a note typed and not saved, they
/// are asked first.
FutureOr<bool> mayLeaveStudent(BuildContext context, String learnerId) =>
    mayLeaveUnsaved(
      context,
      unsaved: (container) =>
          container.read(studentPageProvider(learnerId).notifier).noteUnsaved,
      what: "What you typed in your note isn't saved yet.",
      stay: 'Keep writing',
    );

/// The coach's one note about the student. Save is on only once the text
/// differs from what is saved; a failed save keeps the text and says why.
class _NoteBox extends ConsumerStatefulWidget {
  const _NoteBox({
    required this.learnerId,
    required this.name,
    required this.note,
  });

  final String learnerId;
  final String name;
  final StudentNote? note;

  @override
  ConsumerState<_NoteBox> createState() => _NoteBoxState();
}

class _NoteBoxState extends ConsumerState<_NoteBox>
    with AutomaticKeepAliveClientMixin {
  // Kept while scrolled out of sight, so typed text isn't lost.
  @override
  bool get wantKeepAlive => true;

  late final _text = TextEditingController(text: widget.note?.text ?? '');

  /// The words on their way to the server, or null when none are.
  String? _saving;

  /// Without spaces at its ends, as [_changed] compares it: a note may have
  /// come from the old app with some.
  String get _saved => (widget.note?.text ?? '').trim();
  bool get _changed => _text.text.trim() != _saved;

  /// The note the box was filled from. With words typed since, another one on
  /// the page came from another phone: it is shown under them.
  late String _from;

  @override
  void initState() {
    super.initState();
    _from = _saved;
  }

  @override
  void didUpdateWidget(_NoteBox old) {
    super.didUpdateWidget(old);
    // A note read again (pull to refresh, or just saved) replaces the box's
    // text, unless the coach has typed something of their own since.
    final before = (old.note?.text ?? '').trim();
    if (_saved != before && _text.text.trim() == before) {
      _text.text = _saved;
      _from = _saved;
    } else if (!_changed || _saved == _saving) {
      _from = _saved;
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final text = _text.text.trim();
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = text);
    try {
      await ref
          .read(studentPageProvider(widget.learnerId).notifier)
          .saveNote(text, shown: _saved);
      // Anything typed since Save stays, to be saved next.
      if (mounted && _text.text.trim() == text) _text.text = text;
    } on ApiError catch (e) {
      // Said under the box, with the note there is now.
      final said = mounted && e.code == noteChanged;
      if (e.status != 401 && !said) {
        _notSaved(
          messenger,
          e.message,
          perhaps: const {'no_answer', 'unexpected_response'}.contains(e.code),
        );
      }
    } on FormatException {
      _notSaved(messenger, unreadableAnswer, perhaps: true);
    } finally {
      if (mounted) setState(() => _saving = null);
    }
  }

  /// Says why the note wasn't saved, and which note once the coach has left
  /// the page. [perhaps]: the answer was lost, so it may have been saved.
  void _notSaved(
    ScaffoldMessengerState messenger,
    String why, {
    required bool perhaps,
  }) {
    final what = perhaps ? 'may not be saved' : "wasn't saved";
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            mounted ? why : 'Your note about ${widget.name} $what. $why',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.colors;
    final note = widget.note;
    final unsaved = _changed && _text.text.trim() != _saving;
    ref.read(studentPageProvider(widget.learnerId).notifier).noteUnsaved =
        unsaved;
    // The question itself is asked by the route (mayLeaveStudent). This stops
    // the iPhone's edge swipe, which would slide the page away before asking.
    return PopScope(
      canPop: !unsaved,
      onPopInvokedWithResult: (didPop, _) {
        // With nothing under the page its band answers Back (HcPhoneBack).
        if (!didPop && !nothingUnder(context)) {
          leavePage(context, Routes.students);
        }
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The box's name for a screen reader once there are words in it: the
          // example text, read until then, is gone.
          Semantics(
            label: _text.text.isEmpty ? null : 'Your note about ${widget.name}',
            child: TextField(
              controller: _text,
              onChanged: (_) => setState(() {}),
              minLines: 4,
              maxLines: 10,
              maxLength: 2000,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: 'Add a note about ${widget.name}. Only you see it.',
                counterText: '',
              ),
            ),
          ),
          if (_changed && _saved != _from) ...[
            const SizedBox(height: HiCoachShape.space8),
            HcRefusal(
              'You changed this on another phone or computer, after you '
              'opened it. ${note == null ? 'There is no note now.' : 'The note now:'}',
            ),
            if (note != null)
              SelectableText(
                note.text,
                style: HiCoachText.bodyText.copyWith(color: c.ink),
              ),
            const SizedBox(height: HiCoachShape.space4),
            Text(
              note == null
                  ? 'What you typed is still in the box. Save keeps it.'
                  : 'What you typed is still in the box. Save puts it in place '
                        'of this one.',
              style: HiCoachText.caption.copyWith(color: c.grey),
            ),
          ],
          const SizedBox(height: HiCoachShape.space8),
          Row(
            children: [
              Expanded(
                child: Text(
                  note == null
                      ? ''
                      : 'Saved ${note.savedOn} · only you see this',
                  style: HiCoachText.caption.copyWith(color: c.grey),
                ),
              ),
              const SizedBox(width: HiCoachShape.space8),
              FilledButton(
                onPressed: _changed && _saving == null ? _save : null,
                child: const Text('Save'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The finished lessons in one card, a row each: when and where on the left,
/// what happened on the right. Tapping a row opens the lesson.
class _History extends StatelessWidget {
  const _History({required this.rows, required this.now, required this.onOpen});

  final List<HistoryRow> rows;
  final DateTime now;
  final void Function(HistoryRow row) onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.paper,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, row) in rows.indexed) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: c.line),
            _HistoryRowTile(row: row, now: now, onTap: () => onOpen(row)),
          ],
        ],
      ),
    );
  }
}

class _HistoryRowTile extends StatelessWidget {
  const _HistoryRowTile({
    required this.row,
    required this.now,
    required this.onTap,
  });

  final HistoryRow row;
  final VoidCallback onTap;

  /// A lesson of an earlier year says its year ("Mon 8 Dec 2025").
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final start = SgFormat.toSingapore(row.startsAt);
    final end = SgFormat.toSingapore(row.endsAt);
    final place = row.locationName;
    return HcPressable(
      onTap: onTap,
      builder: (context, pressed) => Container(
        color: pressed ? c.emerald50 : null,
        padding: const EdgeInsets.symmetric(
          horizontal: HiCoachShape.space16,
          vertical: HiCoachShape.space12,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    SgFormat.pastDay(start, now),
                    style: HiCoachText.labelStrong.copyWith(color: c.ink),
                  ),
                  Text(
                    SgFormat.times(start, end),
                    style: HiCoachText.caption.copyWith(color: c.grey),
                  ),
                  if (row.classTitle case final title?)
                    Text(
                      title,
                      style: HiCoachText.caption.copyWith(color: c.grey),
                    ),
                  if (place != null)
                    Text(
                      place,
                      style: HiCoachText.caption.copyWith(color: c.grey),
                    ),
                ],
              ),
            ),
            const SizedBox(width: HiCoachShape.space12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 150),
              child: Text(
                row.outcome,
                textAlign: TextAlign.end,
                style: HiCoachText.label.copyWith(color: c.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Loads the next 20 lessons of history; says so if it can't.
class _ShowMore extends ConsumerStatefulWidget {
  const _ShowMore({required this.learnerId});

  final String learnerId;

  @override
  ConsumerState<_ShowMore> createState() => _ShowMoreState();
}

class _ShowMoreState extends ConsumerState<_ShowMore> {
  bool _loading = false;

  Future<void> _more() async {
    setState(() => _loading = true);
    try {
      await ref.read(studentPageProvider(widget.learnerId).notifier).showMore();
    } on ApiError catch (e) {
      if (mounted) _say(context, e.message);
    } on FormatException {
      if (mounted) {
        _say(context, unreadableAnswer);
      }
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
