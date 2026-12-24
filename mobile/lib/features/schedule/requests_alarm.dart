import 'dart:async';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/push_opening.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/api/api_error.dart';
import '../../core/app_in_view.dart';
import '../../core/auth/session_controller.dart';
import '../../core/models/json_fields.dart';
import '../../core/widgets/phone_back.dart';
import '../notices/notices.dart';
import '../settings/coach_reviews.dart';
import 'requests_view.dart';
import 'schedule_controller.dart';
import 'schedule_models.dart';

/// The alarm-style pop-up for everything waiting on the coach's answer
/// (docs/requirements.md, "Notifications"): it covers the app whenever the
/// coach has it open and something waits. It goes away when they answer
/// everything, snooze or close it (the cross, a tap beside it, Back or Escape).
/// Snooze hides it for 30 minutes, on every device (the server keeps the
/// time). Closing hides it on this device until a new request arrives or the
/// app comes back to the front.
///
/// While the app is in view it asks again every minute and whenever the app
/// comes back to the front, so a request that arrives meanwhile brings the
/// pop-up up, and a snooze that runs out brings it back.
class RequestsAlarm extends ConsumerStatefulWidget {
  const RequestsAlarm({super.key, required this.active, required this.child});

  /// Whether a signed-in screen is showing (not sign-in or start-up).
  final bool active;
  final Widget child;

  @override
  ConsumerState<RequestsAlarm> createState() => _RequestsAlarmState();
}

