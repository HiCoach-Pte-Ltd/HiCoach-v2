import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_theme.dart';
import '../auth/session_controller.dart';

/// Whether one of the coach's screens may close, for its route's `onExit`:
/// with something [unsaved] they are asked first, told [what] would be lost.
/// Signed out, or on the login's student side, the screen can't stay. Answers
/// at once when there is nothing to ask: a move that waits a turn is lost to a
/// `push` right after it.
FutureOr<bool> mayLeaveUnsaved(
  BuildContext context, {
  required bool Function(ProviderContainer container) unsaved,
  required String what,
  required String stay,
}) {
  // In the middle of a build nobody is leaving: the window changed size, or
  // the computer layout went from a tab to a page, and AppFrame's new router
  // sets the same screens again. The context can't be used then either.
  if (SchedulerBinding.instance.schedulerPhase ==
      SchedulerPhase.persistentCallbacks) {
    return true;
  }
  final container = ProviderScope.containerOf(context);
  final session = container.read(sessionControllerProvider);
  if (session is! SignedIn ||
      session.side != Side.coach ||
      !unsaved(container)) {
    return true;
  }
  // The menu on a computer can be tapped beside the question: the last place
  // tapped is asked about, in place of the one before.
  const question = 'leave-unsaved';
  Navigator.of(
    context,
    rootNavigator: true,
  ).popUntil((route) => route.settings.name != question);
  return showDialog<bool>(
    context: context,
    routeSettings: const RouteSettings(name: question),
    builder: (context) => AlertDialog(
      title: const Text('Leave without saving?'),
      content: Text(what),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(stay),
        ),
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(true),
          style: dangerButtonStyle(context.colors),
          child: const Text('Leave'),
        ),
      ],
    ),
  ).then((leave) => leave ?? false);
}
