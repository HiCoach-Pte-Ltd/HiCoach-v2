import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_theme.dart';
import '../layout/wide_layout.dart';

/// A coach's two answers to a request, "Decline" and "Accept". Side by side
/// where both fit; with large text, or in a narrow space such as the request
/// pop-up on a small phone, one under another with the answer that moves the
/// lesson on top: side by side, "Decline" split.
class HcAnswerPair extends StatelessWidget {
  const HcAnswerPair({super.key, required this.decline, required this.accept});

  final Widget decline, accept;

  /// Under this width at 100% text, "Decline" no longer fits its share.
  static const double _sideBySide = 232;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final stacked =
          HcLayout.largeTextOf(context) ||
          box.maxWidth < MediaQuery.textScalerOf(context).scale(_sideBySide);
      return Flex(
        direction: stacked ? Axis.vertical : Axis.horizontal,
        verticalDirection: stacked
            ? VerticalDirection.up
            : VerticalDirection.down,
        crossAxisAlignment: stacked
            ? CrossAxisAlignment.stretch
            : CrossAxisAlignment.center,
        spacing: HiCoachShape.space8,
        children: [
          Expanded(flex: stacked ? 0 : 10, child: decline),
          Expanded(flex: stacked ? 0 : 16, child: accept),
        ],
      );
    },
  );
}
