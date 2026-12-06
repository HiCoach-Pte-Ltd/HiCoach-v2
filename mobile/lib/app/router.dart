import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/auth/session_controller.dart';
import '../features/auth/email_sign_in_screen.dart';
import '../features/auth/google_password_screen.dart';
import '../features/auth/holding_screen.dart';
import '../features/auth/reset_code_screen.dart';
import '../features/auth/reset_password_screen.dart';
import '../features/auth/restore_screen.dart';
import '../features/auth/sign_in_screen.dart';
import '../features/home/coming_later_screen.dart';
import '../features/home/home_screen.dart';
import '../features/schedule/schedule_screen.dart';

abstract final class Routes {
  static const starting = '/starting';
  static const signIn = '/sign-in';
  static const signInEmail = '/sign-in/email';

  /// Takes a [GooglePasswordNeeded] as `extra`.
  static const signInGooglePassword = '/sign-in/google-password';

  /// Forgotten password. Takes the email to fill in (a `String`) as `extra`,
  /// or nothing.
  static const signInReset = '/sign-in/reset';

  /// Takes the email the code was sent to (a `String`) as `extra`.
  static const signInResetCode = '/sign-in/reset/code';
  static const holding = '/coach-setup';
  static const home = '/home';
  static const schedule = '/schedule';
  static const students = '/students';
  static const messages = '/messages';
  static const wallet = '/wallet';

  /// Coming-later pages for actions whose journeys are built later. Only these
  /// routes change when the journeys land. `tab` is the tab to keep lit.
  static const lessonLink = '/lesson-link';
  static const invite = '/invite';

  static String lessonLinkFrom(int tab) => '$lessonLink?tab=$tab';
  static String inviteFrom(int tab) => '$invite?tab=$tab';

  /// The screen behind each coach tab: Home, Schedule, Students, Messages,
  /// Wallet.
  static String forTab(int index) =>
      const [home, schedule, students, messages, wallet][index];
}

/// Screens a signed-in person never sees.
const _signedOutOnly = {
  Routes.starting,
  Routes.signIn,
  Routes.signInEmail,
  Routes.signInGooglePassword,
  Routes.signInReset,
  Routes.signInResetCode,
};

/// The router, driven by who is signed in: signed out goes to Sign in, a coach
/// to Home, anyone else to the holding screen.
final routerProvider = Provider<GoRouter>((ref) {
  final changes = ValueNotifier<int>(0);
  ref.listen(sessionControllerProvider, (_, _) => changes.value++);
  ref.onDispose(changes.dispose);
  final router = buildRouter(
    session: () => ref.read(sessionControllerProvider),
    refresh: changes,
  );
  ref.onDispose(router.dispose);
  return router;
});

GoRouter buildRouter({
  required SessionState Function() session,
  required Listenable refresh,
  String initialLocation = Routes.home,
}) => GoRouter(
  initialLocation: initialLocation,
  refreshListenable: refresh,
  redirect: (context, state) => _redirect(session(), state.uri.path),
  routes: [
    GoRoute(path: Routes.starting, builder: (_, _) => const RestoreScreen()),
    GoRoute(path: Routes.signIn, builder: (_, _) => const SignInScreen()),
    GoRoute(
      path: Routes.signInEmail,
      builder: (_, _) => const EmailSignInScreen(),
    ),
    GoRoute(
      path: Routes.signInGooglePassword,
      // Without the pending Google sign-in (e.g. a restored route) there is
      // nothing to link: show Sign in.
      redirect: (_, state) =>
          state.extra is GooglePasswordNeeded ? null : Routes.signIn,
      builder: (_, state) =>
          GooglePasswordScreen(pending: state.extra! as GooglePasswordNeeded),
    ),
    GoRoute(
      path: Routes.signInReset,
      builder: (_, state) => ResetPasswordScreen(
        email: state.extra is String ? state.extra! as String : null,
      ),
    ),
    GoRoute(
      path: Routes.signInResetCode,
      // Without the email the code went to, start the reset again.
      redirect: (_, state) => state.extra is String ? null : Routes.signInReset,
      builder: (_, state) => ResetCodeScreen(email: state.extra! as String),
    ),
    GoRoute(path: Routes.holding, builder: (_, _) => const HoldingScreen()),
    GoRoute(path: Routes.home, builder: (_, _) => const HomeScreen()),
    GoRoute(path: Routes.schedule, builder: (_, _) => const ScheduleScreen()),
    GoRoute(
      path: Routes.students,
      builder: (_, _) => const ComingLaterScreen(tabIndex: 2, name: 'Students'),
    ),
    GoRoute(
      path: Routes.messages,
      builder: (_, _) => const ComingLaterScreen(tabIndex: 3, name: 'Messages'),
    ),
    GoRoute(
      path: Routes.lessonLink,
      builder: (_, state) => ComingLaterScreen(
        tabIndex: _tabParam(state),
        message: 'Lesson links are coming in a later update.',
      ),
    ),
    GoRoute(
      path: Routes.invite,
      builder: (_, state) => ComingLaterScreen(
        tabIndex: _tabParam(state),
        message: 'Inviting students is coming in a later update.',
      ),
    ),
    GoRoute(
      path: Routes.wallet,
      builder: (_, _) => const ComingLaterScreen(tabIndex: 4, name: 'Wallet'),
    ),
  ],
);

/// The tab named by `?tab=` (0 to 4), Home when it is missing or wrong.
int _tabParam(GoRouterState state) {
  final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '');
  return tab != null && tab >= 0 && tab <= 4 ? tab : 0;
}

String? _redirect(SessionState session, String path) {
  String? to(String target) => path == target ? null : target;
  return switch (session) {
    Restoring() || RestoreFailed() => to(Routes.starting),
    SignedOut() =>
      _signedOutOnly.contains(path) && path != Routes.starting
          ? null
          : Routes.signIn,
    SignedIn(:final user) when !user.isCoach => to(Routes.holding),
    SignedIn() =>
      _signedOutOnly.contains(path) || path == Routes.holding
          ? Routes.home
          : null,
  };
}
