import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../api/api_error.dart';
import '../auth/session_controller.dart';
import '../auth/token_store.dart';
import 'phone_calendar.dart';

/// The server's `PHONE_ID`: 8 to 100 letters, digits, `-` or `_`.
final phoneIdPattern = RegExp(r'^[A-Za-z0-9_-]{8,100}$');

/// A new id for this phone: 32 random letters and digits.
String makePhoneId([Random? random]) {
  const letters =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
  final r = random ?? Random.secure();
  return String.fromCharCodes([
    for (var i = 0; i < 32; i++) letters.codeUnitAt(r.nextInt(letters.length)),
  ]);
}

/// This phone's id for Apple Calendar (`phone_id`, docs/api/README.md), made
/// once by the app. Never the push token.
final phoneIdStoreProvider = Provider<TokenStore>(
  (_) => const SecureTokenStore('hicoach_phone_id'),
);

/// What the phone keeps about its HiCoach calendar: [appleCalendarOn] while
/// Apple Calendar is on here, [hicoachCalendarToRemove] when signing out
/// couldn't take the HiCoach calendar off the phone (no full access, or an
/// error), so the next run with full access does.
final appleCalendarMemoProvider = Provider<TokenStore>(
  (_) => const SecureTokenStore('hicoach_apple_calendar'),
);

const appleCalendarOn = 'on';
const hicoachCalendarToRemove = 'remove';

/// The calendars the coach ticked to block lesson times (spec, "Slice 9's
/// choices", which calendars), as a JSON list of the phone's calendar ids.
/// Kept on the phone for each login (another person signing in on the same
/// iPhone starts from the default calendar), never sent, and cleared when
/// Apple Calendar is turned off here.
final appleCalendarTicksProvider = Provider<TokenStore Function(String login)>(
  (_) =>
      (login) => SecureTokenStore('hicoach_apple_calendar_ticks_$login'),
);

/// How long reading the ticks may take before the default calendar is used,
/// so a stuck read can't hold a run.
const ticksReadWait = Duration(seconds: 2);

/// The phone's calendars that can block lesson times (never a HiCoach one),
/// and the ids of those ticked. The kept ticks, unless nothing is kept (or
/// no login, [ticks] null), the kept list can't be read in [ticksReadWait]
/// or isn't a list of ids, or none of the kept calendars is on the phone
/// any more: then the default calendar. Ticks kept as an empty list stay
/// empty: the coach unticked everything, and nothing blocks.
Future<(List<PhoneCalendarInfo>, Set<String>)> tickedCalendars(
  PhoneCalendar phone,
  TokenStore? ticks,
) async {
  final own = [
    for (final c in await phone.calendars())
      if (!c.hicoach) c,
  ];
  final ids = {for (final c in own) c.id};
  final byDefault = {
    for (final c in own)
      if (c.isDefault) c.id,
  };
  Set<String>? kept;
  try {
    final text = await ticks?.read().timeout(ticksReadWait);
    if (text != null) {
      kept = {for (final id in jsonDecode(text) as List) id as String};
    }
  } on Object {
    kept = null;
  }
  if (kept == null) return (own, byDefault);
  final still = kept.intersection(ids);
  return (own, kept.isNotEmpty && still.isEmpty ? byDefault : still);
}

/// Keeps the phone's Apple Calendar and HiCoach in step (slice 9, piece 4;
/// spec, "Slice 9's choices", when the phone and HiCoach catch up): while
/// Apple Calendar is on for this sign-in on this iPhone, a run sends the
/// busy times of the phone's calendars and brings its HiCoach calendar up to
/// date (`PUT /api/v1/calendar/phone/busy`, `POST
/// /api/v1/calendar/phone/sync`). It runs when a sign-in starts (signing in,
/// or the app opening signed in) and every 15 minutes after ([signedIn]),
/// when the app opens signed out or comes to the front (AppFrame), and when
/// a push arrives in front or is tapped (PushOpening). One run at a time: a
/// trigger during a run makes one more run after it. A failed step is silent
/// and waits for the next run. Nothing runs without full access to the
/// phone's calendars, or where there is no Apple Calendar
/// ([PhoneCalendar.available]: the browser, Android). Whether it is on comes
/// from the server (`apple` on `GET /api/v1/student/calendar`, which any login
/// can read); signing in again finds it off, and the person turns it on again
/// on the calendar screen.
final phoneCalendarSyncProvider = Provider<PhoneCalendarSync>((ref) {
  final sync = PhoneCalendarSync(ref);
  ref.onDispose(sync._dispose);
  return sync;
});

class PhoneCalendarSync {
  PhoneCalendarSync(this._ref);

  final Ref _ref;

  static const every = Duration(minutes: 15);

