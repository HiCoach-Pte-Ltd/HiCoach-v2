import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import 'setup_controller.dart';

/// Leaves a set-up step: back to where the coach came from (the path or
/// Home), or the path when the step was opened directly.
void leaveSetupStep(BuildContext context) =>
    context.canPop() ? context.pop() : context.go(Routes.setup);

/// The step was opened from Settings (`Routes.fromSettings`): it has no
/// step count or Skip, and saving goes back to Settings.
bool openedFromSettings(BuildContext context) =>
    GoRouterState.of(context).uri.queryParameters['from'] == 'settings';

/// A step's main button: "Save" from Settings, else "Save and continue".
String setupSaveLabel(BuildContext context) =>
    openedFromSettings(context) ? 'Save' : 'Save and continue';

/// A set-up step's frame (design Setup-hours): Back, "Step 5 of 6" and Skip
/// at the top, the step's [title] and [line], its [children], and the main
/// [action] fixed at the bottom.
class SetupStepScaffold extends StatelessWidget {
  const SetupStepScaffold({
    super.key,
    required this.stepNumber,
    required this.title,
    this.line,
    required this.children,
    this.action,
  });

  /// 1 to 6, in the path's order.
  final int stepNumber;
  final String title;
  final String? line;
  final List<Widget> children;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final action = this.action;
    final fromSettings = openedFromSettings(context);
    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                HiCoachShape.space8,
                HiCoachShape.space4,
                HiCoachShape.space8,
                0,
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 64,
                    child: IconButton(
                      tooltip: 'Back',
                      onPressed: () => leaveSetupStep(context),
                      icon: Icon(Symbols.chevron_left_rounded, color: c.ink),
                    ),
                  ),
                  Expanded(
                    child: fromSettings
                        ? const SizedBox.shrink()
                        : Text(
                            'Step $stepNumber of 6',
                            textAlign: TextAlign.center,
                            style: HiCoachText.label.copyWith(color: c.grey),
                          ),
                  ),
                  SizedBox(
                    width: 64,
                    child: fromSettings
                        ? null
                        : TextButton(
                            onPressed: () => leaveSetupStep(context),
                            child: const Text('Skip'),
                          ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  HiCoachShape.space20,
                  HiCoachShape.space16,
                  HiCoachShape.space20,
                  HiCoachShape.space24,
                ),
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: HiCoachText.title1.copyWith(color: c.ink),
                    ),
                  ),
                  if (line != null) ...[
                    const SizedBox(height: HiCoachShape.space8),
                    Text(
                      line!,
                      style: HiCoachText.bodyText.copyWith(color: c.grey),
                    ),
                  ],
                  const SizedBox(height: HiCoachShape.space20),
                  ...children,
                ],
              ),
            ),
            if (action != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  HiCoachShape.space20,
                  HiCoachShape.space8,
                  HiCoachShape.space20,
                  HiCoachShape.space16,
                ),
                child: SizedBox(width: double.infinity, child: action),
              ),
          ],
        ),
      ),
    );
  }
}

/// What a step shows while its data loads, or when it couldn't load.
class SetupLoading extends StatelessWidget {
  const SetupLoading({super.key, required this.error, required this.onRetry});

  /// Null while loading.
  final Object? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (error == null) {
      return Padding(
        padding: const EdgeInsets.only(top: HiCoachShape.space40),
        child: Center(child: CircularProgressIndicator(color: c.emerald500)),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: HiCoachShape.space40),
      child: Column(
        spacing: HiCoachShape.space16,
        children: [
          Text(
            "Couldn't load this step.",
            style: HiCoachText.bodyStrong.copyWith(color: c.ink),
          ),
          OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}

/// A step is saved: say [message], then leave the step.
void setupStepSaved(BuildContext context, WidgetRef ref, String message) {
  ref.invalidate(setupProvider);
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  leaveSetupStep(context);
}
