import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../api/api_error.dart';
import '../models/json_fields.dart' show jsonString;
import '../models/short_name.dart';
import '../offline/last_loaded.dart' show showKeptAfter;
import '../push/push_devices.dart';

/// The two sides of the app: the coach's screens, and those of a student or
/// parent (docs/requirements.md, "Student screens in the phone app").
enum Side { coach, student }

/// The signed-in person, as the API returns them.
class User {
  const User({
    required this.id,
    required this.name,
    required this.sides,
    this.whatsappNumber,
    this.nameNeeded = false,
    this.parentQuestion,
    this.hasPassword = false,
  });

  factory User.fromJson(Map<String, dynamic> json) => User(
    id: json['id'] as String,
    name: json['name'] as String,
    sides: [
      for (final side in Side.values)
        if ((json['sides'] as List).contains(side.name)) side,
    ],
    whatsappNumber: json['whatsapp_number'] as String?,
    nameNeeded: json['name_needed'] == true,
    parentQuestion: switch (json['parent_question']) {
      final Map<String, dynamic> ask => ParentQuestion.fromJson(ask),
      _ => null,
    },
    hasPassword: json['has_password'] == true,
  );

  final String id;
  final String name;

  /// The sides this login has, the coach side first; empty for someone new,
  /// who is asked how they will use HiCoach. The server works it out.
  final List<Side> sides;

  /// "+6591234567"; null until the person has given it (they are asked right
  /// after signing in).
  final String? whatsappNumber;

  /// True for a login moved from the old app without a name: it was given
  /// the start of its email, and is asked for a real name right after
  /// signing in, before the WhatsApp number. Read leniently, so an older
  /// server that doesn't send it asks nothing.
  final bool nameNeeded;

  /// Asked first of one of the old app's students under 18: a parent takes
  /// the login over. Null when there is nothing to ask.
  final ParentQuestion? parentQuestion;

  /// False for a login with Google or Apple only, which has no password to
  /// change.
  final bool hasPassword;

  /// "Lisa" for "Lisa Moh", to greet them with.
  String get firstName => shortName(name);
}

/// The question that hands the login of a student under 18 to a parent, in
/// the server's words (docs/requirements.md, "Sign-in").
class ParentQuestion {
  const ParentQuestion({
    required this.title,
    required this.lines,
    required this.email,
    required this.newPassword,
    required this.tick,
    required this.helpLine,
    required this.helpLabel,
    required this.helpUrl,
  });

  factory ParentQuestion.fromJson(Map<String, dynamic> json) {
    final help = json['help'] as Map<String, dynamic>;
    return ParentQuestion(
      title: json['title'] as String,
      lines: (json['lines'] as List).cast<String>(),
      email: json['email'] as String,
      newPassword: json['new_password'] as String,
      tick: json['tick'] as String,
      helpLine: help['line'] as String,
      helpLabel: help['label'] as String,
      helpUrl: Uri.parse(help['url'] as String),
    );
  }

  final String title;
  final List<String> lines;

  /// Under the parent's email.
  final String email;

  /// Under the new password.
  final String newPassword;

  /// Beside the box to tick.
  final String tick;

  /// The way to HiCoach's staff, on WhatsApp.
  final String helpLine;
  final String helpLabel;
  final Uri helpUrl;
}

/// Google sign-in found an existing HiCoach login with this email that Google
/// does not vouch for: the person enters that login's password once, and the
/// same Google [idToken] is sent again with it. The token is only kept in
/// memory.
class GooglePasswordNeeded implements Exception {
  const GooglePasswordNeeded({required this.email, required this.idToken});

  final String email;
  final String idToken;

  @override
  String toString() => 'GooglePasswordNeeded($email)';
}

/// Google or Apple sign-in found a HiCoach account, moved from the old app,
/// under another email. Nobody is signed in yet: the API has emailed a code
/// to that account's address, and [confirmation] with the code finishes the
/// sign-in (docs/requirements.md, "Google and Apple for accounts moved from
/// v1"). [confirmation] is only kept in memory.
class EmailCodeNeeded implements Exception {
  const EmailCodeNeeded({
    required this.provider,
    required this.confirmation,
    required this.rules,
  });

  /// "Google" or "Apple".
  final String provider;

  /// What the API gave for this sign-in; it stands for 30 minutes, or until
  /// the sign-in is finished. Kept in memory only, by the code screen.
  final String confirmation;
  final SignInCodeRules rules;

