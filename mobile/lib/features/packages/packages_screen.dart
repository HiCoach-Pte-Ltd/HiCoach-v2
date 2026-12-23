import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart';
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;
import '../links/share_link_sheet.dart';
import '../settings/rates_screen.dart' show SettingsPage;
import '../setup/setup_scaffold.dart' show SetupLoading;
import '../setup/setup_steps_card.dart' show setupStepAction;
import 'package_controller.dart';
import 'package_models.dart';

/// The packages the coach offers (spec, "Lesson packages"): hours of one
/// sport for one price. Tapping one opens it to change, pause or delete;
/// the button adds another. Under them, "Send a package" makes a link for a
/// student, and the links sent are listed: one not bought yet can be shared
/// again or cancelled.
class PackagesScreen extends ConsumerWidget {
  const PackagesScreen({super.key});

  /// A link that isn't bought yet: share it again, or cancel it.
  Future<void> _openLink(
    BuildContext context,
    WidgetRef ref,
    PackageLinkSent link,
  ) async {
    final share = link.share;
    if (share == null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final choice = await showLessonSheet<String>(
      context,
      (_) => _SentLinkSheet(link: link),
    );
    if (!context.mounted) return;
    if (choice == 'share') {
      await showShareLinkSheet(context, share);
      return;
    }
    if (choice != 'cancel') return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const HcDialogTitle('Cancel this link?'),
        content: const Text(
          'It closes for good: no one can buy through it. You can send a '
          'new one at any time.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep it'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Cancel link'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    try {
      await ref.read(packagesProvider.notifier).cancelLink(link.id);
    } on ApiError catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text(e.message)));
    } on FormatException {
      messenger?.showSnackBar(
        const SnackBar(
          content: Text(
            'The server sent something the app does not understand.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final state = ref.watch(packagesProvider);
    final value = state.value;
    return SettingsPage(
      title: 'Packages',
      line:
          'Hours of lessons a student pays for in one go, then uses lesson '
          'by lesson.',
      action: value == null
          ? null
          : value.sports.isEmpty
          ? FilledButton(
              onPressed: () async {
                await context.push(Routes.fromSettings(Routes.setupSport));
                if (context.mounted) ref.invalidate(packagesProvider);
              },
              child: Text(setupStepAction('sport')),
            )
          : FilledButton(
              onPressed: () => context.push(Routes.packageNew),
              child: const Text('Add a package'),
            ),
      children: value == null
          ? [
              SetupLoading(
                error: state.error,
                onRetry: () => ref.invalidate(packagesProvider),
              ),
            ]
          : [
              if (value.sports.isEmpty)
                Text(
                  'Add the sport you teach first, then its packages.',
                  style: HiCoachText.bodyText.copyWith(color: c.ink),
                )
              else if (value.packages.isEmpty)
                Text(
                  'No packages yet. Coaches often offer 10 hours for a '
                  'little less an hour than their rate.',
                  style: HiCoachText.bodyText.copyWith(color: c.ink),
                )
              else
                HcList(
                  children: [
                    for (final p in value.packages)
                      HcListRow(
                        key: ValueKey('package-${p.id}'),
                        icon: Symbols.confirmation_number_rounded,
                        caption: p.paused ? 'Paused' : null,
                        title: p.title,
                        sub: '${p.priceLine}\n${p.termsLine}',
                        onTap: () => context.push(Routes.packageEdit(p.id)),
                      ),
                  ],
                ),
              if (value.packages.any((p) => !p.paused)) ...[
                const SizedBox(height: HiCoachShape.space16),
                OutlinedButton.icon(
                  key: const ValueKey('packages-send'),
                  onPressed: () => context.push(Routes.packageSend),
                  icon: const Icon(Symbols.send_rounded, size: 18),
                  label: const Text('Send a package to a student'),
                ),
              ],
              if (value.links.isNotEmpty) ...[
                const SizedBox(height: HiCoachShape.space24),
                const HcSectionLabel('Links sent'),
                const SizedBox(height: HiCoachShape.space8),
                HcList(
                  children: [
                    for (final l in value.links)
                      HcListRow(
                        key: ValueKey('package-link-${l.id}'),
                        icon: l.bought
                            ? Symbols.check_circle_rounded
                            : Symbols.link_rounded,
                        caption: l.student,
                        title: l.title,
                        sub: l.line,
                        onTap: l.share == null
                            ? null
                            : () => _openLink(context, ref, l),
                      ),
                  ],
                ),
              ],
            ],
    );
  }
}

/// What the coach can do with a link nobody has bought through yet.
class _SentLinkSheet extends StatelessWidget {
  const _SentLinkSheet({required this.link});

  final PackageLinkSent link;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          HiCoachShape.space20,
          HiCoachShape.space8,
          HiCoachShape.space20,
          HiCoachShape.space24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HiCoachShape.space12,
          children: [
            const SheetGrabber(),
            Semantics(
              header: true,
              child: Text(
                link.title,
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            Text(link.student, style: HiCoachText.label.copyWith(color: c.ink)),
            Text(link.line, style: HiCoachText.label.copyWith(color: c.grey)),
            FilledButton(
              onPressed: () => Navigator.of(context).pop('share'),
              child: const Text('Share the link again'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop('cancel'),
              style: TextButton.styleFrom(foregroundColor: c.danger),
              child: const Text('Cancel this link'),
            ),
          ],
        ),
      ),
    );
  }
}
