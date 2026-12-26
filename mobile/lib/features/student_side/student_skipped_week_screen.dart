import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/format/sg_format.dart';
import '../../core/api/api_error.dart';
import '../../core/widgets/typed_text.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/ink_band.dart';
import '../../core/widgets/page_band.dart';
import '../../core/widgets/page_foot.dart';
import '../../core/widgets/page_list.dart';
import '../../core/widgets/phone_back.dart';
import '../../core/widgets/whole_text.dart';
import 'student_models.dart';
import 'student_move_screen.dart'
    show MoveDays, MoveFooter, MoveTimesDay, chosenTimes;
import 'student_page.dart';
import 'student_providers.dart';

/// Where a refusal is said: by the times, by the note, or above the button.
enum _At { times, note, send }

const _timesRefusals = {'book_times', 'slot_not_offered', 'too_many_times'};

/// Another time for skipped week [id] (spec, "Picking another time for a
/// skipped week"), from its card on Lessons: why the week has no lesson, the
/// suggested times first, then the coach's free times by day, a note and the
/// API's button. It looks like the screen for moving a lesson and picks the
/// times with its widgets. Every word and every time is the API's.
class StudentSkippedWeekScreen extends ConsumerStatefulWidget {
  const StudentSkippedWeekScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<StudentSkippedWeekScreen> createState() =>
      _StudentSkippedWeekScreenState();
}

