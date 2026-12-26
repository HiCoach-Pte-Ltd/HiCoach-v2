import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/auth/session_controller.dart';
import '../core/auth/token_store.dart';
import '../core/offline/last_loaded.dart';
import '../core/sharing/sharing.dart';
import '../features/students/student_screen.dart';
import '../features/students/students_screen.dart';
import '../features/student_side/find_coach_models.dart';
import '../features/student_side/find_coach_screen.dart';
import '../features/student_side/student_booking_screen.dart';
import '../features/student_side/card_models.dart'
    show AskingCard, paymentsPath;
import '../features/student_side/student_calendar_screen.dart';
import '../features/student_side/student_card_screen.dart';
import '../features/student_side/student_chat_screen.dart';
import '../features/student_side/student_children_screen.dart';
import '../features/student_side/student_holidays_screen.dart';
import '../features/student_side/student_home_screen.dart';
import '../features/student_side/student_lesson_screen.dart';
import '../features/student_side/student_class_screen.dart';
import '../features/student_side/student_coach_packages_screen.dart';
import '../features/student_side/student_link_screen.dart';
import '../features/student_side/student_lessons_screen.dart';
import '../features/student_side/student_disagreement_screen.dart';
import '../features/student_side/student_move_screen.dart';
import '../features/student_side/student_class_no_show_screen.dart';
import '../features/student_side/student_no_show_screen.dart';
import '../features/student_side/student_package_link_screen.dart';
import '../features/student_side/student_packages_screen.dart';
import '../features/student_side/student_payments_screen.dart';
import '../features/student_side/student_review_screen.dart';
import '../features/student_side/student_skipped_week_screen.dart';
import '../features/student_side/student_tabs.dart';
import '../features/student_side/student_weather_screen.dart';
import '../features/auth/adult_screen.dart';
import '../features/auth/change_password_screen.dart';
import '../features/auth/email_sign_in_screen.dart';
import '../features/briefing/briefing_screen.dart';
import '../features/auth/forgot_password_screen.dart';
import '../features/auth/google_password_screen.dart';
import '../features/auth/holding_screen.dart';
import '../features/auth/on_the_website_screen.dart';
import '../features/auth/parent_takes_over_screen.dart';
import '../features/auth/restore_screen.dart';
import '../features/auth/sign_in_code_screen.dart';
import '../features/auth/sign_in_screen.dart';
import '../features/auth/welcome_screen.dart';
import '../features/auth/whatsapp_number_screen.dart';
import '../features/auth/your_name_screen.dart';
import '../core/widgets/typed_text.dart';
import '../core/widgets/page_band.dart';
import '../core/widgets/tab_bar.dart';
import '../features/chat/chat_screen.dart';
import '../features/chat/messages_screen.dart';
import '../features/chat/new_chat_screen.dart';
import '../features/holiday/holiday_change_screens.dart';
import '../features/holiday/holiday_dates_screen.dart';
import '../features/holiday/holiday_done_screen.dart';
import '../features/holiday/holiday_review_screen.dart';
import '../features/holiday/holidays_screen.dart';
import '../features/student_holiday/student_holiday_screens.dart';
import '../features/home/home_screen.dart';
import '../features/home/notifications_ask.dart';
import '../features/insights/earnings_screen.dart';
import '../features/insights/stats_screen.dart';
import '../features/insights/students_away_screen.dart';
import '../features/lesson/lesson_screen.dart';
import '../features/lesson/reschedule_screen.dart';
import '../features/lesson/series_scope_sheet.dart';
import '../features/links/group_class_screen.dart';
import '../features/links/invite_screen.dart';
import '../features/links/new_lesson_screen.dart';
import '../features/payments/bank_account_screen.dart';
import '../features/payments/id_check_screen.dart';
import '../features/payments/wallet_screen.dart';
import '../features/schedule/schedule_screen.dart';
import '../features/packages/package_form_screen.dart';
import '../features/packages/packages_screen.dart';
import '../features/packages/send_package_form.dart';
import '../features/settings/class_rates_screen.dart';
import '../features/settings/close_account_screen.dart';
import '../features/notices/notices_screen.dart';
import '../features/settings/notification_settings_screen.dart';
import '../features/settings/price_change_screen.dart';
import '../features/settings/promo_code_form_screen.dart';
import '../features/settings/promo_codes_screen.dart';
import '../features/settings/rates_screen.dart';
import '../features/settings/reviews_screen.dart';
import '../features/calendar/calendar_screen.dart';
import '../features/calendar/finish_google_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/setup/hours_step_screen.dart';
import '../features/setup/photo_step_screen.dart';
import '../features/setup/rate_step_screen.dart';
import '../features/setup/setup_path_screen.dart';
import '../features/setup/sport_step_screen.dart';
import 'install_referrer.dart';
import 'providers.dart'
    show
        phoneClockProvider,
        isWebProvider,
        studentsOnWebsiteProvider,
        waitingLinkStoreProvider;
import 'theme/hicoach_theme.dart' show HiCoachShape;
import 'web_links.dart';

abstract final class Routes {
  static const starting = '/starting';
  static const signIn = '/sign-in';
  static const signInEmail = '/sign-in/email';
  static const signInForgot = '/sign-in/forgot';

  /// Takes a [GooglePasswordNeeded] as `extra`.
  static const signInGooglePassword = '/sign-in/google-password';

  /// Takes an [EmailCodeNeeded] as `extra`.
  static const signInCode = '/sign-in/code';

  /// Takes an [AdultNeeded] as `extra`.
  static const signInAdult = '/sign-in/adult';

  /// Makes the login a coach as it opens, so it opens only from a tap on
  /// "I'm a coach" or "Start coaching on HiCoach", which pass `extra: true`:
  /// its address alone does nothing.
  static const holding = '/coach-setup';

  /// "How will you use HiCoach?": asked once, from someone new.
  static const welcome = '/welcome';

  /// The student side: every address starts with [studentSide].
  static const studentSide = '/my/';

  /// Instead of the student side, in the live browser build.
  static const onTheWebsite = '/my/website';
  static const studentHome = '/my/home';
  static const studentLessons = '/my/lessons';

  /// The Lessons tab, open on History.
  static const studentHistory = '/my/lessons?show=history';

  /// One lesson's page. Open it with `push`, so Back returns to Home or
  /// Lessons.
  static String studentLesson(String id) => '/my/lessons/$id';

  /// A weekly request's page, which has no lesson until the coach accepts.
  /// Opened with `push`, as a lesson's.
  static String studentWeeklyRequest(String id) => '/my/requests/$id';

  /// A lesson the coach sent, by its link's code. Opened with `push`, as a
  /// lesson's.
  static String studentLink(String code) => '/my/links/$code';

  /// A package the coach sent, by its link's code. Opened with `push`, as a
  /// lesson's.
  static String studentPackageLink(String code) => '/my/package-links/$code';

  /// A group class the family is in, from its card on Home or Lessons.
  /// Opened with `push`, as a lesson's. [groupClass] is the coach's screen.
  static String studentClass(String id) => '/my/classes/$id';

