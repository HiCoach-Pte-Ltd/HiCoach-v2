import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/widgets/label_and_value.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/whole_text.dart';
import 'setup_models.dart';

/// Where each set-up step is done, or null for one with nothing to open (the
/// account, done by signing in).
String? setupStepRoute(String key) => switch (key) {
  'sport' => Routes.setupSport,
  'photo_video' => Routes.setupPhoto,
  'rate' => Routes.setupRate,
  'hours' => Routes.setupHours,
  'bank_account' => Routes.settingsBankAccount,
  'invite' => Routes.setupInvite,
  _ => null,
};

/// The words on the set-up path's main button for the next step.
String setupStepAction(String key) => switch (key) {
  'sport' => 'Add your sport',
  'photo_video' => 'Add your photo and video',
  'rate' => 'Set your rate',
  'hours' => 'Set your hours',
  'bank_account' => 'Add your bank account',
  'invite' => 'Invite your students',
  _ => 'Continue',
};

/// Opens the step's screen, and says so when the coach left it with Skip.
Future<void> openSetupStep(
  BuildContext context,
  String key, {
  ValueChanged<String>? onSkipped,
}) async {
  final route = setupStepRoute(key);
  // A step this version of the app doesn't know.
  if (route == null) return context.go(Routes.home);
  final skipped = await context.push<Object?>(route);
  if (skipped == true) onSkipped?.call(key);
}

/// The API's title ("Get set up") with its count, the bar, and the steps (designs
/// Setup-path and Home-new-coach). [nextOnly] shows only the next step and a
/// way to the others, as Home does.
class SetupStepsCard extends StatelessWidget {
  const SetupStepsCard({
    super.key,
    required this.progress,
    this.nextOnly = false,
    required this.next,
    this.onSkipped,
  });

  final SetupProgress progress;
  final bool nextOnly;

  /// The step marked "Next" (`SetupProgress.nextAfter`).
  final SetupStep? next;

  /// The coach pressed Skip on the step with this key.
  final ValueChanged<String>? onSkipped;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final p = progress;
    final steps = nextOnly ? [?next] : p.steps;
    return Container(
      padding: EdgeInsets.fromLTRB(
        HiCoachShape.space16,
        HiCoachShape.space16,
        HiCoachShape.space16,
        HiCoachShape.space8,
      ),
      decoration: BoxDecoration(
        color: c.paper,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HcLabelAndValue(
            oneStop: false,
            gap: 0,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            label: Semantics(
              header: true,
              child: Text(
                p.title,
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            value: Text(
              p.label,
              style: HiCoachText.bodyStrong.copyWith(color: c.emerald700),
            ),
          ),
          const SizedBox(height: HiCoachShape.space12),
          _Bar(done: p.doneCount, total: p.total),
          const SizedBox(height: HiCoachShape.space4),
          for (var i = 0; i < steps.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: c.line),
            _StepRow(
              step: steps[i],
              isNext: steps[i].key == next?.key,
              showLine: !nextOnly,
              onSkipped: onSkipped,
            ),
          ],
          if (nextOnly)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: const ValueKey('setup-all-steps'),
                // In line with the step above it.
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                onPressed: () => context.push(Routes.setup),
                child: const Text('See all steps'),
              ),
            ),
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.done, required this.total});

  final int done;
  final int total;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Says nothing to a screen reader: "2 of 6 done" stands above it.
    return Row(
      spacing: HiCoachShape.space4,
      children: [
        for (var i = 0; i < total; i++)
          Expanded(
            child: Container(
              key: i < done ? const ValueKey('setup-bar-done') : null,
              height: 6,
              decoration: BoxDecoration(
                color: i < done ? c.emerald600 : c.emerald200,
                borderRadius: BorderRadius.circular(HiCoachShape.radiusPill),
              ),
            ),
          ),
      ],
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.step,
    required this.isNext,
    required this.showLine,
    this.onSkipped,
  });

  final SetupStep step;
  final bool isNext;
  final bool showLine;
  final ValueChanged<String>? onSkipped;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final route = setupStepRoute(step.key);
    final done = step.done;
    final large = HcLayout.crowdedOf(context);
    final mark = Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: done ? c.emerald100 : null,
        border: Border.all(
          color: done
              ? c.emerald100
              : isNext
              ? c.emerald700
              : c.grey2,
          width: 1.5,
        ),
      ),
      child: Icon(
        done ? Symbols.check_rounded : _icon(step.key),
        size: 16,
        color: done
            ? c.emerald800
            : isNext
            ? c.emerald700
            : c.grey,
      ),
    );
    final Widget? state = done
        ? Text(
            'Done',
            style: HiCoachText.label.copyWith(
              color: c.grey,
              fontWeight: FontWeight.w600,
            ),
          )
        : isNext
        ? Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: c.emerald500,
              borderRadius: BorderRadius.circular(HiCoachShape.radiusSm),
            ),
            child: Text(
              'Next',
              style: HiCoachText.label.copyWith(
                color: c.ink,
                fontWeight: FontWeight.w600,
              ),
            ),
          )
        : null;
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: HiCoachShape.space8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          spacing: HiCoachShape.space12,
          children: [
            mark,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  HcWholeWords(
                    step.title,
                    style: HiCoachText.bodyStrong.copyWith(
                      color: done ? c.grey : c.ink,
                      fontWeight: done ? FontWeight.w500 : FontWeight.w600,
                    ),
                  ),
                  if (showLine)
                    HcWholeWords(
                      step.line,
                      style: HiCoachText.label.copyWith(color: c.grey),
                    ),
                  // Under the step with large text: beside it, "Next" left too
                  // little room for "showcase".
                  if (large && state != null)
                    Padding(
                      padding: const EdgeInsets.only(top: HiCoachShape.space4),
                      child: state,
                    ),
                ],
              ),
            ),
            if (!large) ?state,
            if (route != null && !done)
              Icon(Symbols.chevron_right_rounded, size: 20, color: c.grey),
          ],
        ),
      ),
    );
    if (route == null) return row;
    void open() => openSetupStep(context, step.key, onSkipped: onSkipped);
    return HcTapSemantics(
      button: true,
      label:
          '${step.title}, ${done
              ? 'done'
              : isNext
              ? 'next'
              : 'not done'}',
      excludeSemantics: true,
      onTap: open,
      child: HcPressable(
        onTap: open,
        radius: BorderRadius.circular(HiCoachShape.radiusSm),
        builder: (context, pressed) =>
            ColoredBox(color: pressed ? c.emerald50 : c.paper, child: row),
      ),
    );
  }

  static IconData _icon(String key) => switch (key) {
    'sport' => Symbols.sports_tennis_rounded,
    'photo_video' => Symbols.photo_camera_rounded,
    'rate' => Symbols.sell_rounded,
    'hours' => Symbols.schedule_rounded,
    'bank_account' => Symbols.account_balance_rounded,
    'invite' => Symbols.person_add_rounded,
    _ => Symbols.person_rounded,
  };
}
