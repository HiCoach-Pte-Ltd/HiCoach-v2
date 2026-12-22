import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/focus_ring.dart';
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;
import 'link_models.dart';

/// "Share the link" (design/canvas/project/Link-share): the address, the
/// ready-made message, and where to send it. [recipient] is the first name of
/// who it's for ("Lisa"), or null for a new student.
Future<void> showShareLinkSheet(
  BuildContext context,
  LinkShare share, {
  String? recipient,
}) => showLessonSheet<void>(
  context,
  (_) => ShareLinkSheet(share: share, recipient: recipient),
);

class ShareLinkSheet extends ConsumerWidget {
  const ShareLinkSheet({super.key, required this.share, this.recipient});

  final LinkShare share;
  final String? recipient;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final sharing = ref.read(sharingProvider);
    final messenger = ScaffoldMessenger.maybeOf(context);

    Future<void> open(Uri uri) async {
      final opened = await sharing.open(uri);
      if (!opened) {
        messenger?.showSnackBar(
          const SnackBar(
            content: Text("Couldn't open that app. Copy the link instead."),
          ),
        );
      }
    }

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
          spacing: HiCoachShape.space16,
          children: [
            const SheetGrabber(),
            Semantics(
              header: true,
              child: Text(
                share.heading,
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            LinkAddressBox(shown: share.shown, url: share.url),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: HiCoachShape.space8,
              children: [
                Text(
                  recipient == null ? 'Message' : 'Message to $recipient',
                  style: HiCoachText.label.copyWith(color: c.grey),
                ),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(HiCoachShape.space16),
                  decoration: BoxDecoration(
                    border: Border.all(color: c.line),
                    borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
                  ),
                  child: SelectableText(
                    share.message,
                    style: HiCoachText.bodyText.copyWith(color: c.ink),
                  ),
                ),
              ],
            ),
            Row(
              children: [
                _ShareTarget(
                  icon: Symbols.chat_bubble_rounded,
                  label: 'WhatsApp',
                  onTap: () => open(ShareLinks.whatsapp(share.message)),
                ),
                _ShareTarget(
                  icon: Symbols.sms_rounded,
                  label: 'Messages',
                  onTap: () => open(ShareLinks.sms(share.message)),
                ),
                _ShareTarget(
                  icon: Symbols.mail_rounded,
                  label: 'Mail',
                  onTap: () =>
                      open(ShareLinks.mail(share.heading, share.message)),
                ),
                _ShareTarget(
                  icon: Symbols.ios_share_rounded,
                  label: 'More',
                  onTap: () =>
                      sharing.share(share.message, subject: share.heading),
                ),
              ],
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }
}

/// A link's address as [shown], with Copy, which copies [url] and says so.
class LinkAddressBox extends ConsumerWidget {
  const LinkAddressBox({super.key, required this.shown, required this.url});

  final String shown;
  final String url;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space16,
        HiCoachShape.space4,
        HiCoachShape.space4,
        HiCoachShape.space4,
      ),
      decoration: BoxDecoration(
        color: c.paper2,
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      ),
      child: Row(
        children: [
          Icon(Symbols.link_rounded, size: 20, color: c.grey),
          const SizedBox(width: HiCoachShape.space8),
          Expanded(
            child: Text(shown, style: HiCoachText.label.copyWith(color: c.ink)),
          ),
          TextButton(
            onPressed: () async {
              final messenger = ScaffoldMessenger.maybeOf(context);
              await ref.read(sharingProvider).copy(url);
              messenger?.showSnackBar(
                const SnackBar(content: Text('Link copied')),
              );
            },
            child: const Text('Copy'),
          ),
        ],
      ),
    );
  }
}

class _ShareTarget extends StatelessWidget {
  const _ShareTarget({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Each target takes a quarter of the row, so four fit a narrow phone.
    return Expanded(
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        onTap: onTap,
        child: HcFocusRing(
          radius: BorderRadius.circular(HiCoachShape.radiusMd),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                vertical: HiCoachShape.space8,
              ),
              child: Column(
                spacing: HiCoachShape.space4,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: c.emerald50,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, color: c.emerald800),
                  ),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: HiCoachText.caption.copyWith(color: c.ink),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
