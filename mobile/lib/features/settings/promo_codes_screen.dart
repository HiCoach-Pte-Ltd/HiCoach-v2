import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/widgets/dialogs.dart';
import '../setup/setup_scaffold.dart' show SetupLoading;
import 'promo_codes.dart';
import 'rates_screen.dart' show SettingsPage;

/// The coach's "Promo codes" (spec, "Promo codes"; slice 11, piece 12), from
/// "Your profile and settings": each code with what it takes off, what it
/// works on, how often it was used and what a lesson then brings, the ones
/// students can type first. A running code can be stopped, after a question; the button adds
/// another. Every word but Back and the loading failure is the API's.
class PromoCodesScreen extends ConsumerStatefulWidget {
  const PromoCodesScreen({super.key});

  @override
  ConsumerState<PromoCodesScreen> createState() => _PromoCodesScreenState();
}

class _PromoCodesScreenState extends ConsumerState<PromoCodesScreen> {
  /// A stop is on its way: no second one starts meanwhile.
  bool _stopping = false;

  Future<void> _stop(PromoStop words, PromoCode code) async {
    final messenger = ScaffoldMessenger.of(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: HcDialogTitle(code.code),
        content: Text(words.line),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(words.no),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(words.yes),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _stopping = true);
    try {
      await ref.read(promoCodesProvider.notifier).stop(code.id);
    } on ApiError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } on FormatException {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'The server sent something the app does not understand.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _stopping = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = ref.watch(promoCodesProvider);
    final value = state.value;
    return SettingsPage(
      title: value?.title ?? 'Promo codes',
      line: value?.introLine,
      action: value == null
          ? null
          : FilledButton(
              key: const ValueKey('promo-add'),
              onPressed: () => context.push(Routes.settingsPromoCodeNew),
              child: Text(value.addLabel),
            ),
      children: value == null
          ? [
              SetupLoading(
                // While Try again reads, the spinner is back.
                error: state.isLoading ? null : state.error,
                onRetry: () => ref.invalidate(promoCodesProvider),
              ),
            ]
          : [
              if (value.codes.isEmpty)
                Text(
                  value.emptyLine,
                  key: const ValueKey('promo-empty'),
                  style: HiCoachText.bodyText.copyWith(color: c.ink),
                ),
              for (final code in value.codes) ...[
                _CodeCard(
                  code: code,
                  stopLabel: value.stop.label,
                  onStop: _stopping ? null : () => _stop(value.stop, code),
                ),
                const SizedBox(height: HiCoachShape.space12),
              ],
            ],
    );
  }
}

/// One code. A running one is a Paper card with Ink words and its state in
/// Emerald 700; a stopped or ended one sits back on Paper 2 with Grey words
/// (docs/brand.md: what is done or cancelled stays Paper 2), and its state
/// line says so in words.
class _CodeCard extends StatelessWidget {
  const _CodeCard({
    required this.code,
    required this.stopLabel,
    required this.onStop,
  });

  final PromoCode code;
  final String stopLabel;

  /// Null while another stop is on its way.
  final VoidCallback? onStop;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final words = code.running ? c.ink : c.grey;
    return Container(
      key: ValueKey('promo-${code.id}'),
      width: double.infinity,
      padding: const EdgeInsets.all(HiCoachShape.space16),
      decoration: BoxDecoration(
        color: code.running ? c.paper : c.paper2,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Side by side while they fit; the discount drops under the code
          // with a long word or large text.
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: HiCoachShape.space12,
              children: [
                Text(
                  code.code,
                  style: HiCoachText.title2.copyWith(color: words),
                ),
                Text(
                  code.discountLine,
                  style: HiCoachText.price.copyWith(color: words),
                ),
              ],
            ),
          ),
          const SizedBox(height: HiCoachShape.space4),
          Text(
            code.stateLine,
            style: HiCoachText.labelStrong.copyWith(
              color: code.running ? c.emerald700 : c.grey,
            ),
          ),
          const SizedBox(height: HiCoachShape.space12),
          for (final line in [code.coversLine, ...code.lines])
            Text(line, style: HiCoachText.bodyText.copyWith(color: words)),
          const SizedBox(height: HiCoachShape.space8),
          Text(code.usedLine, style: HiCoachText.label.copyWith(color: c.grey)),
          if (code.receiveLine case final line?) ...[
            const SizedBox(height: HiCoachShape.space4),
            Text(line, style: HiCoachText.label.copyWith(color: c.grey)),
          ],
          if (code.canStop) ...[
            const SizedBox(height: HiCoachShape.space8),
            OutlinedButton(
              key: ValueKey('promo-stop-${code.id}'),
              onPressed: onStop,
              child: Text(stopLabel),
            ),
          ],
        ],
      ),
    );
  }
}
