import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/widgets/page_band.dart';
import '../../core/widgets/told.dart';
import '../../core/widgets/typed_text.dart';
import '../../core/widgets/waiting.dart';
import 'setup_controller.dart';

/// Leaves a set-up step: back to where the coach came from (the path or
/// Home), or [_under]. [skipped] tells the path to offer the step after this
/// one.
void leaveSetupStep(BuildContext context, {bool skipped = false}) =>
    context.canPop() ? context.pop(skipped) : context.go(_under(context));

/// Where a step leads with no page under it (opened directly, or loaded again
/// in a browser): Settings, if it was opened there, or the path.
String _under(BuildContext context) =>
    openedFromSettings(context) ? Routes.settings : Routes.setup;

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
    final fromSettings = openedFromSettings(context);
    // Nothing until the progress loads, or if it can't.
    final progress = fromSettings ? null : ref.watch(setupProvider).value;
    return HcInnerPage(
      band: HcPageBand(
        onBack: () => leaveSetupStep(context),
        trailing: fromSettings
            ? null
            : Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (progress != null)
                    Text(
                      progress.label,
                      style: HiCoachText.label.copyWith(
                        color: HcPageBand.darkOf(context)
                            ? c.greyOnDark
                            : c.grey,
                      ),
                    ),
                  HcBandButton(
                    'Skip',
                    onPressed: () => TypedText.of(context)?.leave(
                      context,
                      () => leaveSetupStep(context, skipped: true),
                    ),
                  ),
                ],
              ),
        title: title,
        about: line,
      ),
      footer: action,
      children: children,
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
        child: const Center(child: HcWaiting()),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: HiCoachShape.space40),
      child: Column(
        spacing: HiCoachShape.space16,
        children: [
          HcTold(
            child: Text(
              "Couldn't load this page.",
              textAlign: TextAlign.center,
              style: HiCoachText.bodyStrong.copyWith(color: c.ink),
            ),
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
  if (ModalRoute.of(context)?.isActive ?? false) {
    leaveSaved(context, _under(context), false);
  }
}