  /// A group class by its link's code, whether or not the family is in it.
  /// [week] ("2026-12-30") is another week of a weekly class.
  static String studentClassLink(String code, {String? week}) => Uri(
    path: '/my/classes/$code',
    queryParameters: week == null ? null : {'week': week},
  ).toString();

  /// Asking the coach to move a lesson, from its page.
  static String studentMove(String id) => '/my/lessons/$id/move';

  /// Reporting weather on a lesson, from its page.
  static String studentWeather(String id) => '/my/lessons/$id/weather';

  /// Reporting that the coach didn't show up, from the lesson's page.
  static String studentNoShow(String id) => '/my/lessons/$id/no_show';

  /// The same for [learnerId]'s place in a group class, from the class's page.
  static String studentClassNoShow(String id, String learnerId) =>
      '/my/classes/$id/no_show/$learnerId';

  /// Reporting weather on a group class, for [learnerId]'s place in it.
  static String studentClassWeather(String id, String learnerId) =>
      '/my/classes/$id/weather/$learnerId';

  /// Reporting a problem with a lesson (a disagreement), or adding files to
  /// what was sent, from the lesson's page.
  static String studentDisagreement(String id) =>
      '/my/lessons/$id/disagreement';

  /// The same for the family's place [placeId] in a group class, from the
  /// class's page.
  static String studentClassDisagreement(String id, String placeId) =>
      '/my/classes/$id/disagreements/$placeId';

  /// Another time for a skipped week, from its card on Lessons. Opened with
  /// `push`, as a lesson's.
  static String studentSkippedWeek(String id) => '/my/weeks/$id';

  /// Booking a coach, by their address, from their card on Home and on Find
  /// a coach.
  static String studentBook(String slug) => '/my/coaches/$slug/book';

  /// A coach's packages on offer, from "Buy a package" on their booking
  /// screen. Opened with `push`.
  static String studentCoachPackages(String slug) =>
      '/my/coaches/$slug/packages';

  /// Find a coach, from Home and Account (opened with `push`), and from a
  /// hicoach.app/explore link with its filters in the query
  /// (`?sport=tennis&tags=kid_friendly&area=tampines`).
  static const studentFind = '/my/find';

  /// Rating a coach, from a taught lesson and their card on Home; and every
  /// review of them, from their booking screen. Opened with `push`.
  static String studentReview(String slug) => '/my/coaches/$slug/review';
  static String studentReviews(String slug) => '/my/coaches/$slug/reviews';
  static const studentMessages = '/my/messages';

  /// "Your packages", from a coach's card on Home. Opened with `push`.
  static const studentPackages = '/my/packages';

  /// The chat with a coach, by the coach's address, so it opens before there
  /// is a chat ("Message Daniel"). Opened with `push`, so Back returns to
  /// where the person was.
  static String studentChat(String slug) => '/my/chat/$slug';
  static const studentAccount = '/my/account';

  /// "Your children" and changing the name or WhatsApp number, from Account. Open
  /// them with `push`, so Back returns to Account.
  static const studentChildren = '/my/account/children';
  static const studentName = '/my/account/name';
  static const studentNumber = '/my/account/whatsapp-number';

  /// "Change password", from Account. Open it with `push`.
  static const studentPassword = '/my/account/password';

  /// "Holidays", from Account (push), and new dates for one of them (push,
  /// from Holidays).
  static const studentHolidays = '/my/account/holidays';
  static String studentHolidayChange(String id) =>
      '/my/account/holidays/$id/dates';

  /// "Google Calendar", from Account (push). Google's return opens the phone
  /// app here for a student, with `?calendar=` saying what happened.
  static const studentCalendar = '/my/account/calendar';

  /// "Notifications", from Account (push).
  static const studentNotifications = '/my/account/notifications';

  /// "Close your account", from the bottom of Account (push).
  static const studentCloseAccount = '/my/account/close';

  /// "Your card", from Account (push). A payment the bank wants to approve
  /// opens `/my/payments/lessons/<id>` or `/my/payments/class_places/<id>`
  /// (push, from the address the API gives: card_models.dart's
  /// `ApproveLink.route`).
  static const studentCard = '/my/account/card';

  /// "Payments", from Account (push).
  static const studentPayments = '/my/account/payments';

  /// "Approve your payment" for a lesson whose hold the bank wants approved,
  /// opened after a booking (push).
  static String studentLessonPayment(String lessonId) =>
      '/my/payments/lessons/$lessonId';

  /// "Approve your payment" for a class place (push).
  static String studentClassPlacePayment(String placeId) =>
      '/my/payments/class_places/$placeId';

  /// The list of notices, from the bell on Home (push), on each side.
  static const notices = '/notifications';
  static const studentNotices = '/my/notifications';

  /// "Your WhatsApp number": asked right after sign-in from a login that has
  /// none, before anything else.
  static const yourNumber = '/your-number';

  /// "Your name": asked right after sign-in from a login moved from the old
  /// app without a name, before the WhatsApp number.
  static const yourName = '/your-name';
  static const parentTakesOver = '/parent-account';

  /// The set-up path (design Setup-path) and its steps. Open a step with
  /// `push`; it pops back to where the coach was once saved.
  static const setup = '/setup';
  static const setupSport = '/setup/sport';
  static const setupPhoto = '/setup/photo';
  static const setupRate = '/setup/rate';
  static const setupHours = '/setup/hours';
  static const setupInvite = '$invite?tab=0';

  /// "Your profile and settings". Open it with `push` from Home's photo.
  static const settings = '/settings';

  /// Settings' Sports and rates, and the price sheet for one of the sports.
  /// Open them with `push`; the price sheet pops with what changed.
  static const settingsRates = '/settings/rates';

  /// Changing the name or WhatsApp number from Settings. Open them with `push`.
  static const settingsName = '/settings/name';
  static const settingsNumber = '/settings/whatsapp-number';

  /// "Change password", from Settings. Open it with `push`.
  static const settingsPassword = '/settings/password';

  /// Where payouts go, from Settings or the Wallet tab. Open it with `push`.
  static const settingsBankAccount = '/settings/bank-account';

  /// The pictures of the coach's ID, from Settings and the Wallet tab.
  static const settingsIdCheck = '/settings/id-check';

  /// Settings' Google Calendar. Google sends the coach back here after its
  /// "allow HiCoach" page, with `?calendar=` saying what happened.
  static const settingsCalendar = '/settings/calendar';

  /// "Notifications", from Settings. Open it with `push`.
  static const settingsNotifications = '/settings/notifications';

  /// "Close your account", from the bottom of Settings. Open it with `push`.
  static const settingsCloseAccount = '/settings/close-account';

  /// The coach's "Reviews", from Settings (`push`) and from a new review's
  /// notice, whose address it is.
  static const settingsReviews = '/settings/reviews';