  @override
  String toString() => 'EmailCodeNeeded($provider)';
}

/// Google or Apple sign-in found nobody: an account is made only for someone
/// of 18 or over (docs/requirements.md, "Sign-in"). [make] sends the same
/// sign-in again, saying so, which makes the account and signs in; it throws
/// [ApiError]. What it sends is only kept in memory.
class AdultNeeded implements Exception {
  const AdultNeeded(this.make);

  final Future<void> Function() make;

  @override
  String toString() => 'AdultNeeded';
}

/// What the API says when a sign-in code is asked for: where it went (the
/// address masked, "t•••@o•••.sg"), how many digits it has and how long it
/// lasts.
typedef SignInCodeRules = ({
  String sentTo,
  int codeDigits,
  int codeLastsMinutes,
});

/// What the API says when a forgotten-password code is asked for: how many
/// digits the code has, how long it lasts and the shortest password it takes.
typedef PasswordCodeRules = ({
  int codeDigits,
  int codeLastsMinutes,
  int passwordMinLength,
});

sealed class SessionState {
  const SessionState();
}

/// Launch: checking a saved token with the API.
class Restoring extends SessionState {
  const Restoring();
}

/// The saved token could not be checked (offline or a server problem). The
/// token is kept; the person can try again.
class RestoreFailed extends SessionState {
  const RestoreFailed();
}

class SignedOut extends SessionState {
  const SignedOut({this.notice, this.ranOut});

  /// Why the session ended, in the API's words, when the person should be
  /// told: their account has been switched off, or their sign-in ran out.
  /// Shown on the sign-in screen.
  final String? notice;

  /// The login whose sign-in ran out while they were using the app: signing in
  /// as them again goes back to the screen they were on.
  final String? ranOut;
}

class SignedIn extends SessionState {
  /// Opens the [last] side used, when this login still has it; otherwise the
  /// first it has.
  SignedIn(this.user, {Side? last, this.restored = false, this.kept = false})
    : side = user.sides.contains(last) ? last : user.sides.firstOrNull;

  final User user;

  /// The side being used; null until a new person has chosen one.
  final Side? side;

  /// Signing up isn't finished: something is still asked before the app opens
  /// (the router's `_redirect`).
  bool get signingUp =>
      side == null ||
      user.parentQuestion != null ||
      user.nameNeeded ||
      user.whatsappNumber == null;

  /// Opened with the sign-in saved on this device, not by signing in now.
  final bool restored;

  /// Opened as the login last loaded, before the server had answered.
  final bool kept;
}

final sessionControllerProvider =
    NotifierProvider<SessionController, SessionState>(SessionController.new);

/// Owns who is signed in. The router follows its state.
class SessionController extends Notifier<SessionState> {
  @override
  SessionState build() {
    // Not inside build: the API client may call back into this controller.
    Future.microtask(restore);
    return const Restoring();
  }

  Future<void>? _expiry;

  DateTime? _openedAt;

  /// How much of [showKeptAfter] is left for the first screen: checking the
  /// sign-in comes out of the same 5 seconds. Every later screen has them all.
  Duration takeWait() {
    final opened = _openedAt;
    _openedAt = null;
    if (opened == null) return showKeptAfter;
    final gone = ref.read(clockProvider)().difference(opened);
    // Longer ago, or the phone's clock was set: not the first screen's wait.
    if (gone.isNegative || gone > showKeptAfter * 2) return showKeptAfter;
    return gone < showKeptAfter ? showKeptAfter - gone : Duration.zero;
  }

  /// Every token is plain letters, digits and signs. The phone refuses to send
  /// anything else, which would read as "Can't reach HiCoach" at every try.
  static final _canBeSent = RegExp(r'^[\x20-\x7e]*$');