class _StudentSkippedWeekScreenState
    extends ConsumerState<StudentSkippedWeekScreen> {
  /// The `value` of each time picked, in the order picked.
  List<String> _picked = const [];
  final _note = TextEditingController();

  /// The request is on its way: every button is off until it lands.
  bool _sending = false;
  ({String message, _At at})? _refusal;

  /// The refusal said in the list, scrolled into view when it shows.
  final _refusalKey = GlobalKey();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _leave() =>
      context.canPop() ? context.pop() : context.go(Routes.studentLessons);

  /// The times picked that the screen still offers: after it is read again,
  /// one that went is no longer picked.
  List<String> _live(SkippedWeekScreen screen) {
    final offered = screen.offered;
    return [
      for (final value in _picked)
        if (offered.contains(value)) value,
    ];
  }

  void _pick(SkippedWeekScreen screen, String value) => setState(() {
    if (_refusal?.at != _At.note) _refusal = null;
    final live = _live(screen);
    if (screen.oneTime) {
      _picked = [value];
    } else if (live.contains(value)) {
      _picked = [...live]..remove(value);
    } else if (live.length < screen.maxTimes) {
      _picked = [...live, value];
    }
  });

  /// The week can't have another time any more (also a second ask after one
  /// that worked), or isn't the family's: said, and back to Lessons, which no
  /// longer lists it.
  void _closed(String message) {
    ref
      ..invalidate(studentHomeProvider)
      ..invalidate(comingUpProvider);
    leaveGoneLesson(context, message);
  }

  /// Sends the times and the note, with the amount the screen showed for
  /// them. A retry of one that worked, its answer lost on the way, is answered
  /// by the server with the request that one made.
  Future<void> _send(SkippedWeekScreen screen) async {
    final times = _live(screen);
    if (_sending || times.isEmpty) return;
    setState(() {
      _sending = true;
      _refusal = null;
    });
    final note = _note.text.trim();
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final container = ProviderScope.containerOf(context);
    try {
      final json = await ref
          .read(apiClientProvider)
          .post(
            skippedWeekPath(widget.id),
            body: {
              'times': times,
              if (note.isNotEmpty) 'note': note,
              'shown_cents': ?screen.amountFor(times)?.shownCents,
            },
          );
      final sent = SkippedWeekSent.fromJson(json);
      container
        ..invalidate(studentHomeProvider)
        ..invalidate(comingUpProvider);
      sayNotice(messenger, [sent.notice, ?sent.approve?.line].join('\n'));
      if (stillOpen(this)) _open(router, sent);
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      if (!mounted || (e is ApiError && e.status == 401)) return;
      final code = e is ApiError ? e.code : '';
      if (e is ApiError && (e.status == 404 || code == 'week_not_open')) {
        return _closed(e.message);
      }
      final at = _timesRefusals.contains(code)
          ? _At.times
          : code == 'text_too_long'
          ? _At.note
          : _At.send;
      setState(() {
        _sending = false;
        _refusal = (message: refusalMessage(e), at: at);
      });
      // A time that went meanwhile, or another price: read again.
      if (const {'slot_not_offered', 'book_price_changed'}.contains(code)) {
        ref.invalidate(skippedWeekProvider(widget.id));
      }
      if (at != _At.send) _showRefusal();
      // "Your card", as booking opens it; back on this week, the person
      // sends again.
      if (e is ApiError &&
          const {'card_needed', 'payment_owed'}.contains(code)) {
        context.push(Routes.studentCard);
      }
    }
  }

  /// Brings the refusal said in the list into view, at once with reduced
  /// motion.
  void _showRefusal() {
    final still = MediaQuery.disableAnimationsOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _refusalKey.currentContext;
      if (target == null || !target.mounted) return;
      Scrollable.ensureVisible(
        target,
        alignment: 0.3,
        duration: still ? Duration.zero : const Duration(milliseconds: 250),
      );
    });
  }

  /// The request's own page, over Lessons.
  void _open(GoRouter router, SkippedWeekSent sent) => moveOn(context, () {
    router
      ..go(Routes.studentLessons)
      ..push(Routes.studentLesson(sent.lessonId));
    // The bank's approval screen over the lesson's page, as booking opens it.
    if (sent.approve?.lessonId case final id?) {
      router.push(Routes.studentLessonPayment(id));
    }
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    ref.listen(skippedWeekProvider(widget.id), (_, next) {
      if (next.error case final ApiError e
          when e.status == 404 || e.code == 'week_not_open') {
        _closed(e.message);
      }
    });
    final state = ref.watch(skippedWeekProvider(widget.id));
    // A re-read after "no longer free" keeps the times shown, so the refusal
    // can be scrolled to; only the first read and a failed one have none.
    final screen = state.hasError ? null : state.value;
    final live = screen == null ? const <String>[] : _live(screen);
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
              foot: screen == null ? null : _foot(context, screen, live),
              // The band scrolls away with the rest, so large text keeps
              // room for the times.
              page: (end) => HcPageList(
                padding: EdgeInsets.zero,
                end: end,
                children: [
                  _Band(screen: screen, onBack: _leave),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      HiCoachShape.space20,
                      HiCoachShape.space16,
                      HiCoachShape.space20,
                      HiCoachShape.space32,
                    ),
                    child: screen == null
                        ? StudentNotLoaded(
                            state: state,
                            failed: refusalMessage(state.error ?? ''),
                            onRetry: () =>
                                ref.invalidate(skippedWeekProvider(widget.id)),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: HiCoachShape.space20,
                            children: _body(context, screen, live),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _foot(
    BuildContext context,
    SkippedWeekScreen screen,
    List<String> live,
  ) => MoveFooter(
    keepLabel: screen.backLabel,
    button: screen.button ?? screen.messageLabel,
    sending: _sending,
    chosen: chosenTimes(screen.days, live, suggested: screen.suggested),
    moneyLine: screen.amountFor(live)?.line,
    onKeep: _sending
        ? null
        : () => TypedText.of(context)?.leave(context, _leave),
    onSend: _sending
        ? null
        : screen.button != null
        ? (live.isEmpty ? null : () => _send(screen))
        : () => context.push(Routes.studentChat(screen.coachSlug)),
    refusal: _refusal?.at == _At.send ? _refusal!.message : null,
  );

  List<Widget> _body(
    BuildContext context,
    SkippedWeekScreen screen,
    List<String> live,
  ) {
    final c = context.colors;
    final full = !screen.oneTime && live.length >= screen.maxTimes;
    final refusal = _refusal;
    return [
      for (final line in screen.introLines)
        Text(
          SgFormat.wholeTimes(line),
          style: HiCoachText.bodyText.copyWith(color: c.ink),
        ),
      if (screen.noneLine case final none?)
        Text(
          SgFormat.wholeTimes(none),
          style: HiCoachText.bodyStrong.copyWith(color: c.ink),
        ),
      if (screen.busyLine case final line?)
        Text(
          SgFormat.wholeTimes(line),
          style: HiCoachText.label.copyWith(color: c.grey),
        ),
      if (screen.suggested case final day?)
        MoveTimesDay(
          day: day,
          dated: true,
          picked: live,
          full: full,
          onPick: _sending ? null : (value) => _pick(screen, value),
        ),
      if (screen.days.isNotEmpty)
        MoveDays(
          days: screen.days,
          fold: screen.fold,
          picked: live,
          full: full,
          onPick: _sending ? null : (value) => _pick(screen, value),
        ),
      if (refusal case (:final message, at: _At.times))
        KeyedSubtree(key: _refusalKey, child: StudentRefusal(message)),
      if (screen.noteLabel case final label?)
        KeyedSubtree(
          key: refusal?.at == _At.note ? _refusalKey : null,
          child: HcTextField(
            label: label,
            controller: _note,
            enabled: !_sending,
            maxLength: screen.noteMax,
            maxLines: 4,
            keyboardType: TextInputType.multiline,
            textCapitalization: TextCapitalization.sentences,
            errorText: refusal?.at == _At.note ? refusal!.message : null,
          ),
        ),
    ];
  }
}

/// The dark top: Back, what is being asked and for which week, then the
/// coach and whose lesson it is. Before the screen has loaded only Back.
class _Band extends StatelessWidget {
  const _Band({required this.screen, required this.onBack});

  final SkippedWeekScreen? screen;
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
                HcPageName(
                  child: HcWholeWords(
                    screen.title,
                    style: HiCoachText.title2.copyWith(color: c.paper),
                  ),
                ),
                Text(
                  SgFormat.wholeTimes(screen.when),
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
                        Text(
                          screen.who,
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