  /// The coach's promo codes and the form for a new one, from Settings.
  /// Open them with `push`.
  static const settingsPromoCodes = '/settings/promo-codes';
  static const settingsPromoCodeNew = '/settings/promo-codes/new';
  static String priceChange(String sportId) => '/settings/rates/$sportId';

  /// The usual rates by group class size, for one of the coach's sports.
  static String classRates(String sportId) =>
      '/settings/rates/$sportId/classes';

  /// The packages the coach offers, a new one, and one to change. Open
  /// them with `push`.
  static const settingsPackages = '/settings/packages';
  static const packageNew = '/settings/packages/new';
  static const packageSend = '/settings/packages/send';

  /// "Send a package" with one of the coach's students already chosen.
  static String packageSendTo(String learnerId, String payerId) =>
      '$packageSend?learner=$learnerId&payer=$payerId';
  static String packageEdit(String id) => '/settings/packages/$id';

  /// A set-up step opened from Settings: no step count or Skip, and its
  /// button says Save.
  static String fromSettings(String step) => '$step?from=settings';
  static const home = '/home';
  static const schedule = '/schedule';

  /// Schedule, open on Requests (Home's "See all requests").
  static const scheduleRequests = '/schedule?show=requests';
  static const students = '/students';

  /// One student's page, from their card on Students.
  static String student(String learnerId) => '/students/$learnerId';
  static const messages = '/messages';

  /// "New message": picking who to write to.
  static const newChat = '/messages/new';

  /// One chat.
  static String chat(String id) => '/messages/chat/$id';

  /// The chat with whoever pays for a lesson ("Message" on the lesson).
  static String chatFromLesson(String lessonId) => '/messages/lesson/$lessonId';

  /// New lesson, sent into a chat as a card.
  static String chatLesson(String id) => '/messages/chat/$id/lesson';
  static const wallet = '/wallet';

  /// The daily briefing, which the 8 pm push opens with `?date=2026-12-14`
  /// and the push's words as `extra` (a String). Phone app only: the
  /// browser shows Home.
  static const briefing = '/briefing';

  /// Wallet, open on Earnings.
  static const earnings = '/wallet?show=earnings';

  /// Wallet, open on Earnings at the top students.
  static const earningsStudents = '/wallet?show=students';

  /// Wallet, open on Stats.
  static const stats = '/wallet?show=stats';

  /// Set a holiday: pick the dates, review, done. Open each with `push`; "Back
  /// to schedule" leaves all three.
  static const holiday = '/holiday';
  static const holidayReview = '/holiday/review';
  static const holidayDone = '/holiday/done';

  /// "Set a holiday" with both dates ("2026-12-28") already picked.
  static String holidayOn(String from, String to) =>
      '$holiday?from=$from&to=$to';

  /// "Students away", the holiday outlook. It starts with `/holiday`, so
  /// "Done" on a holiday set from it goes back to Schedule.
  static const studentsAway = '/holiday/students-away';
  static String studentsAwayIn(String month) => '$studentsAway?period=$month';

  /// "Who is away?": the coach (the screens above) or one student. A
  /// student's holiday then has its own dates, review and done screens; a
  /// lesson's Holiday button opens the dates. All start with `/holiday`, so
  /// "Done" leaves them all.
  static const holidayWho = '/holiday/who';
  static const studentHolidayDates = '/holiday/student';
  static const studentHolidayReview = '/holiday/student/review';
  static const studentHolidayDone = '/holiday/student/done';

  /// "Your holidays": every holiday the coach set that hasn't ended. Open it
  /// with `push`; `holidayDetails` opens it with that holiday outlined.
  static const holidays = '/holidays';

  /// One holiday already set: change its dates or remove it. Open each with
  /// `push`; "Back to schedule" leaves them all.
  static String holidayDetails(String id) => '/holidays/$id';
  static String holidayChangeDates(String id) => '/holidays/$id/dates';
  static String holidayChangeReview(String id) => '/holidays/$id/review';
  static String holidayChangeDone(String id) => '/holidays/$id/done';

  /// New lesson (send a lesson link) and Invite. `tab` is the tab to go
  /// back to.
  static const lessonLink = '/lesson-link';
  static const invite = '/invite';

  /// One lesson's details (Home, Schedule and Requests open it with `push`,
  /// so Back returns to where the coach was).
  static String lesson(String id) => '/lessons/$id';

  /// A lesson just sent as a link, with "Share the link" open.
  static String lessonShare(String id) => '/lessons/$id?share=1';

  /// One group class of the coach.
  static String groupClass(String id) => '/classes/$id';

  /// A class just made, with "Share the link" open.
  static String groupClassShare(String id) => '/classes/$id?share=1';

  /// Pick a new time for a lesson. Open it with `push`; it pops back to the
  /// lesson once the request is sent. [until] (`YYYY-MM-DD`) only goes with
  /// [SeriesScope.until].
  static String reschedule(
    String id, {
    SeriesScope scope = SeriesScope.thisLesson,
    String? until,
  }) =>
      '/lessons/$id/reschedule?scope=${scope.wire}'
      '${until == null ? '' : '&until=$until'}';

  /// [date] (`YYYY-MM-DD`): the day the lesson starts on.
  static String lessonLinkFrom(int tab, {String? date}) =>
      '$lessonLink?tab=$tab${date == null ? '' : '&date=$date'}';

  /// New lesson with one of the coach's students already chosen, from the
  /// Students tab.
  ///
  /// [sportId], [minutes] (the length) and [date] with [start] (a Singapore
  /// day, `YYYY-MM-DD`, and minutes into it) fill in the rest of the form,
  /// as a lesson that stays cancelled after a holiday asks for.
  static String lessonLinkFor(
    String learnerId,
    String payerId, {
    int tab = HcTabBar.studentsIndex,
    String? sportId,
    int? minutes,
    String? date,
    int? start,
  }) =>
      '$lessonLink?tab=$tab&learner=$learnerId&payer=$payerId'
      '${sportId == null ? '' : '&sport=$sportId'}'
      '${minutes == null ? '' : '&minutes=$minutes'}'
      '${date == null || start == null ? '' : '&date=$date&start=$start'}';
  static String inviteFrom(int tab) => '$invite?tab=$tab';

  /// The screen behind each coach tab: Home, Schedule, Students, Messages,
  /// Wallet.
  static String forTab(int index) =>
      const [home, schedule, students, messages, wallet][index];

  /// The screen behind each student tab: Home, Lessons, Messages, Account.
  static String forStudentTab(int index) => const [
    studentHome,
    studentLessons,
    studentMessages,
    studentAccount,
  ][index];
}

/// The screen a browser was refreshed at, kept in [Routes.starting]'s address.
const _startingAt = 'to';

/// Screens nobody sees once they are signed in, have given their number and
/// have a side.
const _beforeHome = {
  Routes.starting,
  Routes.signIn,
  Routes.signInEmail,
  Routes.signInForgot,
  Routes.signInGooglePassword,
  Routes.signInCode,
  Routes.signInAdult,
  Routes.parentTakesOver,
  Routes.yourName,
  Routes.yourNumber,
  Routes.welcome,
};

