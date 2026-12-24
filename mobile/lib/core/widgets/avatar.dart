import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import 'whole_text.dart';

/// How many pixels wide a picture shown [width] wide is kept in memory: as
/// many as the phone shows, so a list of coaches doesn't fill a cheap phone's
/// memory. Null, its own size, in a browser, which can show another site's
/// picture without its pixels.
int? shownPixels(BuildContext context, double width) =>
    kIsWeb ? null : (width * MediaQuery.devicePixelRatioOf(context)).ceil();

/// A person's photo, or their initial on Emerald 100 when there is none (or it
/// will not load). Decorative: the name always sits beside it.
class HcAvatar extends StatelessWidget {
  const HcAvatar({
    super.key,
    required this.name,
    required this.photoUrl,
    this.onDark = false,
    this.size = 40,
  });

  final String? name;
  final String? photoUrl;

  /// Drawn on an Ink surface: the border is Line (dark).
  final bool onDark;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final initial = (name == null || name!.isEmpty)
        ? ''
        : name!.substring(0, 1).toUpperCase();
    final fallback = Center(
      child: HcWholeText(
        initial,
        style: HiCoachText.startTime.copyWith(color: c.emerald800),
        alignment: Alignment.center,
      ),
    );
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: c.emerald100,
          shape: BoxShape.circle,
          border: Border.all(color: onDark ? c.lineDark : c.line),
        ),
        child: photoUrl == null
            ? fallback
            // The letter stays under the photo: in a browser a plain picture
            // that fails to load reports nothing and draws nothing.
            : Stack(
                fit: StackFit.expand,
                children: [
                  fallback,
                  // A plain picture in a browser (below) takes a press of Tab
                  // that shows nothing.
                  ExcludeFocus(
                    child: Image.network(
                      photoUrl!,
                      fit: BoxFit.cover,
                      cacheWidth: shownPixels(context, size),
                      // In a browser, a photo from another site that doesn't
                      // allow its bytes to be read is still shown, as a plain
                      // picture.
                      webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