  /// The server keeps busy times for 12 weeks; the phone's HiCoach calendar
  /// is read from yesterday to 13 weeks ahead.
  static const busyAhead = Duration(days: 7 * 12);
  static const eventsBehind = Duration(days: 1);
  static const eventsAhead = Duration(days: 7 * 13);

  /// The most spans or events the server takes in one request.
  static const most = 2000;

  static const _wait = Duration(seconds: 8);

  Timer? _timer;
  Future<void>? _running;
  bool _again = false;

  /// Signing out: a run still going stops before it changes anything.
  bool _leaving = false;

  PhoneCalendar get _phone => _ref.read(phoneCalendarProvider);

  /// A sign-in has started: runs now and every 15 minutes while it lasts.
  void signedIn() {
    _leaving = false;
    _timer?.cancel();
    _timer = null;
    if (!_phone.available) return;
    _timer = Timer.periodic(every, (_) => run());
    run();
  }

  /// Signed out (or the sign-in ended): the HiCoach calendar leaves the
  /// phone. When it can't now, the phone keeps a note and the next run with
  /// full access takes it away.
  Future<void> signedOut() async {
    _leaving = true;
    _timer?.cancel();
    _timer = null;
    if (!_phone.available) return;
    try {
      await _running?.timeout(_wait);
    } on Object {
      // Too slow: it stops before changing anything anyway.
    }
    try {
      if (await _memo.read() != appleCalendarOn) return;
      try {
        if (await _phone.access() != CalendarAccess.full) {
          throw StateError('no full access');
        }
        await _phone.removeHiCoachCalendar();
        await _memo.clear();
      } on Object {
        await _memo.write(hicoachCalendarToRemove);
      }
    } on Object {
      // The phone's storage can't be read: nothing more to do.
    } finally {
      _leaving = false;
    }
  }

  /// Runs once, or once more after the run going on now.
  Future<void> run() {
    if (!_phone.available) return Future.value();
    final running = _running;
    if (running != null) {
      _again = true;
      return running;
    }
    return _running = _loop().whenComplete(() => _running = null);
  }

  Future<void> _loop() async {
    do {
      _again = false;
      try {
        await _once();
      } on Object {
        // Offline, a server error, or the phone said no: the next run tries.
      }
    } while (_again && !_leaving);
  }

  /// This phone's id, made the first time it is asked for.
  Future<String> phoneId() async {
    final store = _ref.read(phoneIdStoreProvider);
    final kept = await store.read();
    if (kept != null && phoneIdPattern.hasMatch(kept)) return kept;
    final made = makePhoneId();
    await store.write(made);
    return made;
  }

  /// Turns Apple Calendar on for this sign-in on this phone (`PUT
  /// /api/v1/calendar/phone`), [replace] taking it over from Google Calendar
  /// or another iPhone, then brings the phone up to date at once. Throws
  /// ApiError (`409 calendar_other_on` without [replace]). Asks nothing of
  /// iOS: the screen has asked first. Gives the server's notice when lessons
  /// may still be in the Google Calendar it replaced.
  Future<String?> turnOn({required bool replace}) async {
    final api = _ref.read(apiClientProvider);
    final still = api.samePerson();
    final phone = await phoneId();
    still();
    final json = await api.put(
      '/api/v1/calendar/phone',
      body: {'phone_id': phone, 'replace': replace},
    );
    await _memo.write(appleCalendarOn);
    unawaited(run());
    return json['notice'] as String?;
  }

  /// How long the phone may take to say what the HiCoach calendar holds.
  static const lookWait = Duration(seconds: 2);

  /// Whether events the person added go with this phone's HiCoach calendar;
  /// true also when the phone can't tell.
  Future<bool> ownEventsGo() async {
    try {
      if (await _phone.access() != CalendarAccess.full) return true;
      return await _phone.holdsOwnEvents().timeout(lookWait) ?? true;
    } on Object {
      return true;
    }
  }

  /// Whether signing out takes a HiCoach calendar off this phone with events
  /// the person added.
  Future<bool> signingOutTakesOwnEvents() async {
    try {
      return _phone.available &&
          await _memo.read() == appleCalendarOn &&
          await ownEventsGo();
    } on Object {
      return false; // Nothing is taken then either (signedOut).
    }
  }

  /// Turns Apple Calendar off (`DELETE /api/v1/calendar/phone`; already off
  /// is no error), waits for a run still going (as [signedOut] does), so it
  /// can't make the HiCoach calendar again afterwards, and takes the HiCoach
  /// calendar off this phone, or leaves the note for the next run with full
  /// access when it can't now. The coach's ticks go too.
  Future<void> turnOff() async {
    try {
      await _ref.read(apiClientProvider).delete('/api/v1/calendar/phone');
    } on ApiError catch (e) {
      if (e.status != 404) rethrow;
    }
    try {
      await _running?.timeout(_wait);
    } on Object {
      // Too slow: the next run finds it off and takes the calendar away.
    }
    try {
      if (await _phone.access() != CalendarAccess.full) {
        throw StateError('no full access');
      }
      await _phone.removeHiCoachCalendar();
      await _memo.clear();
    } on Object {
      await _memo.write(hicoachCalendarToRemove);
    }
    await _ticks?.clear();
  }

