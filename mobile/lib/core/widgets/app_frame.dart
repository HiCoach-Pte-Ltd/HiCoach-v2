import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_line.dart';
import '../../app/install_referrer.dart' show isAndroidProvider;
import '../../app/providers.dart';
import '../../app/push_opening.dart';
import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../features/chat/chat_controller.dart';
import '../../features/notices/notices.dart';
import '../../features/rain/rain_notice.dart';
import '../../features/schedule/requests_alarm.dart';
import '../../features/student_side/student_chat_controller.dart';
import '../../features/student_side/student_providers.dart';
import '../auth/session_controller.dart';
import '../calendar/phone_calendar_sync.dart';
import '../layout/wide_layout.dart';
import '../offline/last_loaded.dart';
import '../push/push_devices.dart';
import '../sharing/sharing.dart' show forgetWebViewProvider;
import 'ink_band.dart';
import 'last_updated_strip.dart';
import 'lock_screen_cover.dart';
import 'phone_frame.dart';
import 'side_menu.dart';
import 'typed_text.dart';

/// Lays out every screen for the window (docs/requirements.md, "Coach in the
/// browser"). A window at least [wideLayoutMinWidth] wide, once signed in,
/// gets the side menu: the tab screens fill the rest of the window and other
/// screens sit beside the menu at [wideReadingWidth]. Narrower windows, and
/// sign-in and the student side at any width, keep the phone layout
/// ([PhoneFrame]).
class AppFrame extends ConsumerStatefulWidget {
  const AppFrame({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AppFrame> createState() => _AppFrameState();
}

class _AppFrameState extends ConsumerState<AppFrame>
    with WidgetsBindingObserver {
  GoRouter? _router;

  /// The app's screens, so they move as they are when the menu comes or goes
  /// (a computer signing back in, a window resized). Built anew, the router
  /// would open the address it was last given again: Home, for a browser
  /// refreshed on another screen.
  final _screens = GlobalKey();

  /// The app left the screen and hasn't come back to the front yet.
  bool _wasHidden = false;

  /// Looks for news once a minute, in a browser ([_lookForNews]).
  Timer? _news;

  /// The next reading of the open screens while the app stays in view.
  Timer? _next;

  /// When the open screens were last all read; null until they were.
  DateTime? _readAt;

  /// Shows that the screens are old while an answer is long in coming.
  Timer? _late;

  /// Plans the next reading: just after the next quarter of an hour. Lessons
  /// start on one and the day changes on one, and both change what a screen
  /// says ("Today") and offers (Cancel, "Didn't show up").
  void _plan() {
    _next?.cancel();
    const quarter = 15 * 60;
    final now = ref.read(clockProvider)().millisecondsSinceEpoch ~/ 1000;
    _next = Timer(Duration(seconds: quarter - now % quarter + 5), () {
      _plan();
      _readScreens(ref.read(unreadNoticesProvider.notifier).refresh());
    });
  }

  /// Nothing is asked in the background; coming back starts it all again.
  void _stopReading() {
    _next?.cancel();
    _late?.cancel();
  }

  /// Reads the lessons on screen again; [asked] is the bell's number, asked
  /// for at the same time. With no connection the screens stay, say how old
  /// they are, and the server is tried until it answers. [chats]: the chats
  /// too, over a new live connection, and Find a coach, where a coach may
  /// have paused or changed their price.
  void _readScreens(Future<bool> asked, {bool chats = false}) {
    final session = ref.read(sessionControllerProvider);
    if (session is! SignedIn || session.side == null) return;
    final student = session.side == Side.student;
    readLessonsAgain((open) {
      if (open != newsProvider) ref.invalidate(open);
    }, student: student);
    if (chats && student) {
      ref
        ..invalidate(studentChatListProvider)
        ..invalidate(studentChatProvider)
        ..invalidate(findCoachProvider);
    } else if (chats) {
      ref
        ..invalidate(chatListProvider)
        ..invalidate(chatThreadProvider);
    }
    unawaited(_markAge(asked));
  }

  Future<void> _markAge(Future<bool> asked) async {
    final notices = ref.read(unreadNoticesProvider.notifier);
    final old = ref.read(screensOldSinceProvider.notifier);
    _late?.cancel();
    _late = Timer(showKeptAfter, () => old.set(_readAt));
    final answered = await asked;
    // In the background, or signed out: there is nothing to say it on.
    if (!mounted || _wasHidden) return;
    _late?.cancel();
    if (ref.read(sessionControllerProvider) is! SignedIn) return;
    if (answered) {
      // Not a second time at the next look for news.
      ref.read(newsProvider.notifier).screensRead();
      _readAt = ref.read(clockProvider)();
      return old.set(null);
    }
    // A fault at HiCoach: the next reading tries again.
    if (!notices.noConnection && ref.read(screensOldSinceProvider) == null) {
      return;
    }
    old.set(_readAt);
    _late = Timer(const Duration(seconds: 20), () async {
      final again = notices.refresh();
      final reached = await again;
      if (!mounted || _wasHidden) return;
      reached ? _readScreens(again, chats: true) : unawaited(_markAge(again));
    });
  }

  @override
  void initState() {
    super.initState();
    if (ref.read(isWebProvider)) {
      _news = Timer.periodic(const Duration(minutes: 1), (_) => _lookForNews());
    }
    _plan();
    WidgetsBinding.instance.addObserver(this);
    FocusManager.instance
      ..addListener(_showFocused)
      ..addListener(_keepPlace)
      ..addEarlyKeyEventHandler(_keyFirst);
    // Each sign-in tells the server about this phone, for push, opens a
    // notice that is waiting for it, and brings Apple Calendar up to date
    // when it is on here. Signing out takes the HiCoach calendar off the
    // phone; opening signed out finishes a removal that couldn't happen then.
    ref.listenManual(sessionControllerProvider, (before, now) {
      _forgetLastLogin(before, now);
      if (now is SignedIn && before is! SignedIn) {
        // Opened without an answer, nothing was read yet.
        _readAt = now.kept ? null : ref.read(clockProvider)();
        ref.read(pushDevicesProvider).signedIn();
        ref.read(pushOpeningProvider).signedIn();
        ref.read(phoneCalendarSyncProvider).signedIn();
      } else if (now is SignedOut) {
        ref.read(pushOpeningProvider).signedOut();
        final calendar = ref.read(phoneCalendarSyncProvider);
        if (before is SignedIn) {
          calendar.signedOut();
        } else {
          calendar.run();
        }
      }
      // The mark the screens opened now start from.
      if (_news != null && _isStudent(now) && !_isStudent(before)) {
        ref.read(unreadNoticesProvider.notifier).refresh();
      }
    }, fireImmediately: true);
  }

  /// What the phone itself still shows of a login that left: its notices, and
  /// on Android hicoach.app's pages. A sign-in that ran out leaves them for
  /// the same person, until somebody else signs in.
  void _forgetLastLogin(SessionState? before, SessionState now) {
    final left = switch ((before, now)) {
      (SignedIn(), SignedOut(:final ranOut)) => ranOut == null,
      (SignedOut(:final ranOut), SignedIn(:final user)) => ranOut != user.id,
      _ => false,
    };
    if (!left) return;
    ref.read(pushDevicesProvider).clearNotices();
    if (ref.read(isAndroidProvider)) {
      ref.read(forgetWebViewProvider)().ignore();
    }
  }

  static bool _isStudent(SessionState? session) =>
      session is SignedIn && session.side == Side.student;

  /// A browser gets no push. While a student's tab is in view, the bell's
  /// number is asked for with the mark that says whether there is a new
  /// notice, and only then are the open screens read again, as after a push.
  /// A coach's app hears it with the requests (RequestsAlarm).
  Future<void> _lookForNews() async {
    if (_wasHidden || !_isStudent(ref.read(sessionControllerProvider))) return;
    // Not read: the next minute tries again.
    if (!await ref.read(unreadNoticesProvider.notifier).refresh()) return;
    if (!mounted || !_isStudent(ref.read(sessionControllerProvider))) return;
    final news = ref.read(newsProvider.notifier);
    if (!news.waiting) return;
    ref
      ..invalidate(noticesProvider)
      ..invalidate(pastLessonsProvider);
    readLessonsAgain(ref.invalidate, student: true);
    news.screensRead();
  }

  /// Back at the front: a signed-in coach's or student's unread counts (the
  /// Messages tab's, docs/requirements.md, "Chat, 8 Dec 2026", and the
  /// bell's, with the list of notices) are asked for again, the server
  /// hears about this phone again, and Apple Calendar is brought up to date.
  /// After the background, so are the lessons and chats on screen; not after
  /// the phone's own notices or a click in another window, which only cover
  /// it.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden) {
      _wasHidden = true;
      _stopReading();
    }
    if (state != AppLifecycleState.resumed) return;
    final wasHidden = _wasHidden;
    _wasHidden = false;
    if (wasHidden) _plan();
    ref.read(pushDevicesProvider).tell();
    ref.read(phoneCalendarSyncProvider).run();
    final session = ref.read(sessionControllerProvider);
    if (session is SignedIn && session.side != null) {
      ref.read(unreadMessagesProvider.notifier).refresh();
      final asked = ref.read(unreadNoticesProvider.notifier).refresh();
      // And the list of notices, if it is open.
      ref.invalidate(noticesProvider);
      if (wasHidden) {
        _readScreens(asked, chats: true);
        ref.read(sessionControllerProvider.notifier).readAgain();
      }
    }
  }

