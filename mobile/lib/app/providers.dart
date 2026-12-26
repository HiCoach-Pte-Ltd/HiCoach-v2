import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api/api_client.dart';
import '../core/api/api_error.dart';
import '../core/auth/session_controller.dart';
import '../core/auth/social_sign_in.dart';
import '../core/auth/token_store.dart';
import '../core/push/push_devices.dart' show appVersion;
import 'push_opening.dart';
import 'install_referrer.dart' show isAndroidProvider;
import 'update_required.dart' show appVersionNameProvider;
import 'app_line.dart';

/// The API address, set at build time: `--dart-define=API_BASE_URL=https://...`.
const apiBaseUrl = String.fromEnvironment('API_BASE_URL');

/// The host of [apiBaseUrl]. On a test build it is the test site, which
/// serves the student's pages at its own address until cutover (the server's
/// `WEB_BASE_URL`), so a push may open a page there (web_links.dart's
/// `isOwnPage`). Empty when the address isn't set. Tests set it.
final serverHostProvider = Provider<String>(
  (_) => Uri.tryParse(apiBaseUrl)?.host ?? '',
);

/// True in the browser build (the coach app ships in the browser first,
/// Decided 7 Dec 2026). Tests set it.
final isWebProvider = Provider<bool>((_) => kIsWeb);

/// `--dart-define=STUDENTS_ON_WEBSITE=true`, for the live coach.hicoach.app
/// only (docs/deploy/cutover.md). Off, the browser build shows the student
/// side, as the test site does. Tests set it.
final studentsOnWebsiteBuildProvider = Provider<bool>(
  (_) => const bool.fromEnvironment('STUDENTS_ON_WEBSITE'),
);

/// Whether someone who is only a student or parent is sent to hicoach.app.
/// Never in the phone apps, whatever they were built with.
final studentsOnWebsiteProvider = Provider<bool>(
  (ref) =>
      ref.watch(isWebProvider) && ref.watch(studentsOnWebsiteBuildProvider),
);

final tokenStoreProvider = Provider<TokenStore>(
  (_) => const SecureTokenStore(),
);

/// The side of the app used last on this phone, for someone who is both a
/// coach and a student or parent. Signing out keeps it.
final lastSideStoreProvider = Provider<TokenStore>(
  (_) => const SecureTokenStore('hicoach_last_side'),
);

/// The area picked last on Find a coach (an area's key, "tampines"), sent
/// the next time it opens. Signing out keeps it: it says nothing about who
/// signed in.
final lastAreaStoreProvider = Provider<TokenStore>(
  (_) => const SecureTokenStore('hicoach_last_area'),
);

/// The coach's Home and Schedule as last loaded, shown with no signal
/// (core/offline/last_loaded.dart). Signing out deletes them.
final lastHomeStoreProvider = Provider<TokenStore>(
  (_) => const SecureTokenStore('hicoach_last_home'),
);
final lastScheduleStoreProvider = Provider<TokenStore>(
  (_) => const SecureTokenStore('hicoach_last_schedule'),
);

/// A student's or parent's Home as last loaded, kept the same way.
final lastStudentHomeStoreProvider = Provider<TokenStore>(
  (_) => const SecureTokenStore('hicoach_last_student_home'),
);

/// What a coach wrote about a new class when the phone put the app away
/// (GroupClassForm). Signing out deletes it.
final classWordsStoreProvider = Provider<TokenStore>(
  (_) => const SecureTokenStore('hicoach_class_words'),
);

/// The weekly hours a coach had changed and not saved, kept the same way
/// (HoursStepScreen).
final changedHoursStoreProvider = Provider<TokenStore>(
  (_) => const SecureTokenStore('hicoach_changed_hours'),
);

/// The screen of a hicoach.app link that waits for a sign-in (router.dart).
final waitingLinkStoreProvider = Provider<TokenStore>(
  (_) => const SecureTokenStore('hicoach_waiting_link'),
);

/// The page that last opened Android's photo picker, kept the same way
/// (OffersLostPick).
final pickingStoreProvider = Provider<TokenStore>(
  (_) => const SecureTokenStore('hicoach_picking'),
);

/// Who was signed in, as the server last said it, so the app opens with no
/// signal too ([SessionController.restore]). Signing out deletes it.
final lastLoginStoreProvider = Provider<TokenStore>(
  (_) => const SecureTokenStore('hicoach_last_login'),
);

final socialSignInProvider = Provider<SocialSignIn>(
  (_) => PluginSocialSignIn(),
);

/// Tests replace this to fake the network, so the real client (built only
/// here) is where a missing API address is caught, in debug builds.
final dioProvider = Provider<Dio>((_) {
  assert(
    apiBaseUrl.isNotEmpty,
    'API_BASE_URL is not set: run with --dart-define=API_BASE_URL=https://...',
  );
  return Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      sendTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 15),
    ),
  );
});

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(
    baseUrl: apiBaseUrl,
    tokens: ref.watch(tokenStoreProvider),
    dio: ref.watch(dioProvider),
    app: ref.watch(isWebProvider) || ref.watch(appVersionNameProvider) == null
        ? null
        : '${ref.watch(isAndroidProvider) ? 'android' : 'ios'} $appVersion',
    onRefusedPage: (words) {
      final line = ref.read(appLineProvider.notifier);
      words == null ? line.forgetRefusal() : line.refused(words);
    },
    onServerTime: (now) => ref.read(clockDriftProvider.notifier).heard(now),
    isWeb: ref.watch(isWebProvider),
    // Read lazily: the session controller itself uses this client.
    signedIn: () => switch (ref.read(sessionControllerProvider)) {
      SignedIn(:final user) => user.id,
      _ => null,
    },
    onUnauthorized: (sent, error) => ref
        .read(sessionControllerProvider.notifier)
        .onUnauthorized(sent, error),
    // The container's: these read through this client, and its own ref may
    // not invalidate them.
    onAnswerLost: () => readAfterLostAnswer(ref.container),
  );
});

