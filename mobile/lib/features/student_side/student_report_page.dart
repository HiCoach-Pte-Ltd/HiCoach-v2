import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/ink_band.dart';
import '../../core/widgets/page_band.dart';
import '../../core/widgets/page_foot.dart';
import '../../core/widgets/phone_back.dart';
import '../../core/widgets/whole_text.dart';
import 'student_models.dart';
import 'student_move_screen.dart' show MoveFooter;
import 'student_page.dart';
import 'student_providers.dart';

/// The way back when the screen couldn't be read, so the server sent no
/// `back_label`. The same words the server uses.
const backToLesson = 'Back to the lesson';
const backToClass = 'Back to the class';

/// Back to lesson [id]'s page, which opened the report.
void leaveReport(BuildContext context, String id) =>
    context.canPop() ? context.pop() : context.go(Routes.studentLesson(id));

/// The report can't be made now: lesson [id], Home and Lessons are read
/// again, so going back shows how the lesson stands.
void refreshReportedLesson(WidgetRef ref, String id) => ref
  ..invalidate(studentLessonProvider(id))
  ..invalidate(studentHomeProvider)
  ..invalidate(comingUpProvider);

/// A report sent again after one whose answer was lost, or one that can't be
/// made any more: the lesson is read again and shown, as the API's README
/// says, with the API's [message] to read, when there is one.
void showReportedLesson(
  BuildContext context,
  WidgetRef ref,
  String id,
  String? message,
) {
  final messenger = ScaffoldMessenger.of(context);
  refreshReportedLesson(ref, id);
  leaveSaved(context, Routes.studentLesson(id));
  messenger.hideCurrentSnackBar();
  if (message != null) messenger.showSnackBar(SnackBar(content: Text(message)));
}

/// The code a report screen is refused with once it can't be sent any more.
const notReportable = 'not_reportable';

/// Reading report [screen] of lesson [id]: a lesson gone goes back to
/// Lessons, and one that can't be reported any more ([closedCode]) is read
/// again; with no [id] it is about a group class, and those are. Called from
/// `build`.
void listenToReport(
  WidgetRef ref,
  BuildContext context,
  ProviderListenable<AsyncValue<Object?>> screen,
  String? id, {
  String closedCode = notReportable,
}) => ref.listen(screen, (_, next) {
  switch (next.error) {
    case ApiError(status: 404, :final message):
      leaveGoneLesson(context, message);
    case ApiError(:final code) when code == closedCode:
      id == null
          ? ref.invalidate(groupClassProvider)
          : refreshReportedLesson(ref, id);
  }
});

/// A report on a lesson (weather, a no-show, a disagreement), read from
/// [state]: the dark band
/// with Back, the question, the lesson's time, the coach and whose lesson it
/// is; then the intro lines, what [below] adds, and the bottom bar with the
/// API's button and back label. Once the report can't be made (said on
/// opening) the API's sentence stands in for all of it, with the way
/// back. Every word is the API's.
class StudentReportPage<S extends LessonReportScreen> extends StatelessWidget {
  const StudentReportPage({
    super.key,
    required this.state,
    required this.sending,
    required this.onBack,
    required this.onRetry,
    required this.onSend,
    this.below,
    this.refusal,
    this.closedCode = notReportable,
    this.backLabel = backToLesson,
  });

  final AsyncValue<S> state;

  /// The way back's words when the screen couldn't be read.
  final String backLabel;

  /// The code the screen is refused with on opening once nothing can be
  /// sent: `cant_disagree` for a disagreement.
  final String closedCode;

  /// The report is on its way: the way back is off until it lands.
  final bool sending;
  final VoidCallback onBack;
  final VoidCallback onRetry;

  /// What the button does for the screen shown; null greys it.
  final VoidCallback? Function(S screen) onSend;

  /// What follows the intro lines (the times to pick).
  final List<Widget> Function(S screen)? below;

