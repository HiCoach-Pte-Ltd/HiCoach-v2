import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/format/sg_format.dart';
import '../../core/api/api_error.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/lesson_action_bar.dart';
import '../../core/widgets/milestone_row.dart' show HcList;
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;
import '../links/link_form_widgets.dart' show LinkDropdown;
import '../places/place_field.dart';
import '../places/place_models.dart';
import 'follows_others.dart';
import 'student_lesson_screen.dart'
    show StudentFact, StudentNote, StudentPageBand;
import 'student_models.dart';
import 'student_page.dart';
import 'student_providers.dart';
import '../../core/widgets/singapore_time_line.dart';
import '../../core/widgets/whole_text.dart';

/// A lesson, or a weekly lesson, the coach sent (design/student, Lesson-offer
/// and Lesson-offer-weekly; spec, "A lesson the coach sends, 11 Dec 2026"),
/// in every state the API gives, each in its own words. While this login may
/// answer it: "Accept this lesson?" with what Accept asks for first (a new
/// child's name and birth year, the place) and Accept, or what stops it for
/// now with a button to hicoach.app; and Decline, which asks first.
class StudentLinkScreen extends ConsumerStatefulWidget {
  const StudentLinkScreen({super.key, required this.code});

  final String code;

  @override
  ConsumerState<StudentLinkScreen> createState() => _StudentLinkScreenState();
}

