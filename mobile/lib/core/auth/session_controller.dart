import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../api/api_error.dart';

/// The signed-in person, as the API returns them.
class User {
  const User({required this.id, required this.name, required this.roles});

  factory User.fromJson(Map<String, dynamic> json) => User(
    id: json['id'] as String,
    name: json['name'] as String,
    roles: List<String>.from(json['roles'] as List),
  );

  final String id;
  final String name;
  final List<String> roles;

  bool get isCoach => roles.contains('coach');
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

  /// Checks a saved token. 200 signs in, 401 clears it, anything else
  /// (no connection, server trouble) keeps it and waits for a retry.
  Future<void> restore() async {
    state = const Restoring();
    final tokens = ref.read(tokenStoreProvider);
    if (await tokens.read() == null) {
      state = const SignedOut();
      return;
    }
    try {
      final body = await ref.read(apiClientProvider).get('/api/v1/me');
      state = SignedIn(User.fromJson(body['user'] as Map<String, dynamic>));
    } on ApiError catch (e) {
      if (e.status == 401) {
        await expire();
      } else {
        state = const RestoreFailed();
      }
    }
  }

  /// Throws [ApiError] on a failed sign-in (`invalid_login`, `invalid_token`,
  /// `provider_unavailable`, `network_error`). The password is never logged.
  Future<void> signInWithEmail(String email, String password) => _signIn(
    '/api/v1/sessions',
    {'email': email.trim(), 'password': password},
  );

  /// Returns false when the person cancelled the Google sheet.
  Future<bool> signInWithGoogle() async {
    final idToken = await ref.read(socialSignInProvider).googleIdToken();
    if (idToken == null) return false;
    await _signIn('/api/v1/sessions/google', {'id_token': idToken});
    return true;
  }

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
    await ref.read(tokenStoreProvider).write(answer['token'] as String);
    state = SignedIn(User.fromJson(answer['user'] as Map<String, dynamic>));
  }

  /// Ends the session on the server, then clears the token here even if that
  /// call fails (the person asked to sign out).
  Future<void> signOut() async {
    try {
      await ref.read(apiClientProvider).delete('/api/v1/session');
    } on ApiError {
      // Offline or already expired: signing out here is still right.
    }
    await expire();
  }

  /// The token is no longer good (the API answered 401): forget it and go to
  /// Sign in, with no error screen.
  Future<void> expire() async {
    await ref.read(tokenStoreProvider).clear();
    state = const SignedOut();
  }
}
