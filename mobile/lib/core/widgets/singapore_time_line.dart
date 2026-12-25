import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';

/// "Times are Singapore time.", for a page that says until when something is
/// free, and null on a phone that has Singapore's time already (or another
/// place's with the same, such as Perth). In London "Free to cancel until
/// 7:00 am" can be read as 8 hours later than it is. hicoach.app says it in
/// the same places (web/shared/_singapore_time).
Widget? singaporeTimeLine(WidgetRef ref) =>
    ref.watch(phoneOffsetProvider)() == const Duration(hours: 8)
    ? null
    : const _Line();

class _Line extends StatelessWidget {
  const _Line();

  @override
  Widget build(BuildContext context) => Text(
    'Times are Singapore time.',
    style: HiCoachText.label.copyWith(color: context.colors.grey),
  );
}