/// The phone's own clock, right or wrong: for how long something has been kept
/// on this phone, which must not change when the server's time is heard.
/// Tests pin the time here.
final phoneClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

/// How far the phone's own time zone is from UTC now, for the line that says
/// whose time a page's times are (singapore_time_line.dart).
final phoneOffsetProvider = Provider<Duration Function()>(
  (_) =>
      () => DateTime.now().timeZoneOffset,
);

/// The current instant. Screens read "now" from here (and convert with
/// `SgFormat.toSingapore`): the phone's clock, put right by the server's when
/// it is set wrong, so "Today" is today.
final clockProvider = Provider<DateTime Function()>((ref) {
  final clock = ref.watch(phoneClockProvider);
  final drift = ref.watch(clockDriftProvider);
  return drift == Duration.zero ? clock : () => clock().add(drift);
});

/// How far the phone's clock is behind the server's (negative: ahead). Zero
/// until an answer says otherwise, and for less than 5 minutes, which a slow
/// answer can look like.
final clockDriftProvider = NotifierProvider<ClockDrift, Duration>(
  ClockDrift.new,
);

class ClockDrift extends Notifier<Duration> {
  @override
  Duration build() => Duration.zero;

  void heard(DateTime server) {
    final behind = server.difference(ref.read(phoneClockProvider)());
    final now = behind.abs() < const Duration(minutes: 5)
        ? Duration.zero
        : behind;
    // Not again for the seconds between two answers.
    if ((now - state).abs() > const Duration(minutes: 1)) state = now;
  }
}

/// How many requests wait for the coach, as the API last said (Home and
/// Schedule both carry `requests_waiting`). Lives for the whole session so the
/// Schedule tab's badge is the same on every tab; the app never counts it.
final requestsWaitingProvider = NotifierProvider<RequestsWaiting, int>(
  RequestsWaiting.new,
);

class RequestsWaiting extends Notifier<int> {
  @override
  int build() {
    // A new sign-in starts from nothing.
    ref.watch(sessionControllerProvider);
    return 0;
  }

  void set(int count) => state = count;
}

/// Whether the alarm-style pop-up for requests waiting on the coach is on
/// (features/schedule/requests_alarm.dart). Tests that are not about it turn
/// it off.
final requestsAlarmProvider = Provider<bool>((_) => true);

/// Until when the coach has snoozed that pop-up, as the API last said; null
/// when it isn't snoozed.
final requestsSnoozeProvider = NotifierProvider<RequestsSnooze, DateTime?>(
  RequestsSnooze.new,
);

class RequestsSnooze extends Notifier<DateTime?> {
  @override
  DateTime? build() {
    // A new sign-in starts from nothing.
    ref.watch(sessionControllerProvider);
    return null;
  }

  void set(DateTime? until) => state = until;
}

/// The requests the pop-up listed when the coach closed it without
/// answering; null while it isn't closed. Kept on this device only: the
/// pop-up comes back when a request not in the list arrives, or when the
/// coach opens the app again.
final requestsAlarmClosedProvider =
    NotifierProvider<RequestsAlarmClosed, Set<String>?>(
      RequestsAlarmClosed.new,
    );

class RequestsAlarmClosed extends Notifier<Set<String>?> {
  @override
  Set<String>? build() {
    // A new sign-in starts from nothing.
    ref.watch(sessionControllerProvider);
    return null;
  }

  void close(Iterable<String> requestIds) => state = requestIds.toSet();

  void open() => state = null;
}

/// How many chat messages the signed-in person hasn't read, as the API last
/// said (Home and the Messages tab carry it, on the coach's side and the
/// student's, and so does what is asked once a minute: the coach's requests
/// and a student's bell; reading a chat answers with the new number). Lives for the
/// whole session so the Messages tab's badge is the same on every tab; the
/// app never counts it.
final unreadMessagesProvider = NotifierProvider<UnreadMessages, int>(
  UnreadMessages.new,
);

class UnreadMessages extends Notifier<int> {
  @override
  int build() {
    // A new sign-in starts from nothing.
    ref.watch(sessionControllerProvider);
    return 0;
  }

  void set(int count) => state = count;

  /// Asks the API again, for the side in use: the app has come back to the
  /// front. A failure keeps the last number.
  Future<void> refresh() async {
    final session = ref.read(sessionControllerProvider);
    final student = session is SignedIn && session.side == Side.student;
    try {
      final answer = await ref
          .read(apiClientProvider)
          .get(
            student
                ? '/api/v1/student/chats/unread'
                : '/api/v1/coach/conversations/unread',
          );
      final count = answer['unread'];
      if (ref.mounted && count is int && count >= 0) state = count;
    } on ApiError {
      // Keep the last number.
    }
  }
}
