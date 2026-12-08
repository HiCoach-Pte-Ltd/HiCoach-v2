import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../api/api_error.dart';

/// The signed-in person, as the API returns them.
class User {
  const User({
    required this.id,
    required this.name,
    required this.roles,
    this.whatsappNumber,
  });

  factory User.fromJson(Map<String, dynamic> json) => User(
    id: json['id'] as String,
    name: json['name'] as String,
    roles: List<String>.from(json['roles'] as List),
    whatsappNumber: json['whatsapp_number'] as String?,
  );

  final String id;
  final String name;
  final List<String> roles;

  /// "+6591234567"; null until the person has given it (they are asked right
  /// after signing in).
  final String? whatsappNumber;

  bool get isCoach => roles.contains('coach');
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
  const SignedOut();
}

class SignedIn extends SessionState {
  const SignedIn(this.user);

  final User user;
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

  /// Checks a saved token. 200 signs in, 401 clears it, anything else
  /// (no connection, server trouble, an answer the app cannot read) keeps it
  /// and waits for a retry.
  Future<void> restore() async {
    state = const Restoring();
    _expiry = null;
    final tokens = ref.read(tokenStoreProvider);
    final String? token;
    try {
      token = await tokens.read();
    } on Object {
      // Unreadable storage (e.g. after a backup restore): start clean rather
      // than loop on it.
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
      final body = await ref.read(apiClientProvider).get('/api/v1/me');
      state = SignedIn(User.fromJson(body['user'] as Map<String, dynamic>));
    } on ApiError catch (e) {
      if (e.status == 401) {
        // The API client has already reported this 401; wait for that.
        await (_expiry ?? expire(token));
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

  /// Returns false when the person cancelled the Google sheet. Throws
  /// [GooglePasswordNeeded] when the existing login's password is needed
  /// first (see [linkGoogleWithPassword]); other failures throw [ApiError].
  Future<bool> signInWithGoogle() async {
    final idToken = await ref.read(socialSignInProvider).googleIdToken();
    if (idToken == null) return false;
    try {
      await _signIn('/api/v1/sessions/google', {'id_token': idToken});
    } on ApiError catch (e) {
      final email = e.details['email'];
      if (e.code == 'password_needed' && email is String) {
        throw GooglePasswordNeeded(email: email, idToken: idToken);
      }
      rethrow;
    }
    return true;
  }

  /// Sends the Google token again with the existing login's password, which
  /// links Google to it and signs in. Throws [ApiError] (`invalid_login` for a
  /// wrong password). The password is never logged.
  Future<void> linkGoogleWithPassword(String idToken, String password) =>
      _signIn('/api/v1/sessions/google', {
        'id_token': idToken,
        'password': password,
      });

  /// Returns false when the person cancelled the Apple sheet.
  Future<bool> signInWithApple() async {
    final result = await ref.read(socialSignInProvider).apple();
    if (result == null) return false;
    await _signIn('/api/v1/sessions/apple', {
      'identity_token': result.identityToken,
      if (result.name != null) 'name': result.name,
    });
    return true;
  }

  Future<void> _signIn(String path, Map<String, dynamic> body) async {
    final answer = await ref.read(apiClientProvider).post(path, body: body);
    // Read the whole answer before saving anything.
    final token = answer['token'] as String;
    final user = User.fromJson(answer['user'] as Map<String, dynamic>);
    await ref.read(tokenStoreProvider).write(token);
    state = SignedIn(user);
  }

  /// Makes the signed-in login a coach with a coach profile (spec, "Becoming
  /// a coach": a login that signs in to the coach app is made a coach at
  /// once). The router then leaves the holding screen for the set-up path.
  /// Throws [ApiError] when it fails; nothing changes here then.
  Future<void> becomeCoach() async {
    final answer = await ref
        .read(apiClientProvider)
        .post('/api/v1/coach/profile');
    final user = answer['user'];
    if (user is! Map<String, dynamic>) {
      throw const FormatException('"user" must be an object');
    }
    if (state is SignedIn) state = SignedIn(User.fromJson(user));
  }

  /// Saves the WhatsApp number as [typed] ("9123 4567" or with a country
  /// code). Throws [ApiError] (`422 invalid_number`, with the API's message)
  /// when it doesn't look like a number; nothing changes here then.
  Future<void> saveWhatsappNumber(String typed) async {
    final answer = await ref
        .read(apiClientProvider)
        .patch('/api/v1/me', body: {'whatsapp_number': typed.trim()});
    final user = answer['user'];
    if (user is! Map<String, dynamic>) {
      throw const FormatException('"user" must be an object');
    }
    if (state is SignedIn) state = SignedIn(User.fromJson(user));
  }

  /// Ends the session on the server, then clears the token here even if that
  /// call fails (the person asked to sign out).
  Future<void> signOut() async {
    try {
      await ref.read(apiClientProvider).delete('/api/v1/session');
    } on ApiError {
      // Offline or already expired: signing out here is still right.
    }
    try {
      await ref.read(tokenStoreProvider).clear();
    } finally {
      state = const SignedOut();
    }
  }

  /// The API answered 401 to a request sent with [sentToken].
  void onUnauthorized(String? sentToken) => _expiry = expire(sentToken);

  /// Forgets the saved token and goes to Sign in, with no error screen, but
  /// only if it is still the token that was refused: a late 401 for an old
  /// token must not sign out a newer sign-in.
  Future<void> expire(String? sentToken) async {
    final tokens = ref.read(tokenStoreProvider);
    try {
      if (await tokens.read() != sentToken) return;
      await tokens.clear();
    } on Object {
      // Storage trouble: still leave the session; the token is refused anyway.
    }
    state = const SignedOut();
  }
}