  /// Keeps the coach's ticks on the phone and sends the busy times of the
  /// ticked calendars at once.
  Future<void> choose(Set<String> ids) async {
    final ticks = _ticks;
    if (ticks == null) return;
    await ticks.write(jsonEncode([...ids]..sort()));
    unawaited(run());
  }

  /// The signed-in login's ticks; null signed out.
  TokenStore? get _ticks => ticksOf(_login);

  /// [login]'s ticks; null for none.
  TokenStore? ticksOf(String? login) =>
      login == null ? null : _ref.read(appleCalendarTicksProvider)(login);

  TokenStore get _memo => _ref.read(appleCalendarMemoProvider);

  String? get _login {
    final session = _ref.read(sessionControllerProvider);
    return session is SignedIn ? session.user.id : null;
  }

  bool _still(String login) => !_leaving && _login == login;

  Future<void> _once() async {
    if (_leaving) return;
    if (await _phone.access() != CalendarAccess.full) return;
    if (await _memo.read() == hicoachCalendarToRemove) {
      // Signing out couldn't take it away then.
      await _phone.removeHiCoachCalendar();
      await _memo.clear();
    }
    final login = _login;
    if (login == null || _leaving) return;
    final api = _ref.read(apiClientProvider);
    final screen = await api.get('/api/v1/student/calendar');
    if (!_still(login)) return;
    final apple = screen['apple'] as Map<String, dynamic>;
    final on = await _memo.read() == appleCalendarOn;
    if (apple['on_this_iphone'] != true) {
      // Off here: turned off elsewhere, or on another iPhone now, whose own
      // HiCoach calendar can be on this one too, through iCloud.
      if (on) {
        await _phone.removeHiCoachCalendar(keptOnly: apple['on'] == true);
        await _memo.clear();
      }
      return;
    }
    if (!on) await _memo.write(appleCalendarOn);
    // The server's time, not the phone's, which can be set wrong by hand: with
    // a clock hours ahead, the busy times in those hours would be left out.
    final now =
        DateTime.tryParse('${apple['server_time']}') ??
        _ref.read(clockProvider)();
    // Two steps, each failing on its own: busy times that can't be sent
    // don't hold the lessons back.
    try {
      await _sendBusy(login, now);
    } on Object {
      // Sent again on the next run.
    }
    if (!_still(login)) return;
    await _sync(login, now, confirming: false);
  }

  Future<void> _sendBusy(String login, DateTime now) async {
    // The coach's ticks; a student never ticks, so theirs is the default
    // calendar (spec, "Slice 9's choices", which calendars).
    final (_, chosen) = await tickedCalendars(_phone, ticksOf(login));
    final spans = await _phone.busySpans(
      chosen,
      from: now,
      to: now.add(busyAhead),
    );
    final phone = await phoneId();
    if (!_still(login)) return;
    await _ref
        .read(apiClientProvider)
        .put(
          '/api/v1/calendar/phone/busy',
          body: {
            'phone_id': phone,
            'spans': [for (final s in inPieces(spans).take(most)) s.toJson()],
          },
        );
  }

  /// Sends what the HiCoach calendar holds and does what the server answers.
  /// After writing events, it sends them again at once ([confirming]), so the
  /// server sees them written and a deletion on the phone counts from then.
  Future<void> _sync(
    String login,
    DateTime now, {
    required bool confirming,
  }) async {
    final from = now.subtract(eventsBehind);
    final to = now.add(eventsAhead);
    final found = await _phone.findHiCoachCalendar();
    final events = found
        ? await _phone.hicoachEvents(from: from, to: to)
        : const <HiCoachEvent>[];
    final sorted = [...events]
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    final phone = await phoneId();
    if (!_still(login)) return;
    final answer = SyncAnswer.fromJson(
      await _ref
          .read(apiClientProvider)
          .post(
            '/api/v1/calendar/phone/sync',
            body: {
              'phone_id': phone,
              'calendar_found': found,
              'events': [for (final e in sorted.take(most)) e.toJson()],
            },
            asks: true,
          ),
    );
    if (!_still(login)) return;
    if (!answer.makeCalendar && answer.put.isEmpty && answer.remove.isEmpty) {
      return;
    }
    await _phone.apply(answer, from: from, to: to);
    if (answer.put.isNotEmpty && !confirming) {
      await _sync(login, now, confirming: true);
    }
  }

  void _dispose() => _timer?.cancel();
}
