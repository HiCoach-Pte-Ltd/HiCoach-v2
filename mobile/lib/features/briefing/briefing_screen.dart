import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/models/json_fields.dart';
import '../../core/models/line_names.dart';
import '../../core/push/lock_screen.dart';
import '../../core/widgets/ink_band.dart';
import '../../core/widgets/milestone_row.dart' show HcList;
import '../../core/widgets/pressable.dart';
import '../../core/widgets/whole_text.dart';

/// One lesson or group class on the briefing, in the API's words
/// (`GET /api/v1/coach/briefing`).
class BriefingItem {
  const BriefingItem({
    required this.kind,
    required this.id,
    required this.time,
    required this.name,
    required this.place,
  });

  factory BriefingItem.fromJson(Map<String, dynamic> j) => BriefingItem(
    kind: jsonString(j, 'kind'),
    id: jsonString(j, 'id'),
    time: jsonString(j, 'time'),
    name: jsonString(j, 'name'),
    place: jsonOptString(j, 'place'),
  );

  /// `lesson` or `group_class`.
  final String kind;
  final String id;

  /// "8:00 to 9:00 am".
  final String time;

  /// The student's name, or the class's title.
  final String name;
  final String? place;

  bool get groupClass => kind == 'group_class';
}

class Briefing {
  const Briefing({required this.line, required this.items});

  factory Briefing.fromJson(Map<String, dynamic> j) => Briefing(
    line: jsonString(j, 'line'),
    items: jsonList(j, 'items', BriefingItem.fromJson),
  );

  /// "Tomorrow: 2 lessons, the first at 8:00 am".
  final String line;
  final List<BriefingItem> items;
}

/// The day's briefing; [date] is `YYYY-MM-DD`, or null for tomorrow (the
/// server's default).
final briefingProvider = FutureProvider.autoDispose.family<Briefing, String?>(
  retry: (_, _) => null,
  (ref, date) async {
    final json = await ref
        .watch(apiClientProvider)
        .get('/api/v1/coach/briefing', query: {'date': ?date});
    return readAnswer(() => Briefing.fromJson(json));
  },
);

/// [date] when it is a real `YYYY-MM-DD` day, else null, so a bad address
/// asks for tomorrow.
String? briefingDate(String? date) {
  if (date == null) return null;
  try {
    final day = parseJsonDate(date, 'date');
    // 2026-02-30 parses as 2 March: not the day the address named.
    final back =
        '${day.year.toString().padLeft(4, '0')}-'
        '${day.month.toString().padLeft(2, '0')}-'
        '${day.day.toString().padLeft(2, '0')}';
    return back == date ? date : null;
  } on FormatException {
    return null;
  }
}

/// The coach's daily briefing (slice 8, piece 9; spec, "Slice 8's
/// choices"), opened by the 8 pm push at `/briefing?date=…`: the day's
/// lessons and group classes as the server lists them. Alarm-style and
/// full-screen; it goes with a swipe up, the Done button, Escape or a
/// screen reader's dismiss, and then shows Home.
///
/// Over the lock screen (Android's full-screen alarm opened the app) it
/// shows as the request pop-up does: dismissing needs no unlock, and opening
/// a lesson or class asks the phone to unlock first.
///
/// [line] is the push's own words ("Tomorrow: 2 lessons, the first at 7:30
/// am"), shown until the list arrives and when it can't be loaded.
class BriefingScreen extends ConsumerStatefulWidget {
  const BriefingScreen({super.key, this.date, this.line});

  final String? date;
  final String? line;

  @override
  ConsumerState<BriefingScreen> createState() => _BriefingScreenState();
}

/// How far up, as a share of the screen, a swipe must go to dismiss.
const _swipeShare = 0.2;

/// A flick up at least this fast (logical pixels a second) dismisses too.
const _flickSpeed = 700.0;

class _BriefingScreenState extends ConsumerState<BriefingScreen> {
  /// How far the screen has been pulled up, as a share of its height.
  double _pulled = 0;
  bool _dragging = false;
  bool _opening = false;

  void _done() => context.go(Routes.home);

  void _dragUpdate(DragUpdateDetails d) {
    final height = context.size?.height ?? 1;
    setState(() {
      _dragging = true;
      _pulled = (_pulled - d.primaryDelta! / height).clamp(0.0, 1.0);
    });
  }

  void _dragEnd(DragEndDetails d) {
    final up = -(d.primaryVelocity ?? 0);
    if (_pulled >= _swipeShare || up >= _flickSpeed) {
      _done();
      return;
    }
    setState(() {
      _dragging = false;
      _pulled = 0;
    });
  }

