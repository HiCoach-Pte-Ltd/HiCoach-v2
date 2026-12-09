import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart';
import 'setup_controller.dart';
import 'setup_models.dart';
import 'setup_scaffold.dart';

/// Step 2, the sports the coach teaches (spec, "Adding a new sport"): pick
/// from HiCoach's list, or type one that isn't there; it joins the list for
/// everyone at once.
class SportStepScreen extends ConsumerStatefulWidget {
  const SportStepScreen({super.key});

  @override
  ConsumerState<SportStepScreen> createState() => _SportStepScreenState();
}

class _SportStepScreenState extends ConsumerState<SportStepScreen> {
  final _typed = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() call) async {
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await call();
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on FormatException {
      if (mounted) {
        setState(
          () =>
              _error = 'The server sent something the app does not understand.',
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _addTyped() async {
    final name = _typed.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Type the sport you teach.');
      return;
    }
    await _run(() => ref.read(sportsProvider.notifier).add(name: name));
    if (mounted && _error == null) _typed.clear();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = ref.watch(sportsProvider);
    final sports = state.value;
    final notifier = ref.read(sportsProvider.notifier);
    return SetupStepScaffold(
      stepNumber: 2,
      title: 'What do you teach?',
      line: 'Students find you by sport. Add every sport you coach.',
      action: FilledButton(
        onPressed: sports == null || sports.sports.isEmpty || _sending
            ? null
            : () => setupStepSaved(context, ref, 'Sports saved'),
        child: Text(setupSaveLabel(context)),
      ),
      children: sports == null
          ? [
              SetupLoading(
                error: state.error,
                onRetry: () => ref.invalidate(sportsProvider),
              ),
            ]
          : [
              if (sports.sports.isNotEmpty) ...[
                const HcSectionLabel('You teach'),
                const SizedBox(height: HiCoachShape.space8),
                HcList(
                  children: [
                    for (final s in sports.sports)
                      HcListRow(
                        icon: Symbols.sports_tennis_rounded,
                        title: s.name,
                        sub: s.rateLabel ?? 'Rate not set yet',
                        trailing: sports.sports.length > 1
                            ? IconButton(
                                tooltip: 'Stop teaching ${s.name}',
                                onPressed: _sending
                                    ? null
                                    : () => _run(() => notifier.remove(s.id)),
                                icon: Icon(
                                  Symbols.close_rounded,
                                  color: c.grey,
                                ),
                              )
                            : null,
                      ),
                  ],
                ),
                const SizedBox(height: HiCoachShape.space24),
              ],
              if (sports.choices.isNotEmpty) ...[
                HcSectionLabel(
                  sports.sports.isEmpty ? 'Pick one' : 'Add another',
                ),
                const SizedBox(height: HiCoachShape.space8),
                Wrap(
                  spacing: HiCoachShape.space8,
                  runSpacing: HiCoachShape.space8,
                  children: [
                    for (final choice in sports.choices)
                      _ChoiceChip(
                        choice: choice,
                        onTap: _sending
                            ? null
                            : () =>
                                  _run(() => notifier.add(sportId: choice.id)),
                      ),
                  ],
                ),
                const SizedBox(height: HiCoachShape.space24),
              ],
              Text(
                "Not on the list? Type it and it's added for everyone.",
                style: HiCoachText.label.copyWith(color: c.grey),
              ),
              const SizedBox(height: HiCoachShape.space8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                spacing: HiCoachShape.space8,
                children: [
                  Expanded(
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
                    height: HiCoachShape.tapTarget,
                    child: OutlinedButton(
                      onPressed: _sending ? null : _addTyped,
                      child: const Text('Add'),
                    ),
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: HiCoachShape.space8),
                Text(
                  _error!,
                  style: HiCoachText.label.copyWith(color: c.danger),
                ),
              ],
            ],
    );
  }
}

class _ChoiceChip extends StatelessWidget {
  const _ChoiceChip({required this.choice, required this.onTap});

  final SportChoice choice;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: const Icon(Symbols.add_rounded, size: 18),
      label: Text(choice.name),
    );
  }
}