/// The router, driven by who is signed in: signed out goes to Sign in, someone
/// new to "How will you use HiCoach?", everyone else to the side they used
/// last.
final routerProvider = Provider<GoRouter>((ref) {
  final changes = ValueNotifier<int>(0);
  ref.listen(sessionControllerProvider, (_, _) => changes.value++);
  ref.onDispose(changes.dispose);
  final web = ref.read(isWebProvider);
  final link = ref.read(waitingLinkStoreProvider);
  final now = ref.read(phoneClockProvider);
  final router = buildRouter(
    session: () => ref.read(sessionControllerProvider),
    refresh: changes,
    openInBrowser: ref.read(openInBrowserProvider),
    web: web,
    studentsOnWebsite: ref.read(studentsOnWebsiteProvider),
    installCoach: coachFromInstall(
      android: ref.read(isAndroidProvider),
      referrer: ref.read(installReferrerProvider),
      readBefore: ref.read(installReferrerReadProvider),
    ),
    // A browser's own address keeps its link.
    keptLink: web ? null : _linkKept(link, now()),
    keepLink: web ? null : (screen) => _keepLink(link, screen, now()),
  );
  ref.onDispose(router.dispose);
  return router;
});

/// How long a link waits on the phone for its sign-in: long enough to read the
/// emailed code while the phone closes the app.
const _linkWaitsFor = Duration(hours: 1);

/// Keeps the [screen] of a link that waits for a sign-in, so that it still
/// opens when the phone closes the app meanwhile. Null forgets it.
Future<void> _keepLink(TokenStore store, String? screen, DateTime at) async {
  if (screen != null) {
    return LastLoaded.keep(store, userId: '', json: {'screen': screen}, at: at);
  }
  try {
    await store.clear();
  } on Object {
    // It is too old to open within the hour.
  }
}

Future<String?> _linkKept(TokenStore store, DateTime now) async {
  final kept = await LastLoaded.read(store, '');
  if (kept == null) return null;
  final age = now.difference(kept.savedAt);
  if (kept.json['screen'] case final String screen
      when !age.isNegative && age <= _linkWaitsFor) {
    return screen;
  }
  await _keepLink(store, null, now);
  return null;
}

/// Opens a page the app doesn't show (a hicoach.app link's, a push's) in the
/// browser. Android hands the app only its App Links' addresses, and would
/// hand them straight back from the browser, so there it is a web view inside
/// the app.
final openInBrowserProvider = Provider<void Function(Uri)>(
  (ref) => ref.read(isAndroidProvider)
      ? (uri) => ref.read(webViewProvider)(uri)
      : (uri) => ref.read(sharingProvider).open(uri),
);

/// Addresses that open the phone app from outside it (AndroidManifest.xml and
/// Info.plist): `com.app.hicoach://app/settings/calendar?calendar=connected`.
const appLinkScheme = 'com.app.hicoach';

/// The Google Calendar screens Google's return opens the phone app at: the
/// coach's and the student's.
const _calendarScreens = {Routes.settingsCalendar, Routes.studentCalendar};

/// Where a hicoach.app link the app doesn't show "goes": no route matches it,
/// so the router's onException keeps every screen as it was.
const _stay = '/stays-where-it-was';

/// What the server says happened on Google's page (`GoogleCalendar::RESULTS`).
const _calendarResults = {
  'connected',
  'connected_soon',
  'connected_left',
  'cancelled',
  'not_allowed',
  'expired',
  'other_login',
  'unavailable',
};

/// Google's answer, sealed by the server (`GoogleCalendar.finish_code`): a
/// calendar screen opened with it finishes connecting first.
const _finishCode = 'finish_code';

/// The calendar screen at [state]'s address, or the step before it.
Widget _calendar(GoRouterState state, Widget Function(String? result) screen) {
  final query = state.uri.queryParameters;
  final code = query[_finishCode];
  return code == null
      ? screen(query['calendar'])
      : FinishGoogleScreen(
          key: ValueKey(code),
          code: code,
          screen: state.uri.path,
        );
}

/// Where an address from outside the phone app leads. Any app or web page can
/// make one, so only a calendar screen is opened, with its result, or with
/// Google's answer to finish connecting with, which the server checks was
/// asked for by this login; anything else opens Home. The router then sends a login to its own side's Home
/// when the screen isn't on its side. The student's screen takes only a
/// result the server sends.
String _fromAppLink(Uri uri) {
  final path = uri.path;
  if (!_calendarScreens.contains(path)) return Routes.home;
  final code = uri.queryParameters[_finishCode];
  if (code != null) {
    return Uri(path: path, queryParameters: {_finishCode: code}).toString();
  }
  final given = uri.queryParameters['calendar'];
  final result =
      path == Routes.studentCalendar && !_calendarResults.contains(given)
      ? null
      : given;
  return Uri(
    path: path,
    queryParameters: result == null ? null : {'calendar': result},
  ).toString();
}

