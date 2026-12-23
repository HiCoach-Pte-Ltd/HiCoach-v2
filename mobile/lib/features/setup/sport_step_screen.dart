import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/refusal.dart';
import 'setup_controller.dart';
import 'setup_models.dart';
import 'setup_scaffold.dart';
import 'sport_changes.dart';

/// Step 2, the sports the coach teaches. Tapping a sport changes its rate:
/// the price sheet for a sport with a rate, the Rate step for one without.
/// Any sport can be removed, the only one too, after the coach confirms
/// (docs/requirements.md, "Changing what a coach teaches"). Later on, this is
/// Settings' "Sports and rates".
class SportStepScreen extends ConsumerStatefulWidget {
  const SportStepScreen({super.key});

  @override
  ConsumerState<SportStepScreen> createState() => _SportStepScreenState();
}

class _SportStepScreenState extends ConsumerState<SportStepScreen> {
  bool _removing = false;
  String? _error;

  /// Opens the price sheet for a sport with a rate (it asks whether the new
  /// rate reaches recurring classes), or the Rate step for one without.
  Future<void> _changeRate(CoachSport s) async {
    if (s.hourlyRateCents == null) {
      await context.push(Routes.setupRate);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final lines = await context.push<List<String>>(Routes.priceChange(s.id));
    if (lines != null && lines.isNotEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(lines.join(' '))));
    }
  }

  Future<void> _remove(CoachSport s, {required bool only}) async {
    if (!await confirmStopTeaching(context, s, only: only) || !mounted) return;
    setState(() {
      _removing = true;
      _error = null;
    });
    final refusal = await stopTeaching(this, s);
    if (!mounted) return;
    setState(() {
      _removing = false;
      _error = refusal;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = ref.watch(sportsProvider);
    final sports = state.value;
    return SetupStepScaffold(
      title: 'What do you teach?',
      line: sports?.sports.any((s) => s.rateLabel != null) ?? false
          ? 'Students find you by sport. Add every sport you coach, and tap '
                'one to change its rate.'
          : 'Students find you by sport. Add every sport you coach. You set '
                'your rate later.',
      action: FilledButton(
        onPressed: sports == null || sports.sports.isEmpty || _removing
            ? null
            : () => setupStepSaved(context, ref, 'Sports saved.'),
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
                        onTap: _removing ? null : () => _changeRate(s),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Stop teaching ${s.name}',
                              onPressed: _removing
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
                if (_error != null) ...[
                  const SizedBox(height: HiCoachShape.space8),
                  HcRefusal(_error!),
                ],
                const SizedBox(height: HiCoachShape.space24),
              ],
              AddSport(sports: sports),
            ],
    );
  }
}
