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

/// A set-up step's frame (design Setup-hours): Back, the path's progress
/// ("5 of 6 done", the same count as Home) and Skip at the top, the step's
/// [title] and [line], its [children], and the main [action] fixed at the
/// bottom. Steps can be done in any order, so a fixed step number would
/// disagree with Home (issue #259).
class SetupStepScaffold extends ConsumerWidget {
  const SetupStepScaffold({
    super.key,
    required this.title,
    this.line,
    required this.children,
    this.action,
  });

  final String title;
  final String? line;
  final List<Widget> children;
  final Widget? action;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final action = this.action;
    final fromSettings = openedFromSettings(context);
    // Nothing until the progress loads, or if it can't.
    final progress = fromSettings ? null : ref.watch(setupProvider).value;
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
                    child: progress == null
                        ? const SizedBox.shrink()
                        : Text(
                            progress.label,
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
                            // Drawn smaller at large text rather than broken.
                            child: const FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text('Skip'),
                            ),
                          ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  HiCoachShape.space20,
                  HiCoachShape.space16,
                  HiCoachShape.space20,
                  HiCoachShape.space24,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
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
        child: Center(child: CircularProgressIndicator(color: c.emerald700)),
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

/// A step is saved: leave it, unless Back has already closed it. Settings says
/// [message]; the set-up path shows the step ticked instead, as the bar would
/// cover its button for the next step.
void setupStepSaved(BuildContext context, WidgetRef ref, String message) {
  ref.invalidate(setupProvider);
  if (openedFromSettings(context)) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
  if (ModalRoute.of(context)?.isActive ?? false) leaveSetupStep(context);
}
