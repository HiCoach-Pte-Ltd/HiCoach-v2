import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_theme.dart';

/// The phone's own clock and battery drawn light, over an Ink area at the top
/// of a screen.
const lightStatusBar = SystemUiOverlayStyle(
  statusBarBrightness: Brightness.dark,
  statusBarIconBrightness: Brightness.light,
);

/// The same drawn dark, over Paper: every other screen. The app sets it at its
/// root, or they would stay light after a screen with a band.
const darkStatusBar = SystemUiOverlayStyle(
  statusBarBrightness: Brightness.light,
  statusBarIconBrightness: Brightness.dark,
);

/// The Ink area across the top of a screen, with rounded lower corners
/// (design/student, Home and Welcome). It reaches under the status bar.
class HcInkBand extends StatelessWidget {
  const HcInkBand({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(HiCoachShape.space20),
    this.joined = false,
  });

  final Widget child;
  final EdgeInsets padding;

  /// The dark area carries on under it, so its lower corners are square.
  final bool joined;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: lightStatusBar,
    child: Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: context.colors.ink,
        borderRadius: joined
            ? null
            : const BorderRadius.vertical(
                bottom: Radius.circular(HiCoachShape.radiusLg),
              ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(padding: padding, child: child),
      ),
    ),
  );
}

/// The strip behind the phone's clock, dark as the band under it scrolls away.
class HcClockStrip extends StatelessWidget {
  const HcClockStrip({super.key});

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: lightStatusBar,
    child: Container(
      height: MediaQuery.paddingOf(context).top,
      color: context.colors.ink,
    ),
  );
}
