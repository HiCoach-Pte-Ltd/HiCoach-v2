import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/api/api_error.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/whole_text.dart';
import '../chat/chat_controller.dart' show openChat;
import 'student_page_controller.dart';
import 'students_controller.dart';
import 'students_models.dart';

/// One student: who they are and who pays, the figures, the credit left and
/// the three buttons. On the Students tab, tapping it opens the student's
/// page ([onOpen]); the page shows the same card under its top, which has the
/// name.
class StudentCard extends ConsumerStatefulWidget {
  const StudentCard({
    super.key,
    required this.student,
    required this.packagesOnOffer,
    this.onOpen,
  });

  final StudentRow student;
  final bool packagesOnOffer;

  /// Opens the student's page; null on the page itself.
  final VoidCallback? onOpen;

  @override
  ConsumerState<StudentCard> createState() => StudentCardState();
}

class StudentCardState extends ConsumerState<StudentCard> {
  bool _opening = false;

  Future<void> _message() async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      final id = await openChat(
        ref.read(apiClientProvider),
        personId: widget.student.payerId,
      );
      if (mounted) await context.push(Routes.chat(id));
    } on ApiError catch (e) {
      _say(e.message);
    } on FormatException {
      _say(unreadableAnswer);
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  /// Sends the payer a package; with none on offer, opens Packages, and
  /// reads the list again on the way back in case one was added.
  Future<void> _package() async {
    final s = widget.student;
    if (widget.packagesOnOffer) {
      await context.push(Routes.packageSendTo(s.learnerId, s.payerId));
      return;
    }
    await context.push(Routes.settingsPackages);
    ref
      ..invalidate(studentsOverviewProvider)
      ..invalidate(studentPageProvider(s.learnerId));
  }

  /// Opens New lesson for the student; their page is read again on the way
  /// back, in case a lesson was sent.
  Future<void> _newLesson() async {
    final s = widget.student;
    await context.push(Routes.lessonLinkFor(s.learnerId, s.payerId));
    if (mounted) ref.invalidate(studentPageProvider(s.learnerId));
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = widget.student;
    final subLine = s.whoLine;
    final open = widget.onOpen;
    final who = Row(
      children: [
        HcAvatar(name: s.name, photoUrl: null),
        const SizedBox(width: HiCoachShape.space12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              HcWholeWords(
                s.name,
                style: HiCoachText.bodyStrong.copyWith(color: c.ink),
              ),
              if (subLine != null)
                Text(subLine, style: HiCoachText.label.copyWith(color: c.grey)),
            ],
          ),
        ),
        Icon(Symbols.chevron_right_rounded, size: 20, color: c.grey),
      ],
    );
    return HcPressable(
      onTap: open,
      radius: BorderRadius.circular(HiCoachShape.radiusLg),
      tapInBuilder: true,
      builder: (context, pressed) => Container(
        padding: const EdgeInsets.all(HiCoachShape.space16),
        decoration: BoxDecoration(
          color: pressed ? c.emerald50 : c.paper,
          border: Border.all(color: c.line),
          borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The student's own page names them in its top.
            if (open != null) ...[
              // Screen readers hear who it is and can open the page from here.
              HcTapSemantics(
                inBuilder: true,
                button: true,
                label: [s.name, ?subLine].join(', '),
                hint: 'Opens their page',
                excludeSemantics: true,
                onTap: open,
                // 44 high, so the part a screen reader taps is a full target.
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Align(alignment: Alignment.centerLeft, child: who),
                ),
              ),
              const SizedBox(height: HiCoachShape.space12),
            ],
            // Read as one piece, between who it is and the buttons.
            Semantics(
              container: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (s.lessonsTaught > 0) ...[
                    Wrap(
                      spacing: HiCoachShape.space16,
                      runSpacing: HiCoachShape.space4,
                      children: [
                        _Figure(
                          value: '${s.lessonsTaught}',
                          caption: s.lessonsTaught == 1 ? 'lesson' : 'lessons',
                        ),
                        if (s.earned case final earned?)
                          _Figure(value: earned, caption: 'earned'),
                        if (s.lastLesson case final last?)
                          _Figure(value: last, caption: 'last lesson'),
                      ],
                    ),
                    if (s.nextLesson case final next?) ...[
                      const SizedBox(height: HiCoachShape.space8),
                      Text.rich(
                        TextSpan(
                          text: 'Next lesson ',
                          children: [
                            TextSpan(
                              text: next,
                              style: TextStyle(
                                color: c.ink,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        style: HiCoachText.label.copyWith(color: c.grey),
                      ),
                    ],
                  ] else
                    Text.rich(
                      TextSpan(
                        text: 'No lessons yet',
                        children: [
                          if (s.nextLesson case final next?) ...[
                            const TextSpan(text: ' · Next lesson '),
                            TextSpan(
                              text: next,
                              style: TextStyle(
                                color: c.ink,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                      style: HiCoachText.label.copyWith(color: c.grey),
                    ),
                  for (final credit in s.credit) _Credit(credit: credit),
                  if (s.shutLine case final line?) ...[
                    const SizedBox(height: HiCoachShape.space12),
                    Text(
                      line,
                      style: HiCoachText.label.copyWith(color: c.grey),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: HiCoachShape.space16),
            // One height for all three, the tallest one's when large text
            // wraps a word. With very large text they go one under another,
            // each icon beside its word: three across split "Message".
            IntrinsicHeight(
              child: Flex(
                direction: HcLayout.crowdedOf(context)
                    ? Axis.vertical
                    : Axis.horizontal,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: HiCoachShape.space8,
                children: [
                  _Action(
                    icon: Symbols.chat_bubble_rounded,
                    label: 'Message',
                    semanticsLabel: 'Message ${s.payerFirstName}',
                    onTap: _message,
                  ),
                  if (s.shutLine == null) ...[
                    _Action(
                      icon: Symbols.add_rounded,
                      label: 'New lesson',
                      semanticsLabel: 'New lesson for ${s.name}',
                      onTap: _newLesson,
                    ),
                    _Action(
                      icon: Symbols.confirmation_number_rounded,
                      label: 'Package',
                      semanticsLabel: 'Send ${s.payerFirstName} a package',
                      onTap: _package,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A figure in Sora with its caption under it: "14" / "lessons".
class _Figure extends StatelessWidget {
  const _Figure({required this.value, required this.caption});

  final String value;
  final String caption;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: HiCoachText.price.copyWith(color: c.ink)),
        Text(caption, style: HiCoachText.caption.copyWith(color: c.grey)),
      ],
    );
  }
}

/// One payer's credit for one sport: the package bar when it came from a
/// package, then the line.
class _Credit extends StatelessWidget {
  const _Credit({required this.credit});

  final StudentCredit credit;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final used = credit.packageUsed;
    return Padding(
      padding: const EdgeInsets.only(top: HiCoachShape.space12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (used != null)
            Padding(
              padding: const EdgeInsets.only(bottom: HiCoachShape.space8),
              child: Semantics(
                label: 'Package used',
                value: '${(used * 100).round()}%',
                // The bar says its own bare number too: "70".
                excludeSemantics: true,
                child: ClipRRect(
                  key: const ValueKey('package-bar'),
                  borderRadius: BorderRadius.circular(HiCoachShape.radiusSm),
                  child: LinearProgressIndicator(
                    value: used,
                    minHeight: 6,
                    backgroundColor: c.paper2,
                    color: c.emerald500,
                  ),
                ),
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(
                  Symbols.confirmation_number_rounded,
                  size: 18,
                  color: c.emerald700,
                ),
              ),
              const SizedBox(width: HiCoachShape.space8),
              Expanded(
                child: Text(
                  credit.line,
                  style: HiCoachText.label.copyWith(color: c.ink),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One of the card's three equal buttons: an icon above a short word. Screen
/// readers hear the whole action ("Message Lisa").
class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.label,
    required this.semanticsLabel,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String semanticsLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final large = HcLayout.crowdedOf(context);
    return Expanded(
      flex: large ? 0 : 1,
      child: HcTapSemantics(
        button: true,
        label: semanticsLabel,
        excludeSemantics: true,
        onTap: onTap,
        child: HcPressable(
          onTap: onTap,
          radius: BorderRadius.circular(HiCoachShape.radiusMd),
          builder: (context, pressed) => Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(
              horizontal: HiCoachShape.space4,
              vertical: HiCoachShape.space8,
            ),
            decoration: BoxDecoration(
              color: pressed ? c.emerald50 : c.paper2,
              borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
            ),
            child: Flex(
              direction: large ? Axis.horizontal : Axis.vertical,
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: large ? HiCoachShape.space8 : 2,
              children: [
                Icon(icon, size: 18, color: c.ink),
                Flexible(
                  flex: large ? 1 : 0,
                  child: Text(
                    label,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: HiCoachText.labelStrong.copyWith(
                      color: c.ink,
                      fontSize: 13,
                      height: 16 / 13,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
