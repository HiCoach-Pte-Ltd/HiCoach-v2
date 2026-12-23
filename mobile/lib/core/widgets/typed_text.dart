import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_theme.dart';

/// How many boxes of a page or sheet hold something typed that isn't sent.
/// Each [HcTextField] counts itself; [HcPhoneBack] and [HcTypedSheet] ask
/// before the page or sheet closes over them.
class TypedText extends ChangeNotifier {
  TypedText._();

  static final _of = Expando<TypedText>();

  /// Of the page or sheet [context] is on; null outside one.
  static TypedText? of(BuildContext context) =>
      switch (ModalRoute.of(context)) {
        final route? => _of[route] ??= TypedText._(),
        null => null,
      };

  /// Every page and sheet that holds something typed.
  static final _all = <TypedText>{};

  /// Whether the app may go elsewhere from outside the page, by the side menu
  /// or a tapped notice: asked over [context]'s screens with something typed
  /// on any of them. Answers at once with nothing typed.
  static FutureOr<bool> mayGo(BuildContext? context) {
    if (_all.isEmpty || context == null) return true;
    // The menu can be tapped beside the question: the last place is asked about.
    const question = 'leave-typed';
    Navigator.of(context).popUntil((route) => route.settings.name != question);
    return askLeaveUnsaved(
      context,
      routeSettings: const RouteSettings(name: question),
    );
  }

  int _boxes = 0;
  bool _asking = false;

  bool get any => _boxes > 0;

  void _count(int by) {
    _boxes += by;
    any ? _all.add(this) : _all.remove(this);
    // A box can come or go in the middle of a build.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => notifyListeners());
    } else {
      notifyListeners();
    }
  }

  /// Calls [leave] at once with nothing typed, or [when] false; otherwise once
  /// the person says so.
  Future<void> leave(
    BuildContext context,
    VoidCallback leave, {
    bool? when,
  }) async {
    if (!(when ?? any)) return leave();
    if (_asking) return;
    _asking = true;
    final sure = await askLeaveUnsaved(context);
    _asking = false;
    if (sure && context.mounted) leave();
  }
}

/// "Leave without saving?", told [what] would be lost.
Future<bool> askLeaveUnsaved(
  BuildContext context, {
  String what = "What you typed isn't saved yet.",
  String stay = 'Keep writing',
  RouteSettings? routeSettings,
}) async =>
    await showDialog<bool>(
      context: context,
      routeSettings: routeSettings,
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
    ) ??
    false;

/// Counts a box in [TypedText] while its text differs from what the screen
/// put in it. A box that can't be typed in (it is being sent) doesn't count.
mixin CountsTyped<T extends StatefulWidget>
    on AutomaticKeepAliveClientMixin<T> {
  TextEditingController get typedIn;
  bool get counts;
  String? get saved;

  final focus = FocusNode();
  late String _from = typedIn.text;
  TypedText? _page;
  bool _typed = false;
  bool _counted = false;

  /// Scrolled away, a box in a list would otherwise forget what it held first.
  @override
  bool get wantKeepAlive => _counted;

  @override
  void initState() {
    super.initState();
    typedIn.addListener(read);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _page = TypedText.of(context);
    _tell();
  }

  /// After the widget changed; [before] is its last controller.
  void follow(TextEditingController before) {
    if (before != typedIn) {
      before.removeListener(read);
      typedIn.addListener(read);
      _from = typedIn.text;
      _typed = false;
    }
    _compare();
  }

  void read() {
    // Filled in by the screen, not by the person.
    if (!_typed && !focus.hasFocus) _from = typedIn.text;
    _compare();
  }

  void _compare() {
    _typed = typedIn.text.trim() != (saved ?? _from).trim();
    _tell();
  }

  void _tell() {
    final counted = counts && _typed;
    if (counted == _counted) return;
    _counted = counted;
    _page?._count(counted ? 1 : -1);
    updateKeepAlive();
  }

  @override
  void dispose() {
    typedIn.removeListener(read);
    if (_counted) _page?._count(-1);
    focus.dispose();
    super.dispose();
  }
}

/// A sheet that asks before Back, a tap beside it or a drag down closes it
/// over typed text. [showLessonSheet] puts it around every sheet.
class HcTypedSheet extends StatelessWidget {
  const HcTypedSheet({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final typed = TypedText.of(context)!;
    void close() => Navigator.of(context).maybePop();
    return ListenableBuilder(
      listenable: typed,
      child: child,
      builder: (context, child) => PopScope(
        canPop: !typed.any,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) {
            typed.leave(context, () => Navigator.of(context).pop());
          }
        },
        // Taken from the sheet's own drag, which closes without asking. A slow
        // one leaves the sheet where it is.
        child: GestureDetector(
          excludeFromSemantics: true,
          onVerticalDragEnd: typed.any
              ? (drag) {
                  if ((drag.primaryVelocity ?? 0) > 0) close();
                }
              : null,
          child: child,
        ),
      ),
    );
  }
}