class _StudentLinkScreenState extends ConsumerState<StudentLinkScreen>
    with FollowsOthers {
  /// The decline sheet is open, so a second tap doesn't open another.
  bool _asking = false;

  /// Accept is on its way: the buttons are off until it lands, so a double
  /// tap sends once.
  bool _sending = false;

  /// Why the last answer was refused, and the hicoach.app page that fixes
  /// it (a card, the bank's approval) when there is one.
  ({String message, String? code, String? webUrl})? _refusal;

  final _name = TextEditingController();
  int? _year;

  /// The place, typed or picked, and its "Court or meeting point" line. Made
  /// from the first answer, so a place picked before shows as picked.
  PlaceFieldController? _place;

  AsyncNotifierProvider<LessonLinkController, LessonLinkPage> get _provider =>
      lessonLinkProvider(widget.code);

  @override
  void dispose() {
    _name.dispose();
    _place?.dispose();
    super.dispose();
  }

  /// The card or the bank's approval in the app, then the page read again;
  /// anything else on hicoach.app.
  Future<void> _open(String url) async {
    setState(() => _refusal = null);
    await openFix(
      GoRouter.of(context),
      ref.read(sharingProvider),
      url,
      messenger: ScaffoldMessenger.of(context),
    );
    if (mounted) ref.invalidate(_provider);
  }

  /// The inputs as the API first asks for them: the name it offers, and the
  /// place picked so far.
  PlaceFieldController _startForm(LinkAccept accept) {
    final place = _place;
    if (place != null) return place;
    _name.text = accept.name?.value ?? '';
    final picked = accept.place?.picked;
    return _place = PlaceFieldController(
      name: picked?.name ?? '',
      placeId: picked == null ? null : 'picked',
      address: picked?.address,
    );
  }

  /// The place picked on another phone, which Accept would book, in the box in
  /// place of the one before. Words being typed stay.
  void _showPicked(({String name, String? address})? picked) {
    final place = _place;
    if (place == null || picked == null) return;
    if (place.placeId == null && place.name.isNotEmpty) return;
    place.pick(placeId: 'picked', name: picked.name, address: picked.address);
  }

  /// What `accept` asked for, as typed and picked. A place picked from the
  /// search is on the link already; one typed is sent only while search is
  /// off and nothing was picked.
  Map<String, Object> _body(LinkAccept accept, PlaceFieldController place) {
    final p = accept.place;
    return {
      if (accept.name != null) 'learner_name': _name.text.trim(),
      if (accept.birthYear != null) 'birth_year': ?_year,
      if (p != null && !p.search && p.picked == null && place.name.isNotEmpty)
        'location_name': place.name,
      if (p != null && place.detailText.isNotEmpty)
        'location_detail': place.detailText,
      'shown_cents': ?accept.shownCents,
      'shown': ?accept.shown,
      if (p != null) 'shown_place': p.picked?.name ?? '',
    };
  }

  Future<void> _accept(LinkAccept accept, PlaceFieldController place) async {
    if (_sending) return;
    // Another place typed over the picked one isn't picked: the link still has
    // the first, which Accept would book.
    if (accept.place case LinkPlace(search: true, picked: final picked?)
        when place.name.isNotEmpty && place.placeId == null) {
      setState(
        () => _refusal = (
          message:
              'Pick the place from the suggestions, or clear what you typed to '
              'keep ${picked.name}.',
          code: 'place_pick',
          webUrl: null,
        ),
      );
      return;
    }
    setState(() {
      _sending = true;
      _refusal = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final link = ref.read(_provider.notifier);
    try {
      final notice = await keepUntilDone(
        context,
        _provider,
        () => link.accept(_body(accept, place)),
      );
      // Still here: the page's own first line now says it.
      if (saidOnceClosed(this, messenger, notice)) return;
      setState(() => _sending = false);
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      if (!mounted || (e is ApiError && e.status == 401)) return;
      if (e is ApiError && e.status == 404) {
        return leaveGoneLesson(context, e.message);
      }
      final webUrl = e is ApiError ? e.details['web_url'] as String? : null;
      // Closed or changed meanwhile: the page says how it stands now.
      if (e is ApiError && e.status == 409 && webUrl == null) {
        ref.invalidate(_provider);
      }
      setState(() {
        _sending = false;
        _refusal = (
          message: refusalMessage(e),
          code: e is ApiError ? e.code : null,
          webUrl: webUrl,
        );
      });
    }
  }

  Future<String> _pickPlace(PlaceSuggestion suggestion, String session) async {
    final ticket = suggestion.ticket;
    if (ticket == null) {
      throw const ApiError('unexpected_response', unreadableAnswer, 0);
    }
    await ref.read(_provider.notifier).place(ticket, session);
    // Put right: the line that asked for it goes.
    if (mounted && _refusal?.code == 'place_pick') {
      setState(() => _refusal = null);
    }
    return ticket;
  }

  Future<void> _decline(LessonLinkPage link) async {
    final decline = link.decline;
    if (_asking || _sending || decline == null) return;
    setState(() {
      _asking = true;
      _refusal = null;
    });
    final refusal = await showLessonSheet<String>(
      context,
      (_) => _DeclineSheet(code: widget.code, decline: decline),
    );
    if (!mounted) return;
    setState(() {
      _asking = false;
      _refusal = refusal == null
          ? null
          : (message: refusal, code: null, webUrl: null);
    });
  }

  @override
  bool get halfDone => _sending || _asking;

  @override
  Future<void> readAgain() async {
    final read = await ref.read(_provider.notifier).follow();
    if (read == null || !mounted) return;
    final (:before, :now) = read;
    if ((before.accept?.shownCents, now.accept?.shownCents)
        case (final was?, final price?) when was != price) {
      setState(
        () => _refusal = (
          message:
              'What your card pays for this lesson changed. Check it before '
              'you accept.',
          code: null,
          webUrl: null,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    followOthers();
    ref.listen(
      _provider.select((link) => link.value?.accept?.place?.picked),
      (_, picked) => _showPicked(picked),
    );
    final c = context.colors;
    final state = ref.watch(_provider);
    final link = state.value;
    return StudentBandPage(
      onRefresh: () {
        setState(() => _refusal = null);
        return ref.refresh(_provider.future);
      },
      band: StudentPageBand(when: link?.when, about: link?.title),
      children: link == null
          ? [
              StudentNotLoaded(
                state: state,
                failed: "Couldn't load this lesson.",
                onRetry: () => ref.invalidate(_provider),
              ),
            ]
          : [
              if (_refusal case final refusal?) ...[
                StudentRefusal(refusal.message),
                if (refusal.webUrl case final url?)
                  // Accept stays the one Emerald button.
                  OutlinedButton(
                    onPressed: () => _open(url),
                    style: OutlinedButton.styleFrom(backgroundColor: c.paper),
                    child: Text(
                      fixButtonFor(url, code: refusal.code),
                      textAlign: TextAlign.center,
                    ),
                  ),
              ],
              ?singaporeTimeLine(ref),
              if (link.question case final question?)
                _askBox(link, question)
              else
                for (final line in link.lines)
                  // Read out as it comes: it is the answer to Accept.
                  Semantics(
                    container: true,
                    liveRegion: true,
                    child: Text(
                      SgFormat.wholeTimes(line),
                      style: HiCoachText.bodyText.copyWith(color: c.ink),
                    ),
                  ),
              if (link.rows.isNotEmpty)
                HcList(
                  children: [for (final row in link.rows) StudentFact(row)],
                ),
              // Above Accept in the box while it can be pressed.
              if (link.paymentLine case final line? when !_canAccept(link))
                Text(
                  SgFormat.wholeTimes(line),
                  style: HiCoachText.label.copyWith(color: c.grey),
                ),
              if (link.notes.isNotEmpty)
                HcList(
                  children: [
                    for (final note in link.notes)
                      StudentNote(label: note.label, text: note.text),
                  ],
                ),
              if (link.lesson case final lesson?)
                FilledButton(
                  onPressed: () =>
                      context.push(Routes.studentLesson(lesson.id)),
                  child: Text(lesson.label),
                ),
              HcLessonActionBar(
                actions: [
                  if (link.messageLabel case final label?)
                    HcLessonAction(
                      icon: Symbols.chat_bubble_rounded,
                      label: label,
                      onTap: () =>
                          context.push(Routes.studentChat(link.coachSlug)),
                    ),
                ],
              ),
            ],
    );
  }

  bool _canAccept(LessonLinkPage link) =>
      link.accept != null && link.accept?.blocked == null;

  /// The question, with the inputs Accept needs, or what stops it.
  Widget _askBox(LessonLinkPage link, String question) {
    final accept = link.accept;
    final blocked = accept?.blocked;
    final place = accept == null ? null : _startForm(accept);
    final (String? label, VoidCallback? onAccept) = switch ((accept, blocked)) {
      (_, (button: final button?, webUrl: final url?, line: _)) => (
        button,
        () => _open(url),
      ),
      (_, _?) => (null, null),
      (final accept?, null) when link.acceptLabel != null => (
        link.acceptLabel,
        _sending ? null : () => _accept(accept, place!),
      ),
      _ => (null, null),
    };
    return _AskBox(
      question: question,
      lines: [...link.lines, ?blocked?.line],
      inputs: accept == null || blocked != null
          ? const []
          : _inputs(accept, place!),
      paymentLine: _canAccept(link) ? link.paymentLine : null,
      acceptLabel: label,
      sending: _sending,
      declineLabel: link.decline?.button,
      onAccept: onAccept,
      onDecline: _sending ? null : () => _decline(link),
    );
  }

  List<Widget> _inputs(LinkAccept accept, PlaceFieldController place) {
    final c = context.colors;
    final hint = HiCoachText.label.copyWith(color: c.amberDeep);
    final name = accept.name;
    final year = accept.birthYear;
    final p = accept.place;
    return [
      if (name != null) ...[
        HcTextField(
          label: name.label,
          controller: _name,
          enabled: !_sending,
          maxLength: name.max,
          textCapitalization: TextCapitalization.words,
        ),
        Text(name.hint, style: hint),
      ],
      if (year != null)
        LinkDropdown<int?>(
          label: year.label,
          value: _year,
          items: {null: 'Choose a year', for (final y in year.years) y: '$y'},
          onChanged: (y) => setState(() => _year = y),
        ),
      if (p != null) ...[
        if (p.search)
          HcPlaceField(
            controller: place,
            enabled: !_sending,
            label: p.label,
            withRecent: false,
            withDetail: false,
            onPick: _pickPlace,
          )
        else if (p.picked case final picked?)
          _PickedPlace(
            label: p.label,
            name: picked.name,
            address: picked.address,
          )
        else ...[
          HcTextField(
            label: p.label,
            controller: place.text,
            enabled: !_sending,
            maxLength: 120,
            textCapitalization: TextCapitalization.sentences,
          ),
          Text(p.typeHint, style: hint),
        ],
        if (p.hint case final line? when p.picked == null)
          Text(SgFormat.wholeTimes(line), style: hint),
        HcTextField(
          label: p.detailLabel,
          controller: place.detail,
          enabled: !_sending,
          maxLength: p.detailMax,
          textCapitalization: TextCapitalization.sentences,
        ),
      ],
    ];
  }
}

/// A place picked before place search stopped working: kept as it is.
class _PickedPlace extends StatelessWidget {
  const _PickedPlace({
    required this.label,
    required this.name,
    required this.address,
  });

  final String label;
  final String name;
  final String? address;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        Text(label, style: HiCoachText.label.copyWith(color: c.ink)),
        Text(name, style: HiCoachText.bodyStrong.copyWith(color: c.ink)),
        if (address case final address?)
          Text(address, style: HiCoachText.caption.copyWith(color: c.ink2)),
      ],
    );
  }
}

/// "Accept this lesson?", what to know before answering, and the two answers
/// side by side, as drawn.
class _AskBox extends StatelessWidget {
  const _AskBox({
    required this.question,
    required this.lines,
    required this.inputs,
    required this.paymentLine,
    required this.acceptLabel,
    required this.sending,
    required this.declineLabel,
    required this.onAccept,
    required this.onDecline,
  });

  final String question;
  final List<String> lines;

  /// What Accept asks for first, between the lines and the buttons.
  final List<Widget> inputs;

  /// What accepting holds on the card, right above it (spec, "the new amount
  /// above Accept").
  final String? paymentLine;

  /// Accept, or the button to hicoach.app that unblocks it; null for none.
  /// The callbacks are null while an answer is on its way, and [sending] is
  /// true while that answer is Accept.
  final String? acceptLabel;
  final bool sending;
  final String? declineLabel;
  final VoidCallback? onAccept;
  final VoidCallback? onDecline;

  /// A button's width for [label]: its words at the phone's text size, and
  /// the theme's 20 at each side.
  static double _width(BuildContext context, String label) {
    final words = TextPainter(
      text: TextSpan(
        text: label,
        style: drawnStyle(context, HiCoachText.bodyStrong),
      ),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: TextDirection.ltr,
    )..layout();
    final width = words.width + 2 * HiCoachShape.space20;
    words.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Container(
        padding: const EdgeInsets.all(HiCoachShape.space16),
        decoration: BoxDecoration(
          color: c.amberSoft,
          border: Border.all(color: c.amber),
          borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HiCoachShape.space12,
          children: [
            // Its own node, so the lines and inputs under it aren't read as
            // part of the heading.
            Semantics(
              header: true,
              container: true,
              child: Text(
                question,
                style: HiCoachText.title2.copyWith(color: c.amberDeep),
              ),
            ),
            for (final line in lines)
              Text(
                SgFormat.wholeTimes(line),
                style: HiCoachText.label.copyWith(color: c.amberDeep),
              ),
            ...inputs,
            if (paymentLine case final line?)
              Text(
                SgFormat.wholeTimes(line),
                style: HiCoachText.bodyText.copyWith(color: c.ink),
              ),
            LayoutBuilder(
              builder: (context, box) {
                final buttons = [
                  if (acceptLabel case final label?)
                    FilledButton(
                      onPressed: onAccept,
                      // The spinner takes the room at the sides, so the word
                      // never breaks on its half of a small phone.
                      style: sending
                          ? FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: HiCoachShape.space4,
                                vertical: 14,
                              ),
                            )
                          : null,
                      child: sending
                          ? StudentSending(label: label)
                          : Text(label, textAlign: TextAlign.center),
                    ),
                  if (declineLabel case final label?)
                    OutlinedButton(
                      onPressed: onDecline,
                      style: OutlinedButton.styleFrom(backgroundColor: c.paper),
                      child: Text(label, textAlign: TextAlign.center),
                    ),
                ];
                // Side by side, as drawn, while each word fits on its half;
                // with large text, one under the other.
                final half = (box.maxWidth - HiCoachShape.space8) / 2;
                final paired = [acceptLabel, declineLabel].every(
                  (label) => label == null || _width(context, label) <= half,
                );
                return paired
                    ? Row(
                        spacing: HiCoachShape.space8,
                        children: [
                          for (final button in buttons) Expanded(child: button),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: HiCoachShape.space8,
                        children: buttons,
                      );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// "Decline this lesson?", asked once. Declined, it says the API's notice and
/// goes back to where the person came from, which is read again. A refusal
/// the link has moved on from (closed meanwhile) closes the sheet and is
/// given back to the page, which reads the link again; one worth trying again
/// (no connection) stays here.
class _DeclineSheet extends ConsumerStatefulWidget {
  const _DeclineSheet({required this.code, required this.decline});

  final String code;
  final DeclineQuestion decline;

  @override
  ConsumerState<_DeclineSheet> createState() => _DeclineSheetState();
}

class _DeclineSheetState extends ConsumerState<_DeclineSheet> {
  /// On its way: the buttons are off until it lands, so a double tap sends
  /// once.
  bool _sending = false;
  String? _refusal;

  Future<void> _send() async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _refusal = null;
    });
    final provider = lessonLinkProvider(widget.code);
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final container = ProviderScope.containerOf(context);
    final page = router.state.uri.path;
    final link = ref.read(provider.notifier);
    try {
      final notice = await keepUntilDone(
        context,
        provider,
        () => link.decline(widget.decline.shown),
      );
      if (mounted) closeLessonSheet<String>(context);
      sayNotice(messenger, notice);
      goBackFrom(router, page);
    } on Object catch (e) {
      if (e is ApiError && e.status == 401) return;
      if (saidOnceClosed(this, messenger, refusalMessage(e))) {
        return container.invalidate(provider);
      }
      if (!mounted) return;
      if (e is ApiError && e.status == 404) {
        return leaveGoneLesson(context, e.message, fromSheet: true);
      }
      if (e is ApiError && e.status == 409) {
        ref.invalidate(provider);
        closeLessonSheet(context, e.message);
        return;
      }
      setState(() {
        _sending = false;
        _refusal = refusalMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final decline = widget.decline;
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
                decline.question,
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            Text(
              SgFormat.wholeTimes(decline.line),
              style: HiCoachText.bodyText.copyWith(color: c.ink),
            ),
            if (_refusal case final refusal?) StudentRefusal(refusal),
            OutlinedButton(
              onPressed: _sending ? null : _send,
              style: dangerButtonStyle(c, ready: !_sending),
              child: Text(decline.button),
            ),
            TextButton(
              onPressed: _sending ? null : () => Navigator.of(context).pop(),
              child: Text(decline.keep),
            ),
          ],
        ),
      ),
    );
  }
}
