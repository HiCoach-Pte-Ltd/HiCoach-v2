import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;

import '../core/auth/session_controller.dart';
import '../core/calendar/phone_calendar_sync.dart';
import '../core/push/push_devices.dart';
import '../core/push/push_phone.dart';
import '../core/widgets/typed_text.dart';
import '../features/chat/chat_controller.dart';
import '../features/holiday/coach_holidays.dart';
import '../features/home/earnings_trend.dart';
import '../features/home/home_controller.dart';
import '../features/insights/earnings_models.dart';
import '../features/insights/income_card.dart';
import '../features/insights/stats_models.dart';
import '../features/insights/students_away_models.dart';
import '../features/lesson/lesson_controller.dart';
import '../features/links/group_class_controller.dart' as coach_class;
import '../features/notices/notices.dart';
import '../features/packages/package_controller.dart';
import '../features/payments/id_check_controller.dart';
import '../features/payments/wallet_controller.dart';
import '../features/schedule/schedule_controller.dart';
import '../features/settings/coach_reviews.dart';
import '../features/settings/notification_settings_screen.dart';
import '../features/settings/settings_controller.dart';
import '../features/settings/promo_codes.dart';
import '../features/setup/media_controller.dart';
import '../features/setup/setup_controller.dart'
    show setupProvider, weeklyHoursProvider;
import '../features/student_holiday/student_holiday_controller.dart';
import '../features/student_side/follows_others.dart';
import '../features/student_side/student_chat_controller.dart';
import '../features/student_side/student_providers.dart';
import '../features/students/student_page_controller.dart';
import '../features/students/students_controller.dart';
import 'providers.dart';
import 'router.dart';
import 'web_links.dart';

/// What a push is about, for what the app loads again when one comes while
/// it is open (spec, Notifications, "Slice 8's choices").
enum PushFamily {
  /// The coach's requests: the Requests list and the pop-up, and the coach's
  /// other screens, as each is about a lesson.
  requests,

  /// The rain card over the coach app.
  rain,

  /// A chat, and the Messages tab's number.
  chat,

  /// Anything else: the lesson lists and Home of the notice's side.
  lessons,
}

PushFamily familyOf(PushNotice notice) => switch (notice) {
  PushNotice(channel: 'messages') => PushFamily.chat,
  PushNotice(kind: 'rain_before_lesson') => PushFamily.rain,
  PushNotice(channel: 'requests') when !_studentNotice(notice) =>
    PushFamily.requests,
  _ => PushFamily.lessons,
};

/// The student's side: its screens are under `/my/`, and a page (an https
/// address) is one of the student's pages.
bool _studentNotice(PushNotice notice) =>
    notice.address.startsWith(Routes.studentSide) ||
    (Uri.tryParse(notice.address)?.isScheme('https') ?? false);

/// Reads one side's screens that the other side changes again, where they are
/// open: after a push about one, and when the app comes back from the
/// background, as someone may have answered meanwhile. For a student that is
/// Home, lessons, classes, "Your children", "Holidays", Account and a coach's
/// packages, and by [changedElsewhereProvider] what they book or pay on, once
/// nothing is half done there; for a coach also their students, the balance
/// and its figures, and packages with the links sent. A screen keeps what it
/// shows until the answer is there, also when it can't be read.
void readLessonsAgain(
  void Function(ProviderOrFamily) invalidate, {
  required bool student,
}) {
  final List<ProviderOrFamily> open = student
      ? [
          studentHomeProvider,
          comingUpProvider,
          studentLessonProvider,
          studentWeeklyRequestProvider,
          groupClassProvider,
          // The other parent joins from a link, or removes this one.
          childrenProvider,
          myHolidaysProvider,
          studentAccountProvider,
          studentPaymentsProvider,
          coachPackagesProvider,
          // Booking, the card, payments, packages and links a coach sent.
          changedElsewhereProvider,
        ]
      : [
          homeControllerProvider,
          earningsTrendProvider,
          scheduleProvider,
          requestsProvider,
          newsProvider,
          lessonDetailsProvider,
          coach_class.groupClassProvider,
          studentsOverviewProvider,
          studentPageProvider,
          studentsAwayProvider,
          walletProvider,
          idCheckProvider,
          earningsPageProvider,
          incomeStatementProvider,
          statsPageProvider,
          packagesProvider,
          // Settings changed on the coach's other phone or computer.
          settingsProvider,
          weeklyHoursProvider,
          notificationSettingsProvider,
        ];
  open.forEach(invalidate);
}

