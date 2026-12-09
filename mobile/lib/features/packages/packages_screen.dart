import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart';
import '../settings/rates_screen.dart' show SettingsPage;
import '../setup/setup_scaffold.dart' show SetupLoading;
import 'package_controller.dart';

/// The packages the coach offers (spec, "Lesson packages"): hours of one
/// sport for one price. Tapping one opens it to change, pause or delete;
/// the button adds another.
class PackagesScreen extends ConsumerWidget {
  const PackagesScreen({super.key});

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
      action: value == null || value.sports.isEmpty
          ? null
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
                        icon: Icons.confirmation_number_outlined,
                        caption: p.paused ? 'Paused' : null,
                        title: p.title,
                        sub: '${p.priceLine}\n${p.termsLine}',
                        onTap: () => context.push(Routes.packageEdit(p.id)),
                      ),
                  ],
                ),
              const SizedBox(height: HiCoachShape.space16),
              Text(
                'Sending a package to a student comes next. Until then no '
                'one can buy these.',
                style: HiCoachText.label.copyWith(color: c.grey),
              ),
            ],
    );
  }
}
