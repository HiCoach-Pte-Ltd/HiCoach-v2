import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/radio_row.dart';
import '../../core/widgets/refusal.dart';
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;
import 'group_class_controller.dart';
import 'group_class_models.dart';

/// "Edit title and description": what the class is called and what it covers.
/// A week of a weekly class also asks which classes the words are for.
Future<void> showClassWordsSheet(
  BuildContext context,
  GroupClassDetails details,
) => showLessonSheet<void>(context, (_) => _ClassWordsSheet(details: details));

class _ClassWordsSheet extends ConsumerStatefulWidget {
  const _ClassWordsSheet({required this.details});

  final GroupClassDetails details;

  @override
  ConsumerState<_ClassWordsSheet> createState() => _ClassWordsSheetState();
}

class _ClassWordsSheetState extends ConsumerState<_ClassWordsSheet> {
  /// What a class without a title is called; not a title of its own.
  late final _default = '${widget.details.sportName} group class';
  late final _shownTitle = widget.details.title == _default
      ? ''
      : widget.details.title;
  late final _shownDescription = widget.details.description ?? '';
  late final _title = TextEditingController(text: _shownTitle);
  late final _description = TextEditingController(text: _shownDescription);
  late String _scope = widget.details.editChoices.first.scope;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final provider = groupClassProvider(widget.details.id);
    final it = ref.read(provider.notifier);
    final title = _title.text.trim();
    final description = _description.text.trim();
    // Only what was changed: the other text may be newer on the server. With
    // neither, the coach gives later classes the words this one has.
    final newTitle = title != _shownTitle.trim();
    final newDescription = description != _shownDescription.trim();
    final neither = !newTitle && !newDescription;
    try {
      await keepUntilDone(
        context,
        provider,
        () => it.editWords(
          scope: _scope,
          title: newTitle || neither ? title : null,
          description: newDescription || neither ? description : null,
        ),
      );
      if (mounted) closeLessonSheet<void>(context);
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      setState(() => _error = refusalMessage(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final choices = widget.details.editChoices;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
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
                  'Edit title and description',
                  style: HiCoachText.title2.copyWith(color: c.ink),
                ),
              ),
              HcTextField(
                label: 'Title',
                controller: _title,
                enabled: !_saving,
                maxLength: 60,
                textCapitalization: TextCapitalization.sentences,
              ),
              Text(
                'Leave it empty for "$_default".',
                style: HiCoachText.caption.copyWith(color: c.grey),
              ),
              HcTextField(
                label: 'What the class covers',
                controller: _description,
                enabled: !_saving,
                maxLength: 600,
                maxLines: 5,
                textCapitalization: TextCapitalization.sentences,
              ),
              if (choices.length > 1)
                HcRadioList(
                  label: 'Which classes',
                  children: [
                    for (final choice in choices)
                      HcRadioRow(
                        label: choice.label,
                        selected: choice.scope == _scope,
                        onTap: _saving
                            ? null
                            : () => setState(() => _scope = choice.scope),
                      ),
                  ],
                ),
              Text(
                "Students see this on the class page. They aren't told that "
                'it changed.',
                style: HiCoachText.caption.copyWith(color: c.grey),
              ),
              Text(
                widget.details.changeTerms == null
                    ? 'For another time, place or price, cancel the class and '
                          'make a new one. Your students join it from its link.'
                    : 'For another price or place, use "Change price or '
                          'place". For another time, cancel the class and make '
                          'a new one. Your students join it from its link.',
                style: HiCoachText.caption.copyWith(color: c.grey),
              ),
              if (_error != null) HcRefusal(_error!),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving ? 'Saving…' : 'Save'),
              ),
              TextButton(
                onPressed: _saving
                    ? null
                    : () => Navigator.of(context).maybePop(),
                child: const Text('Go back'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