/// The answer to a change was lost, and the server may have made it: the
/// lessons on show are read again, on the coach's side as after a push, and
/// the lists a change is made on. A student's lesson, card and payment screens
/// read themselves again after a lost answer, and what they book or pay on
/// must keep what was sent, so those are not read here.
void readAfterLostAnswer(ProviderContainer app) {
  final session = app.read(sessionControllerProvider);
  if (session is! SignedIn) return;
  if (session.side == Side.student) {
    app
      ..invalidate(studentHomeProvider)
      ..invalidate(comingUpProvider)
      ..invalidate(childrenProvider)
      ..invalidate(myHolidaysProvider)
      ..invalidate(studentAccountProvider);
  } else {
    readLessonsAgain(app.invalidate, student: false);
    app
      ..invalidate(coachHolidaysProvider)
      ..invalidate(studentHolidaysProvider)
      ..invalidate(promoCodesProvider)
      ..invalidate(notificationSettingsProvider)
      ..invalidate(mediaProvider)
      ..invalidate(setupProvider);
  }
}

/// Pushes while the app runs (slice 8, piece 4). In front, the phone shows
/// no notice and the app loads again at once what the push is about, instead
/// of waiting for its one-minute checks. A tap on a notice, in the
/// background or from closed, opens its address: an app screen (switching to
/// the coach or student side first when it is the other's), or a hicoach.app
/// page through web_links.dart (its app screen, "Your card" and "Approve your
/// payment" included, or the browser; only HiCoach's own pages, see
/// `isOwnPage`). An address the app has no screen
/// for, or any other site, opens Home. Signed out, the notice waits for the
/// sign-in. A notice for another login than the one signed in (it stayed on
/// the phone after that login signed out here) opens Home and nothing else:
/// the server says which login each push is for. A notice that says no login
/// and waited for a sign-in opens Home too, as it may be anyone's. A sign-in
/// that hasn't chosen its side yet, or is still asked for a name or a number,
/// drops the notice, which stays unread in the list.
///
/// Starts with each sign-in (AppFrame calls [signedIn]), after
/// [PushDevices] has started Firebase; nothing happens on a build without
/// push. On Android it makes the notice channels the server names.
final pushOpeningProvider = Provider<PushOpening>((ref) {
  final opening = PushOpening(ref);
  ref.onDispose(opening._dispose);
  return opening;
});

class PushOpening {
  PushOpening(this._ref);

  final Ref _ref;

  bool _listening = false;
  StreamSubscription<PushNotice>? _arrivals;
  StreamSubscription<PushNotice>? _taps;

  /// A notice tapped while signed out, or the one that started the app,
  /// until a sign-in can open it.
  PushNotice? _waiting;

  /// Whether [_waiting] waited for a sign-in: it may be another login's.
  bool _waited = false;

  /// The app has been signed out in this run (or started signed out).
  bool _signedOutSeen = false;

  /// Signed out, or the app started signed out.
  void signedOut() => _signedOutSeen = true;

  /// A sign-in has started (signing in, or the app opening signed in).
  Future<void> signedIn() async {
    if (!await _ref.read(pushDevicesProvider).started()) return;
    if (!_listening) {
      _listening = true;
      final phone = _ref.read(pushPhoneProvider);
      if (phone.platform == 'android') {
        try {
          await phone.makeChannels(noticeChannels);
        } on Object {
          // Firebase's own channel takes the notices meanwhile.
        }
      }
      // A push may be about a lesson that moved: Apple Calendar on this
      // iPhone is brought up to date too.
      _arrivals = phone.arrivals.listen((notice) {
        _arrived(notice);
        _ref.read(phoneCalendarSyncProvider).run();
      }, onError: (Object _) {});
      _taps = phone.taps.listen((notice) {
        _open(notice);
        _ref.read(phoneCalendarSyncProvider).run();
      }, onError: (Object _) {});
      PushNotice? opened;
      try {
        // Read once a run: the notice that started the app opens once.
        opened = await phone.opening();
      } on Object {
        // Started some other way, as far as can be told.
      }
      if (opened != null && _waiting == null) {
        _waiting = opened;
        // Started signed out: whoever signs in may not be its login.
        _waited = _signedOutSeen;
      }
    }
    final waiting = _waiting;
    _waiting = null;
    if (waiting != null) _open(waiting, waited: _waited);
  }

  SignedIn? get _signedIn {
    final session = _ref.read(sessionControllerProvider);
    return session is SignedIn && session.side != null ? session : null;
  }

  bool _otherLogin(PushNotice notice, SignedIn session) =>
      notice.login != null && notice.login != session.user.id;

  /// A row of the list of notices (slice 8, piece 12): its address opens as
  /// a tapped push's does, side switch included. A screen of the side in
  /// use opens over the list, so Back returns to it, and that completes it.
  Future<void> openAddress(String address) =>
      _open(PushNotice(kind: '', address: address), overList: true);

