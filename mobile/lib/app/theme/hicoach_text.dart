import 'package:material_ui/material_ui.dart';

/// HiCoach type scale for the app (docs/brand.md, "App scale").
/// Sora for titles and numbers, Plus Jakarta Sans for body and UI text.
/// Colours come from the theme; these styles only set font, size and spacing.
abstract final class HiCoachText {
  static const String display = 'Sora';
  static const String body = 'PlusJakartaSans';

  // Letter spacing in the guide is in em; Flutter takes logical pixels.
  static double _em(double em, double size) => em * size;

  static final TextStyle displayLarge = TextStyle(
    fontFamily: display,
    fontSize: 34,
    height: 40 / 34,
    fontWeight: FontWeight.w700,
    letterSpacing: _em(-0.03, 34),
  );

  static final TextStyle title1 = TextStyle(
    fontFamily: display,
    fontSize: 26,
    height: 32 / 26,
    fontWeight: FontWeight.w700,
    letterSpacing: _em(-0.02, 26),
  );

  static final TextStyle title2 = TextStyle(
    fontFamily: display,
    fontSize: 20,
    height: 26 / 20,
    fontWeight: FontWeight.w600,
    letterSpacing: _em(-0.01, 20),
  );

  /// Prices, ratings and stats.
  static const TextStyle price = TextStyle(
    fontFamily: display,
    fontSize: 18,
    height: 24 / 18,
    fontWeight: FontWeight.w700,
  );

  static const TextStyle bodyText = TextStyle(
    fontFamily: body,
    fontSize: 16,
    height: 24 / 16,
    fontWeight: FontWeight.w400,
  );

  static const TextStyle bodyStrong = TextStyle(
    fontFamily: body,
    fontSize: 16,
    height: 24 / 16,
    fontWeight: FontWeight.w600,
  );

  static const TextStyle label = TextStyle(
    fontFamily: body,
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w500,
  );

  static final TextStyle caption = TextStyle(
    fontFamily: body,
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w500,
    letterSpacing: _em(0.01, 12),
  );

  /// Section and status labels ("Today", "Booked"), written in sentence case
  /// (docs/brand.md, "Design rules").
  static const TextStyle labelStrong = TextStyle(
    fontFamily: body,
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w600,
  );

  /// Counts in badges and pills (tab bar, segmented control): Sora 12px bold.
  static const TextStyle badge = TextStyle(
    fontFamily: display,
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w700,
  );

  /// Start time on a lesson card: Sora 16px bold.
  static final TextStyle startTime = TextStyle(
    fontFamily: display,
    fontSize: 16,
    height: 24 / 16,
    fontWeight: FontWeight.w700,
    letterSpacing: _em(-0.01, 16),
  );
}
