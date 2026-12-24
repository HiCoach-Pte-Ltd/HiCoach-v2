import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../models/lesson_card.dart';
import 'pressable.dart';

/// How far a lesson's package is (spec, "Money on the lesson card"): a bar
/// filled up to and including this lesson, the line under it ("3 hours left
/// after this lesson"), what the lesson puts in the wallet, and, near the
/// end, "A good time to offer Marcus the next package" with a button that
/// opens Send a package for that student.
///
/// Credit that came from no package has no bar: only its line. The words
/// come from the backend; the app only draws them.
class HcPackageProgress extends StatelessWidget {
  const HcPackageProgress({super.key, required this.credit, this.onOffer});

  final LessonCredit credit;

  /// Opens "Send a package" for the lesson's student. The button shows only
  /// when the backend says it is a good time and this is set.
  final VoidCallback? onOffer;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fraction = credit.fraction;
    final offerLine = credit.offerLine;
    return Padding(
      padding: const EdgeInsets.only(top: HiCoachShape.space8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (fraction != null)
            Semantics(
              label: 'Package progress',
              value: '${(fraction * 100).round()}%',
              // The bar says its own bare number too: "70".
              excludeSemantics: true,
              child: ClipRRect(
                key: const ValueKey('package-bar'),
                borderRadius: BorderRadius.circular(HiCoachShape.radiusSm),
                child: LinearProgressIndicator(
                  value: fraction,
                  minHeight: 6,
                  backgroundColor: c.paper2,
                  color: c.emerald500,
                ),
              ),
            ),
          _Line(
            icon: credit.finishes
                ? Symbols.flag_rounded
                : Symbols.confirmation_number_rounded,
            text: credit.line,
            color: c.ink,
            strong: credit.finishes,
          ),
          if (credit.partLine case final part?)
            _Line(icon: Symbols.credit_card_rounded, text: part, color: c.ink),
          if (credit.walletLine case final wallet?)
            _Line(
              icon: Symbols.account_balance_wallet_rounded,
              text: wallet,
              color: c.ink,
            ),
          if (credit.unlockLine case final unlock?)
            _Line(icon: Symbols.lock_open_rounded, text: unlock, color: c.grey),
          // No icon: a light bulb added nothing to the words (Joshua, 9 Dec
          // 2026).
          if (offerLine != null) _Line(text: offerLine, color: c.grey),
          if (credit.offer != null && onOffer != null) ...[
            const SizedBox(height: HiCoachShape.space8),
            _OfferButton(onTap: onOffer!),
          ],
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({
    this.icon,
    required this.text,
    required this.color,
    this.strong = false,
  });

  /// Null leaves the space, so the words line up with the lines above.
  final IconData? icon;
  final String text;
  final Color color;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: HiCoachShape.space4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: icon == null
                ? const SizedBox(width: 16)
                : Icon(icon, size: 16, color: context.colors.grey),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: (strong ? HiCoachText.bodyStrong : HiCoachText.label)
                  .copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Send a package link": a button inside the card. Tapping it does not
/// open the lesson.
class _OfferButton extends StatelessWidget {
  const _OfferButton({required this.onTap});

  final VoidCallback onTap;

  static const _label = 'Send a package link';

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HcTapSemantics(
      button: true,
      label: _label,
      excludeSemantics: true,
      onTap: onTap,
      child: HcPressable(
        radius: BorderRadius.circular(HiCoachShape.radiusMd),
        onTap: onTap,
        builder: (context, pressed) => Container(
          key: const ValueKey('offer-package'),
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(
            horizontal: HiCoachShape.space12,
            vertical: 10,
          ),
          decoration: BoxDecoration(
            color: pressed ? c.emerald50 : c.paper,
            border: Border.all(color: c.emerald600),
            borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
          ),
          child: Row(
            children: [
              Icon(Symbols.send_rounded, size: 18, color: c.emerald700),
              const SizedBox(width: HiCoachShape.space8),
              Expanded(
                child: Text(
                  _label,
                  style: HiCoachText.bodyStrong.copyWith(color: c.emerald700),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
