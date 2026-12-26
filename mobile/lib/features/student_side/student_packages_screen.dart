import 'dart:async';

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
import '../../core/widgets/empty_state_card.dart';
import '../../core/widgets/whole_text.dart';
import '../lesson/series_scope_sheet.dart' show showLessonSheet;
import 'follows_others.dart';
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

class _StudentPackagesScreenState extends ConsumerState<StudentPackagesScreen>
    with FollowsOthers {
  bool _busy = false;

  /// The package whose switch is on its way; its button shows it.
  String? _sending;

  /// Reads the screen again once a package bought by turning it on is there.
  Timer? _bought;

  /// The refusal, the package it was for, and the page that fixes it when
  /// there is one.
  ({String id, String message, String? webUrl})? _refusal;

  @override
  void dispose() {
    _bought?.cancel();
    super.dispose();
  }

  /// The card in the app, then the packages read again; anything else on
  /// hicoach.app.
  Future<void> _open(String url) async {
    setState(() => _refusal = null);
    await openFix(GoRouter.of(context), ref.read(sharingProvider), url);
    if (mounted) ref.invalidate(studentPackagesProvider);
  }

  Future<void> _switch(PackageEntry package) async {
    final path = package.apiPath;
    if (_busy || path == null) return;
    setState(() {
      _busy = true;
      _refusal = null;
    });
    // Asked first when turning it on buys the next package now, in the
    // server's words.
    if (package.renewNowLine case final line?) {
      final sure =
          await showLessonSheet<bool>(
            context,
            (_) => SureSheet(
              label: package.button,
              line: line,
              danger: false,
              keepLabel: 'Not now',
            ),
          ) ??
          false;
      if (!mounted) return;
      if (!sure) return setState(() => _busy = false);
    }
    setState(() => _sending = package.id);
    final messenger = ScaffoldMessenger.of(context);
    final control = ref.read(studentPackagesProvider.notifier);
    await keepUntilDone(context, studentPackagesProvider, () async {
      try {
        final (:notice, :renewed) = await control.send(
          path,
          shownCents: package.shownCents,
          shown: package.shown,
        );
        // The package's own line says it now is off or on. Money taken, or a
        // screen that was left, needs the bar.
        final bought = package.shownCents != null;
        if (!saidOnceClosed(this, messenger, notice) && (bought || renewed)) {
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(notice)));
        }
        if (bought && mounted) _readOnceBought();
      } on Object catch (e) {
        // A 401 is a sign-out the session is already acting on.
        if (e is ApiError && e.status == 401) return;
        final webUrl = e is ApiError ? e.details['web_url'] as String? : null;
        // Can't renew any more, gone, or the price wasn't the one shown: the
        // screen says how it stands now. A lost answer may have been a yes: then
        // the screen has it, and nothing was refused.
        if (answerLost(e)) {
          final now = await _switched(package, control);
          if (now != null) {
            if (saidOnceClosed(this, messenger, now.line)) return;
            if (package.shownCents != null) _readOnceBought();
            return;
          }
        }
        if (saidOnceClosed(this, messenger, e)) return;
        if (e is ApiError &&
            !answerLost(e) &&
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
        if (mounted) {
          setState(() {
            _busy = false;
            _sending = null;
          });
        }
      }
    });
  }

  /// [package] as it reads now, when it was switched, or renewed, although its
  /// answer was lost; else null.
  Future<PackageEntry?> _switched(
    PackageEntry package,
    StudentPackagesController control,
  ) async {
    final now = await control.readAgain();
    return now?.coaches
        .expand((coach) => coach.packages)
        .where((p) => p.id == package.id && p.autoRenew != package.autoRenew)
        .firstOrNull;
  }

  /// The next package is bought just after the answer, so its credit is read a
  /// little later.
  // shortcut: one read after 5 seconds; a slower purchase shows at the next
  // visit or pull. Have the answer wait for the purchase if that is ever seen.
  void _readOnceBought() {
    _bought?.cancel();
    _bought = Timer(const Duration(seconds: 5), () {
      ref
        ..invalidate(studentPackagesProvider)
        ..invalidate(studentHomeProvider);
    });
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
  bool get halfDone => _busy;

  @override
  Future<void> readAgain() async {
    final read = await ref.read(studentPackagesProvider.notifier).follow();
    if (read == null || !mounted) return;
    final before = {
      for (final coach in read.before.coaches)
        for (final package in coach.packages) package.id: package.shownCents,
    };
    for (final package in read.now.coaches.expand((c) => c.packages)) {
      final (was, price) = (before[package.id], package.shownCents);
      if (was == null || price == null || was == price) continue;
      setState(
        () => _refusal = (
          id: package.id,
          message: 'The price changed. Check it before you turn it on.',
          webUrl: null,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    followOthers();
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
    final next = screen?.next ?? const [];
    final oneWayOn = next.length == 1 ? next.single : null;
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
                HcEmptyStateCard(
                  title: line,
                  text: '',
                  actionLabel: oneWayOn?.label,
                  onAction: oneWayOn == null
                      ? null
                      : () => context.push(oneWayOn.address),
                ),
              // One way on is in the card; of several, each has its button.
              if (oneWayOn == null)
                for (final step in screen.next)
                  OutlinedButton(
                    onPressed: () => context.push(step.address),
                    child: Text(step.label, textAlign: TextAlign.center),
                  ),
              for (final coach in screen.coaches)
                _CoachPackages(
                  coach: coach,
                  busy: _busy,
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
    required this.busy,
    required this.sending,
    required this.refusalFor,
    required this.onSwitch,
    required this.onOpen,
  });

  final PackageCoach coach;
  final bool busy;

  /// The package whose switch is on its way.
  final String? sending;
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
                        HcWholeWords(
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
                Semantics(
                  liveRegion: true,
                  child: HcWholeWords(
                    package.line,
                    style: HiCoachText.bodyText.copyWith(color: c.ink),
                  ),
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
    final label = sending == package.id
        ? StudentSending(label: package.button)
        : Text(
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
    final onPressed = busy ? null : () => onSwitch(package);
    return package.autoRenew
        ? OutlinedButton(onPressed: onPressed, child: label)
        : FilledButton(onPressed: onPressed, child: label);
  }
}