  Future<void> _open(
    PushNotice notice, {
    bool waited = false,
    bool overList = false,
  }) async {
    final session = _ref.read(sessionControllerProvider);
    if (session is! SignedIn) {
      _waiting = notice;
      _waited = true;
      return;
    }
    // Signing up isn't finished: nothing opens, and nothing is kept.
    if (session.signingUp) return;
    final router = _ref.read(routerProvider);
    if (!overList) {
      final screens = router.routerDelegate.navigatorKey;
      final may = TypedText.mayGo(screens.currentContext);
      if (!(may is bool ? may : await may)) return;
    }
    if (notice.login == null ? waited : _otherLogin(notice, session)) {
      router.go(Routes.home);
      return;
    }
    if (notice.id != null) unawaited(_markRead(notice.id!));
    final uri = Uri.tryParse(notice.address);
    if (uri == null) {
      router.go(Routes.home);
    } else if (!uri.hasScheme) {
      // A screen of the app: a path, never `//host/...`.
      if (uri.hasAuthority || !notice.address.startsWith('/')) {
        router.go(Routes.home);
      } else {
        await _openScreen(
          notice.address,
          session,
          body: notice.body,
          overList: overList,
        );
      }
    } else if (!isOwnPage(uri, serverHost: _ref.read(serverHostProvider))) {
      router.go(Routes.home);
    } else {
      final card = cardScreenFor(uri);
      final screen = card ?? appScreenFor(uri);
      // The card page of a class's notice says where to go after it
      // (`?return_to=/g/<code>`): the class opens under the card, for Back.
      final after = Uri.tryParse(uri.queryParameters['return_to'] ?? '');
      final under = card == null || after == null || after.path.isEmpty
          ? null
          : appScreenFor(after);
      if (under != null && session.user.sides.contains(Side.student)) {
        _openScreen(under, session, overList: overList);
        await router.push(card!);
      } else if (screen != null) {
        await _openScreen(screen, session, overList: overList);
      } else {
        // A page the app doesn't show.
        _ref.read(openInBrowserProvider)(uri);
      }
    }
  }

  /// A tapped push has been opened, as a row of the list is: the bell stops
  /// counting it. If the server doesn't hear of it, it stays unread.
  Future<void> _markRead(String id) async {
    try {
      await _ref.read(unreadNoticesProvider.notifier).markRead(id);
      _ref.invalidate(noticesProvider);
    } on Object {
      // The list still has it, unread.
    }
  }

  /// [body], the notice's words, goes to the daily briefing, which shows them
  /// while its list can't load.
  Future<void> _openScreen(
    String screen,
    SignedIn session, {
    String? body,
    bool overList = false,
  }) async {
    final router = _ref.read(routerProvider);
    final uri = Uri.parse(screen);
    // An address of no screen (an older app, say) opens Home, not the
    // router's error.
    if (router.configuration.findMatch(uri).isError) {
      router.go(Routes.home);
      return;
    }
    final side = screen.startsWith(Routes.studentSide)
        ? Side.student
        : Side.coach;
    if (session.side != side) {
      if (!session.user.sides.contains(side)) {
        router.go(Routes.home);
        return;
      }
      _ref.read(sessionControllerProvider.notifier).useSide(side);
    } else if (overList) {
      await router.push(screen);
      return;
    }
    router.go(screen, extra: uri.path == Routes.briefing ? body : null);
  }

  /// A push while the app is in front: what it is about is read again now.
  void _arrived(PushNotice notice) {
    final session = _signedIn;
    if (session == null || _otherLogin(notice, session)) return;
    final student = _studentNotice(notice);
    final family = familyOf(notice);
    // Every push but a chat message's is a notice: the bell's number and
    // the list read again.
    if (family != PushFamily.chat) {
      _ref.read(unreadNoticesProvider.notifier).refresh();
      _ref.invalidate(noticesProvider);
    }
    switch (family) {
      case PushFamily.requests:
        // The lesson it is about may be open, or on the schedule.
        readLessonsAgain(_ref.invalidate, student: false);
      case PushFamily.rain:
        // The rain card comes with the requests, and needs no other screen
        // read, now or at the next check.
        _ref
          ..invalidate(requestsProvider)
          ..invalidate(newsProvider)
          ..invalidate(homeControllerProvider);
      case PushFamily.chat:
        _ref.read(unreadMessagesProvider.notifier).refresh();
        _ref
          ..invalidate(chatListProvider)
          ..invalidate(studentChatListProvider);
      case PushFamily.lessons when student:
        readLessonsAgain(_ref.invalidate, student: true);
        _ref.invalidate(pastLessonsProvider);
      case PushFamily.lessons:
        readLessonsAgain(_ref.invalidate, student: false);
        _ref
          ..invalidate(lessonListProvider)
          ..invalidate(coachOwnReviewsProvider);
    }
  }

  void _dispose() {
    _arrivals?.cancel();
    _taps?.cancel();
  }
}
