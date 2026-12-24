import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/refusal.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/whole_text.dart';
import '../../core/layout/wide_layout.dart';
import 'setup_controller.dart';
import 'setup_models.dart';

/// Runs [call] and answers why it was refused, for [page] to say; null when it
/// worked, or when the coach had left and was told on the page they are on.
Future<String?> _refusalOf(State page, Future<void> Function() call) async {
  final messenger = ScaffoldMessenger.of(page.context);
  try {
    await keepUntilDone(page.context, sportsProvider, call);
    return null;
  } on Object catch (e) {
    return saidOnceClosed(page, messenger, e) ? null : refusalMessage(e);
  }
}

/// Asks before the coach stops teaching [sport]: its packages go, and with
/// the [only] sport gone there is nothing to book.
Future<bool> confirmStopTeaching(
  BuildContext context,
  CoachSport sport, {
  required bool only,
}) async {
  final sure = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: HcDialogWords('Stop teaching ${sport.name}?'),
      content: HcDialogWords(
        [
          'Students can no longer book ${sport.name} with you, and your '
              '${sport.name} packages are deleted.',
          if (only) "It's your only sport, so add the one you teach next.",
        ].join(' '),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Keep it'),
        ),
        HcDangerAnswer('Stop teaching ${sport.name}'),
      ],
    ),
  );
  return sure ?? false;
}

/// Stops teaching [sport]. Answers why it was refused, for [page] to say, or
/// null.
Future<String?> stopTeaching(ConsumerState page, CoachSport sport) =>
    _refusalOf(
      page,
      () => page.ref.read(sportsProvider.notifier).remove(sport.id),
    );

/// Adding a sport (spec, "Adding a new sport"): pick from HiCoach's list, or
/// type one that isn't there; it joins the list for everyone at once. The
/// set-up path's Sport step and Settings' "Sports and rates" both show it.
class AddSport extends ConsumerStatefulWidget {
  const AddSport({super.key, required this.sports});

  final CoachSports sports;

  @override
  ConsumerState<AddSport> createState() => _AddSportState();
}

class _AddSportState extends ConsumerState<AddSport> {
  final _typed = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  Future<void> _add({String? sportId, String? name}) async {
    setState(() {
      _sending = true;
      _error = null;
    });
    final refusal = await _refusalOf(
      this,
      () => ref.read(sportsProvider.notifier).add(sportId: sportId, name: name),
    );
    if (!mounted) return;
    setState(() {
      _sending = false;
      _error = refusal;
    });
    if (name != null && refusal == null) _typed.clear();
  }

  void _addTyped() {
    final name = _typed.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Type the sport you teach.');
      return;
    }
    _add(name: name);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final choices = widget.sports.choices;
    final first = widget.sports.sports.isEmpty;
    final large = HcLayout.largeTextOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HcSectionLabel(first ? 'Add your sport' : 'Add another sport'),
        const SizedBox(height: HiCoachShape.space8),
        if (choices.isNotEmpty) ...[
          Wrap(
            spacing: HiCoachShape.space8,
            runSpacing: HiCoachShape.space8,
            children: [
              for (final choice in choices)
                OutlinedButton.icon(
                  onPressed: _sending ? null : () => _add(sportId: choice.id),
                  icon: const Icon(Symbols.add_rounded, size: 18),
                  label: HcWholeWords(choice.name),
                ),
            ],
          ),
          const SizedBox(height: HiCoachShape.space16),
        ],
        Text(
          choices.isEmpty
              ? 'Type your sport. Every coach can pick it after that.'
              : 'Not on the list? Type your sport. Every coach can pick it '
                    'after that.',
          style: HiCoachText.label.copyWith(color: c.grey),
        ),
        const SizedBox(height: HiCoachShape.space8),
        // With large text Add goes under the box, as tall as its word: beside
        // it, at one height, the word was cut away.
        Flex(
          direction: large ? Axis.vertical : Axis.horizontal,
          crossAxisAlignment: large
              ? CrossAxisAlignment.stretch
              : CrossAxisAlignment.end,
          spacing: HiCoachShape.space8,
          children: [
            Expanded(
              flex: large ? 0 : 1,
              child: HcTextField(
                label: 'Sport',
                controller: _typed,
                enabled: !_sending,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.done,
                maxLength: 40,
                onSubmitted: (_) => _addTyped(),
              ),
            ),
            SizedBox(
              height: large ? null : HiCoachShape.tapTarget,
              child: OutlinedButton(
                onPressed: _sending ? null : _addTyped,
                child: const Text('Add'),
              ),
            ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: HiCoachShape.space8),
          HcRefusal(_error!),
        ],
      ],
    );
  }
}