  /// Checks a saved token. 200 signs in, 401 clears it, anything else
  /// (no connection, server trouble, an answer the app cannot read) keeps it
  /// and waits for a retry. With no connection they still get in, as the
  /// login last loaded: Home, and a coach's Schedule, are kept on the phone
  /// (docs/requirements.md, "No signal"), also when no answer has come after
  /// [showKeptAfter]. A sign-in the server has ended closes at the first
  /// answer.
  Future<void> restore() async {
    state = const Restoring();
    _expiry = null;
    _openedAt = ref.read(clockProvider)();
    final tokens = ref.read(tokenStoreProvider);
    final String? token;
    try {
      token = await tokens.read();
      if (token != null && !_canBeSent.hasMatch(token)) {
        throw const FormatException('Not a token');
      }
    } on Object {
      // Unreadable storage (e.g. after a backup restore), or something no
      // request can carry: start clean rather than loop on it.
      try {
        await tokens.clear();
      } on Object {
        // Nothing more to do; the person signs in again.
      }
      state = const SignedOut();
      return;
    }
    if (token == null) {
      state = const SignedOut();
      return;
    }
    try {
      final answer = ref.read(apiClientProvider).get('/api/v1/me');
      SignedIn? early;
      final body = await answer.timeout(
        showKeptAfter,
        onTimeout: () async {
          early = await _keptLogin();
          return early == null ? answer : const {};
        },
      );
      if (early case final kept?) {
        // The answer is still awaited for one thing: a sign-in that has ended,
        // which the API client reports by itself.
        if (state is Restoring) state = kept;
        return;
      }
      final user = await _keepLogin(body);
      state = SignedIn(user, last: await _lastSide(), restored: true);
    } on ApiError catch (e) {
      final kept = e.status == 0 ? await _keptLogin() : null;
      if (e.status == 401) {
        // The API client has already reported this 401; wait for that.
        await (_expiry ?? expire(token));
      } else if (kept != null) {
        state = kept;
      } else {
        state = const RestoreFailed();
      }
    } on Object {
      state = const RestoreFailed();
    }
  }

  /// Throws [ApiError] on a failed sign-in (`invalid_login`, `invalid_token`,
  /// `provider_unavailable`, `network_error`). The password is never logged.
  Future<void> signInWithEmail(String email, String password) => _signIn(
    '/api/v1/sessions',
    {'email': email.trim(), 'password': password},
  );

  /// The last forgotten-password code asked for, so that someone who left the
  /// screen to read the email can come back to the box for the code. Gone once
  /// somebody signs in, and when the app is closed: it isn't kept on the phone.
  ({String email, PasswordCodeRules rules})? passwordCodeAsked;

  /// Asks for a forgotten-password code by email. The API answers the same
  /// whether or not the email has an account. Throws [ApiError]
  /// (`too_many_tries`, `network_error`).
  Future<PasswordCodeRules> askForPasswordCode(String email) async {
    final answer = await ref
        .read(apiClientProvider)
        .post(
          '/api/v1/password_resets',
          body: {'email': email.trim()},
          asks: true,
        );
    final rules = (
      codeDigits: answer['code_digits'] as int,
      codeLastsMinutes: answer['code_lasts_minutes'] as int,
      passwordMinLength: answer['password_min_length'] as int,
    );
    passwordCodeAsked = (email: email.trim(), rules: rules);
    return rules;
  }

  /// Sets a new password with the emailed code, which signs in. Throws
  /// [ApiError] (`invalid_code`, `invalid_password`, `too_many_tries`). The
  /// code and the password are never logged.
  Future<void> resetPassword(String email, String code, String password) =>
      _signIn('/api/v1/password_resets/finish', {
        'email': email.trim(),
        'code': code,
        'password': password,
      });

  /// Returns false when the person cancelled the Google sheet. Throws
  /// [GooglePasswordNeeded] when the existing login's password is needed
  /// first (see [linkGoogleWithPassword]), [EmailCodeNeeded] when a code from
  /// the account's email is (see [signInWithCode]) and [AdultNeeded] for
  /// someone new; other failures throw [ApiError]. In the browser Google's own
  /// button has already given [answer], its ID token.
  Future<bool> signInWithGoogle({String? answer}) async {
    final idToken =
        answer ?? await ref.read(socialSignInProvider).googleIdToken();
    if (idToken == null) return false;
    const path = '/api/v1/sessions/google';
    // `adult`: this app can ask someone new if they are 18 or over.
    final body = {'id_token': idToken, 'adult': false};
    try {
      await _signIn(path, body);
    } on ApiError catch (e) {
      _askForAdultIfNeeded(e, path, body);
      final email = e.details['email'];
      if (e.code == 'password_needed' && email is String) {
        throw GooglePasswordNeeded(email: email, idToken: idToken);
      }
      await _askForCodeIfNeeded(e, 'Google');
      rethrow;
    }
    return true;
  }

  /// When the sign-in answered `adult_needed`: throws [AdultNeeded].
  void _askForAdultIfNeeded(
    ApiError e,
    String path,
    Map<String, dynamic> body,
  ) {
    if (e.code != 'adult_needed') return;
    throw AdultNeeded(() => _signIn(path, {...body, 'adult': true}));
  }