  /// A refusal said above the button.
  final String? refusal;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final error = state.error;
    final closed = error is ApiError && error.code == closedCode
        ? error.message
        : null;
    // A re-read keeps what was shown until it lands.
    final screen = state.hasError ? null : state.value;
    return Scaffold(
      backgroundColor: c.paper2,
      body: Column(
        children: [
          AnnotatedRegion<SystemUiOverlayStyle>(
            value: lightStatusBar,
            child: Container(
              height: MediaQuery.paddingOf(context).top,
              color: c.ink,
            ),
          ),
          Expanded(
            child: HcPageFoot(
              foot: closed != null
                  ? MoveFooter(
                      keepLabel: screen?.backLabel ?? backLabel,
                      button: null,
                      onKeep: onBack,
                      onSend: null,
                    )
                  : screen == null
                  ? null
                  : MoveFooter(
                      keepLabel: screen.backLabel,
                      button: screen.button,
                      refusal: refusal,
                      sending: sending,
                      onKeep: sending ? null : onBack,
                      onSend: onSend(screen),
                    ),
              // The band scrolls away with the rest, so large text keeps
              // room for what is below it. Everything is built, not only
              // what is in view, so a refusal far down (beside a field) can
              // be scrolled to.
              page: (end) => SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Once it can't be reported the question is gone: the same
                    // screen whether that was said on opening or on sending.
                    _Band(
                      screen: closed == null ? screen : null,
                      onBack: onBack,
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        HiCoachShape.space20,
                        HiCoachShape.space16,
                        HiCoachShape.space20,
                        HiCoachShape.space32,
                      ),
                      child: closed != null
                          ? Semantics(
                              liveRegion: true,
                              child: Text(
                                closed,
                                style: HiCoachText.bodyStrong.copyWith(
                                  color: c.ink,
                                ),
                              ),
                            )
                          : screen == null
                          ? StudentNotLoaded(
                              state: state,
                              failed: refusalMessage(error ?? ''),
                              onRetry: onRetry,
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: HiCoachShape.space20,
                              children: [
                                for (final line in screen.introLines)
                                  Text(
                                    line,
                                    style: HiCoachText.bodyText.copyWith(
                                      color: c.ink,
                                    ),
                                  ),
                                ...?below?.call(screen),
                              ],
                            ),
                    ),
                    ?end,
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The dark top: Back, the question and the lesson's time, then the coach,
/// what the lesson is and whose it is. Before the screen has loaded only Back.
class _Band extends StatelessWidget {
  const _Band({required this.screen, required this.onBack});

  final LessonReportScreen? screen;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final screen = this.screen;
    return HcInkBand(
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        HiCoachShape.space12,
        HiCoachShape.space20,
        HiCoachShape.space20,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: HiCoachShape.space8,
        children: [
          Transform.translate(
            offset: const Offset(-HiCoachShape.space12, 0),
            child: HcPhoneBack(
              onBack: onBack,
              builder: (back) => IconButton(
                tooltip: 'Back',
                onPressed: back,
                icon: Icon(Symbols.chevron_left_rounded, color: c.paper),
              ),
            ),
          ),
          if (screen != null) ...[
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Semantics(
                  header: true,
                  child: HcWholeWords(
                    screen.title,
                    style: HiCoachText.title2.copyWith(color: c.paper),
                  ),
                ),
                Text(
                  screen.when,
                  style: HiCoachText.bodyText.copyWith(color: c.greyOnDark),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: HiCoachShape.space4),
              child: Row(
                spacing: HiCoachShape.space12,
                children: [
                  HcAvatar(
                    name: screen.coachName,
                    photoUrl: screen.coachPhotoUrl,
                    onDark: true,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text(
                          screen.coachName,
                          style: HiCoachText.bodyStrong.copyWith(
                            color: c.paper,
                          ),
                        ),
                        for (final line in [screen.about, screen.who])
                          Text(
                            line,
                            style: HiCoachText.label.copyWith(
                              color: c.greyOnDark,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
