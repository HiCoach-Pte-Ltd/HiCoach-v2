import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/price_advice.dart';
import '../../core/widgets/refusal.dart';
import '../links/link_models.dart';
import 'setup_controller.dart';
import 'setup_models.dart';
import 'setup_scaffold.dart';
import 'setup_steps_card.dart' show setupStepAction;

/// Step 4, "Rate and packages": the hourly rate for each sport, and a row
/// that opens the coach's packages. A sport that already has a rate shows
/// it; changing a rate later is Settings' price sheet, which asks whether it
/// reaches the coach's recurring classes.
class RateStepScreen extends ConsumerStatefulWidget {
  const RateStepScreen({super.key});

  @override
  ConsumerState<RateStepScreen> createState() => _RateStepScreenState();
}

class _RateStepScreenState extends ConsumerState<RateStepScreen> {
  final _boxes = <String, TextEditingController>{};
  final _errors = <String, String>{};
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    for (final b in _boxes.values) {
      b.dispose();
    }
    super.dispose();
  }

  TextEditingController _box(CoachSport s) =>
      _boxes.putIfAbsent(s.id, TextEditingController.new);

  /// A package is priced from the rate, so what is typed here is saved before
  /// the packages open: a new one was refused at its last button without it. A
  /// box left empty is asked for only while no sport has a rate.
  void _packages(List<CoachSport> unrated, {required bool anyRated}) {
    final typed = [
      for (final s in unrated)
        if (_box(s).text.trim().isNotEmpty) s,
    ];
    if (typed.isEmpty && anyRated) {
      context.push(Routes.settingsPackages);
    } else {
      _save(typed.isEmpty ? unrated : typed, thenPackages: true);
    }
  }

  Future<void> _save(
    List<CoachSport> unrated, {
    bool thenPackages = false,
  }) async {
    final rates = <CoachSport, int>{};
    _errors.clear();
    for (final s in unrated) {
      final cents = parseRateCents(_box(s).text);
      if (cents == null) {
        _errors[s.id] = 'Type a rate up to S\$1,000.';
      } else {
        rates[s] = cents;
      }
    }
    if (_errors.isNotEmpty) {
      setState(() => _error = null);
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final notifier = ref.read(sportsProvider.notifier);
    final still = ref.read(apiClientProvider).samePerson();
    try {
      // Every rate typed is sent, also when the coach leaves before the last.
      await keepUntilDone(context, sportsProvider, () async {
        for (final entry in rates.entries) {
          still();
          await notifier.setFirstRate(entry.key.id, entry.value);
        }
      });
      if (mounted && thenPackages) {
        ref.invalidate(setupProvider);
        context.push(Routes.settingsPackages);
      } else if (mounted) {
        setupStepSaved(context, ref, 'Rate saved.');
      } else {
        messenger.showSnackBar(const SnackBar(content: Text('Rate saved.')));
      }
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      setState(() => _error = refusalMessage(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = ref.watch(sportsProvider);
    final sports = state.value;
    final unrated = [
      for (final s in sports?.sports ?? const <CoachSport>[])
        if (s.hourlyRateCents == null) s,
    ];
    final rated = [
      for (final s in sports?.sports ?? const <CoachSport>[])
        if (s.hourlyRateCents != null) s,
    ];
    return SetupStepScaffold(
      title: 'Your rate',
      line: 'What one hour of a private lesson costs.',
      action: sports == null
          ? null
          : sports.sports.isEmpty
          // Over this step: once the sport is added, Back brings the rate.
          ? FilledButton(
              onPressed: () => context.push(Routes.setupSport),
              child: Text(setupStepAction('sport')),
            )
          : unrated.isEmpty
          ? openedFromSettings(context)
                ? null
                // Back from the packages, with the rate saved on the way.
                : FilledButton(
                    onPressed: () => leaveSetupStep(context),
                    child: const Text('Continue'),
                  )
          : FilledButton(
              onPressed: _sending ? null : () => _save(unrated),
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
              if (sports.sports.isEmpty)
                Text(
                  'Add the sport you teach first, then set its rate.',
                  style: HiCoachText.bodyText.copyWith(color: c.ink),
                ),
              for (final s in unrated) ...[
                HcTextField(
                  label: unrated.length == 1 && rated.isEmpty
                      ? 'S\$ an hour'
                      : '${s.name}, S\$ an hour',
                  controller: _box(s),
                  enabled: !_sending,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  // Enter saves, from the last box.
                  onSubmitted: s == unrated.last ? (_) => _save(unrated) : null,
                  errorText: _errors[s.id],
                  // The coach is putting it right: what Save said no longer
                  // holds.
                  onChanged: (_) {
                    if (_error == null && _errors[s.id] == null) return;
                    setState(() {
                      _error = null;
                      _errors.remove(s.id);
                    });
                  },
                ),
                RateAdvice(controller: _box(s), enabled: !_sending),
                const SizedBox(height: HiCoachShape.space16),
              ],
              if (rated.isNotEmpty) ...[
                HcList(
                  children: [
                    for (final s in rated)
                      HcListRow(
                        icon: Symbols.sell_rounded,
                        title: s.name,
                        sub: s.rateLabel,
                      ),
                  ],
                ),
                const SizedBox(height: HiCoachShape.space8),
                Text(
                  'To change a rate later, open Sports and rates in Settings. '
                  'It asks whether the new rate reaches your weekly lessons.',
                  style: HiCoachText.label.copyWith(color: c.grey),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: HiCoachShape.space8),
                HcRefusal(_error!),
              ],
              if (sports.sports.isNotEmpty) ...[
                const SizedBox(height: HiCoachShape.space24),
                HcList(
                  children: [
                    HcListRow(
                      key: const ValueKey('rate-packages'),
                      icon: Symbols.confirmation_number_rounded,
                      title: 'Packages',
                      sub: 'Sell hours in one go, if you like',
                      onTap: _sending
                          ? null
                          : () =>
                                _packages(unrated, anyRated: rated.isNotEmpty),
                    ),
                  ],
                ),
              ],
            ],
    );
  }
}
