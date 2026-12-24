import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/web_links.dart' show appScreenFor, cardScreenFor;
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/ink_band.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/not_loaded.dart';
import '../../core/widgets/page_band.dart';
import '../../core/widgets/page_list.dart';
import '../../core/widgets/refusal.dart';
import '../../core/widgets/tab_bar.dart';
import '../../core/widgets/waiting.dart';
import '../../core/widgets/whole_text.dart';
import '../lesson/series_scope_sheet.dart' show SheetGrabber;
import 'card_models.dart' show closeOnceSaved;
import 'student_models.dart' show StudentLesson;
import 'student_providers.dart' show StudentLessonController;

export '../../core/widgets/left_early.dart';

/// The button under a refusal that hicoach.app fixes (a package's bank
/// approval), whose answer names no button.
const openOnTheWebsite = 'Open hicoach.app';

/// The button under a refusal whose page (`web_url`) is the card or a
/// payment's approval, which the app shows itself (piece A5); else
/// [openOnTheWebsite]. [code] is the refusal's: a declined card's sentence
/// says "Change your card", and so does its button.
String fixButtonFor(String url, {String? code}) =>
    switch (cardScreenFor(Uri.tryParse(url) ?? Uri())) {
      Routes.studentCard =>
        code == 'card_declined' ? 'Change your card' : 'Your card',
      _? => 'Approve the payment',
      null => openOnTheWebsite,
    };

/// hicoach.app's words for it, too.
const cardSaved = 'Your card is saved.';

/// Opens the page a refusal names (`web_url`): the app's own "Your card" or
/// "Approve your payment" (web_links.dart's [cardScreenFor]), finishing when
/// it closes, or else hicoach.app. "Your card" closes by itself once a card
/// is saved, which is true here. The caller then reads its page again.
/// [messenger] says the card was saved, over the page it came back to: that
/// page looks as it did before.
Future<bool> openFix(
  GoRouter router,
  Sharing sharing,
  String url, {
  ScaffoldMessengerState? messenger,
}) async {
  final uri = Uri.tryParse(url);
  if (uri == null) return false;
  if (cardScreenFor(uri) case final route?) {
    final saved = await router.push<bool>(route, extra: closeOnceSaved);
    if (saved == true && messenger != null && route == Routes.studentCard) {
      sayNotice(messenger, cardSaved);
    }
    return saved ?? false;
  }
  await sharing.open(uri);
  return false;
}

/// Opens the API's address of a page: the app's screen for it over this one
/// (web_links.dart's [appScreenFor]), or else hicoach.app.
void openPage(BuildContext context, Sharing sharing, String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return;
  if (appScreenFor(uri) case final route?) {
    context.push(route);
  } else {
    sharing.open(uri);
  }
}

/// A lesson was found gone (`404`): says so in the API's [message] and goes
/// back to Lessons, which no longer lists it. From a sheet, the sheet closes
/// first. Does nothing once the page or sheet was left. A browser's Back would
/// find it gone again, so Lessons takes its place.
void leaveGoneLesson(
  BuildContext context,
  String message, {
  bool fromSheet = false,
}) {
  if (!(ModalRoute.of(context)?.isActive ?? false)) return;
  final messenger = ScaffoldMessenger.of(context);
  if (fromSheet) closeLessonSheet<Object>(context);
  sayNotice(messenger, message);
  openSaved(context, Routes.studentLessons);
}

/// Says [notice] in the bar at the bottom, over whichever page is on the
/// screen.
void sayNotice(ScaffoldMessengerState messenger, String notice) => messenger
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(notice)));

/// Goes back from the page at [page], unless the person already left it.
void goBackFrom(GoRouter router, String page) {
  if (router.state.uri.path != page) return;
  leaveSaved(
    router.routerDelegate.navigatorKey.currentContext!,
    Routes.studentLessons,
  );
}

/// Runs [change] on a lesson to its end, even if the person leaves [state]'s
/// page or closes its sheet meanwhile. True once it is done with that still
/// open; its refusals are then thrown for it to say. Left before the answer,
/// false: the notice or the refusal is said over the page on the screen,
/// except a notice on the lesson's own page ([lessonPage]), which shows it.
Future<bool> changeLesson(
  ConsumerState state,
  AsyncNotifierProvider<StudentLessonController, StudentLesson> provider,
  String lessonPage,
  Future<String?> Function(StudentLessonController lesson) change,
) {
  final context = state.context;
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);
  final lesson = state.ref.read(provider.notifier);
  return keepUntilDone(context, provider, () async {
    try {
      final notice = await change(lesson);
      if (stillOpen(state)) return true;
      if (notice != null && router.state.uri.path != lessonPage) {
        sayNotice(messenger, notice);
      }
    } on Object catch (e) {
      if (!saidOnceClosed(state, messenger, e)) rethrow;
      // A lost answer may have been a yes.
      await lesson.readAgain();
    }
    return false;
  });
}

/// A refusal on the student side, the same as the coach's.
typedef StudentRefusal = HcRefusal;

/// Asked once before a change that can't be undone: "[label]?" (or [title]),
/// [line] under it when there is one, [label] as the Danger button, and
/// [keepLabel]. Pops true for the button. With [danger] false the button is
/// the primary one, for a change that is wanted but costs (a package bought).
class SureSheet extends StatelessWidget {
  const SureSheet({
    super.key,
    required this.label,
    this.title,
    this.line,
    this.danger = true,
    this.keepLabel = 'Keep it',
  });

