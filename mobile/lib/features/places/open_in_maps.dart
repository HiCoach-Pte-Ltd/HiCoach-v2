import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/sharing/sharing.dart';
import '../../core/widgets/link_line.dart';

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
  Widget build(BuildContext context, WidgetRef ref) => HcLinkLine(
    icon: Symbols.map_rounded,
    label: 'Open in Google Maps',
    onTap: () => openInMaps(ref, mapsUrl),
  );
}
