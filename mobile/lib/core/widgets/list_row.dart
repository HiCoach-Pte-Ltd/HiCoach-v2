import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import 'label_and_value.dart';
import 'pressable.dart';
import 'whole_text.dart';

/// One line of a list (design/system/project/components/ListRow): a leading
/// icon on Emerald 50 or an avatar, an optional small [caption] above the
/// [title] (semibold), and a [sub] line in Grey. Put rows in an `HcList`.
/// Tappable only when [onTap] is given; at least 56 high.
class HcListRow extends StatelessWidget {
  const HcListRow({
    super.key,
    this.icon,
    this.lead,
    this.caption,
    required this.title,
    this.sub,
    this.onTap,
    this.expanded,
    this.action,
    this.trailing,
  }) : assert(icon != null || lead != null);

  /// The icon drawn on an Emerald 50 square; ignored when [lead] is given.
  final IconData? icon;

  /// A replacement for the icon square, such as an `HcAvatar`.
  final Widget? lead;
  final String? caption;
  final String title;
  final String? sub;
  final VoidCallback? onTap;

  /// For a row that a tap opens and shuts: whether it is open.
  final bool? expanded;

  /// A button at the end of the row ("Change"). With large text it goes under
  /// the words when both don't fit, so the words stay large.
  final Widget? action;

  /// A small mark at the end of the row: a chevron, a tick box.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (caption != null)
          Text(caption!, style: HiCoachText.caption.copyWith(color: c.grey)),
        HcWholeWords(
          title,
          style: HiCoachText.bodyStrong.copyWith(color: c.ink),
        ),
        if (sub != null)
          HcWholeWords(sub!, style: HiCoachText.label.copyWith(color: c.grey)),
      ],
    );
    return HcPressable(
      onTap: onTap,
      tapInBuilder: true,
      builder: (context, pressed) => HcTapSemantics(
        inBuilder: true,
        container: true,
        button: onTap != null,
        expanded: expanded,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(
            horizontal: HiCoachShape.space16,
            vertical: HiCoachShape.space12,
          ),
          color: pressed ? c.emerald50 : c.paper,
          child: Row(
            // Beside a long open list the icon stays by the title.
            crossAxisAlignment: expanded == true
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
            children: [
              lead ??
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: c.emerald50,
                      borderRadius: BorderRadius.circular(
                        HiCoachShape.radiusSm,
                      ),
                    ),
                    child: ExcludeSemantics(
                      child: Icon(icon, size: 22, color: c.emerald700),
                    ),
                  ),
              const SizedBox(width: HiCoachShape.space12),
              Expanded(
                child: switch (action) {
                  final action? => HcLabelAndValue(
                    oneStop: false,
                    gap: 0,
                    label: words,
                    value: action,
                  ),
                  null => words,
                },
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}
