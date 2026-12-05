import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'theme/hicoach_text.dart';
import 'theme/hicoach_theme.dart';
import 'welcome_screen.dart';

abstract final class Routes {
  static const welcome = '/';
  static const home = '/home';
  static const schedule = '/schedule';
}

GoRouter buildRouter({String initialLocation = Routes.welcome}) => GoRouter(
  initialLocation: initialLocation,
  routes: [
    GoRoute(path: Routes.welcome, builder: (_, _) => const WelcomeScreen()),
    GoRoute(path: Routes.home, builder: (_, _) => const _Placeholder('Home')),
    GoRoute(
      path: Routes.schedule,
      builder: (_, _) => const _Placeholder('Schedule'),
    ),
  ],
);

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