  /// When the sign-in answered `email_code_needed`: asks for the code and
  /// throws [EmailCodeNeeded]. An ask that fails throws its own [ApiError]
  /// (`too_many_tries`, `network_error`).
  Future<void> _askForCodeIfNeeded(ApiError e, String provider) async {
    final confirmation = e.details['confirmation'];
    if (e.code != 'email_code_needed' || confirmation is! String) return;
    throw EmailCodeNeeded(
      provider: provider,
      confirmation: confirmation,
      rules: await askForSignInCode(confirmation),
    );
  }

  /// Asks for a sign-in code, which goes to the account's email. Throws
  /// [ApiError] (`sign_in_again` once the sign-in has ended: over 30 minutes
  /// old, or finished already; `too_many_tries`, `network_error`).
  Future<SignInCodeRules> askForSignInCode(String confirmation) async {
    final answer = await ref
        .read(apiClientProvider)
        .post(
          '/api/v1/sign_in_codes',
          body: {'confirmation': confirmation},
          asks: true,
        );
    return (
      sentTo: answer['sent_to'] as String,
      codeDigits: answer['code_digits'] as int,
      codeLastsMinutes: answer['code_lasts_minutes'] as int,
    );
  }

  /// Finishes a Google or Apple sign-in with the emailed code. Throws
  /// [ApiError] (`invalid_code`, `sign_in_again`, `too_many_tries`). The code
  /// is never logged.
  Future<void> signInWithCode(String confirmation, String code) => _signIn(
    '/api/v1/sign_in_codes/finish',
    {'confirmation': confirmation, 'code': code},
  );

  /// Sends the Google token again with the existing login's password, which
  /// links Google to it and signs in. Throws [ApiError] (`invalid_login` for a
  /// wrong password). The password is never logged.
  Future<void> linkGoogleWithPassword(String idToken, String password) =>
      _signIn('/api/v1/sessions/google', {
        'id_token': idToken,
        'password': password,
        'adult': false,
      });

  /// Returns false when the person cancelled the Apple sheet. Throws
  /// [EmailCodeNeeded] and [AdultNeeded] as [signInWithGoogle] does.
  Future<bool> signInWithApple() async {
    final result = await ref.read(socialSignInProvider).apple();
    if (result == null) return false;
    const path = '/api/v1/sessions/apple';
    final body = {
      'identity_token': result.identityToken,
      'name': ?result.name,
      'authorization_code': ?result.authorizationCode,
      'redirect_uri': ?result.redirectUri,
      'adult': false,
    };
    try {
      await _signIn(path, body);
    } on ApiError catch (e) {
      _askForAdultIfNeeded(e, path, body);
      await _askForCodeIfNeeded(e, 'Apple');
      rethrow;
    }
    return true;
  }

  Future<void> _signIn(String path, Map<String, dynamic> body) async {
    final answer = await ref
        .read(apiClientProvider)
        .post(path, body: body, asks: true);
    // Read the whole answer before saving anything.
    final token = answer['token'] as String;
    final user = _userIn(answer);
    await ref.read(tokenStoreProvider).write(token);
    await _keepLogin(answer);
    passwordCodeAsked = null;
    state = SignedIn(user, last: await _lastSide());
  }

  /// The side used last on this phone; null when there is none, or it can't
  /// be read.
  Future<Side?> _lastSide() async {
    try {
      return Side.values.asNameMap()[await ref
          .read(lastSideStoreProvider)
          .read()];
    } on Object {
      return null;
    }
  }

  /// Opens the other side of the app, for someone who is both, and remembers
  /// it on this phone.
  void useSide(Side side) {
    final now = state;
    if (now is SignedIn) _open(now.user, side);
  }

  void _open(User user, Side side) {
    state = SignedIn(user, last: side);
    // Not remembering it only means the other side opens next time.
    ref.read(lastSideStoreProvider).write(side.name).ignore();
  }

  /// Makes the signed-in login a coach with a coach profile, once they have
  /// picked "I'm a coach" or "Start coaching on HiCoach". The router then
  /// leaves the holding screen for the set-up path. Throws [ApiError] when it
  /// fails; nothing changes here then.
  Future<void> becomeCoach() => _become(Side.coach, '/api/v1/coach/profile');

