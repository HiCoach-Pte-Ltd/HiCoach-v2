import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/avatar.dart';
import '../lesson/series_scope_sheet.dart' show showLessonSheet;
import 'package_models.dart';
import 'student_lesson_screen.dart' show StudentPageBand;
import 'student_page.dart';
import 'student_providers.dart';

/// "Your packages" (spec, "Lesson packages", "Auto-renew"), from a coach's
/// card on Home: the credit and packages hicoach.app's home shows on each
/// coach card, in its words, with its button to turn each package's
/// auto-renew off or on. A package whose credit is used up says first that
/// turning it on buys the next one now, and asks with that sentence. Each
/// change shows the API's notice and the screen it answers with; a refusal
/// says the server's sentence under the package, with "Open hicoach.app" when
/// a card is needed. One change at a time: the buttons are off while one is
/// on its way.
class StudentPackagesScreen extends ConsumerStatefulWidget {
  const StudentPackagesScreen({super.key});

  @override
  ConsumerState<StudentPackagesScreen> createState() =>
      _StudentPackagesScreenState();
}

class _StudentPackagesScreenState extends ConsumerState<StudentPackagesScreen> {
  bool _sending = false;

  /// The refusal, the package it was for, and the page that fixes it when
  /// there is one.
  ({String id, String message, String? webUrl})? _refusal;

  /// The card in the app, then the packages read again; anything else on
  /// hicoach.app.
  Future<void> _open(String url) async {
    setState(() => _refusal = null);
    await openFix(GoRouter.of(context), ref.read(sharingProvider), url);
    if (mounted) ref.invalidate(studentPackagesProvider);
  }

  Future<void> _switch(PackageEntry package) async {
    final path = package.apiPath;
    if (_sending || path == null) return;
    setState(() {
      _sending = true;
      _refusal = null;
    });
    // Asked first when turning it on buys the next package now, in the
    // server's words.
    if (package.renewNowLine case final line?) {
      final sure =
          await showLessonSheet<bool>(
            context,
            (_) => SureSheet(label: package.button, line: line, danger: false),
          ) ??
          false;
      if (!mounted) return;
      if (!sure) return setState(() => _sending = false);
    }
    final messenger = ScaffoldMessenger.of(context);
    try {
      final notice = await ref
          .read(studentPackagesProvider.notifier)
          .send(path);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(notice)));
    } on Object catch (e) {
      // A 401 is a sign-out the session is already acting on.
      if (!mounted || (e is ApiError && e.status == 401)) return;
      final webUrl = e is ApiError ? e.details['web_url'] as String? : null;
      // Can't renew any more, or gone: the screen says how it stands now.
      if (e is ApiError &&
          (e.status == 404 || e.status == 409) &&
          webUrl == null) {
        ref.invalidate(studentPackagesProvider);
      }
      setState(
        () => _refusal = (
          id: package.id,
          message: refusalMessage(e),
          webUrl: webUrl,
        ),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Widget _refusalBox(({String id, String message, String? webUrl}) refusal) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space8,
        children: [
          StudentRefusal(refusal.message),
          if (refusal.webUrl case final url?)
            FilledButton(
              onPressed: () => _open(url),
              child: Text(fixButtonFor(url)),
            ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = ref.watch(studentPackagesProvider);
    final screen = state.value;
    final refusal = _refusal;
    // A package read again without it (it can't renew any more) has its
    // refusal at the top.
    final listed =
        screen?.coaches.any(
          (coach) => coach.packages.any((p) => p.id == refusal?.id),
        ) ??
        false;
    return StudentBandPage(
      onRefresh: () {
        setState(() => _refusal = null);
        return ref.refresh(studentPackagesProvider.future);
      },
      band: StudentPageBand(
        when: screen?.title ?? 'Your packages',
        back: Routes.studentHome,
      ),
      children: screen == null
          ? [
              StudentNotLoaded(
                state: state,
                failed: "Couldn't load your packages.",
                onRetry: () => ref.invalidate(studentPackagesProvider),
              ),
            ]
          : [
              if (refusal != null && !listed) _refusalBox(refusal),
              if (screen.noneLine case final line?)
                Text(line, style: HiCoachText.bodyText.copyWith(color: c.ink)),
              for (final coach in screen.coaches)
                _CoachPackages(
                  coach: coach,
                  sending: _sending,
                  refusalFor: (id) => refusal != null && refusal.id == id
                      ? _refusalBox(refusal)
                      : null,
                  onSwitch: _switch,
                  onOpen: _open,
                ),
            ],
    );
  }
}

/// A coach, the credit left with them, and each package with its button.
class _CoachPackages extends StatelessWidget {
  const _CoachPackages({
    required this.coach,
    required this.sending,
    required this.refusalFor,
    required this.onSwitch,
    required this.onOpen,
  });

  final PackageCoach coach;
  final bool sending;
  final Widget? Function(String id) refusalFor;
  final void Function(PackageEntry) onSwitch;
  final void Function(String url) onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(HiCoachShape.space16),
      decoration: BoxDecoration(
        color: c.paper,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space16,
        children: [
          MergeSemantics(
            child: Row(
              spacing: HiCoachShape.space12,
              children: [
                HcAvatar(name: coach.name, photoUrl: coach.photoUrl, size: 48),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          coach.name,
                          style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                        ),
                      ),
                      for (final line in coach.creditLines)
                        Text(
                          line,
                          style: HiCoachText.label.copyWith(color: c.grey),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          for (final package in coach.packages)
            Column(
              key: ValueKey('package-${package.id}'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: HiCoachShape.space8,
              children: [
                Text(
                  package.line,
                  style: HiCoachText.bodyText.copyWith(color: c.ink),
                ),
                if (package.renewNowLine case final line?)
                  Text(
                    line,
                    style: HiCoachText.labelStrong.copyWith(color: c.ink),
                  ),
                _button(package),
                ?refusalFor(package.id),
              ],
            ),
        ],
      ),
    );
  }

  /// Turn off, Turn on, or "Add a card to turn it on" opening "Your card"
  /// (off while payments are off and it has none).
  Widget _button(PackageEntry package) {
    // Read with its package, as a coach can have several.
    final label = Text(
      package.button,
      textAlign: TextAlign.center,
      semanticsLabel: '${package.button}: ${package.line}',
    );
    if (package.apiPath == null) {
      final url = package.webUrl;
      return OutlinedButton(
        onPressed: url == null ? null : () => onOpen(url),
        child: label,
      );
    }
    final onPressed = sending ? null : () => onSwitch(package);
    return package.autoRenew
        ? OutlinedButton(onPressed: onPressed, child: label)
        : FilledButton(onPressed: onPressed, child: label);
  }
}
