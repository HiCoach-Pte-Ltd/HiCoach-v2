import 'dart:math' as math;

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../layout/wide_layout.dart';
import 'ink_band.dart';

/// On a window wider than a phone (an iPad, an Android tablet, a phone turned
/// on its side, a browser), the app keeps its phone layout, centred, with the
/// space either side in the page colour (Recommended, 7 Dec 2026, for the
/// browser; everywhere since 23 Dec 2026).
///
/// The tree is the same at every width, so turning the device or changing a
/// split view never loses what is typed or open.
class PhoneFrame extends StatelessWidget {
  const PhoneFrame({super.key, required this.child});

  final Widget child;

  /// The widest the app is laid out, as wide as a screen beside the computer
  /// layout's menu. Half an iPad beside another app is narrower and is filled.
  static const maxWidth = wideReadingWidth;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final media = MediaQuery.of(context);
    final width = math.min(media.size.width, maxWidth);
    final side = (media.size.width - width) / 2;
    final framed = side > 0;
    // A notch at the side takes the space beside the frame first.
    EdgeInsets inside(EdgeInsets edges) => edges.copyWith(
      left: math.max(0, edges.left - side),
      right: math.max(0, edges.right - side),
    );
    return Stack(
      children: [
        Positioned.fill(
          child: ColoredBox(
            color: c.paper2,
            child: Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.symmetric(
                    vertical: framed
                        ? BorderSide(color: c.line)
                        : BorderSide.none,
                  ),
                ),
                child: SizedBox(
                  width: width,
                  // Screens that size themselves from the window see the frame.
                  child: MediaQuery(
                    data: media.copyWith(
                      size: Size(width, media.size.height),
                      padding: inside(media.padding),
                      viewPadding: inside(media.viewPadding),
                    ),
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        ),
        // The clock and the battery are in the corners, over the page colour,
        // whatever the screen in the middle has at its top.
        if (framed)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: media.padding.top,
            child: const IgnorePointer(
              child: AnnotatedRegion<SystemUiOverlayStyle>(
                value: darkStatusBar,
                child: SizedBox.expand(),
              ),
            ),
          ),
      ],
    );
  }
}
