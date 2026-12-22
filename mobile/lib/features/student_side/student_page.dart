import 'package:flutter/rendering.dart' show RenderAbstractViewport;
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
import '../../core/widgets/tab_bar.dart';
import '../lesson/series_scope_sheet.dart' show SheetGrabber;

/// The button under a refusal that hicoach.app fixes (a package's bank
/// approval), whose answer names no button.
const openOnTheWebsite = 'Open hicoach.app';

/// The button under a refusal whose page (`web_url`) is the card or a
/// payment's approval, which the app shows itself (piece A5); else
/// [openOnTheWebsite].
String fixButtonFor(String url) =>
    switch (cardScreenFor(Uri.tryParse(url) ?? Uri())) {
      Routes.studentCard => 'Your card',
      _? => 'Approve the payment',
      null => openOnTheWebsite,
    };

/// Opens the page a refusal names (`web_url`): the app's own "Your card" or
/// "Approve your payment" (web_links.dart's [cardScreenFor]), finishing when
/// it closes, or else hicoach.app. The caller then reads its page again.
Future<void> openFix(GoRouter router, Sharing sharing, String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null) return;
  if (cardScreenFor(uri) case final route?) {
    await router.push(route);
  } else {
    await sharing.open(uri);
  }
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

/// A change found the lesson gone (`404`): says so in the API's [message] and
/// goes back to Lessons, which no longer lists it. From a sheet, the sheet
/// closes first.
void leaveGoneLesson(
  BuildContext context,
  String message, {
  bool fromSheet = false,
}) {
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);
  if (fromSheet) Navigator.of(context).pop();
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
  router.go(Routes.studentLessons);
}

/// The API's words for a refusal; anything else is a fault of the app's.
String refusalMessage(Object error) => error is ApiError
    ? error.message
    : 'The server sent something the app does not understand.';

/// The look of a button that can't be undone (Cancel, Decline): Danger words
/// and edge on Paper, Grey while it is off, and the focus ring in Emerald 700.
ButtonStyle dangerButtonStyle(HiCoachColors c, {required bool ready}) =>
    OutlinedButton.styleFrom(
      backgroundColor: c.paper,
      foregroundColor: c.danger,
      disabledForegroundColor: c.grey,
      disabledBackgroundColor: c.paper2,
    ).copyWith(
      side: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.focused)
            ? BorderSide(color: c.emerald700, width: 2)
            : BorderSide(color: ready ? c.danger : c.line, width: 1.5),
      ),
    );

/// A refusal, said where the person acted; read out as it appears, and
/// scrolled to when it is off the screen: a page says it at the top when the
/// button pressed was at the bottom.
class StudentRefusal extends StatefulWidget {
  const StudentRefusal(this.message, {super.key});

  final String message;

  @override
  State<StudentRefusal> createState() => _StudentRefusalState();
}

class _StudentRefusalState extends State<StudentRefusal> {
  @override
  void initState() {
    super.initState();
    _show();
  }

  @override
  void didUpdateWidget(StudentRefusal old) {
    super.didUpdateWidget(old);
    if (old.message != widget.message) _show();
  }

  /// At once with reduced motion.
  void _show() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    final position = Scrollable.maybeOf(context)?.position;
    final box = context.findRenderObject();
    final view = RenderAbstractViewport.maybeOf(box);
    if (position == null || box == null || view == null) return;
    final at = position.pixels;
    final inView =
        view.getOffsetToReveal(box, 0).offset >= at &&
        view.getOffsetToReveal(box, 1).offset <= at;
    if (inView) return;
    Scrollable.ensureVisible(
      context,
      alignment: 0.3,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 250),
    );
  });

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      widget.message,
      style: HiCoachText.labelStrong.copyWith(color: context.colors.danger),
    ),
  );
}

/// Asked once before a change that can't be undone: "[label]?" (or [title]),
/// [line] under it when there is one, [label] as the Danger button, and
/// "Keep it". Pops true for the button. With [danger] false the button is
/// the primary one, for a change that is wanted but costs (a package bought).
class SureSheet extends StatelessWidget {
  const SureSheet({
    super.key,
    required this.label,
    this.title,
    this.line,
    this.danger = true,
  });

  final String label;
  final String? title;
  final String? line;
  final bool danger;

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
              child: Text(
                title ?? '$label?',
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            if (line != null)
              Text(line, style: HiCoachText.bodyText.copyWith(color: c.ink)),
            if (danger)
              OutlinedButton(
                onPressed: () => Navigator.of(context).pop(true),
                style: dangerButtonStyle(c, ready: true),
                child: Text(label),
              )
            else
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(label),
              ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              style: TextButton.styleFrom(foregroundColor: c.ink),
              child: const Text('Keep it'),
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

/// A list that is read again when it is pulled down.
class StudentList extends StatelessWidget {
  const StudentList({
    super.key,
    required this.onRefresh,
    required this.padding,
    required this.children,
  });

  final Future<void> Function() onRefresh;
  final EdgeInsets padding;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    color: context.colors.emerald700,
    backgroundColor: context.colors.paper,
    onRefresh: () async {
      try {
        await onRefresh();
      } on Object {
        // The screen shows the failure, or keeps what it had.
      }
    },
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: padding,
      children: children,
    ),
  );
}

/// What stands in for a screen's content until there is some: the wait, or
/// what went wrong with a way to try again.
class StudentNotLoaded extends StatelessWidget {
  const StudentNotLoaded({
    super.key,
    required this.state,
    required this.failed,
    required this.onRetry,
  });

  final AsyncValue<Object?> state;

  /// "Couldn't load your lessons."
  final String failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final error = state.error;
    // A 401 is a sign-out the session is already acting on.
    final waiting =
        state.isLoading || (error is ApiError && error.status == 401);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: HiCoachShape.space40),
      child: Column(
        children: waiting
            ? [
                CircularProgressIndicator(
                  color: c.emerald700,
                  semanticsLabel: 'Loading',
                ),
              ]
            : [
                Text(
                  failed,
                  textAlign: TextAlign.center,
                  style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                ),
                const SizedBox(height: HiCoachShape.space16),
                OutlinedButton(
                  onPressed: onRetry,
                  child: const Text('Try again'),
                ),
              ],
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