  /// Keeps the answer "I'm a student or parent" on the server, so a new
  /// person isn't asked again. Throws as [becomeCoach] does.
  Future<void> becomeStudent() =>
      _become(Side.student, '/api/v1/student/profile');

  Future<void> _become(Side side, String path) async {
    final user = await _keepLogin(
      await ref.read(apiClientProvider).post(path, asks: true),
    );
    if (state is SignedIn) _open(user, side);
  }

  User _userIn(Map<String, dynamic> answer) {
    final json = answer['user'];
    if (json is! Map<String, dynamic>) {
      throw const FormatException('"user" must be an object');
    }
    return User.fromJson(json);
  }

  /// The login in an answer, kept on the phone for the next start with no
  /// signal. One write at a time: in a browser, two at once on a first
  /// sign-in would each make their own key, and one couldn't be read again.
  Future<User> _keepLogin(Map<String, dynamic> answer) async {
    final user = _userIn(answer);
    try {
      await ref.read(lastLoginStoreProvider).write(jsonEncode(answer['user']));
    } on Object {
      // Not keeping it only means the app needs a connection to open.
    }
    return user;
  }

  /// The login kept from before; null when there is none, it can't be read or
  /// it has no side to open on.
  Future<SignedIn?> _keptLogin() async {
    try {
      final raw = await ref.read(lastLoginStoreProvider).read();
      if (raw == null) return null;
      final user = User.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      final kept = SignedIn(user, last: await _lastSide(), kept: true);
      return kept.side == null ? null : kept;
    } on Object {
      return null;
    }
  }

  /// Saves the WhatsApp number as [typed] ("9123 4567" or with a country
  /// code). Throws [ApiError] (`422 invalid_number`, with the API's message)
  /// when it doesn't look like a number; nothing changes here then.
  Future<void> saveWhatsappNumber(String typed) async {
    final answer = await ref
        .read(apiClientProvider)
        .patch(
          '/api/v1/me',
          body: {'whatsapp_number': typed.trim()},
          asks: true,
        );
    final user = await _keepLogin(answer);
    final now = state;
    if (now is SignedIn) state = SignedIn(user, last: now.side);
  }

  /// Reads the login again when the app comes back from the background: the
  /// name or the WhatsApp number may have been changed on another phone or
  /// computer. With no answer the app keeps what it has.
  Future<void> readAgain() async {
    final before = state;
    if (before is! SignedIn) return;
    try {
      final answer = await ref.read(apiClientProvider).get('/api/v1/me');
      final User(:name, :whatsappNumber) = before.user;
      final user = _userIn(answer);
      if (user.name == name && user.whatsappNumber == whatsappNumber) return;
      // Something was changed here meanwhile: that is the newer one.
      if (!identical(state, before)) return;
      await _keepLogin(answer);
      if (identical(state, before)) {
        state = SignedIn(user, last: before.side, restored: before.restored);
      }
    } on Object {
      // Asked again the next time.
    }
  }

  /// Sets a new password with the [current] one. This phone stays signed in
  /// and every other phone and browser is signed out. Throws [ApiError]
  /// (`wrong_password`, `invalid_password`, `too_many_tries`). The passwords
  /// are never logged.
  Future<void> changePassword(String current, String password) => ref
      .read(apiClientProvider)
      .post(
        '/api/v1/me/password',
        body: {'current_password': current, 'password': password},
      );

  /// Saves the name asked of a login moved from the old app without one.
  Future<void> saveName(String typed) async {
    final answer = await ref
        .read(apiClientProvider)
        .patch('/api/v1/me', body: {'name': typed.trim()}, asks: true);
    await _changed(answer);
  }

  /// Asks for a code to a parent's own [email], before they take over the
  /// login ([takeOverAsParent]). Throws [ApiError] (`invalid_email`,
  /// `email_off`, `too_many_tries`).
  Future<SignInCodeRules> askForParentCode(String email) async {
    final answer = await ref
        .read(apiClientProvider)
        .post(
          '/api/v1/me/parent/code',
          body: {'email': email.trim()},
          asks: true,
        );
    return (
      sentTo: answer['sent_to'] as String,
      codeDigits: answer['code_digits'] as int,
      codeLastsMinutes: answer['code_lasts_minutes'] as int,
    );
  }

