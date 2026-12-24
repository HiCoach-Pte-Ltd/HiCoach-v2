import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/focus_ring.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/refusal.dart';
import '../../core/widgets/whole_text.dart';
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

class ShareLinkSheet extends ConsumerStatefulWidget {
  const ShareLinkSheet({super.key, required this.share, this.recipient});

  final LinkShare share;
  final String? recipient;

  @override
  ConsumerState<ShareLinkSheet> createState() => _ShareLinkSheetState();
}

class _ShareLinkSheetState extends ConsumerState<ShareLinkSheet> {
  /// The app last tapped didn't open.
  bool _notOpened = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final sharing = ref.read(sharingProvider);
    final share = widget.share;
    final recipient = widget.recipient;
    final message = recipient == null ? 'Message' : 'Message to $recipient';

    Future<void> open(Uri uri) async {
      final opened = await sharing.open(uri);
      if (mounted) setState(() => _notOpened = !opened);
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
              child: HcWholeWords(
                share.heading,
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            LinkAddressBox(shown: share.shown, url: share.url),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: HiCoachShape.space8,
              children: [
                // The name of the words below it, so it isn't read twice.
                ExcludeSemantics(
                  child: Text(
                    message,
                    style: HiCoachText.label.copyWith(color: c.grey),
                  ),
                ),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(HiCoachShape.space16),
                  decoration: BoxDecoration(
                    border: Border.all(color: c.line),
                    borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
                  ),
                  child: Semantics(
                    label: message,
                    child: SelectableText(
                      share.message,
                      style: HiCoachText.bodyText.copyWith(color: c.ink),
                    ),
                  ),
                ),
              ],
            ),
            // The step the sheet is opened for; "Done" only closes it.
            FilledButton.icon(
              onPressed: () => open(ShareLinks.whatsapp(share.message)),
              icon: const Icon(Symbols.chat_bubble_rounded),
              label: const Text('Send on WhatsApp'),
            ),
            Row(
              children: [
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
                Builder(
                  builder: (button) => _ShareTarget(
                    icon: Symbols.ios_share_rounded,
                    label: 'More',
                    onTap: () => sharing.share(
                      share.message,
                      origin: placeOf(button),
                      subject: share.heading,
                    ),
                  ),
                ),
              ],
            ),
            if (_notOpened)
              const HcRefusal("Couldn't open that app. Copy the link instead."),
            TextButton(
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
///
/// It says so in the box: a message at the foot of the page would be under
/// the sheet, unseen and unread.
class LinkAddressBox extends ConsumerStatefulWidget {
  const LinkAddressBox({super.key, required this.shown, required this.url});

  final String shown;
  final String url;

  @override
  ConsumerState<LinkAddressBox> createState() => _LinkAddressBoxState();
}

class _LinkAddressBoxState extends ConsumerState<LinkAddressBox> {
  /// What the last press on Copy did, said under the address.
  String? _said;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final large = HcLayout.largeTextOf(context);
    final copy = TextButton(
      onPressed: () async {
        final copied = await copyText(ref.read(sharingProvider), widget.url);
        if (mounted) {
          setState(() => _said = copied ? 'Link copied' : copyRefused);
        }
      },
      child: const Text('Copy', semanticsLabel: 'Copy link'),
    );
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Symbols.link_rounded, size: 20, color: c.grey),
              const SizedBox(width: HiCoachShape.space8),
              Expanded(
                child: Text(
                  widget.shown,
                  style: HiCoachText.label.copyWith(color: c.ink),
                ),
              ),
              if (!large) copy,
            ],
          ),
          // Beside it, large text would leave the link two letters a line.
          if (large) copy,
          if (_said case final said?)
            Semantics(
              container: true,
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.only(bottom: HiCoachShape.space8),
                child: Text(
                  said,
                  style: HiCoachText.label.copyWith(color: c.ink),
                ),
              ),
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
    // Each target takes a third of the row, so three fit a narrow phone.
    return Expanded(
      child: HcTapSemantics(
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
                  HcWholeText(
                    label,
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