class _RequestsAlarmState extends ConsumerState<RequestsAlarm>
    with WidgetsBindingObserver {
  Timer? _tick;

  /// The alarm is up, and what the keyboard was on when it came up.
  bool _shown = false;
  FocusNode? _before;

  /// The alarm's own screens, so Back goes to them while it is up.
  final _alarm = GlobalKey<NavigatorState>();

  /// Whether the app under the alarm has a page to go back to. Android asks
  /// before Back is pressed, so it is told again when the alarm goes.
  bool _appHandlesBack = false;

  /// Under the alarm the app gives up the keyboard. When the alarm goes, what
  /// had it gets it back, so the next Tab carries on in the app instead of
  /// leaving the page (and coming back to it, which opens the alarm again).
  void _keepFocus(bool show) {
    if (show == _shown) return;
    _shown = show;
    if (show) {
      _before = FocusManager.instance.primaryFocus;
      return;
    }
    final before = _before;
    _before = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _shown) return;
      before?.requestFocus();
      NavigationNotification(canHandlePop: _appHandlesBack).dispatch(context);
    });
  }

  bool get _on {
    if (!widget.active || !ref.read(requestsAlarmProvider)) return false;
    final session = ref.read(sessionControllerProvider);
    return session is SignedIn && session.side == Side.coach;
  }

  @override
  void initState() {
    super.initState();
    if (!ref.read(requestsAlarmProvider)) return;
    WidgetsBinding.instance.addObserver(this);
    _tick = Timer.periodic(const Duration(minutes: 1), (_) => _everyMinute());
  }

  /// Reads the requests again. When others wait than before (one was taken
  /// back, which sends no notice), or there is a new notice (the app in a
  /// browser gets no push), the coach's other screens are read again too, and
  /// for a notice also what a push reads: the bell, the list of notices, the
  /// list of lessons and Reviews.
  Future<void> _everyMinute() async {
    if (!mounted || !_on || !appInView) return;
    final before = ref.read(requestsProvider).value;
    _again();
    final List<CoachRequest> now;
    try {
      now = await ref.read(requestsProvider.future);
    } on Object {
      // Not read: the next minute tries again.
      return;
    }
    if (!mounted || !_on) return;
    Set<String> ids(List<CoachRequest> list) => {for (final r in list) r.id};
    final others = before != null && !setEquals(ids(before), ids(now));
    final news = ref.read(newsProvider.notifier);
    if (!others && !news.waiting) return;
    if (news.waiting) {
      ref.read(unreadNoticesProvider.notifier).refresh();
      ref
        ..invalidate(noticesProvider)
        ..invalidate(lessonListProvider)
        ..invalidate(coachOwnReviewsProvider);
    }
    readLessonsAgain((open) {
      // Both were read just now.
      if (open != requestsProvider && open != newsProvider) {
        ref.invalidate(open);
      }
    }, student: false);
    news.screensRead();
  }

  /// Reads the requests again, and looks at the clock again for a snooze
  /// that has run out.
  void _again() {
    if (!mounted || !_on) return;
    ref.invalidate(requestsProvider);
    setState(() {});
  }

  /// Android's Back closes the alarm, or the question open on top of it. It
  /// would leave the app, or turn back a page the coach can't see. This is
  /// asked before the app's own pages, because the alarm is built first.
  @override
  Future<bool> didPopRoute() async {
    final alarm = _alarm.currentState;
    if (!_shown || alarm == null) return false;
    await alarm.maybePop();
    return true;
  }

  /// The app left the screen and hasn't come back to the front yet.
  bool _wasHidden = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden) _wasHidden = true;
    if (state != AppLifecycleState.resumed) return;
    // Opening the app again shows what still waits, even if it was closed. A
    // question of the phone's own ("Allow notifications?") only covers the
    // app. In a browser, a window that comes back to the front counts too.
    if (_wasHidden || ref.read(isWebProvider)) {
      ref.read(requestsAlarmClosedProvider.notifier).open();
    }
    _wasHidden = false;
    _again();
  }

  @override
  void dispose() {
    if (_tick != null) WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    super.dispose();
  }

  static ThemeData _covered(ThemeData theme) =>
      withoutSwipeBack(theme).copyWith(
        snackBarTheme: theme.snackBarTheme.copyWith(
          backgroundColor: Colors.transparent,
          elevation: 0,
          contentTextStyle: const TextStyle(color: Colors.transparent),
          actionTextColor: Colors.transparent,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionControllerProvider);
    final on =
        ref.watch(requestsAlarmProvider) &&
        widget.active &&
        session is SignedIn &&
        session.side == Side.coach;
    var show = false;
    if (on) {
      final requests = _ringing(ref.watch(requestsProvider).value);
      final snoozed = ref.watch(requestsSnoozeProvider);
      final closed = ref.watch(requestsAlarmClosedProvider);
      final now = ref.watch(clockProvider)();
      show =
          requests.isNotEmpty &&
          (snoozed == null || !now.isBefore(snoozed)) &&
          (closed == null || requests.any((r) => !closed.contains(r.id)));
    }
    _keepFocus(show);
    return Stack(
      fit: StackFit.expand,
      children: [
        // Under the alarm the app can't be tapped, tabbed to or read out. Taps
        // and the screen reader are kept off it by the alarm's own route.
        ExcludeFocus(
          excluding: show,
          child: NotificationListener<NavigationNotification>(
            onNotification: (n) {
              _appHandlesBack = n.canHandlePop;
              return _shown;
            },
            // The alarm's own Scaffold shows every message, so the page's
            // copy under it isn't drawn as well. The page still has it when
            // the alarm goes. Nor does the page go back unseen.
            child: Theme(
              data: show ? _covered(Theme.of(context)) : Theme.of(context),
              child: widget.child,
            ),
          ),
        ),
        if (show) _AlarmOverlay(_alarm),
      ],
    );
  }
}

/// The requests the alarm is for.
List<CoachRequest> _ringing(List<CoachRequest>? requests) => [
  for (final r in requests ?? const <CoachRequest>[])
    if (r.alarms) r,
];

/// The alarm in a navigator of its own: the app's own is below this widget.
/// Its own navigator (and so its own overlay) lets the alarm's cards open a
/// sheet, such as the question before accepting one of several requests for
/// the same time.
class _AlarmOverlay extends StatelessWidget {
  const _AlarmOverlay(this.navigator);

  final GlobalKey<NavigatorState> navigator;

  @override
  Widget build(BuildContext context) => Navigator(
    key: navigator,
    onGenerateRoute: (_) => PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: Duration.zero,
      pageBuilder: (_, _, _) => const _AlarmPanel(),
    ),
  );
}

class _AlarmPanel extends ConsumerStatefulWidget {
  const _AlarmPanel();

  @override
  ConsumerState<_AlarmPanel> createState() => _AlarmPanelState();
}

class _AlarmPanelState extends ConsumerState<_AlarmPanel> {
  /// The snooze is on its way: the button is off until it lands.
  bool _snoozing = false;

