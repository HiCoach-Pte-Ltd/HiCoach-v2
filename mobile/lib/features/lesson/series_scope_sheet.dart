import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/widgets/typed_text.dart';
import 'lesson_details.dart';

/// Which lessons of a series a change covers.
enum SeriesScope {
  thisLesson('this_lesson'),
  until('until'),
  allLater('all_later');

  const SeriesScope(this.wire);

  /// The API's `scope`.
  final String wire;
}

/// What the sheet is asking about: Reschedule offers three options, Cancel
/// and Edit details two (a period is a holiday for one student, a later
/// slice).
enum SeriesSheetKind { reschedule, cancel, edit }

/// "Reschedule which lessons?" / "Cancel which lessons?" for a lesson of a
/// series (design/canvas/project/Series-edit-sheet). Answers the scope chosen,
/// or null for "Go back" (or a tap outside, or a drag down). The safest choice
/// is the primary button.
Future<SeriesScope?> showSeriesScopeSheet(
  BuildContext context, {
  required SeriesSheetKind kind,
  required LessonDetails details,
}) {
  return showLessonSheet<SeriesScope>(
    context,
    (_) => _SeriesScopeSheet(kind: kind, details: details),
  );
}

/// A bottom sheet in the app's one style (Paper, a line border, round top).
/// It appears without sliding when the phone asks for less motion. Taps wait
/// until it has slid in: the second tap of a double tap on the button that
/// opens it would close it again, or pick something in it.
Future<T?> showLessonSheet<T>(BuildContext context, WidgetBuilder builder) {
  final c = context.colors;
  final overlay = Navigator.of(context).overlay!;
  final answer = showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: c.paper,
    barrierColor: c.ink.withValues(alpha: 0.45),
    shape: RoundedRectangleBorder(
      side: BorderSide(color: c.line),
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(HiCoachShape.radiusLg),
      ),
    ),
    sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : null,
    // The sheet ends above the keyboard, so what it scrolls to (the box being
    // typed in) is never behind it. Inside there is no keyboard to add room for.
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: MediaQuery.removeViewInsets(
        context: context,
        removeBottom: true,
        child: HcTypedSheet(child: Builder(builder: builder)),
      ),
    ),
  );
  late final OverlayEntry shield;
  shield = OverlayEntry(
    builder: (_) => _TapShield(
      onDone: () => shield
        ..remove()
        ..dispose(),
    ),
  );
  overlay.insert(shield);
  return answer;
}

/// Takes every tap for the time a double tap lasts, also with less motion.
class _TapShield extends StatefulWidget {
  const _TapShield({required this.onDone});

  final VoidCallback onDone;

  @override
  State<_TapShield> createState() => _TapShieldState();
}

class _TapShieldState extends State<_TapShield>
    with SingleTickerProviderStateMixin {
  late final _time = AnimationController(
    vsync: this,
    duration: kDoubleTapTimeout,
    animationBehavior: AnimationBehavior.preserve,
  );

  @override
  void initState() {
    super.initState();
    _time.forward().whenComplete(widget.onDone);
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const AbsorbPointer();
}

/// The small bar at the top of a sheet.
class SheetGrabber extends StatelessWidget {
  const SheetGrabber({super.key});

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: 36,
      height: 4,
      margin: const EdgeInsets.only(bottom: HiCoachShape.space8),
      decoration: BoxDecoration(
        color: context.colors.line,
        borderRadius: BorderRadius.circular(HiCoachShape.radiusPill),
      ),
    ),
  );
}

/// What a sheet says, which scrolls, with its title ([top]) and its buttons
/// ([foot]) in place around it. With large text or on a phone on its side
/// those two would leave it a line or none, so the whole sheet scrolls.
class LessonSheetBody extends StatelessWidget {
  const LessonSheetBody({
    super.key,
    this.top = const [],
    required this.page,
    this.foot = const [],
  });

  final List<Widget> top;
  final List<Widget> page;
  final List<Widget> foot;

  @override
  Widget build(BuildContext context) {
    final low = HcLayout.lowOf(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          HiCoachShape.space20,
          HiCoachShape.space8,
          HiCoachShape.space20,
          HiCoachShape.space24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HiCoachShape.space16,
          children: [
            const SheetGrabber(),
            if (!low) ...top,
            Flexible(
              key: const ValueKey('sheet-page'),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: HiCoachShape.space16,
                  children: [if (low) ...top, ...page, if (low) ...foot],
                ),
              ),
            ),
            if (!low) ...foot,
          ],
        ),
      ),
    );
  }
}

class _SeriesScopeSheet extends StatelessWidget {
  const _SeriesScopeSheet({required this.kind, required this.details});

  final SeriesSheetKind kind;
  final LessonDetails details;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final title = switch (kind) {
      SeriesSheetKind.reschedule => 'Reschedule which lessons?',
      SeriesSheetKind.cancel => 'Cancel which lessons?',
      SeriesSheetKind.edit => 'Change which lessons?',
    };
    void answer(SeriesScope scope) => Navigator.of(context).pop(scope);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          HiCoachShape.space20,
          HiCoachShape.space8,
          HiCoachShape.space20,
          HiCoachShape.space24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HiCoachShape.space16,
          children: [
            const SheetGrabber(),
            Semantics(
              header: true,
              child: Text(
                title,
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            if (details.series != null)
              Text(
                details.series!.repeatsLine,
                style: HiCoachText.bodyText.copyWith(color: c.grey),
              ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: HiCoachShape.space12,
              children: [
                FilledButton(
                  onPressed: () => answer(SeriesScope.thisLesson),
                  child: const Text('This lesson only'),
                ),
                if (kind == SeriesSheetKind.reschedule)
                  OutlinedButton(
                    onPressed: () => answer(SeriesScope.until),
                    child: const Text('From this lesson until…'),
                  ),
                OutlinedButton(
                  onPressed: () => answer(SeriesScope.allLater),
                  child: const Text('This and all future lessons'),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Go back'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