  /// What Tab reaches is scrolled into view. Flutter does it only one way,
  /// down for Tab and up for Shift and Tab, so from the last thing on a long
  /// screen Tab went on to things above the top edge, out of sight.
  void _showFocused() {
    final manager = FocusManager.instance;
    if (_backOnTop(manager.primaryFocus)) return;
    if (manager.highlightMode != FocusHighlightMode.traditional) return;
    final focused = manager.primaryFocus;
    final at = focused?.context;
    if (at == null || focused is FocusScopeNode) return;
    for (final edge in const [
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    ]) {
      Scrollable.ensureVisible(at, alignmentPolicy: edge);
    }
  }

  /// What last had the focus, and a button that had it until it was turned off
  /// (it is sending), with what Flutter gave the focus to instead.
  FocusNode? _last;
  FocusNode? _off;
  FocusNode? _instead;

  /// A button that is sending turns off, and Flutter moves the focus to
  /// something before it, often Back. Once the button is on again (Continue
  /// became "Add package", or it was refused) the focus returns to it, unless
  /// the person has moved it meanwhile.
  void _keepPlace() {
    final now = FocusManager.instance.primaryFocus;
    final before = _last;
    if (identical(now, before)) return;
    _last = now;
    _off?.removeListener(_backFromOff);
    _off = _instead = null;
    final at = before?.context;
    if (at == null || !at.mounted || before!.canRequestFocus) return;
    // After a tap nothing shows where the focus is, and on a phone a box that
    // got it back would open the keyboard again.
    if (FocusManager.instance.highlightMode != FocusHighlightMode.traditional) {
      return;
    }
    _off = before..addListener(_backFromOff);
    _instead = now;
  }