  Future<void> _snooze(BuildContext context) async {
    if (_snoozing) return;
    setState(() => _snoozing = true);
    final messenger = ScaffoldMessenger.of(context);
    // Closed by hand meanwhile, the snooze still counts.
    final snooze = ref.read(requestsSnoozeProvider.notifier);
    try {
      final json = await ref
          .read(apiClientProvider)
          .post('/api/v1/coach/requests/snooze', asks: true);
      snooze.set(jsonOptInstant(json, 'snoozed_until'));
    } on ApiError catch (e) {
      if (e.status != 401) _failed(messenger, e.message);
    } on FormatException {
      _failed(messenger, unreadableAnswer);
    }
    if (mounted) setState(() => _snoozing = false);
  }

  /// Hides the pop-up without answering, until a request not listed now
  /// arrives or the app is opened again.
  void _close() {
    final requests = _ringing(ref.read(requestsProvider).value);
    ref
        .read(requestsAlarmClosedProvider.notifier)
        .close(requests.map((r) => r.id));
  }

  void _failed(ScaffoldMessengerState messenger, String message) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final requests = _ringing(ref.watch(requestsProvider).value);
    final title = requests.length == 1
        ? '1 request is waiting for your answer'
        : '${requests.length} requests are waiting for your answer';
    // A scaffold of its own under the app's messenger: "Lesson confirmed."
    // shows on top of the alarm, and stays on the screen under it when the
    // last answer closes the alarm.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        backgroundColor: c.ink.withValues(alpha: 0.6),
        body: CallbackShortcuts(
          bindings: {const SingleActivator(LogicalKeyboardKey.escape): _close},
          child: Focus(
            autofocus: true,
            // Holds the keyboard for Escape; Tab goes past it to the buttons.
            skipTraversal: true,
            child: Stack(
              children: [
                // A tap on the dimmed app beside the pop-up closes it. Screen
                // readers use the close button instead.
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTap: _close,
                  ),
                ),
                Builder(builder: (context) => _panel(context, title, requests)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _panel(
    BuildContext context,
    String title,
    List<CoachRequest> requests,
  ) {
    final c = context.colors;
    // With large text everything scrolls together, so the title and Snooze
    // don't leave the requests less than one card's height (coach screens
    // audit, finding 7).
    final large = HcLayout.largeTextOf(context);
    return SafeArea(
      minimum: const EdgeInsets.all(HiCoachShape.space16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Semantics(
            scopesRoute: true,
            namesRoute: true,
            explicitChildNodes: true,
            label: 'Requests waiting for your answer',
            child: Material(
              key: const ValueKey('requests-alarm'),
              color: c.paper,
              borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.all(HiCoachShape.space20),
                child: _scrollTogether(
                  large: large,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          // A decoration: with large text the title takes
                          // its room.
                          if (!large) ...[
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: c.amberSoft,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Symbols.notifications_active_rounded,
                                color: c.amberDeep,
                              ),
                            ),
                            const SizedBox(width: HiCoachShape.space12),
                          ],
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Semantics(
                                  header: true,
                                  child: Text(
                                    title,
                                    style: HiCoachText.title2.copyWith(
                                      color: c.ink,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: HiCoachShape.space4),
                                Text(
                                  'Answer now, or snooze for 30 minutes.',
                                  style: HiCoachText.label.copyWith(
                                    color: c.grey,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            key: const ValueKey('alarm-close'),
                            onPressed: _close,
                            tooltip: 'Close for now',
                            icon: Icon(Symbols.close_rounded, color: c.grey),
                          ),
                        ],
                      ),
                      const SizedBox(height: HiCoachShape.space16),
                      Flexible(
                        // Inside the whole pop-up's scroll, at large text, the
                        // list takes its own height.
                        flex: large ? 0 : 1,
                        // Its own Tab group: every request comes before
                        // Snooze, also those scrolled out of sight under it.
                        child: FocusTraversalGroup(
                          child: SingleChildScrollView(
                            primary: false,
                            physics: large
                                ? const NeverScrollableScrollPhysics()
                                : null,
                            child: RequestCardList(
                              requests: requests,
                              openLessons: false,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: HiCoachShape.space16),
                      OutlinedButton.icon(
                        key: const ValueKey('alarm-snooze'),
                        onPressed: _snoozing ? null : () => _snooze(context),
                        icon: const Icon(Symbols.snooze_rounded, size: 18),
                        label: const Text('Snooze for 30 minutes'),
                      ),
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

  /// With large text, the pop-up's whole content in one scroll.
  Widget _scrollTogether({required bool large, required Widget child}) =>
      large ? SingleChildScrollView(child: child) : child;
}
