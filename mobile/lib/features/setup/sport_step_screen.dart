import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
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
/// everyone at once. Tapping a sport changes its rate: the price sheet for a
/// sport with a rate, the Rate step for one without. Any sport can be
/// removed, the only one too, after the coach confirms (docs/requirements.md,
/// "Changing what a coach teaches").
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

  /// Opens the price sheet for a sport with a rate (it asks whether the new
  /// rate reaches recurring classes), or the Rate step for one without.
  Future<void> _changeRate(CoachSport s) async {
    if (s.hourlyRateCents == null) {
      await context.push(
        openedFromSettings(context)
            ? Routes.fromSettings(Routes.setupRate)
            : Routes.setupRate,
      );
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final lines = await context.push<List<String>>(Routes.priceChange(s.id));
    if (lines != null && lines.isNotEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(lines.join(' '))));
    }
  }

  /// Asks before stopping a sport: its packages go, and with the only sport
  /// gone the coach has to add one before saving.
  Future<void> _remove(CoachSport s, {required bool only}) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Stop teaching ${s.name}?'),
        content: Text(
          [
            'Students can no longer book ${s.name} with you, and your '
                '${s.name} packages are deleted.',
            if (only) "It's your only sport, so add the one you teach next.",
          ].join(' '),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep it'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('Stop teaching ${s.name}'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await _run(() => ref.read(sportsProvider.notifier).remove(s.id));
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
      line:
          'Students find you by sport. Add every sport you coach, and tap '
          'one to change its rate.',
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
                        key: ValueKey('sport-${s.id}'),
                        icon: Symbols.sports_tennis_rounded,
                        title: s.name,
                        sub: s.rateLabel ?? 'Rate not set yet',
                        onTap: _sending ? null : () => _changeRate(s),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Stop teaching ${s.name}',
                              onPressed: _sending
                                  ? null
                                  : () => _remove(
                                      s,
                                      only: sports.sports.length == 1,
                                    ),
                              icon: Icon(Symbols.delete_rounded, color: c.grey),
                            ),
                            ExcludeSemantics(
                              child: Icon(
                                Symbols.chevron_right_rounded,
                                color: c.grey,
                              ),
                            ),
                          ],
                        ),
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
