import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/pressable.dart';

/// Opens Google Maps at a lesson's place, in the Maps app where there is one
/// (spec, "Lesson places from Google Maps": "Open in Google Maps").
Future<void> openInMaps(WidgetRef ref, String mapsUrl) async {
  final uri = Uri.tryParse(mapsUrl);
  if (uri != null) await ref.read(sharingProvider).open(uri);
}

/// "Open in Google Maps" as a line of its own, for a screen without a list.
class OpenInMapsLink extends ConsumerWidget {
  const OpenInMapsLink({super.key, required this.mapsUrl});

  final String mapsUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    return Semantics(
      link: true,
      label: 'Open in Google Maps',
      excludeSemantics: true,
      child: HcPressable(
        onTap: () => openInMaps(ref, mapsUrl),
        builder: (context, pressed) => ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: HiCoachShape.space8,
            children: [
              Icon(Symbols.map_rounded, size: 18, color: c.emerald700),
              Text(
                'Open in Google Maps',
                style: HiCoachText.bodyStrong.copyWith(
                  color: pressed ? c.emerald800 : c.emerald700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