GoRouter buildRouter({
  required SessionState Function() session,
  required Listenable refresh,
  String initialLocation = Routes.home,
  void Function(Uri link)? openInBrowser,
  bool web = false,
  bool studentsOnWebsite = false,
  Future<String?>? installCoach,
  Future<String?>? keptLink,
  void Function(String? screen)? keepLink,
}) {
  String? sideFor(SessionState s, String path) =>
      _redirect(s, path, studentsOnWebsite: studentsOnWebsite);

  // A screen to open once the person is signed in, instead of Home: a
  // hicoach.app link's, the coach's page after an install from it, or a
  // calendar screen Google sends the person back to while the app is still
  // signing back in (a fresh page load, or the phone had closed the app), or
  // the screen that was open when the sign-in ran out. In a browser any
  // screen, as a refresh starts the app again at its address.
  String? afterSignIn;
  // The login that screen is for: anyone else who signs in opens Home.
  String? onlyFor;
  // A hicoach.app link arrived since the app started.
  var linkOpened = false;
  // Whether that link's screen waits for a sign-in, which the sign-in screen
  // says. It may be open already when the link comes.
  final linkWaits = ValueNotifier(false);
  // [afterSignIn] is only the address a browser was refreshed at.
  var refreshed = false;
  // The link's screen the phone keeps, should it close the app meanwhile.
  String? onPhone;
  void keep(String? screen) {
    if (screen != onPhone) keepLink?.call(onPhone = screen);
  }

  late final GoRouter router;

  // In a browser the address follows a pushed screen too, so a refresh, a
  // bookmark or a second tab opens that screen, not the one it came from.
  GoRouter.optionURLReflectsImperativeAPIs = web;
  router = GoRouter(
    initialLocation: initialLocation,
    refreshListenable: refresh,
    // Only _stay, which no route matches, lands here: nothing moves, so the
    // screens open, and what was typed in them, stay as they were. Any
    // other address the app has no screen for opens Home, and is reported,
    // so a broken route fails its test instead of quietly landing on Home.
    // (go_router's onEnter could block instead, but it makes every
    // navigation wait a turn, and a `go` then `push` loses the `go`.)
    onException: (context, state, router) {
      if (state.uri.path == _stay) return;
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: state.error ?? 'No screen for ${state.uri}',
          library: 'router',
          context: ErrorDescription('opening ${state.uri}'),
        ),
      );
      router.go(Routes.home);
    },
    redirect: (context, state) {
      final uri = state.uri;
      if (uri.path == _stay) return null;
      if (uri.scheme == appLinkScheme) return _fromAppLink(uri);
      final s = session();
      final link = isWebLink(uri);
      if (link) {
        linkOpened = true;
        final screen = appScreenFor(uri);
        if (screen == null) {
          // A hicoach.app page the app doesn't show: the browser, and the app
          // stays where it was (Home when the link started the app).
          if (openInBrowser != null) Future(() => openInBrowser(uri));
          return router.routerDelegate.currentConfiguration.isEmpty
              ? Routes.home
              : _stay;
        }
        afterSignIn = screen;
        onlyFor = null;
        refreshed = false;
      } else if ((s is Restoring || s is RestoreFailed) &&
          _calendarScreens.contains(uri.path)) {
        afterSignIn = uri.toString();
        onlyFor = null;
        refreshed = false;
      } else if (web && s is Restoring) {
        final at = uri.path == Routes.starting
            ? uri.queryParameters[_startingAt]
            : uri.toString();
        if (at != null && at.startsWith('/')) {
          afterSignIn = at;
          onlyFor = null;
          refreshed = true;
        }
      } else if (s case SignedOut(:final ranOut?)
          when sideFor(s, uri.path) != null) {
        // A screen opened over another one is the last match's own address.
        final open = router.routerDelegate.currentConfiguration.matches.last;
        afterSignIn =
            '${open is ImperativeRouteMatch ? open.matches.uri : uri}';
        onlyFor = ranOut;
        refreshed = false;
      } else if (refreshed && s is SignedOut) {
        // Whoever signs in next may be someone else.
        afterSignIn = null;
        refreshed = false;
      }
      if (s is! SignedIn) {
        linkWaits.value =
            linkOpened &&
            onlyFor == null &&
            afterSignIn != null &&
            afterSignIn != Routes.home;
        if (s is SignedOut) keep(linkWaits.value ? afterSignIn : null);
      }
      // In a browser, what follows a screen that is over (the one shown while
      // the app starts, or signing in) takes its place in the history. Left
      // there, Back only came to it, and it went on to Home.
      if (web &&
          (uri.path == Routes.starting ||
              s is SignedIn && _beforeHome.contains(uri.path))) {
        final open = router.routerDelegate.navigatorKey.currentContext;
        if (open != null) Router.neglect(open, () {});
      }
      if (s is SignedIn && onlyFor != null && onlyFor != s.user.id) {
        afterSignIn = null;
      }
      final waiting = afterSignIn;
      if (s is SignedIn && waiting != null) {
        final to = sideFor(s, Uri.parse(waiting).path);
        if (to != Routes.yourNumber && to != Routes.welcome) {
          afterSignIn = onlyFor = null;
          keep(null);
          // A screen of the other side opens the login's own Home.
          return to ?? waiting;
        }
        // Signing up isn't finished: the screen waits for the number and
        // the side. Choosing the coach side drops it, as a coach's login
        // opens its own Home.
        if (uri.path == Routes.holding) {
          afterSignIn = null;
          keep(null);
        }
      }
      final to = sideFor(s, link ? Routes.home : uri.path);
      // The address keeps the screen while HiCoach can't be reached, so a
      // refresh then still opens it.
      return web && to == Routes.starting && waiting != null
          ? '${Routes.starting}?$_startingAt=${Uri.encodeQueryComponent(waiting)}'
          : to;
    },
    routes: [
      GoRoute(path: Routes.starting, builder: (_, _) => const RestoreScreen()),
      GoRoute(
        path: Routes.signIn,
        builder: (_, _) => ValueListenableBuilder(
          valueListenable: linkWaits,
          builder: (_, waits, _) => SignInScreen(linkWaits: waits),
        ),
      ),
      GoRoute(
        path: Routes.signInEmail,
        builder: (_, _) => const EmailSignInScreen(),
      ),
      GoRoute(
        path: Routes.signInForgot,
        // The email typed on the sign-in screen, when there is one.
        builder: (_, state) => ForgotPasswordScreen(
          email: state.extra is String ? state.extra! as String : '',
        ),
      ),
      GoRoute(
        path: Routes.signInGooglePassword,
        // Without the pending Google sign-in there is nothing to link: show
        // Sign in. The builder checks too, as the code screen's does below.
        redirect: (_, state) =>
            state.extra is GooglePasswordNeeded ? null : Routes.signIn,
        builder: (_, state) => switch (state.extra) {
          final GooglePasswordNeeded pending => GooglePasswordScreen(
            pending: pending,
          ),
          _ => const SignInScreen(),
        },
      ),
      GoRoute(
        path: Routes.signInCode,
        // Without the pending sign-in there is no code to type: show Sign
        // in. The builder checks too: a browser hands this screen back
        // without it (Forward after Back, a window resize) and skips the
        // redirect.
        redirect: (_, state) =>
            state.extra is EmailCodeNeeded ? null : Routes.signIn,
        builder: (_, state) => switch (state.extra) {
          final EmailCodeNeeded pending => SignInCodeScreen(pending: pending),
          _ => const SignInScreen(),
        },
      ),
      GoRoute(
        path: Routes.signInAdult,
        // As the code screen: nothing to make without the pending sign-in.
        redirect: (_, state) =>
            state.extra is AdultNeeded ? null : Routes.signIn,
        builder: (_, state) => switch (state.extra) {
          final AdultNeeded pending => AdultScreen(pending: pending),
          _ => const SignInScreen(),
        },
      ),
      GoRoute(path: Routes.welcome, builder: (_, _) => const WelcomeScreen()),
      GoRoute(
        path: Routes.holding,
        redirect: (_, state) => state.extra == true ? null : Routes.home,
        builder: (_, _) => const HoldingScreen(),
      ),
      if (studentsOnWebsite)
        GoRoute(
          path: Routes.onTheWebsite,
          builder: (_, _) => const OnTheWebsiteScreen(),
        ),
      GoRoute(
        path: Routes.studentHome,
        builder: (_, _) => const HcTabPage(
          child: AskForNotifications(
            side: Side.student,
            child: StudentHomeScreen(),
          ),
        ),
      ),
      GoRoute(
        path: Routes.studentNotices,
        builder: (_, _) => const NoticesScreen(back: Routes.studentHome),
      ),
      GoRoute(
        path: Routes.studentLessons,
        builder: (_, state) => HcTabPage(
          dark: false,
          child: StudentLessonsScreen(
            history: state.uri.queryParameters['show'] == 'history',
          ),
        ),
      ),
      _ownScreen(
        path: '/my/lessons/:id',
        builder: (_, state) =>
            StudentLessonScreen(id: state.pathParameters['id']!),
      ),
      _ownScreen(
        path: '/my/requests/:id',
        builder: (_, state) =>
            StudentLessonScreen.weeklyRequest(id: state.pathParameters['id']!),
      ),
      _ownScreen(
        path: '/my/links/:code',
        builder: (_, state) =>
            StudentLinkScreen(code: state.pathParameters['code']!),
      ),
      _ownScreen(
        path: '/my/package-links/:code',
        builder: (_, state) =>
            StudentPackageLinkScreen(code: state.pathParameters['code']!),
      ),
      _ownScreen(
        path: '/my/classes/:id',
        builder: (_, state) => StudentClassScreen(
          id: state.pathParameters['id']!,
          week: state.uri.queryParameters['week'],
        ),
      ),
      _ownScreen(
        path: '/my/classes/:id/no_show/:learner_id',
        builder: (_, state) => StudentClassNoShowScreen(
          id: state.pathParameters['id']!,
          learnerId: state.pathParameters['learner_id']!,
        ),
      ),
      _ownScreen(
        path: '/my/classes/:id/weather/:learner_id',
        builder: (_, state) => StudentClassNoShowScreen(
          id: state.pathParameters['id']!,
          learnerId: state.pathParameters['learner_id']!,
          weather: true,
        ),
      ),
      _ownScreen(
        path: '/my/classes/:id/disagreements/:place_id',
        builder: (_, state) => StudentDisagreementScreen(
          id: state.pathParameters['id']!,
          placeId: state.pathParameters['place_id'],
        ),
      ),
      _ownScreen(
        path: '/my/lessons/:id/move',
        builder: (_, state) =>
            StudentMoveScreen(id: state.pathParameters['id']!),
      ),
      _ownScreen(
        path: '/my/lessons/:id/weather',
        builder: (_, state) =>
            StudentWeatherScreen(id: state.pathParameters['id']!),
      ),
      _ownScreen(
        path: '/my/lessons/:id/no_show',
        builder: (_, state) =>
            StudentNoShowScreen(id: state.pathParameters['id']!),
      ),
      _ownScreen(
        path: '/my/lessons/:id/disagreement',
        builder: (_, state) =>
            StudentDisagreementScreen(id: state.pathParameters['id']!),
      ),
      _ownScreen(
        path: '/my/weeks/:id',
        builder: (_, state) =>
            StudentSkippedWeekScreen(id: state.pathParameters['id']!),
      ),
      GoRoute(
        path: Routes.studentFind,
        builder: (_, state) =>
            FindCoachScreen(query: FindCoachQuery.fromUri(state.uri)),
      ),
      _ownScreen(
        path: '/my/coaches/:slug/book',
        // A notice, or a declined lesson's page, adds the time asked for:
        // "?length=60&wanted=2026-12-16T19:00:00+08:00".
        builder: (_, state) => StudentBookingScreen(
          slug: state.pathParameters['slug']!,
          minutes: int.tryParse(state.uri.queryParameters['length'] ?? ''),
          wanted: state.uri.queryParameters['wanted'],
        ),
      ),
      _ownScreen(
        path: '/my/coaches/:slug/packages',
        builder: (_, state) =>
            StudentCoachPackagesScreen(slug: state.pathParameters['slug']!),
      ),
      _ownScreen(
        path: '/my/coaches/:slug/review',
        builder: (_, state) =>
            StudentReviewScreen(slug: state.pathParameters['slug']!),
      ),
      _ownScreen(
        path: '/my/coaches/:slug/reviews',
        builder: (_, state) =>
            StudentReviewsScreen(slug: state.pathParameters['slug']!),
      ),
      GoRoute(
        path: Routes.studentPackages,
        builder: (_, _) => const StudentPackagesScreen(),
      ),
      GoRoute(
        path: Routes.studentMessages,
        builder: (_, _) => const StudentMessagesScreen(),
      ),
      _ownScreen(
        path: '/my/chat/:slug',
        builder: (_, state) =>
            StudentChatScreen(slug: state.pathParameters['slug']!),
      ),
      GoRoute(
        path: Routes.studentAccount,
        builder: (_, _) => const StudentAccountScreen(),
      ),
      GoRoute(
        path: Routes.studentChildren,
        builder: (_, _) => const StudentChildrenScreen(),
      ),
      GoRoute(
        path: Routes.studentPayments,
        builder: (_, _) => const StudentPaymentsScreen(),
      ),
      GoRoute(
        path: Routes.studentCard,
        builder: (_, state) => StudentCardScreen(
          asking: switch (state.extra) {
            final AskingCard asking => asking,
            _ => null,
          },
          closes: state.extra != null,
        ),
      ),
      _ownScreen(
        path: '/my/payments/:kind/:id',
        redirect: (_, state) =>
            const {
              'lessons',
              'class_places',
            }.contains(state.pathParameters['kind'])
            ? null
            : Routes.studentCard,
        builder: (_, state) => StudentPaymentScreen(
          path:
              '$paymentsPath/${state.pathParameters['kind']}/'
              '${state.pathParameters['id']}',
        ),
      ),
      GoRoute(
        path: Routes.studentName,
        builder: (_, _) =>
            const YourNameScreen(edit: true, back: Routes.studentAccount),
      ),
      GoRoute(
        path: Routes.studentNumber,
        builder: (_, _) =>
            const WhatsappNumberScreen(edit: true, back: Routes.studentAccount),
      ),
      GoRoute(
        path: Routes.studentPassword,
        builder: (_, _) =>
            const ChangePasswordScreen(back: Routes.studentAccount),
      ),
      GoRoute(
        path: Routes.studentHolidays,
        builder: (_, _) => const StudentHolidaysScreen(),
      ),
      GoRoute(
        path: Routes.studentCalendar,
        builder: (_, state) =>
            _calendar(state, (result) => StudentCalendarScreen(result: result)),
      ),
      GoRoute(
        path: Routes.studentNotifications,
        builder: (_, _) => const NotificationSettingsScreen(
          side: Side.student,
          back: Routes.studentAccount,
        ),
      ),
      GoRoute(
        path: Routes.studentCloseAccount,
        builder: (_, _) => const CloseAccountScreen(
          side: Side.student,
          back: Routes.studentAccount,
        ),
      ),
      _ownScreen(
        path: '/my/account/holidays/:id/dates',
        builder: (_, state) =>
            StudentHolidayChangeScreen(id: state.pathParameters['id']!),
      ),
      GoRoute(
        path: Routes.parentTakesOver,
        builder: (_, _) => const ParentTakesOverScreen(),
      ),
      GoRoute(path: Routes.yourName, builder: (_, _) => const YourNameScreen()),
      GoRoute(
        path: Routes.yourNumber,
        builder: (_, _) => const WhatsappNumberScreen(),
      ),
      GoRoute(
        path: Routes.settingsName,
        builder: (_, _) => const YourNameScreen(edit: true),
      ),
      GoRoute(
        path: Routes.settingsNumber,
        builder: (_, _) => const WhatsappNumberScreen(edit: true),
      ),
      GoRoute(
        path: Routes.settingsPassword,
        builder: (_, _) => const ChangePasswordScreen(),
      ),
      GoRoute(
        path: Routes.settingsBankAccount,
        onExit: TypedText.mayExit,
        builder: (_, _) => const BankAccountScreen(),
      ),
      GoRoute(
        path: Routes.settingsIdCheck,
        builder: (_, _) => const IdCheckScreen(),
      ),
      GoRoute(path: Routes.setup, builder: (_, _) => const SetupPathScreen()),
      GoRoute(
        path: Routes.setupSport,
        builder: (_, _) => const SportStepScreen(),
      ),
      GoRoute(
        path: Routes.setupPhoto,
        builder: (_, _) => const PhotoStepScreen(),
      ),
      GoRoute(
        path: Routes.setupRate,
        onExit: TypedText.mayExit,
        builder: (_, _) => const RateStepScreen(),
      ),
      GoRoute(
        path: Routes.setupHours,
        onExit: (context, _) => mayLeaveHours(context),
        builder: (_, _) => const HoursStepScreen(),
      ),
      GoRoute(
        path: Routes.settings,
        onExit: TypedText.mayExit,
        builder: (_, _) => const SettingsScreen(),
      ),
      GoRoute(
        path: Routes.settingsRates,
        builder: (_, _) => const RatesScreen(),
      ),
      GoRoute(
        path: Routes.settingsNotifications,
        builder: (_, _) => const NotificationSettingsScreen(
          side: Side.coach,
          back: Routes.settings,
        ),
      ),
      GoRoute(
        path: Routes.settingsCloseAccount,
        builder: (_, _) =>
            const CloseAccountScreen(side: Side.coach, back: Routes.settings),
      ),
      GoRoute(
        path: Routes.settingsReviews,
        builder: (_, _) => const ReviewsScreen(),
      ),
      GoRoute(
        path: Routes.settingsPromoCodes,
        builder: (_, _) => const PromoCodesScreen(),
      ),
      GoRoute(
        path: Routes.settingsPromoCodeNew,
        onExit: TypedText.mayExit,
        builder: (_, _) => const PromoCodeFormScreen(),
      ),
      GoRoute(
        path: Routes.settingsCalendar,
        builder: (_, state) =>
            _calendar(state, (result) => CalendarScreen(result: result)),
      ),
      _ownScreen(
        path: '/settings/rates/:id',
        builder: (_, state) =>
            PriceChangeScreen(sportId: state.pathParameters['id']!),
      ),
      _ownScreen(
        path: '/settings/rates/:id/classes',
        builder: (_, state) =>
            ClassRatesScreen(sportId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: Routes.settingsPackages,
        builder: (_, _) => const PackagesScreen(),
      ),
      GoRoute(
        path: Routes.packageNew,
        onExit: TypedText.mayExit,
        builder: (_, _) => const PackageFormScreen(),
      ),
      GoRoute(
        path: Routes.packageSend,
        onExit: TypedText.mayExit,
        builder: (_, state) => SendPackageScreen(
          learnerId: state.uri.queryParameters['learner'],
          payerId: state.uri.queryParameters['payer'],
        ),
      ),
      _ownScreen(
        path: '/settings/packages/:id',
        onExit: TypedText.mayExit,
        builder: (_, state) =>
            PackageFormScreen(packageId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: Routes.home,
        builder: (_, _) => const HcTabPage(
          child: AskForNotifications(side: Side.coach, child: HomeScreen()),
        ),
      ),
      GoRoute(
        path: Routes.notices,
        builder: (_, _) => const NoticesScreen(back: Routes.home),
      ),
      GoRoute(
        path: Routes.schedule,
        builder: (_, state) => HcTabPage(
          wideSide: HiCoachShape.space20,
          child: ScheduleScreen(
            showRequests: state.uri.queryParameters['show'] == 'requests',
          ),
        ),
      ),
      GoRoute(path: Routes.students, builder: (_, _) => const StudentsScreen()),
      _ownScreen(
        path: '/students/:learnerId',
        builder: (_, state) =>
            StudentScreen(learnerId: state.pathParameters['learnerId']!),
        onExit: (context, state) =>
            mayLeaveStudent(context, state.pathParameters['learnerId']!),
      ),
      GoRoute(path: Routes.messages, builder: (_, _) => const MessagesScreen()),
      GoRoute(path: Routes.newChat, builder: (_, _) => const NewChatScreen()),
      _ownScreen(
        path: '/messages/chat/:id',
        builder: (_, state) =>
            ChatScreen(id: state.pathParameters['id']!, draft: _draft(state)),
      ),
      _ownScreen(
        path: '/messages/lesson/:lessonId',
        builder: (_, state) => ChatFromLessonScreen(
          lessonId: state.pathParameters['lessonId']!,
          draft: _draft(state),
        ),
      ),
      GoRoute(
        path: Routes.lessonLink,
        onExit: TypedText.mayExit,
        builder: (_, state) => NewLessonScreen(
          tabIndex: _tabParam(state),
          learnerId: state.uri.queryParameters['learner'],
          payerId: state.uri.queryParameters['payer'],
          sportId: state.uri.queryParameters['sport'],
          length: int.tryParse(state.uri.queryParameters['minutes'] ?? ''),
          date: DateTime.tryParse(
            '${state.uri.queryParameters['date']}T00:00:00Z',
          ),
          start: int.tryParse(state.uri.queryParameters['start'] ?? ''),
        ),
      ),
      _ownScreen(
        path: '/messages/chat/:id/lesson',
        onExit: TypedText.mayExit,
        builder: (_, state) => NewLessonScreen(
          tabIndex: HcTabBar.messagesIndex,
          chatId: state.pathParameters['id'],
        ),
      ),
      GoRoute(
        path: Routes.invite,
        onExit: TypedText.mayExit,
        builder: (_, state) => InviteScreen(tabIndex: _tabParam(state)),
      ),
      GoRoute(
        path: Routes.holiday,
        builder: (_, state) => HolidayDatesScreen(
          from: DateTime.tryParse('${state.uri.queryParameters['from']}T00Z'),
          to: DateTime.tryParse('${state.uri.queryParameters['to']}T00Z'),
        ),
      ),
      GoRoute(
        path: Routes.studentsAway,
        builder: (_, state) =>
            StudentsAwayScreen(period: state.uri.queryParameters['period']),
      ),
      GoRoute(
        path: Routes.holidayReview,
        builder: (_, _) => const HolidayReviewScreen(),
      ),
      GoRoute(
        path: Routes.holidayDone,
        builder: (_, _) => const HolidayDoneScreen(),
      ),
      GoRoute(
        path: Routes.holidayWho,
        builder: (_, _) => const WhoIsAwayScreen(),
      ),
      GoRoute(
        path: Routes.studentHolidayDates,
        builder: (_, _) => const StudentHolidayDatesScreen(),
      ),
      GoRoute(
        path: Routes.studentHolidayReview,
        builder: (_, _) => const StudentHolidayReviewScreen(),
      ),
      GoRoute(
        path: Routes.studentHolidayDone,
        builder: (_, _) => const StudentHolidayDoneScreen(),
      ),
      GoRoute(path: Routes.holidays, builder: (_, _) => const HolidaysScreen()),
      _ownScreen(
        path: '/holidays/:id',
        builder: (_, state) =>
            HolidaysScreen(highlight: state.pathParameters['id']!),
      ),
      _ownScreen(
        path: '/holidays/:id/dates',
        builder: (_, state) =>
            HolidayChangeDatesScreen(id: state.pathParameters['id']!),
      ),
      _ownScreen(
        path: '/holidays/:id/review',
        builder: (_, state) =>
            HolidayChangeReviewScreen(id: state.pathParameters['id']!),
      ),
      _ownScreen(
        path: '/holidays/:id/done',
        builder: (_, state) =>
            HolidayChangeDoneScreen(id: state.pathParameters['id']!),
      ),
      _ownScreen(
        path: '/classes/:id',
        onExit: TypedText.mayExit,
        builder: (_, state) => GroupClassScreen(
          id: state.pathParameters['id']!,
          openShare: state.uri.queryParameters['share'] == '1',
        ),
      ),
      _ownScreen(
        path: '/lessons/:id',
        onExit: TypedText.mayExit,
        builder: (_, state) => LessonScreen(
          id: state.pathParameters['id']!,
          openShare: state.uri.queryParameters['share'] == '1',
        ),
      ),
      _ownScreen(
        path: '/lessons/:id/reschedule',
        // A scope this app does not know, or a period without its end date, is
        // not a picker it can open: show the lesson.
        redirect: (_, state) => _rescheduleScope(state) == null
            ? Routes.lesson(state.pathParameters['id']!)
            : null,
        builder: (_, state) => RescheduleScreen(
          lessonId: state.pathParameters['id']!,
          scope: _rescheduleScope(state)!,
          untilOn: state.uri.queryParameters['until'],
        ),
      ),
      GoRoute(
        path: Routes.briefing,
        // The web app has no daily briefing (spec, "Notifications").
        redirect: (_, _) => web ? Routes.home : null,
        builder: (_, state) => BriefingScreen(
          date: state.uri.queryParameters['date'],
          line: state.extra is String ? state.extra! as String : null,
        ),
      ),
      GoRoute(
        path: Routes.wallet,
        builder: (_, state) => switch (state.uri.queryParameters['show']) {
          'earnings' => EarningsScreen(
            period: state.uri.queryParameters['period'],
          ),
          'students' => const EarningsScreen(showStudents: true),
          'stats' => StatsScreen(period: state.uri.queryParameters['period']),
          _ => const HcTabPage(child: WalletScreen()),
        },
      ),
    ],
  );

  // Installed from a coach's booking page (Android): that page, once signed
  // in. Only while nobody has moved on: no link opened at this start, and
  // not signed in yet (a slow Play Store never moves someone mid-use).
  installCoach?.then((coach) {
    if (coach == null || linkOpened || session() is SignedIn) return;
    afterSignIn = Routes.studentBook(coach);
    router.refresh();
  });

  // The phone closed the app while a link waited for its sign-in.
  keptLink?.then((screen) {
    if (screen == null) return;
    if (linkOpened || session() is SignedIn) {
      if (onPhone == null) keepLink?.call(null);
      return;
    }
    linkOpened = true;
    afterSignIn = onPhone = screen;
    router.refresh();
  });
  return router;
}

