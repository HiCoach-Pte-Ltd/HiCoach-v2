import 'router.dart';

/// hicoach.app, where the student pages and the links people are sent live.
const webHost = 'hicoach.app';

/// An address on hicoach.app, as the phone hands the app a link that opens it
/// (Android's App Links in AndroidManifest.xml, iOS's Associated Domains in
/// Runner.entitlements).
bool isWebLink(Uri uri) =>
    (uri.scheme == 'https' || uri.scheme == 'http') && uri.host == webHost;

/// Whether a push may open [uri] as a page: https on hicoach.app, or on
/// [serverHost] (the test site's own address before cutover; providers.dart's
/// `serverHostProvider`), with no name or port before the host. Anything else
/// (another site, plain http, `https://hicoach.app@other.example/`) opens
/// nothing.
bool isOwnPage(Uri uri, {required String serverHost}) =>
    uri.isScheme('https') &&
    uri.userInfo.isEmpty &&
    !uri.hasPort &&
    uri.host.isNotEmpty &&
    (uri.host == webHost || uri.host == serverHost);

/// A coach's booking page name ("daniel-reyes"), as the server allows it
/// (`CoachProfile::SLUG_FORMAT`), and not a name hicoach.app keeps for a page
/// of its own (`Coach::BookingPage::RESERVED` and the website's pages).
bool isCoachSlug(String name) => _slug.hasMatch(name) && !_kept.contains(name);

final _slug = RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$');

const _kept = {
  // Coach::BookingPage::RESERVED
  'l', 'p', 'explore', 'admin', 'api', 'up', 'coach', 'coaches', 'help',
  'about', 'terms', 'privacy', 'login', 'logout', 'signin', 'signup',
  'sign-in', 'sign-up', 'book', 'booking', 'bookings', 'lesson', 'lessons',
  'package', 'packages', 'invite', 'student', 'students', 'parent',
  'parents', 'assets', 'rails', 'cable', 'web', 'www', 'app', 'hicoach',
  'support', 'contact', 'pay', 'payments', 'wallet', 'settings', 'account',
  'chat', 'card', 'cards', 'home', 'unread', 'messages',
  // The website's own pages (website/public), and other addresses of one
  // word that are not a coach.
  'get', 'investors', 'roadmap', 'g', 'auth', 'calendar', 'emails', 'webhooks',
};

/// A lesson's, weekly request's or skipped week's id (the server's ids are
/// UUIDs).
final _id = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

/// A lesson, package or class link's code, "K7QM4-XP2RD", in either case and with
/// or without the hyphen, as hicoach.app reads it (`LinkCode.normalize`).
final _code = RegExp(r'^[0-9A-Za-z]{5}-?[0-9A-Za-z]{5}$');

/// The app's screen for a hicoach.app page someone is sent to by link (spec,
/// "Deep links"), or null when the app doesn't show that page and the browser
/// opens it instead: the card, paying, a parent's invitation, an address in
/// the wrong shape, and anything else. So a link never ends nowhere.
String? appScreenFor(Uri link) {
  final parts = link.pathSegments.where((part) => part.isNotEmpty).toList();
  return switch (parts) {
    // The website's "Sign in" page: the app's own sign-in, or Home.
    ['sign-in'] || ['sign-up'] => Routes.home,
    ['home'] => Routes.studentHome,
    ['lessons'] => Routes.studentLessons,
    ['home', 'history'] => Routes.studentHistory,
    // Cancelling is asked from the lesson's own screen.
    ['home', 'lessons', final id] || ['home', 'lessons', final id, 'cancel']
        when _id.hasMatch(id) =>
      Routes.studentLesson(id),
    ['home', 'lessons', final id, 'move'] when _id.hasMatch(id) =>
      Routes.studentMove(id),
    ['home', 'lessons', final id, 'weather'] when _id.hasMatch(id) =>
      Routes.studentWeather(id),
    ['home', 'lessons', final id, 'no-show'] when _id.hasMatch(id) =>
      Routes.studentNoShow(id),
    ['home', 'lessons', final id, 'disagree'] when _id.hasMatch(id) =>
      Routes.studentDisagreement(id),
    ['home', 'lessons', final id, 'disagree', 'files'] when _id.hasMatch(id) =>
      Routes.studentDisagreement(id),
    ['home', 'requests', final id] when _id.hasMatch(id) =>
      Routes.studentWeeklyRequest(id),
    ['home', 'weeks', final id] when _id.hasMatch(id) =>
      Routes.studentSkippedWeek(id),
    ['messages'] => Routes.studentMessages,
    ['chat', final slug] when isCoachSlug(slug) => Routes.studentChat(slug),
    ['account'] => Routes.studentAccount,
    ['account', 'children'] => Routes.studentChildren,
    ['account', 'holidays'] => Routes.studentHolidays,
    ['account', 'calendar'] => Routes.studentCalendar,
    ['l', final code] when _code.hasMatch(code) => Routes.studentLink(code),
    ['p', final code] when _code.hasMatch(code) => Routes.studentPackageLink(
      code,
    ),
    ['g', final code] when _code.hasMatch(code) => Routes.studentClassLink(
      code,
      week: link.queryParameters['week'],
    ),
    ['explore'] => _findCoach(link),
    // A coach's booking page, and its custom time.
    [final slug] ||
    [final slug, 'custom'] when isCoachSlug(slug) => Routes.studentBook(slug),
    _ => null,
  };
}

/// The app's own screen for hicoach.app's card page or a payment's approval
/// page, which the API's refusals name (`web_url`): "Your card", or
/// "Approve your payment" for a lesson or a class place (piece A5). Null for
/// any other address, which the browser opens. Only the path is read: the
/// address is the API's own.
String? cardScreenFor(Uri page) =>
    switch (page.pathSegments.where((part) => part.isNotEmpty).toList()) {
      ['account', 'card'] => Routes.studentCard,
      ['account', 'pay', final id] when _id.hasMatch(id) =>
        Routes.studentLessonPayment(id),
      ['account', 'pay', 'class', final id] when _id.hasMatch(id) =>
        Routes.studentClassPlacePayment(id),
      _ => null,
    };

/// Find a coach with hicoach.app/explore's filters, the sport, the tags
/// (`tags=a&tags=b`) and the area; its page number is left behind.
String _findCoach(Uri link) {
  final query = {
    for (final key in const ['sport', 'tags', 'area'])
      key: ?link.queryParametersAll[key],
  };
  return query.isEmpty
      ? Routes.studentFind
      : Uri(path: Routes.studentFind, queryParameters: query).toString();
}
const faultOnPurpose = "The fee is 3.6%"; // made to fail on purpose, never merged
