import 'dart:async';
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

/// Whose Apple Calendar this phone has: `on:<login id>` while it is on here,
/// `back:<login id>` once that login signed out with it on, so signing in
/// again turns it back on.
final appleCalendarMemoProvider = Provider<TokenStore>(
  (_) => const SecureTokenStore('hicoach_apple_calendar'),
);

/// Keeps the phone's Apple Calendar and HiCoach in step (slice 9, piece 4;
/// spec, "Slice 9's choices", when the phone and HiCoach catch up): while
/// Apple Calendar is on for this sign-in on this iPhone, a run sends the
/// busy times of the phone's calendars and brings its HiCoach calendar up to
/// date (`PUT /api/v1/calendar/phone/busy`, `POST
/// /api/v1/calendar/phone/sync`). It runs when a sign-in starts (signing in,
/// or the app opening signed in) and every 15 minutes after ([signedIn]),
/// when the app comes to the front (AppFrame), and when a push arrives in
/// front or is tapped (PushOpening). One run at a time: a trigger during a
/// run makes one more run after it. A failed run is silent and waits for the
/// next. Nothing runs without full access to the phone's calendars, or where
/// there is no Apple Calendar ([PhoneCalendar.available]: the browser,
/// Android). Whether it is on comes from the server (`apple` on `GET
/// /api/v1/student/calendar`, which any login can read).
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

  /// [login] signed out (or the sign-in ended): the HiCoach calendar leaves
  /// the phone, and the phone remembers that Apple Calendar was on for
  /// [login], so the same login signing in again here gets it back.
  Future<void> signedOut(String login) async {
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
      final memo = _Memo.read(await _memo.read());
      if (memo == null || !memo.on) return;
      if (memo.login == login) {
        await _memo.write('back:$login');
      } else {
        await _memo.clear();
      }
      await _phone.removeHiCoachCalendar();
    } on Object {
      // Can't reach the calendar or the phone's storage: nothing more to do.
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

  TokenStore get _memo => _ref.read(appleCalendarMemoProvider);

  String? get _login {
    final session = _ref.read(sessionControllerProvider);
    return session is SignedIn ? session.user.id : null;
  }

  bool _still(String login) => !_leaving && _login == login;

  Future<void> _once() async {
    final login = _login;
    if (login == null || _leaving) return;
    if (await _phone.access() != CalendarAccess.full) return;
    final api = _ref.read(apiClientProvider);
    final screen = await api.get('/api/v1/student/calendar');
    if (!_still(login)) return;
    final apple = screen['apple'] as Map<String, dynamic>;
    final memo = _Memo.read(await _memo.read());
    if (apple['on_this_iphone'] == true) {
      if (memo == null || !memo.on || memo.login != login) {
        await _memo.write('on:$login');
      }
    } else if (memo != null &&
        !memo.on &&
        memo.login == login &&
        apple['on'] != true) {
      if (!await _turnOnAgain(login)) return;
    } else {
      // Off here: turned off elsewhere, or on another iPhone now.
      if (memo?.on ?? false) {
        await _phone.removeHiCoachCalendar();
        await _memo.clear();
      } else if (memo?.login == login) {
        await _memo.clear();
      }
      return;
    }
    if (!_still(login)) return;
    await _sendBusy(login);
    await _sync(login, confirming: false);
  }

  /// The same login signed in again on this phone: Apple Calendar goes back
  /// on, without asking. False when it can't now; a login whose calendar is
  /// Google's or another iPhone's meanwhile isn't asked again.
  Future<bool> _turnOnAgain(String login) async {
    try {
      await _ref
          .read(apiClientProvider)
          .put(
            '/api/v1/calendar/phone',
            body: {'phone_id': await phoneId(), 'replace': false},
          );
    } on ApiError catch (e) {
      if (e.code == 'calendar_other_on') await _memo.clear();
      return false;
    }
    if (!_still(login)) return false;
    await _memo.write('on:$login');
    return true;
  }

  Future<void> _sendBusy(String login) async {
    final now = _ref.read(clockProvider)();
    // shortcut: only the default calendar blocks; piece 5 adds the coach's
    // ticks (kept on the phone) and reads them here.
    final chosen = {
      for (final c in await _phone.calendars())
        if (c.isDefault && !c.hicoach) c.id,
    };
    final spans = await _phone.busySpans(
      chosen,
      from: now,
      to: now.add(busyAhead),
    );
    if (!_still(login)) return;
    await _ref
        .read(apiClientProvider)
        .put(
          '/api/v1/calendar/phone/busy',
          body: {
            'phone_id': await phoneId(),
            'spans': [for (final s in spans.take(most)) s.toJson()],
          },
        );
  }

  /// Sends what the HiCoach calendar holds and does what the server answers.
  /// After writing events, it sends them again at once ([confirming]), so the
  /// server sees them written and a deletion on the phone counts from then.
  Future<void> _sync(String login, {required bool confirming}) async {
    final now = _ref.read(clockProvider)();
    final from = now.subtract(eventsBehind);
    final to = now.add(eventsAhead);
    final found = await _phone.findHiCoachCalendar();
    final events = found
        ? await _phone.hicoachEvents(from: from, to: to)
        : const <HiCoachEvent>[];
    final sorted = [...events]
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    if (!_still(login)) return;
    final answer = SyncAnswer.fromJson(
      await _ref
          .read(apiClientProvider)
          .post(
            '/api/v1/calendar/phone/sync',
            body: {
              'phone_id': await phoneId(),
              'calendar_found': found,
              'events': [for (final e in sorted.take(most)) e.toJson()],
            },
          ),
    );
    if (!_still(login)) return;
    if (!answer.makeCalendar && answer.put.isEmpty && answer.remove.isEmpty) {
      return;
    }
    await _phone.apply(answer, from: from, to: to);
    if (answer.put.isNotEmpty && !confirming) {
      await _sync(login, confirming: true);
    }
  }

  void _dispose() => _timer?.cancel();
}

/// What [appleCalendarMemoProvider] holds.
class _Memo {
  const _Memo(this.on, this.login);

  static _Memo? read(String? kept) => switch (kept?.split(':')) {
    ['on', final login] when login.isNotEmpty => _Memo(true, login),
    ['back', final login] when login.isNotEmpty => _Memo(false, login),
    _ => null,
  };

  /// On here now; false: on when [login] signed out.
  final bool on;
  final String login;
}