/// A screen whose address names what it shows ("/my/chat/daniel-reyes"), with
/// its own state for each address. go_router keeps one state for every address
/// of a path, so words typed to one person would show in the chat with the
/// next one a notice or link opens.
GoRoute _ownScreen({
  required String path,
  required GoRouterWidgetBuilder builder,
  GoRouterRedirect? redirect,
  ExitCallback? onExit,
}) => GoRoute(
  path: path,
  redirect: redirect,
  onExit: onExit,
  builder: (context, state) => KeyedSubtree(
    key: ValueKey(state.uri.path),
    child: builder(context, state),
  ),
);

/// The scope named by `?scope=` (this lesson when it is missing), or null when
/// it is unknown or a period has no `until` date.
SeriesScope? _rescheduleScope(GoRouterState state) {
  final wire = state.uri.queryParameters['scope'];
  final scope = wire == null
      ? SeriesScope.thisLesson
      : SeriesScope.values.where((s) => s.wire == wire).firstOrNull;
  if (scope == SeriesScope.until &&
      (state.uri.queryParameters['until'] ?? '').isEmpty) {
    return null;
  }
  return scope;
}

/// The tab named by `?tab=` (0 to 4), Home when it is missing or wrong.
/// Words handed to a chat to start its message box with (the question about
/// the court after rain). They travel beside the address, never in it.
String? _draft(GoRouterState state) {
  final extra = state.extra;
  return extra is String && extra.isNotEmpty ? extra : null;
}

