import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// In a browser wider than a phone, the app keeps its phone layout, centred,
/// with the space either side in the page colour (Recommended, 7 Dec 2026: the
/// coach app ships in the browser first; a layout for computers comes later).
/// On a phone, or in the Android and iOS apps, [child] is shown as it is.
class PhoneFrame extends StatelessWidget {
  const PhoneFrame({super.key, required this.child, this.enabled = kIsWeb});

  final Widget child;

  /// Only in the browser by default; tests turn it on.
  final bool enabled;

  /// The widest the app is laid out, about a large phone.
  static const maxWidth = 480.0;

  static const _outside = Color(0xFFEEF3F0);
  static const _edge = Color(0xFFDDE6E1);

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    if (!enabled || media.size.width <= maxWidth) return child;
    return ColoredBox(
      color: _outside,
      child: Center(
        child: DecoratedBox(
          decoration: const BoxDecoration(
            border: Border.symmetric(vertical: BorderSide(color: _edge)),
          ),
          child: SizedBox(
            width: maxWidth,
            // Screens that size themselves from the window see the frame.
            child: MediaQuery(
              data: media.copyWith(size: Size(maxWidth, media.size.height)),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
