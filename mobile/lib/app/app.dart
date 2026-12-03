import 'package:material_ui/material_ui.dart';

import '../core/widgets/hicoach_logo.dart';
import 'theme/hicoach_colors.dart';
import 'theme/hicoach_text.dart';
import 'theme/hicoach_theme.dart';

class HiCoachApp extends StatelessWidget {
  const HiCoachApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'HiCoach',
      debugShowCheckedModeBanner: false,
      theme: buildHiCoachTheme(),
      home: const WelcomeScreen(),
    );
  }
}

/// Placeholder first screen while v2 is being built: shows the brand
/// (reversed lockup on Ink, the primary coach-facing tagline from the brand
/// deck v2.0). Replaced by onboarding later.
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      backgroundColor: c.ink,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(HiCoachShape.margin),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 8),
              const HiCoachLockup(reversed: true),
              const Spacer(),
              Text(
                'THE BUSINESS TOOL FOR COACHES',
                style: HiCoachText.eyebrow.copyWith(color: c.emerald400),
              ),
              const SizedBox(height: 12),
              Text(
                'Coach more.',
                style: HiCoachText.displayLarge.copyWith(color: c.paper),
              ),
              Text(
                'Chase less.',
                style: HiCoachText.displayLarge.copyWith(color: c.emerald400),
              ),
              const SizedBox(height: 16),
              Text(
                'Run your coaching like a real business.',
                style: HiCoachText.bodyText.copyWith(color: c.greyOnDark),
              ),
              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }
}
