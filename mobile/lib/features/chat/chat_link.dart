import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../app/web_links.dart';
import '../../core/auth/session_controller.dart';
import '../../core/calendar/apple_calendar_part.dart' show CalendarSheetWords;
import '../../core/calendar/apple_calendar_widgets.dart' show askFirst;
import '../../core/sharing/sharing.dart';
import '../../core/widgets/pressable.dart';
import '../student_side/student_page.dart' show openPage;

/// Opens a link in a message. Anyone can have sent it: another site opens in
/// the phone's browser once the person has read its address in full and says
/// so. A hicoach.app page opens at once, a student's in the app as elsewhere.
Future<void> openChatLink(
  BuildContext context,
  WidgetRef ref,
  String address,
) async {
  final uri = Uri.tryParse(address);
  if (uri == null) return;
  final sharing = ref.read(sharingProvider);
  if (isOwnPage(uri, serverHost: ref.read(serverHostProvider))) {
    final session = ref.read(sessionControllerProvider);
    // The app's screens for these pages are the student's.
    if (session is SignedIn && session.side == Side.student) {
      openPage(context, sharing, address);
    } else {
      await sharing.open(uri);
    }
    return;
  }
  final sure = await askFirst(
    context,
    CalendarSheetWords(
      title: 'Open this link?',
      line: address,
      confirmLabel: 'Open link',
      keepLabel: 'Not now',
    ),
  );
  if (sure) await sharing.open(uri);
}

/// A message's words with its links. [saidBy] is told to a screen reader
/// before the first of them.
class ChatTextWithLinks extends StatelessWidget {
  const ChatTextWithLinks({
    super.key,
    required this.parts,
    required this.saidBy,
  });

  final List<({String text, bool link})> parts;
  final String? saidBy;

  @override
  Widget build(BuildContext context) {
    String said(int i) =>
        i == 0 && saidBy != null ? '$saidBy: ${parts[i].text}' : parts[i].text;
    return Text.rich(
      TextSpan(
        children: [
          for (final (i, part) in parts.indexed)
            if (part.link)
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: _Link(address: part.text, label: said(i)),
              )
            else
              TextSpan(text: part.text, semanticsLabel: said(i)),
        ],
      ),
      style: HiCoachText.bodyText.copyWith(color: context.colors.ink),
    );
  }
}

class _Link extends ConsumerWidget {
  const _Link({required this.address, required this.label});

  final String address;
  final String label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color = context.colors.emerald800;
    void open() => openChatLink(context, ref, address);
    return HcTapSemantics(
      // Its own node: beside the words it would otherwise merge with them.
      container: true,
      link: true,
      label: label,
      excludeSemantics: true,
      onTap: open,
      child: HcPressable(
        onTap: open,
        radius: BorderRadius.circular(HiCoachShape.radiusSm),
        builder: (context, pressed) => Text(
          address,
          textDirection: TextDirection.ltr,
          style: HiCoachText.bodyText.copyWith(
            color: color,
            decoration: TextDecoration.underline,
            decorationColor: color,
          ),
        ),
      ),
    );
  }
}