int _tabParam(GoRouterState state) {
  final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '');
  return tab != null && tab >= 0 && tab <= 4 ? tab : 0;
}

String? _redirect(
  SessionState session,
  String path, {
  required bool studentsOnWebsite,
}) {
  String? to(String target) => path == target ? null : target;
  return switch (session) {
    Restoring() || RestoreFailed() => to(Routes.starting),
    SignedOut() =>
      path == Routes.signIn ||
              path == Routes.signInEmail ||
              path == Routes.signInForgot ||
              path == Routes.signInGooglePassword ||
              path == Routes.signInCode ||
              path == Routes.signInAdult
          ? null
          : Routes.signIn,
    // The login of a student under 18, moved from the old app: a parent takes
    // it over before anything else.
    SignedIn(:final user) when user.parentQuestion != null => to(
      Routes.parentTakesOver,
    ),
    // A login moved from the old app without a name gives one first.
    SignedIn(:final user) when user.nameNeeded => to(Routes.yourName),
    // Signing up isn't finished without a WhatsApp number.
    SignedIn(:final user) when user.whatsappNumber == null => to(
      Routes.yourNumber,
    ),
    // A login just made a coach goes on to the set-up path.
    SignedIn(side: Side.coach) when path == Routes.holding => Routes.setup,
    SignedIn() when path == Routes.holding => null,
    SignedIn(side: null) => to(Routes.welcome),
    // Someone who coaches too keeps both sides here.
    SignedIn(side: Side.student, :final user)
        when studentsOnWebsite && !user.sides.contains(Side.coach) =>
      to(Routes.onTheWebsite),
    SignedIn(side: Side.student) =>
      path.startsWith(Routes.studentSide) && path != Routes.onTheWebsite
          ? null
          : Routes.studentHome,
    SignedIn(side: Side.coach) =>
      _beforeHome.contains(path) || path.startsWith(Routes.studentSide)
          ? Routes.home
          : null,
  };
}
