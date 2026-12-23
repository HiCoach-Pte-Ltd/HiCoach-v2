import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import 'left_early.dart';
import 'leave_page_stub.dart'
    if (dart.library.js_interop) 'leave_page_web.dart';
import 'phone_back.dart';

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
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Leave'),
        ),
      ],
    ),
  ).then((leave) => leave ?? false);
}

/// The [HcKeepTyped]s on the pages open now.
final _typedFormsProvider = Provider((_) => <_HcKeepTypedState>{});

/// Says that what was typed on [context]'s page is saved, just before the page
/// closes itself: then it closes without asking.
void typedIsSaved(BuildContext context) {
  final path = GoRouterState.of(context).uri.path;
  for (final form in ProviderScope.containerOf(
    context,
  ).read(_typedFormsProvider)) {
    if (form._path == path) form._saved = true;
  }
}

/// The `onExit` of a page with an [HcKeepTyped] in it, or in a sheet over it.
FutureOr<bool> mayLeaveTyped(BuildContext context, GoRouterState state) =>
    _mayLeaveTyped(context, state.uri.path);

FutureOr<bool> _mayLeaveTyped(BuildContext context, String path) =>
    mayLeaveUnsaved(
      context,
      unsaved: (container) => container
          .read(_typedFormsProvider)
          .any((form) => form._path == path && form._typed),
      what: "What you typed isn't saved.",
      stay: 'Keep editing',
    );

/// In a form, anywhere on its page or sheet: while [typed] says that something in its
/// [boxes] isn't saved, leaving the page asks first (its route has
/// [mayLeaveTyped]), and so does closing or refreshing the browser's tab.
/// [typed] is false while the form is being sent.
class HcKeepTyped extends ConsumerStatefulWidget {
  const HcKeepTyped({
    super.key,
    this.boxes = const [],
    required this.typed,
    this.child = const SizedBox.shrink(),
  });

  final List<Listenable> boxes;
  final bool Function() typed;
  final Widget child;

  @override
  ConsumerState<HcKeepTyped> createState() => _HcKeepTypedState();
}

class _HcKeepTypedState extends ConsumerState<HcKeepTyped> {
  late final _forms = ref.read(_typedFormsProvider);

  /// A sheet has no address of its own: its page's is asked about.
  late final _inSheet = ModalRoute.of(context) is PopupRoute;
  late final _path =
      (_inSheet ? GoRouter.of(context).state : GoRouterState.of(context))
          .uri
          .path;
  bool _saved = false;

  bool get _typed => !_saved && widget.typed();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _path;
    _forms.add(this);
  }

  @override
  void dispose() {
    _forms.remove(this);
    askBeforeClosing(_forms.any((form) => form._typed));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge(widget.boxes),
    builder: (context, child) {
      final typed = _typed;
      askBeforeClosing(_forms.any((form) => form._typed));
      // The route asks. This stops the iPhone's edge swipe, which would slide
      // the page away before asking.
      return PopScope(
        canPop: !typed,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          if (_inSheet) {
            final leave = await _mayLeaveTyped(context, _path);
            if (leave && context.mounted) closeLessonSheet<void>(context);
          } else if (!nothingUnder(context) && context.canPop()) {
            // With nothing under the page its band answers Back (HcPhoneBack).
            context.pop();
          }
        },
        child: child!,
      );
    },
    child: widget.child,
  );
}
