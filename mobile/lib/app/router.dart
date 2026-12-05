import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/auth/session_controller.dart';
import '../features/auth/email_sign_in_screen.dart';
import '../features/auth/holding_screen.dart';
import '../features/auth/restore_screen.dart';
import '../features/auth/sign_in_screen.dart';
import '../features/home/coming_later_screen.dart';
import '../features/home/home_screen.dart';
import 'theme/hicoach_text.dart';
import 'theme/hicoach_theme.dart';

abstract final class Routes {
  static const starting = '/starting';
  static const signIn = '/sign-in';
  static const signInEmail = '/sign-in/email';
  static const holding = '/coach-setup';
  static const home = '/home';
  static const schedule = '/schedule';
  static const students = '/students';
  static const messages = '/messages';
  static const wallet = '/wallet';

  /// The screen behind each coach tab: Home, Schedule, Students, Messages,
  /// Wallet.
  static String forTab(int index) =>
      const [home, schedule, students, messages, wallet][index];
}

/// Screens a signed-in person never sees.
const _signedOutOnly = {Routes.starting, Routes.signIn, Routes.signInEmail};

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
    GoRoute(path: Routes.holding, builder: (_, _) => const HoldingScreen()),
    GoRoute(path: Routes.home, builder: (_, _) => const HomeScreen()),
    GoRoute(
      path: Routes.schedule,
      builder: (_, _) => const _Placeholder('Schedule'),
    ),
    GoRoute(
      path: Routes.students,
      builder: (_, _) => const ComingLaterScreen(tabIndex: 2, name: 'Students'),
    ),
    GoRoute(
      path: Routes.messages,
      builder: (_, _) => const ComingLaterScreen(tabIndex: 3, name: 'Messages'),
    ),
    GoRoute(
      path: Routes.wallet,
      builder: (_, _) => const ComingLaterScreen(tabIndex: 4, name: 'Wallet'),
    ),
  ],
);

String? _redirect(SessionState session, String path) {
  String? to(String target) => path == target ? null : target;
  return switch (session) {
    Restoring() || RestoreFailed() => to(Routes.starting),
    SignedOut() =>
      path == Routes.signIn || path == Routes.signInEmail
          ? null
          : Routes.signIn,
    SignedIn(:final user) when !user.isCoach => to(Routes.holding),
    SignedIn() =>
      _signedOutOnly.contains(path) || path == Routes.holding
          ? Routes.home
          : null,
  };
}

/// Stands in for a screen a later task builds.
class _Placeholder extends StatelessWidget {
  const _Placeholder(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(HiCoachShape.margin),
          child: Text(title, style: HiCoachText.title1),
        ),
      ),
    );
  }
}
