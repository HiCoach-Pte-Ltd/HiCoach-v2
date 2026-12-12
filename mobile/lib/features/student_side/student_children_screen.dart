import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/hc_text_field.dart';
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;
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
/// person acted, keeps what was typed and changes nothing else. One change
/// at a time: the buttons are off while one is on its way.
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

  /// The refusal and where it belongs: a child's id, or null for "Add a
  /// child".
  ({String? at, String message})? _refusal;

  @override
  void dispose() {
    _newName.dispose();
    super.dispose();
  }

  /// Sends one change; [done] runs once it has landed.
  Future<void> _send(
    String? at,
    Future<String> Function(ChildrenController children) change, {
    VoidCallback? done,
  }) async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _refusal = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      final notice = await change(ref.read(childrenProvider.notifier));
      if (!mounted) return;
      done?.call();
      if (notice.isNotEmpty) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(notice)));
      }
    } on Object catch (e) {
      // A 401 is a sign-out the session is already acting on.
      if (!mounted || (e is ApiError && e.status == 401)) return;
      setState(() => _refusal = (at: at, message: refusalMessage(e)));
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
  /// the button.
  Future<bool> _sure(String label) async =>
      await showLessonSheet<bool>(context, (_) => _SureSheet(label: label)) ??
      false;

  Future<void> _remove(ChildEntry child, String label) async {
    if (_sending || !await _sure(label) || !mounted) return;
    await _send(child.id, (children) => children.remove(child.id));
  }

  Future<void> _removeParent(
    ChildEntry child,
    String parentId,
    String label,
  ) async {
    if (_sending || !await _sure(label) || !mounted) return;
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
    final c = context.colors;
    final state = ref.watch(childrenProvider);
    final screen = state.value;
    final refusal = _refusal;
    return StudentBandPage(
      onRefresh: () {
        setState(() => _refusal = null);
        return ref.refresh(childrenProvider.future);
      },
      band: StudentPageBand(
        when: screen?.title,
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
                Text(line, style: HiCoachText.bodyText.copyWith(color: c.ink)),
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
                    (children) => children.change(child.id, name, year),
                  ),
                  onRemove: (label) => _remove(child, label),
                  onRemoveParent: (id, label) =>
                      _removeParent(child, id, label),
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
}) => LinkDropdown<int?>(
  label: words.birthYear,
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
  final void Function(String parentId, String label) onRemoveParent;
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
    final child = widget.child;
    if (child.name != old.child.name ||
        child.birthYear != old.child.birthYear) {
      _name.text = child.name;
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
          HcTextField(
            label: words.name,
            controller: _name,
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
            ),
          ),
          if (widget.refusal case final refusal?) StudentRefusal(refusal),
          OutlinedButton(
            onPressed: on
                ? () => widget.onSave(_name.text.trim(), _year)
                : null,
            child: Text(words.save),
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
                    ? () => widget.onRemoveParent(parent.id, label)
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
              label: Text(invite.sendLabel),
            ),
          ] else if (child.addParent case final add?) ...[
            OutlinedButton.icon(
              onPressed: on ? widget.onAddParent : null,
              icon: const Icon(Symbols.person_add_rounded, size: 18),
              label: Text(add.label),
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
        FilledButton(onPressed: sending ? null : onAdd, child: Text(words.add)),
      ],
    );
  }
}

/// "Remove Ethan?", asked once.
class _SureSheet extends StatelessWidget {
  const _SureSheet({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SafeArea(
      // Large text can make it taller than the phone.
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          HiCoachShape.space20,
          HiCoachShape.space8,
          HiCoachShape.space20,
          HiCoachShape.space24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HiCoachShape.space16,
          children: [
            const SheetGrabber(),
            Semantics(
              header: true,
              child: Text(
                '$label?',
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            OutlinedButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: dangerButtonStyle(c, ready: true),
              child: Text(label),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              style: TextButton.styleFrom(foregroundColor: c.ink),
              child: const Text('Keep it'),
            ),
          ],
        ),
      ),
    );
  }
}