  /// A parent, by the name [typed], takes over the login of a student under
  /// 18, having ticked that they are 18 or over ([User.parentQuestion]). The
  /// login gets their [email], shown to be theirs by the [code] sent there,
  /// and their [password]. The API ends every sign-in, so this phone goes to
  /// Sign in with its words. Throws [ApiError] (`invalid_name`,
  /// `invalid_password`, `invalid_code`, `email_taken`, `too_many_tries`). The
  /// code and the password are never logged.
  Future<void> takeOverAsParent(
    String typed, {
    required String email,
    required String code,
    required String password,
  }) async {
    final answer = await ref
        .read(apiClientProvider)
        .post(
          '/api/v1/me/parent',
          body: {
            'email': email,
            'code': code,
            'name': typed.trim(),
            'adult': true,
            'password': password,
          },
        );
    if (answer['notice'] case final String notice) return closed(notice);
    await _changed(answer);
  }

  Future<void> _changed(Map<String, dynamic> answer) async {
    final user = await _keepLogin(answer);
    final now = state;
    if (now is SignedIn) state = SignedIn(user, last: now.side);
  }

  /// Removes this phone from push and ends the session on the server, then
  /// clears the token here even if those calls fail (the person asked to sign
  /// out).
  Future<void> signOut() async {
    await ref.read(pushDevicesProvider).forget();
    try {
      await ref.read(apiClientProvider).delete('/api/v1/session');
    } on ApiError {
      // Offline or already expired: signing out here is still right.
    }
    try {
      await ref.read(tokenStoreProvider).clear();
    } finally {
      await _forgetKeptScreens();
      state = const SignedOut();
    }
  }

  /// "Sign out on all phones": the API ends every sign-in of this login, here
  /// too. Throws [ApiError] when it couldn't.
  Future<void> signOutEverywhere() async {
    final answer = await ref.read(apiClientProvider).delete('/api/v1/sessions');
    await closed(jsonString(answer, 'notice'));
  }

  /// Deletes the login and screens kept for no signal, the words of a class
  /// not made yet, hours not saved, the page a photo was being picked on, a link that
  /// waited and the area Find a coach was set to, so the next person on this phone never sees them.
  Future<void> _forgetKeptScreens() async {
    for (final store in [
      ref.read(lastLoginStoreProvider),
      ref.read(lastHomeStoreProvider),
      ref.read(lastScheduleStoreProvider),
      ref.read(lastStudentHomeStoreProvider),
      ref.read(classWordsStoreProvider),
      ref.read(changedHoursStoreProvider),
      ref.read(pickingStoreProvider),
      ref.read(waitingLinkStoreProvider),
      ref.read(lastAreaStoreProvider),
    ]) {
      try {
        await store.clear();
      } on Object {
        // Each copy is kept with its login and never shown to another.
      }
    }
  }

  /// The API answered 401 to a request sent with [sentToken]. Someone whose
  /// account has been switched off, or whose sign-in ran out, is told so on the
  /// sign-in screen.
  void onUnauthorized(String? sentToken, ApiError error) => _expiry = expire(
    sentToken,
    notice: const {'account_switched_off', _ranOut}.contains(error.code)
        ? error.message
        : null,
    ranOut: error.code == _ranOut,
  );

  static const _ranOut = 'sign_in_ran_out';

  /// The API has ended every sign-in (the account was closed, a parent took it
  /// over, or the person signed out on all phones), so this phone forgets its
  /// token and the sign-in screen says the API's [notice].
  Future<void> closed(String notice) async {
    try {
      await ref.read(tokenStoreProvider).clear();
    } on Object {
      // Storage trouble: still leave the session; the token is refused anyway.
    }
    await _leave(notice: notice);
  }

  /// Forgets the saved token and goes to Sign in, with no error screen, but
  /// only if it is still the token that was refused: a late 401 for an old
  /// token must not sign out a newer sign-in.
  Future<void> expire(
    String? sentToken, {
    String? notice,
    bool ranOut = false,
  }) async {
    final tokens = ref.read(tokenStoreProvider);
    try {
      if (await tokens.read() != sentToken) return;
      await tokens.clear();
    } on Object {
      // Storage trouble: still leave the session; the token is refused anyway.
    }
    await _leave(notice: notice, ranOut: ranOut);
  }

  Future<void> _leave({String? notice, bool ranOut = false}) async {
    await _forgetKeptScreens();
    final was = state;
    // Another request refused in the same moment, with no reason to tell: the
    // sign-in screen keeps the one it already says.
    if (was is SignedOut && notice == null) return;
    state = SignedOut(
      notice: notice,
      ranOut: ranOut && was is SignedIn ? was.user.id : null,
    );
  }
}
