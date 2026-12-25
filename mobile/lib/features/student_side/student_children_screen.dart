import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/empty_state_card.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/whole_text.dart';
import '../lesson/series_scope_sheet.dart' show showLessonSheet;
import '../links/link_form_widgets.dart' show LinkDropdown;
import '../links/share_link_sheet.dart' show LinkAddressBox;
import 'account_models.dart';
import 'student_lesson_screen.dart' show StudentPageBand;
import 'student_page.dart';
import 'student_providers.dart';

/// "Your children" (spec, "Parents and children", "The app's Account tab and
/// Your children"): hicoach.app's page in its words. Each child with its
/// name and birth year to change, Remove (asked first) or why the child
/// stays, the other parents, and "Add another parent" or the link still
/// open; then "Add a child". Each change shows the API's notice and the
/// screen it answers with. A refusal says the server's sentence where the
/// person acted and keeps what was typed; one about a child reads the screen
/// again, as the other parent may have changed it. One change at a time: the
/// buttons are off while one is on its way.
class StudentChildrenScreen extends ConsumerStatefulWidget {
  const StudentChildrenScreen({super.key});

  @override
  ConsumerState<StudentChildrenScreen> createState() =>
      _StudentChildrenScreenState();
}

class _StudentChildrenScreenState extends ConsumerState<StudentChildrenScreen> {
  final _newName = TextEditingController();
  int? _newYear;

  /// Changed after a child is added, so the year list starts empty again.
  int _addForm = 0;
  bool _sending = false;

  /// The child whose removal was sent and whose answer was lost.
  String? _lostRemoval;

  /// The refusal and where it belongs: a child's id, or null for "Add a
  /// child".
  ({String? at, String message})? _refusal;

  @override
  void dispose() {
    _newName.dispose();
    super.dispose();
  }

