import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/widgets/app_frame.dart';
import '../core/widgets/ink_band.dart';
import 'router.dart';
import 'theme/hicoach_theme.dart';
import 'update_required.dart';

class HiCoachApp extends ConsumerWidget {
  const HiCoachApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'HiCoach',
      debugShowCheckedModeBanner: false,
      theme: buildHiCoachTheme(),
      // British dates whatever the phone is set to: the calendar pop-ups read
      // "Tue 22 Dec", start weeks on Monday as Schedule does, and take a typed
      // 05/01/2027 as 5 January. Flutter's own are American.
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('en', 'GB')],
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: darkStatusBar,
        child: UpdateRequiredGate(child: AppFrame(child: child!)),
      ),
    );
  }
}