  void _backFromOff() {
    final button = _off!;
    if (!button.canRequestFocus) return;
    button.removeListener(_backFromOff);
    _off = null;
    if (!identical(FocusManager.instance.primaryFocus, _instead)) return;
    // Enter pressed twice still presses it once (_keyFirst).
    _pressed = _instead;
    button.requestFocus();
  }

  /// What Enter or Space last pressed, and when.
  FocusNode? _pressed;
  Duration _pressedAt = Duration.zero;

  /// Keys the whole window answers, before what has the focus sees them.
  KeyEventResult _keyFirst(KeyEvent event) {
    final focused = FocusManager.instance.primaryFocus;
    final at = focused?.context;
    if (at == null || event is KeyUpEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      return _closesOnTop(at) ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    // A button that is sending turns off, and the focus goes to the one before
    // it. Enter held a moment too long, or pressed twice, then pressed that
    // one: Accept, then Decline or Snooze.
    if (!_presses.contains(event.logicalKey) || _typing(at)) {
      // Tab or an arrow moved the focus: the next Enter is meant.
      _pressed = null;
      return KeyEventResult.ignored;
    }
    if (event is KeyRepeatEvent) return KeyEventResult.handled;
    final again =
        _pressed != null &&
        !identical(focused, _pressed) &&
        event.timeStamp - _pressedAt < const Duration(milliseconds: 500);
    _pressedAt = event.timeStamp;
    if (again) return KeyEventResult.handled;
    _pressed = focused;
    return KeyEventResult.ignored;
  }

  static final _presses = {
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.space,
  };

  static bool _typing(BuildContext at) =>
      at.findAncestorWidgetOfExactType<EditableText>() != null;

  /// The page, sheet or question on top of the others.
  Route<Object?>? get _top {
    Route<Object?>? top;
    _router?.routerDelegate.navigatorKey.currentState?.popUntil((route) {
      top = route;
      return true;
    });
    return top;
  }

  /// A tab gets narrower as a page opens over it, and what had the focus on it
  /// can go. Flutter then gave the focus to something else on that covered
  /// tab, where Tab and Enter went on out of sight: the page on top takes it.
  bool _backOnTop(FocusNode? focused) {
    final at = focused?.context;
    if (at == null || !at.mounted || focused is FocusScopeNode) return false;
    if (ModalRoute.of(at)?.isCurrent ?? true) return false;
    final top = _top;
    if (top is! ModalRoute || top.subtreeContext == null) return false;
    FocusScope.of(
      top.subtreeContext!,
      createDependency: false,
    ).requestScopeFocus();
    return true;
  }

  /// Esc with the focus on the menu, beside an open sheet or question, closes
  /// it as it does from inside. [at] is what has the focus.
  bool _closesOnTop(BuildContext at) {
    if (Navigator.maybeOf(at) != null) return false;
    final top = _top;
    if (top is PopupRoute && top.barrierDismissible) {
      top.navigator?.maybePop();
      return true;
    }
    return false;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow(ref.read(routerProvider));
  }

  void _follow(GoRouter router) {
    if (identical(router, _router)) return;
    _router?.routerDelegate.removeListener(_changed);
    _router = router..routerDelegate.addListener(_changed);
  }

  // The router can announce a change while the app is building (setting the
  // first screen, a redirect): then this rebuilds on the next frame. The app's
  // very first build is done before any frame, and has no root until it ends.
  void _changed() {
    if (!mounted) return;
    if (WidgetsBinding.instance.rootElement == null ||
        SchedulerBinding.instance.schedulerPhase ==
            SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _news?.cancel();
    _stopReading();
    WidgetsBinding.instance.removeObserver(this);
    FocusManager.instance
      ..removeListener(_showFocused)
      ..removeListener(_keepPlace)
      ..removeEarlyKeyEventHandler(_keyFirst);
    _off?.removeListener(_backFromOff);
    _router?.routerDelegate.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    _follow(router);
    // The top-most screen, pushed ones included.
    final uri = router.routerDelegate.currentConfiguration.isEmpty
        ? Uri()
        : router.state.uri;
    final wide =
        MediaQuery.sizeOf(context).width >= wideLayoutMinWidth &&
        _hasMenu(uri.path);
    final signedIn = _hasMenu(uri.path);
    final briefing = uri.path == Routes.briefing;
    // The coach's Home and Schedule say it themselves, with the time of their
    // own copy. The student's Home has one too, and says it here.
    final screensOld = ref.watch(screensOldSinceProvider);
    final homeOld = ref.watch(studentHomeOfflineSinceProvider);
    final old = switch (uri.path) {
      Routes.home || Routes.schedule => null,
      Routes.studentHome => homeOld ?? screensOld,
      _ => screensOld,
    };
    final screens = UnderLine(
      line: old == null
          ? null
          : ColoredBox(
              color: context.colors.paper,
              child: SafeArea(
                bottom: false,
                child: LastUpdatedStrip(
                  savedAt: old,
                  now: ref.watch(clockProvider)(),
                ),
              ),
            ),
      child: KeyedSubtree(key: _screens, child: widget.child),
    );
    if (!wide) {
      return HcLayout(
        wide: false,
        child: RequestsAlarm(
          active: signedIn,
          child: LockScreenCover(
            alarm: briefing,
            child: PhoneFrame(
              child: RainNoticeFrame(active: signedIn, child: screens),
            ),
          ),
        ),
      );
    }
    // Tab goes on from the last thing on a screen to the menu beside it. The
    // app keeps Tab inside its screens, so the menu was out of the keyboard's
    // reach.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final shown = router.routerDelegate.navigatorKey.currentContext;
      if (shown == null) return;
      FocusScope.of(shown, createDependency: false).traversalEdgeBehavior =
          TraversalEdgeBehavior.parentScope;
    });
    return HcLayout(
      wide: true,
      child: RequestsAlarm(
        active: signedIn,
        child: LockScreenCover(
          alarm: briefing,
          child: RainNoticeFrame(
            active: signedIn,
            child: _WideShell(
              uri: uri,
              onGo: (to) async {
                final screens = router.routerDelegate.navigatorKey;
                // The screen that is open keeps what was typed.
                final same = Uri.parse(to).path == uri.path;
                if (same || await TypedText.mayGo(screens.currentContext)) {
                  router.go(to);
                }
              },
              child: screens,
            ),
          ),
        ),
      ),
    );
  }
}