  Future<void> _open(BriefingItem item) async {
    if (_opening) return;
    _opening = true;
    // Over the lock screen, the phone is unlocked first; cancelled, nothing
    // opens. The phone is asked afresh: on a cold start the cover's own first
    // check may not have answered yet.
    final lock = ref.read(overLockScreenProvider.notifier);
    await lock.check();
    final go = await lock.unlock();
    _opening = false;
    if (!go || !mounted) return;
    await context.push(
      item.groupClass ? Routes.groupClass(item.id) : Routes.lesson(item.id),
    );
    // Back from the page: a lesson cancelled or moved there leaves the list.
    if (mounted) ref.invalidate(briefingProvider);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = ref.watch(briefingProvider(briefingDate(widget.date)));
    final line = state.value?.line ?? widget.line;
    final still = MediaQuery.disableAnimationsOf(context);
    // Android's Back and the iPhone's edge swipe dismiss it as Done does,
    // rather than closing the app.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _done();
      },
      child: Scaffold(
        backgroundColor: c.paper2,
        body: CallbackShortcuts(
          bindings: {const SingleActivator(LogicalKeyboardKey.escape): _done},
          child: Focus(
            autofocus: true,
            child: Semantics(
              scopesRoute: true,
              namesRoute: true,
              explicitChildNodes: true,
              label: 'Daily briefing',
              hint: 'Swipe up to dismiss',
              onDismiss: _done,
              child: GestureDetector(
                // Screen readers dismiss through the action above.
                excludeFromSemantics: true,
                onVerticalDragUpdate: _dragUpdate,
                onVerticalDragEnd: _dragEnd,
                child: AnimatedSlide(
                  offset: Offset(0, -_pulled),
                  duration: _dragging || still
                      ? Duration.zero
                      : const Duration(milliseconds: 150),
                  curve: Curves.easeOut,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // It scrolls only when longer than its room (large
                      // text, a long day), so a swipe on a short day
                      // dismisses; a swipe on the foot always does.
                      Expanded(
                        child: SingleChildScrollView(
                          physics: const ClampingScrollPhysics(),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _Band(line: line),
                              Padding(
                                padding: const EdgeInsets.all(
                                  HiCoachShape.space20,
                                ),
                                child: _body(context, state),
                              ),
                            ],
                          ),
                        ),
                      ),
                      _Foot(onDone: _done),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, AsyncValue<Briefing> state) {
    final c = context.colors;
    final briefing = state.value;
    final error = state.error;
    // A 401 is a sign-out the session is already acting on.
    final waiting =
        state.isLoading || (error is ApiError && error.status == 401);
    if (briefing == null && waiting) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: HiCoachShape.space20),
        child: Center(
          child: CircularProgressIndicator(
            color: c.emerald700,
            semanticsLabel: 'Loading',
          ),
        ),
      );
    }
    if (briefing == null) {
      return Column(
        children: [
          Text(
            "Couldn't load your briefing. Check your connection and try "
            'again.',
            textAlign: TextAlign.center,
            style: HiCoachText.bodyStrong.copyWith(color: c.ink),
          ),
          const SizedBox(height: HiCoachShape.space16),
          OutlinedButton(
            onPressed: () => ref.invalidate(briefingProvider),
            child: const Text('Try again'),
          ),
        ],
      );
    }
    if (briefing.items.isEmpty) {
      return Text(
        'Nothing is booked for this day any more.',
        key: const ValueKey('briefing-empty'),
        textAlign: TextAlign.center,
        style: HiCoachText.bodyStrong.copyWith(color: c.ink),
      );
    }
    // Over the lock screen anyone can read the list, so it says first names
    // (spec, Joshua, 22 Dec 2026).
    final short = ref.watch(overLockScreenProvider)
        ? lineNames([
            for (final item in briefing.items)
              if (!item.groupClass) item.name,
          ])
        : const <String, String>{};
    return HcList(
      children: [
        for (final item in briefing.items)
          _Row(
            item: item,
            name: item.groupClass ? item.name : short[item.name] ?? item.name,
            onTap: () => _open(item),
          ),
      ],
    );
  }
}

/// The Ink band: the title, and the day's line, the screen's focal point.
class _Band extends StatelessWidget {
  const _Band({required this.line});

  final String? line;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HcInkBand(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Daily briefing',
              style: HiCoachText.labelStrong.copyWith(color: c.greyOnDark),
            ),
          ),
          if (line != null) ...[
            const SizedBox(height: HiCoachShape.space8),
            HcWholeWords(
              line!,
              key: const ValueKey('briefing-line'),
              style: HiCoachText.title1.copyWith(color: c.paper),
            ),
          ],
        ],
      ),
    );
  }
}

/// One lesson or class: its time leads, in Sora, then who or what, then
/// where.
class _Row extends StatelessWidget {
  const _Row({required this.item, required this.name, required this.onTap});

  final BriefingItem item;
  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return MergeSemantics(
      key: ValueKey('briefing-${item.id}'),
      child: HcPressable(
        onTap: onTap,
        builder: (context, pressed) => Semantics(
          button: true,
          child: Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(
              horizontal: HiCoachShape.space16,
              vertical: HiCoachShape.space12,
            ),
            color: pressed ? c.emerald50 : c.paper,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.time,
                        style: HiCoachText.startTime.copyWith(color: c.ink),
                      ),
                      const SizedBox(height: HiCoachShape.space4),
                      Text(
                        name,
                        style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                      ),
                      if (item.groupClass)
                        Text(
                          'Group class',
                          style: HiCoachText.label.copyWith(color: c.grey),
                        ),
                      if (item.place != null)
                        Text(
                          item.place!,
                          style: HiCoachText.label.copyWith(color: c.grey),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: HiCoachShape.space8),
                ExcludeSemantics(
                  child: Icon(Symbols.chevron_right_rounded, color: c.grey),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The way out: the swipe's hint and Done, for anyone who can't swipe.
class _Foot extends StatelessWidget {
  const _Foot({required this.onDone});

  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        HiCoachShape.space8,
        HiCoachShape.space20,
        HiCoachShape.space20,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Said once, by the screen's own hint, to screen readers. Left out
          // with large text or on a phone on its side: it took the list's
          // room, and there a swipe scrolls the list.
          if (!HcLayout.lowOf(context)) ...[
            ExcludeSemantics(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Symbols.keyboard_arrow_up_rounded, color: c.grey),
                  const SizedBox(width: HiCoachShape.space4),
                  Flexible(
                    child: Text(
                      'Swipe up to dismiss',
                      textAlign: TextAlign.center,
                      style: HiCoachText.label.copyWith(color: c.grey),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: HiCoachShape.space12),
          ],
          FilledButton(
            key: const ValueKey('briefing-done'),
            onPressed: onDone,
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }
}