  final String label;
  final String? title;
  final String? line;
  final bool danger;
  final String keepLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final line = this.line;
    return SafeArea(
      // Large text can make it taller than the phone.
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
                title ?? '$label?',
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            if (line != null)
              HcWholeWords(
                line,
                style: HiCoachText.bodyText.copyWith(color: c.ink),
              ),
            if (danger)
              OutlinedButton(
                onPressed: () => Navigator.of(context).pop(true),
                style: dangerButtonStyle(c),
                child: HcWholeWords(label, textAlign: TextAlign.center),
              )
            else
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: HcWholeWords(label, textAlign: TextAlign.center),
              ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(keepLabel),
            ),
          ],
        ),
      ),
    );
  }
}

/// A student screen that scrolls: the dark [band] at its top, then [children].
/// The strip behind the phone's clock stays dark as the band scrolls away.
class StudentBandPage extends StatelessWidget {
  const StudentBandPage({
    super.key,
    required this.band,
    required this.children,
    required this.onRefresh,
    this.tab,
  });

  final Widget band;
  final List<Widget> children;
  final Future<void> Function() onRefresh;

  /// The tab to light; null on a page opened from one.
  final int? tab;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.colors.paper2,
    body: Column(
      children: [
        AnnotatedRegion<SystemUiOverlayStyle>(
          value: lightStatusBar,
          child: Container(
            height: MediaQuery.paddingOf(context).top,
            color: context.colors.ink,
          ),
        ),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: StudentList(
              onRefresh: onRefresh,
              padding: EdgeInsets.zero,
              children: [
                band,
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    HiCoachShape.space20,
                    HiCoachShape.space16,
                    HiCoachShape.space20,
                    HiCoachShape.space32,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: HiCoachShape.space16,
                    children: children,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
    bottomNavigationBar: switch (tab) {
      final index? => StudentTabBar(index),
      null => null,
    },
  );
}

/// The student side's tabs with [index] lit, and the unread number on
/// Messages as the API last said it.
class StudentTabBar extends ConsumerWidget {
  const StudentTabBar(this.index, {super.key});

  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) => HcStudentTabBar(
    currentIndex: index,
    unreadMessages: ref.watch(unreadMessagesProvider),
    onSelected: (i) => context.go(Routes.forStudentTab(i)),
  );
}

/// A list that is read again when it is pulled down. When that fails it says
/// so, as what it had stays on the screen looking current.
class StudentList extends StatelessWidget {
  const StudentList({
    super.key,
    required this.onRefresh,
    required this.padding,
    required this.children,
    this.end,
  });

  final Future<void> Function() onRefresh;
  final EdgeInsets padding;
  final List<Widget> children;

  /// The page's foot when it has no room to stay in place (HcPageFoot).
  final Widget? end;

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    color: context.colors.emerald700,
    backgroundColor: context.colors.paper,
    onRefresh: () async {
      final messenger = ScaffoldMessenger.of(context);
      try {
        await onRefresh();
      } on Object catch (e) {
        // A 401 is a sign-out the session is already acting on.
        if (e is ApiError && e.status == 401) return;
        final said = switch (e) {
          ApiError(status: 0) =>
            "Couldn't refresh this page. Check your connection and try again.",
          // Gone, say: trying again won't bring it back, and the API says why.
          ApiError(:final status, :final message)
              when status >= 400 && status < 500 =>
            message,
          _ => "Couldn't refresh this page. Try again in a minute.",
        };
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(said)));
      }
    },
    child: HcPageList(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: padding,
      end: end,
      children: children,
    ),
  );
}

/// The way back from a screen or sheet opened from a lesson, when it couldn't
/// be read, so the server sent no `back_label`. The same words the server uses.
const backToLesson = 'Back to the lesson';
const backToClass = 'Back to the class';

/// What stands in for a screen's content until there is some: the wait, or
/// what went wrong with a way to try again.
class StudentNotLoaded extends StatelessWidget {
  const StudentNotLoaded({
    super.key,
    required this.state,
    required this.failed,
    required this.onRetry,
    this.wayOnLabel = 'Go to your lessons',
    this.wayOn = Routes.studentLessons,
    this.onWayOn,
  });

  /// For a screen opened from a lesson: "Back to the lesson" by [onWayOn].
  const StudentNotLoaded.ofLesson({
    super.key,
    required this.state,
    required this.failed,
    required this.onRetry,
    required VoidCallback this.onWayOn,
  }) : wayOnLabel = backToLesson,
       wayOn = Routes.studentLessons;

  final AsyncValue<Object?> state;

  /// "Couldn't load your lessons."
  final String failed;
  final VoidCallback onRetry;

  /// The button in place of "Try again" for what the API said no to, and its
  /// address, or what it does instead of opening one.
  final String wayOnLabel;
  final String wayOn;
  final VoidCallback? onWayOn;

  @override
  Widget build(BuildContext context) {
    final error = state.error;
    // A 401 is a sign-out the session is already acting on.
    final waiting =
        state.isLoading || (error is ApiError && error.status == 401);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: HiCoachShape.space40),
      child: Center(
        child: waiting
            ? const HcWaiting()
            : HcNotLoaded(
                error: error,
                failed: failed,
                onRetry: onRetry,
                wayOnLabel: wayOnLabel,
                wayOn: wayOn,
                onWayOn: onWayOn,
              ),
      ),
    );
  }
}

/// The button's words with a spinner while the answer is on its way; still
/// with the phone's reduce-motion setting.
class StudentSending extends StatelessWidget {
  const StudentSending({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: HiCoachShape.space8,
      children: [
        SizedBox.square(
          dimension: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            value: still ? 0.75 : null,
            color: context.colors.grey,
            semanticsLabel: 'Sending',
          ),
        ),
        Flexible(child: Text(label, textAlign: TextAlign.center)),
      ],
    );
  }
}
