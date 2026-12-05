import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'router.dart';
import 'theme/hicoach_theme.dart';

class HiCoachApp extends StatefulWidget {
  /// [router] is for tests; the app builds its own.
  const HiCoachApp({super.key, this.router});

  final GoRouter? router;

  @override
  State<HiCoachApp> createState() => _HiCoachAppState();
}

class _HiCoachAppState extends State<HiCoachApp> {
  late final GoRouter _router = widget.router ?? buildRouter();

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'HiCoach',
      debugShowCheckedModeBanner: false,
      theme: buildHiCoachTheme(),
      routerConfig: _router,
    );
  }
}