/// The coach's screens: not sign-in, the start-up check, the questions after
/// it, the student side, or the daily briefing, which is an alarm of its own
/// and takes the whole screen.
bool _hasMenu(String path) =>
    path.isNotEmpty &&
    path != Routes.briefing &&
    path != Routes.starting &&
    path != Routes.holding &&
    path != Routes.parentTakesOver &&
    path != Routes.yourName &&
    path != Routes.yourNumber &&
    path != Routes.welcome &&
    !path.startsWith(Routes.studentSide) &&
    !path.startsWith(Routes.signIn);

const _tabPaths = [
  Routes.home,
  Routes.schedule,
  Routes.students,
  Routes.messages,
  Routes.wallet,
];

/// Which menu item a screen belongs to: lessons, classes and holidays to
/// Schedule, a student's page to Students,
/// coming-later pages to the tab they were opened from.
int? menuIndexFor(Uri uri) {
  final path = uri.path;
  final tab = _tabPaths.indexOf(path);
  if (tab >= 0) return tab;
  if (path.startsWith('/lessons') ||
      path.startsWith('/classes') ||
      path.startsWith('/holiday')) {
    return 1;
  }
  if (path.startsWith('${Routes.students}/')) return 2;
  if (path.startsWith('${Routes.messages}/')) return 3;
  final from = int.tryParse(uri.queryParameters['tab'] ?? '');
  if (from != null && from >= 0 && from < _tabPaths.length) return from;
  return null;
}