  /// Sends one change; [done] runs once it has landed. [removed] is what to say
  /// when it removes the child [at] and did so before, its answer lost.
  Future<void> _send(
    String? at,
    Future<String> Function(ChildrenController children) change, {
    VoidCallback? done,
    String? removed,
  }) async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _refusal = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final children = ref.read(childrenProvider.notifier);
    try {
      final notice = await keepUntilDone(
        context,
        childrenProvider,
        () => change(children),
      );
      if (notice.isNotEmpty) sayNotice(messenger, notice);
      if (mounted) done?.call();
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      // A 401 is a sign-out the session is already acting on.
      if (e is ApiError && e.status == 401) return;
      final again = removed != null && _lostRemoval == at;
      if (removed != null && answerLost(e)) _lostRemoval = at;
      final message = again && e is ApiError && e.status == 404
          ? removed
          : refusalMessage(e);
      if (at != null && e is ApiError && e.status != 0) {
        final gone = await children.goneAfterReading(at);
        // The child's card has gone, and the refusal can't be said on it.
        if (gone) return sayNotice(messenger, message);
        if (saidOnceClosed(this, messenger, e)) return;
      }
      setState(() => _refusal = (at: at, message: message));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _add() => _send(
    null,
    (children) => children.add(_newName.text.trim(), _newYear),
    done: () => setState(() {
      _newName.clear();
      _newYear = null;
      _addForm++;
    }),
  );

  /// Asks before a change that can't be undone: "[label]?", with [label] as
  /// the button and [line] saying what it does. [name] is who stays otherwise.
  Future<bool> _sure(String label, String? line, String name) async =>
      await showLessonSheet<bool>(
        context,
        (_) => SureSheet(label: label, line: line, keepLabel: 'Keep $name'),
      ) ??
      false;

  Future<void> _remove(ChildEntry child, String label) async {
    if (_sending ||
        !await _sure(label, child.removeLine, child.name) ||
        !mounted) {
      return;
    }
    await _send(
      child.id,
      (children) => children.remove(child.id),
      removed: '${child.name} is removed.',
    );
  }

  Future<void> _removeParent(
    ChildEntry child,
    String parentId,
    String label,
    String? line,
  ) async {
    final name = child.parents.firstWhere((p) => p.id == parentId).name;
    if (_sending || !await _sure(label, line, name) || !mounted) return;
    await _send(
      child.id,
      (children) => children.removeParent(child.id, parentId),
    );
  }

  Future<void> _openWhatsapp(String url) async {
    final uri = Uri.tryParse(url);
    final messenger = ScaffoldMessenger.of(context);
    if (uri != null && await ref.read(sharingProvider).open(uri)) return;
    messenger.showSnackBar(
      const SnackBar(
        content: Text("Couldn't open that app. Copy the link instead."),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(childrenProvider);
    final screen = state.value;
    final refusal = _refusal;
    return StudentBandPage(
      onRefresh: () {
        setState(() => _refusal = null);
        return ref.refresh(childrenProvider.future);
      },
      band: StudentPageBand(
        when: screen?.title ?? 'Your children',
        about: screen?.intro,
        back: Routes.studentAccount,
      ),
      children: screen == null
          ? [
              StudentNotLoaded(
                state: state,
                failed: "Couldn't load your children.",
                onRetry: () => ref.invalidate(childrenProvider),
              ),
            ]
          : [
              if (screen.noneLine case final line?)
                HcEmptyStateCard(title: line, text: screen.noneHint ?? ''),
              for (final child in screen.children)
                _ChildCard(
                  key: ValueKey('child-${child.id}'),
                  child: child,
                  words: screen.words,
                  nameMax: screen.nameMax,
                  sending: _sending,
                  refusal: refusal != null && refusal.at == child.id
                      ? refusal.message
                      : null,
                  onSave: (name, year) => _send(
                    child.id,
                    (children) => children.change(child, name, year),
                  ),
                  onRemove: (label) => _remove(child, label),
                  onRemoveParent: (id, label, line) =>
                      _removeParent(child, id, label, line),
                  onAddParent: () => _send(child.id, (children) async {
                    await children.addParent(child.id);
                    return '';
                  }),
                  onWhatsapp: _openWhatsapp,
                ),
              _AddChild(
                key: ValueKey('add-child-$_addForm'),
                words: screen.words,
                years: screen.years,
                nameMax: screen.nameMax,
                name: _newName,
                year: _newYear,
                onYear: (year) => setState(() => _newYear = year),
                sending: _sending,
                refusal: refusal != null && refusal.at == null
                    ? refusal.message
                    : null,
                onAdd: _add,
              ),
            ],
    );
  }
}

/// The birth year list: "Choose a year", then [years].
LinkDropdown<int?> _yearList({
  required ChildrenWords words,
  required List<int> years,
  required int? value,
  required ValueChanged<int?> onChanged,
  String? childName,
}) => LinkDropdown<int?>(
  label: words.birthYear,
  saidLabel: childName == null ? null : '${words.birthYear}, $childName',
  value: value,
  items: {null: words.yearPrompt, for (final year in years) year: '$year'},
  onChanged: onChanged,
);

/// One child: the name and age line, the form to change them, and what this
/// login may do with the child, each in the API's words.
class _ChildCard extends StatefulWidget {
  const _ChildCard({
    super.key,
    required this.child,
    required this.words,
    required this.nameMax,
    required this.sending,
    required this.refusal,
    required this.onSave,
    required this.onRemove,
    required this.onRemoveParent,
    required this.onAddParent,
    required this.onWhatsapp,
  });

  final ChildEntry child;
  final ChildrenWords words;
  final int nameMax;
  final bool sending;
  final String? refusal;
  final void Function(String name, int? year) onSave;
  final ValueChanged<String> onRemove;
  final void Function(String parentId, String label, String? line)
  onRemoveParent;
  final VoidCallback onAddParent;
  final ValueChanged<String> onWhatsapp;

  @override
  State<_ChildCard> createState() => _ChildCardState();
}

class _ChildCardState extends State<_ChildCard> {
  late final _name = TextEditingController(text: widget.child.name);
  late int? _year = widget.child.birthYear;

  /// Changed when the server's name or year changes, so the list shows it.
  int _form = 0;

  @override
  void didUpdateWidget(_ChildCard old) {
    super.didUpdateWidget(old);
    final (child, was) = (widget.child, old.child);
    // What is being typed stays when the other parent changed it meanwhile.
    if (child.name != was.name &&
        {was.name, child.name}.contains(_name.text.trim())) {
      _name.text = child.name;
    }
    if (child.birthYear != was.birthYear && _year == was.birthYear) {
      _year = child.birthYear;
      _form++;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final child = widget.child;
    final words = widget.words;
    final on = !widget.sending;
    final invite = child.invite;
    final danger = TextButton.styleFrom(
      foregroundColor: c.danger,
      alignment: Alignment.centerLeft,
      padding: EdgeInsets.zero,
    );
    Widget grey(String text) =>
        Text(text, style: HiCoachText.label.copyWith(color: c.grey));
    return Container(
      padding: const EdgeInsets.all(HiCoachShape.space16),
      decoration: BoxDecoration(
        color: c.paper,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space12,
        children: [
          Semantics(
            header: true,
            child: Wrap(
              spacing: HiCoachShape.space8,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                Text(
                  child.name,
                  style: HiCoachText.title2.copyWith(color: c.ink),
                ),
                Text(
                  child.ageLine,
                  style: HiCoachText.label.copyWith(color: c.grey),
                ),
              ],
            ),
          ),
          if (child.editable) ...[
            HcTextField(
              label: words.name,
              controller: _name,
              saved: child.name,
              enabled: on,
              maxLength: widget.nameMax,
              textCapitalization: TextCapitalization.words,
            ),
            KeyedSubtree(
              key: ValueKey('year-$_form'),
              child: _yearList(
                words: words,
                years: child.years,
                value: _year,
                onChanged: (year) => _year = year,
                childName: child.name,
              ),
            ),
          ],
          if (widget.refusal case final refusal?) StudentRefusal(refusal),
          if (child.editable)
            OutlinedButton(
              onPressed: on
                  ? () => widget.onSave(_name.text.trim(), _year)
                  : null,
              child: HcWholeWords(
                words.save,
                textAlign: TextAlign.center,
                semanticsLabel: '${words.save} ${child.name}',
              ),
            ),
          if (child.removeLabel case final label?)
            TextButton(
              onPressed: on ? () => widget.onRemove(label) : null,
              style: danger,
              child: Text(label),
            )
          else if (child.keptLine case final line?)
            grey(line),
          if (child.parentsLine case final line?)
            Text(line, style: HiCoachText.bodyText.copyWith(color: c.ink)),
          for (final parent in child.parents)
            if (parent.removeLabel case final label?)
              TextButton(
                onPressed: on
                    ? () => widget.onRemoveParent(
                        parent.id,
                        label,
                        parent.removeLine,
                      )
                    : null,
                style: danger,
                child: Text(label),
              ),
          if (invite != null) ...[
            Text(
              invite.line,
              style: HiCoachText.bodyText.copyWith(color: c.ink),
            ),
            LinkAddressBox(shown: invite.shown, url: invite.url),
            OutlinedButton.icon(
              onPressed: () => widget.onWhatsapp(invite.whatsappUrl),
              icon: const Icon(Symbols.chat_bubble_rounded, size: 18),
              label: HcWholeWords(
                invite.sendLabel,
                textAlign: TextAlign.center,
              ),
            ),
          ] else if (child.addParent case final add?) ...[
            OutlinedButton.icon(
              onPressed: on ? widget.onAddParent : null,
              icon: const Icon(Symbols.person_add_rounded, size: 18),
              label: HcWholeWords(add.label, textAlign: TextAlign.center),
            ),
            grey(add.hint),
          ] else if (child.fullLine case final line?)
            grey(line),
        ],
      ),
    );
  }
}

/// "Add a child": the name and the birth year.
class _AddChild extends StatelessWidget {
  const _AddChild({
    super.key,
    required this.words,
    required this.years,
    required this.nameMax,
    required this.name,
    required this.year,
    required this.onYear,
    required this.sending,
    required this.refusal,
    required this.onAdd,
  });

  final ChildrenWords words;
  final List<int> years;
  final int nameMax;
  final TextEditingController name;
  final int? year;
  final ValueChanged<int?> onYear;
  final bool sending;
  final String? refusal;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space12,
      children: [
        const SizedBox(height: HiCoachShape.space8),
        Semantics(
          header: true,
          child: Text(
            words.addTitle,
            style: HiCoachText.title2.copyWith(color: c.ink),
          ),
        ),
        HcTextField(
          label: words.newName,
          controller: name,
          enabled: !sending,
          maxLength: nameMax,
          textCapitalization: TextCapitalization.words,
        ),
        _yearList(words: words, years: years, value: year, onChanged: onYear),
        if (refusal case final refusal?) StudentRefusal(refusal),
        FilledButton(
          onPressed: sending ? null : onAdd,
          child: HcWholeWords(words.add, textAlign: TextAlign.center),
        ),
      ],
    );
  }
}