class _WideShell extends ConsumerWidget {
  const _WideShell({
    required this.uri,
    required this.onGo,
    required this.child,
  });

  final Uri uri;
  final void Function(String) onGo;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final media = MediaQuery.of(context);
    final current = menuIndexFor(uri);
    // New lesson and Invite have buttons of their own in the menu, so no item
    // is lit while one is open (Joshua, 21 Dec 2026).
    final ownButton =
        uri.path == Routes.lessonLink || uri.path == Routes.invite;
    // The tabs, and the one calendar that has two columns of its own.
    final fills =
        _tabPaths.contains(uri.path) || uri.path == Routes.studentsAway;
    final mainWidth = media.size.width - HcSideMenu.width;
    final width = fills
        ? mainWidth
        : (mainWidth < wideReadingWidth ? mainWidth : wideReadingWidth);
    final row = ColoredBox(
      color: c.paper2,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HcSideMenu(
            currentIndex: ownButton ? null : current,
            requestsWaiting: ref.watch(requestsWaitingProvider),
            unreadMessages: ref.watch(unreadMessagesProvider),
            onSelected: (i) => onGo(Routes.forTab(i)),
            onNewLesson: () => onGo(Routes.lessonLinkFrom(current ?? 0)),
            onInvite: () => onGo(Routes.inviteFrom(current ?? 0)),
            onSettings: () => onGo(Routes.settings),
            settingsSelected:
                // Its rows' screens too. New lesson opens packageSend.
                (uri.path.startsWith(Routes.settings) &&
                    uri.path != Routes.packageSend) ||
                uri.queryParameters['from'] == 'settings',
          ),
          Expanded(
            child: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                key: const ValueKey('wide-main'),
                width: width,
                // Screens that size themselves from the window see their
                // own space; the menu takes the left edge's safe area.
                // Its own semantics container: a page blocks what was
                // painted before it, which would hide the menu from screen
                // readers.
                child: Semantics(
                  container: true,
                  child: MediaQuery(
                    data: media.copyWith(
                      size: Size(width, media.size.height),
                      padding: media.padding.copyWith(left: 0, top: 0),
                    ),
                    child: fills
                        ? child
                        : DecoratedBox(
                            decoration: BoxDecoration(
                              border: Border.symmetric(
                                vertical: BorderSide(color: c.line),
                              ),
                            ),
                            child: child,
                          ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    // On a tablet the clock is over the dark menu and the battery over the
    // screen, so both sit on one dark strip.
    return Column(
      children: [
        AnnotatedRegion<SystemUiOverlayStyle>(
          value: lightStatusBar,
          child: ColoredBox(
            color: c.ink,
            child: SizedBox(width: double.infinity, height: media.padding.top),
          ),
        ),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: row,
          ),
        ),
      ],
    );
  }
}
