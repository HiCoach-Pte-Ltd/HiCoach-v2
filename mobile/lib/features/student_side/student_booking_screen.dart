import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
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
import '../../core/calendar/phone_calendar.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/models/json_fields.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/day_strip.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/ink_band.dart';
import '../../core/widgets/page_band.dart';
import '../../core/widgets/page_foot.dart';
import '../../core/widgets/phone_back.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/segmented_control.dart';
import '../../core/widgets/singapore_time_line.dart';
import '../../core/widgets/slot_chip.dart';
import '../../core/widgets/told.dart';
import '../../core/widgets/typed_text.dart';
import '../../core/widgets/whole_text.dart';
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;
import '../places/place_models.dart';
import 'booking_coach.dart';
import 'booking_custom.dart';
import 'booking_details.dart';
import 'booking_models.dart';
import 'booking_steps.dart';
import 'calendar_offer_card.dart';
import 'card_models.dart' show AskingCard;
import 'class_row.dart';
import 'coach_video_screen.dart';
import 'follows_others.dart';
import 'report_widgets.dart';
import 'review_widgets.dart';
import 'student_page.dart';
import 'student_providers.dart';

const _placeRefusals = {
  'place_pick',
  'detail_needs_place',
  'place_not_found',
  'places_unavailable',
  'link_distance_unmeasured',
  'book_charge_changed',
  'book_class_place',
};
const _childRefusals = {'child_name', 'child_birth_year'};
const _cardRefusals = {'card_needed', 'payment_owed'};
const _promoRefusals = {'promo_code', 'promo_class', 'promo_no_card'};

/// The times, the custom time, or the details.
enum _Step { times, custom, details }

/// Asking coach [slug] for lessons (piece A6; design/student, Book-times,
/// Book-custom, Book-details and Book-weekly): the length and the starts, or
/// a custom time, then who it is for, the place, the court and a note, with
/// the money line the API works out as the request changes. Every word and
/// amount is the API's.
class StudentBookingScreen extends ConsumerStatefulWidget {
  const StudentBookingScreen({
    super.key,
    required this.slug,
    this.minutes,
    this.wanted,
  });

  final String slug;

  /// The length and the start of a request that came to nothing, which the
  /// suggested starts are near.
  final int? minutes;
  final String? wanted;

  @override
  ConsumerState<StudentBookingScreen> createState() => _BookingState();
}

class _BookingState extends ConsumerState<StudentBookingScreen>
    with FollowsOthers {
  /// The length asked for; null opens on the API's 1 h.
  late int? _minutes = widget.minutes;

  /// The starts the person couldn't have, joined with commas.
  late String? _wanted = widget.wanted;
  _Step _step = _Step.times;

  /// The day picked, as it was then; null shows the first. Another length can
  /// have no start on it, or none on the days before it.
  BookingDay? _day;

  /// The starts picked, in time order.
  List<BookingStart> _picked = const [];

  /// A taken start's sentence, said once it is tapped.
  String? _said;

  /// The custom time's last answer; null while the first is asked.
  BookingCustom? _custom;

  /// The time picked and being asked about, shown on the rows until the
  /// answer comes; null once it has.
  CustomTime? _customPicked;
  Map<String, String> _customQuery = const {};
  bool _customLoading = false;
  Object? _customError;
  int _customAsked = 0;

  /// "Show 2 more classes" was tapped.
  bool _allClasses = false;

  /// The details are for the custom time, not the starts picked.
  bool _byCustom = false;

  late final form = BookingForm(onPlaceChanged: _placeChanged);

  BookingDetails? _details;
  bool _detailsLoading = false;
  bool _detailsFailed = false;
  int _detailsAsked = 0;

  /// Runs out once the promo code has stopped being typed.
  Timer? _promoWait;

  /// The request is on its way: everything is off until it lands.
  bool _sending = false;

  /// The lines of the weekly question answered with "Just this lesson": a
  /// request that was refused is pressed again without asking it twice.
  String? _justThese;

  /// The weekly question, or "Your card" for this request, is open.
  bool _asking = false;

  /// The times are read again behind what shows ([readAgain]).
  bool _quiet = false;

  /// What the details said it costs before they were read again by
  /// themselves, until the answer comes; null after a change made here.
  String? _costBefore;
  ({String message, BookingAt at})? _refusal;

  /// The card page that fixes [_refusal] said above the button: the card was
  /// declined.
  String? _fixUrl;

  /// A card was added on the way: that step is done, though the screen was
  /// read before it.
  bool _cardAdded = false;

  /// The steps "Your card" had, for the request it sent.
  List<String>? _askedSteps;

  List<String> _steps(BookingScreen screen) =>
      _askedSteps ?? _details?.steps ?? screen.steps;

  String? _cardLine(BookingScreen screen) =>
      _details?.steps == null ? screen.cardLine : _details?.cardLine;

  late final AppLifecycleListener _resumed;

  ({String slug, int? minutes, String? wanted}) get _key =>
      (slug: widget.slug, minutes: _minutes, wanted: _wanted);

  @override
  void initState() {
    super.initState();
    _resumed = AppLifecycleListener(onResume: _readAgainIfShut);
  }

  @override
  void dispose() {
    _resumed.dispose();
    _promoWait?.cancel();
    form.dispose();
    super.dispose();
  }

  /// Back from adding a card on hicoach.app: the screen may be open now.
  void _readAgainIfShut() {
    final screen = ref.read(bookingScreenProvider(_key)).value;
    if (screen != null && !screen.open) {
      ref.invalidate(bookingScreenProvider(_key));
    }
  }

  void _leave() =>
      context.canPop() ? context.pop() : context.go(Routes.studentHome);

  /// From the details to where they came from, with the starts or the
  /// custom time still set; from the custom time to the times, with the
  /// starts picked before still picked.
  void _back() {
    if (_step == _Step.times) {
      TypedText.of(context)?.leave(context, _leave, when: form.typed);
      return;
    }
    _promoWait?.cancel();
    setState(() {
      // An answer still on its way is dropped.
      _detailsAsked++;
      _detailsLoading = false;
      if (_step == _Step.custom) {
        _customAsked++;
        _customLoading = false;
      }
      _step = _step == _Step.details && _byCustom ? _Step.custom : _Step.times;
      _byCustom = false;
      _refusal = null;
    });
  }

  void _pickLength(int minutes) => setState(() {
    _minutes = minutes;
    _picked = const [];
    _said = null;
    _refusal = null;
  });

  void _tapStart(BookingScreen screen, BookingStart start) => setState(() {
    _day ??= screen.days.firstOrNull;
    _said = null;
    _refusal = null;
    final picked = _picked.any((p) => p.startsAt == start.startsAt);
    _picked = picked
        ? [..._picked.where((p) => p.startsAt != start.startsAt)]
        : ([..._picked, start]..sort((a, b) => a.from.compareTo(b.from)));
  });

  int _length(BookingScreen screen) =>
      screen.lengths.firstWhere((l) => l.current).minutes;

  void _next(BookingScreen screen, {bool byCustom = false}) {
    setState(() {
      _step = _Step.details;
      _byCustom = byCustom;
      _details = null;
      _refusal = null;
      form.startFor(screen);
      // The coach's codes ended since it was typed: there is no row to take
      // it out of.
      if (screen.promo == null) form.promo.clear();
    });
    _readDetails(screen);
  }

  /// The promo code typed: the details are asked for again once the typing
  /// stops, and the button waits for them. What was refused about the code
  /// before goes.
  void _promoTyped(BookingScreen screen) {
    _promoWait?.cancel();
    _promoWait = Timer(
      const Duration(milliseconds: 400),
      () => _readDetails(screen),
    );
    setState(() {
      _detailsLoading = true;
      if (_refusal?.at == BookingAt.promo) _refusal = null;
    });
  }

  /// The custom time asked for, once "Next" took it to the details.
  CustomTime? get _customTime => _byCustom ? _custom?.time : null;

  /// The day shown on the times, an index into [days]: the one picked, or the
  /// first. The API lists only days with a free start, so the one picked may
  /// not be there: then none is shown, never another in its place.
  int? _shown(List<BookingDay> days) {
    final date = (_day ?? days.firstOrNull)?.date;
    final i = days.indexWhere((d) => d.date == date);
    return i < 0 ? null : i;
  }

  /// Opens on the day shown and the length picked, as hicoach.app's page
  /// does; the API sets the start.
  void _openCustom(BookingScreen screen) {
    final day = _day ?? screen.days.firstOrNull;
    setState(() {
      _step = _Step.custom;
      _custom = null;
      _customPicked = null;
      _said = null;
      _refusal = null;
    });
    _readCustom({'day': ?day?.date, 'minutes': '${_length(screen)}'});
  }

  void _pickCustom(CustomPick pick, String value) {
    final t = _customPicked ?? _custom!.time;
    final time = switch (pick) {
      CustomPick.day => (day: value, starts: t.starts, minutes: t.minutes),
      CustomPick.starts => (day: t.day, starts: value, minutes: t.minutes),
      CustomPick.minutes => (day: t.day, starts: t.starts, minutes: value),
    };
    setState(() {
      _customPicked = time;
      _refusal = null;
    });
    _readCustom(time.query);
  }

  /// Whether the coach is free at the time asked. A late answer to an
  /// older question is dropped.
  Future<void> _readCustom(Map<String, String> query) async {
    final asked = ++_customAsked;
    _customQuery = query;
    setState(() {
      _customLoading = true;
      _customError = null;
    });
    try {
      final json = await ref
          .read(apiClientProvider)
          .get('${bookingPath(widget.slug)}/custom', query: query);
      final custom = BookingCustom.fromJson(json);
      if (!mounted || asked != _customAsked) return;
      setState(() {
        _custom = custom;
        _customPicked = null;
        _customLoading = false;
      });
    } on Object catch (e) {
      if (!mounted || asked != _customAsked) return;
      if (e is ApiError && e.status == 401) return;
      // Custom times switched off meanwhile, or the coach's screen shut.
      if (e is ApiError && e.status == 409) return _backToTimes(e);
      setState(() {
        _customLoading = false;
        _customError = e;
      });
    }
  }

  /// What was picked can't be asked for any more: said on the times, which are
  /// read again (without the button when custom times are off, or shut with the
  /// way to open them when a lesson isn't paid for).
  void _backToTimes(ApiError e) => setState(() {
    _customAsked++;
    _customLoading = false;
    _sending = false;
    _step = _Step.times;
    _byCustom = false;
    _custom = null;
    _refusal = (message: e.message, at: BookingAt.times);
    ref.invalidate(bookingScreenProvider(_key));
  });

  /// The money line, the heading and the weekly question for the request as
  /// it stands. A late answer to an older request is dropped.
  /// [costBefore], when the person changed nothing: a cost that is no longer
  /// that is said over the button.
  Future<void> _readDetails(BookingScreen screen, {String? costBefore}) async {
    final asked = ++_detailsAsked;
    _promoWait?.cancel();
    setState(() {
      _costBefore = costBefore;
      _detailsLoading = true;
      _detailsFailed = false;
    });
    try {
      final json = await ref
          .read(apiClientProvider)
          .get(
            '${bookingPath(widget.slug)}/details',
            query: {
              if (_customTime case final time?)
                ...time.query
              else ...{
                'times[]': [for (final p in _picked) p.startsAt],
                'length': '${_length(screen)}',
              },
              ...form.detailsQuery(weekly: _customTime == null),
            },
          );
      final details = BookingDetails.fromJson(json);
      if (!mounted || asked != _detailsAsked) return;
      setState(() {
        _details = details;
        _detailsLoading = false;
        if (_costBefore case final before? when before != _cost(details)) {
          _refusal = (
            message: 'What you pay for this changed. Check it before you book.',
            at: BookingAt.send,
          );
          _fixUrl = null;
        }
        _costBefore = null;
      });
    } on Object catch (e) {
      if (!mounted || asked != _detailsAsked) return;
      if (e is ApiError && e.status == 401) return;
      // Custom times switched off meanwhile, or the coach's screen shut.
      if (e is ApiError && e.status == 409) {
        _detailsLoading = false;
        return _backToTimes(e);
      }
      setState(() {
        _detailsLoading = false;
        _detailsFailed = true;
      });
    }
  }

  String _cost(BookingDetails details) => [
    ?details.line,
    ?details.promoLine,
    details.moneyLine,
    ?details.weatherLine,
  ].join(' ');

  @override
  bool get halfDone => _sending || _asking || _detailsLoading || _customLoading;

  /// The times, then the step that is open. A time picked that is no longer
  /// free is taken out and said, on the times; everything else picked or typed
  /// stays.
  @override
  Future<void> readAgain() async {
    final key = _key;
    final was = ref.read(bookingScreenProvider(key));
    if (was.isLoading) return;
    setState(() => _quiet = true);
    final BookingScreen screen;
    try {
      screen = await ref.refresh(bookingScreenProvider(key).future);
    } on Object {
      return;
    } finally {
      if (mounted) setState(() => _quiet = false);
    }
    // Another length was picked, or the request went off, meanwhile.
    if (!mounted || key != _key) return;
    if (halfDone) return readLater();
    if (!screen.open) return;
    final gone = _dropTaken(screen);
    final custom = _step == _Step.custom ? _customQuery : _customTime?.query;
    if (custom != null) {
      final before = _custom;
      await _readCustom(custom);
      final now = _custom;
      if (!mounted || _step == _Step.times || before == null || now == null) {
        return;
      }
      if (_byCustom && !now.free) {
        return setState(() {
          _step = _Step.custom;
          _byCustom = false;
          _refusal = null;
        });
      }
      if (_step == _Step.custom &&
          before.time == now.time &&
          !listEquals(before.priceLines, now.priceLines)) {
        setState(() => _refusal = (message: _priceMoved, at: BookingAt.custom));
      }
    } else if (_step == _Step.times) {
      if (!gone &&
          _picked.isNotEmpty &&
          !listEquals(was.value?.lengthPriceLines, screen.lengthPriceLines)) {
        setState(() => _refusal = (message: _priceMoved, at: BookingAt.times));
      }
    }
    if (_step == _Step.details && !_sending) {
      final details = _details;
      await _readDetails(
        screen,
        costBefore: details == null ? null : _cost(details),
      );
    }
  }

  static const _priceMoved = 'The price changed. Check it before you go on.';

  /// Takes out the starts picked that [screen] no longer has free, and says so
  /// on the times. Whether there were any.
  bool _dropTaken(BookingScreen screen) {
    final free = {
      for (final day in screen.days)
        for (final part in day.parts)
          for (final start in part.starts)
            if (start.free) start.startsAt: start,
      for (final start in screen.suggested?.starts ?? const <BookingStart>[])
        if (start.free) start.startsAt: start,
    };
    final gone = [
      for (final p in _picked)
        if (!free.containsKey(p.startsAt)) p,
    ];
    if (gone.isEmpty) return false;
    final said = [for (final p in gone) "${p.span} isn't free any more."];
    final onCustom = _step == _Step.custom || _byCustom;
    setState(() {
      _picked = [for (final p in _picked) ?free[p.startsAt]];
      _said = null;
      if (onCustom) return;
      _step = _Step.times;
      _refusal = (
        message: [
          ...said,
          _picked.isEmpty
              ? 'Pick another time.'
              : 'Pick another time, or go on with the rest.',
        ].join(' '),
        at: BookingAt.times,
      );
    });
    // The custom time goes on without them.
    if (onCustom) sayNotice(ScaffoldMessenger.of(context), said.join(' '));
    return true;
  }

  /// The place typed or picked: what was refused about the one before goes.
  void _placeChanged() {
    if (_refusal?.at == BookingAt.place) setState(() => _refusal = null);
    final screen = ref.read(bookingScreenProvider(_key)).value;
    if (screen != null && _step == _Step.details) _readDetails(screen);
  }

  /// The place picked from the suggestions: the coach's distance charge for
  /// it, before anything is asked. The ticket is what the place box keeps.
  Future<String> _pickPlace(PlaceSuggestion suggestion, String session) async {
    final ticket = suggestion.ticket;
    if (ticket == null) {
      throw const ApiError('unexpected_response', unreadableAnswer, 0);
    }
    final json = await ref
        .read(apiClientProvider)
        .post(
          '${bookingPath(widget.slug)}/place',
          body: {'ticket': ticket, 'session': session},
        );
    form.picked = PickedPlace.fromJson(json, ticket: ticket, session: session);
    return ticket;
  }

  Future<void> _ask(BookingScreen screen) async {
    if (_sending || _detailsLoading) return;
    // The price and rules sent are the ones they saw: a place picked on a slow
    // line can add its distance charge behind the question, and the API then
    // refuses.
    final details = _details;
    // A class with no place yet, or a new child with no name or birth year,
    // is refused first, so the weekly question isn't asked for nothing.
    if (details?.weekly case final weekly?
        when !form.repeat &&
            !form.needsPlace &&
            !form.needsChild &&
            _justThese != '${weekly.lines}') {
      _asking = true;
      final yes = await _askWeekly(weekly);
      if (!mounted) return;
      setState(() => _asking = false);
      // Closed without an answer: nothing is sent.
      if (yes == null) return;
      if (yes) {
        setState(() => form.repeat = true);
      } else {
        _justThese = '${weekly.lines}';
      }
    }
    await _send(screen, shown: _shownCents(details), rules: details?.shown);
  }

  /// What the screen said the card pays, in [details]: after a
  /// yes to the weekly question, the price in the question.
  int? _shownCents(BookingDetails? details) =>
      form.repeat && details?.weekly != null
      ? details?.weeklyShownCents
      : details?.shownCents;

  Future<bool?> _askWeekly(
    ({
      String question,
      List<String> lines,
      String yesLabel,
      String noLabel,
      bool firstTime,
    })
    weekly,
  ) => showLessonSheet<bool>(context, (sheet) {
    final c = sheet.colors;
    final green = !weekly.firstTime;
    String label(bool yes) => yes ? weekly.yesLabel : weekly.noLabel;
    final picked = form.picked;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          HiCoachShape.space20,
          HiCoachShape.space12,
          HiCoachShape.space20,
          HiCoachShape.space20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HiCoachShape.space8,
          children: [
            const SheetGrabber(),
            Semantics(
              header: true,
              child: Text(
                weekly.question,
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            // The times first, then how to cancel (design/student,
            // Book-weekly). The times name the price without the distance
            // charge of the place picked, so it comes between them.
            for (final (i, line) in weekly.lines.indexed) ...[
              if (i == weekly.lines.length - 1)
                if (picked?.chargeLine case final charge?
                    when picked!.chargeCents > 0)
                  Text(
                    charge,
                    style: HiCoachText.bodyText.copyWith(color: c.ink),
                  ),
              HcWholeWords(
                line,
                style: i == weekly.lines.length - 1 && i > 0
                    ? HiCoachText.label.copyWith(color: c.grey)
                    : HiCoachText.bodyText.copyWith(color: c.ink),
              ),
            ],
            const SizedBox(height: HiCoachShape.space8),
            FilledButton(
              onPressed: () => Navigator.of(sheet).pop(green),
              child: HcWholeWords(label(green), textAlign: TextAlign.center),
            ),
            OutlinedButton(
              onPressed: () => Navigator.of(sheet).pop(!green),
              child: HcWholeWords(label(!green), textAlign: TextAlign.center),
            ),
          ],
        ),
      ),
    );
  });

  /// Sends the request. The body is made from the form alone, so a retry
  /// after a dropped connection sends the very same request, which the
  /// server answers as the first. [shown] is what the screen said the card
  /// pays: when it is no longer that, nothing is booked or held. Nor when the
  /// coach's rules aren't what it said any more ([BookingDetails.shown]).
  Future<void> _send(
    BookingScreen screen, {
    required int? shown,
    required String? rules,
  }) async {
    setState(() {
      _sending = true;
      _refusal = null;
    });
    final custom = _customTime;
    final body = {
      if (custom != null)
        ...custom.query
      else ...{
        'times': [for (final p in _picked) p.startsAt],
        'length': _length(screen),
      },
      ...form.body(weekly: custom == null),
      'shown_cents': ?shown,
      'shown': ?rules,
    };
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context);
    try {
      final json = await ref
          .read(apiClientProvider)
          .post(bookingPath(widget.slug), body: body);
      final sent = BookingSent.fromJson(json);
      container
        ..invalidate(studentHomeProvider)
        ..invalidate(comingUpProvider);
      if (stillOpen(this)) return _sent(screen, sent);
      // They went to another page meanwhile: said there, and nothing opens
      // over it. The lesson's page has the bank's step.
      final (:title, :line) = sent.sent;
      sayNotice(
        messenger,
        [title, if (line.isNotEmpty) line, ?sent.approve?.line].join('\n'),
      );
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      if (!mounted || (e is ApiError && e.status == 401)) return;
      final code = e is ApiError ? e.code : '';
      if (e is ApiError && code == 'book_custom_off') return _backToTimes(e);
      // The custom time was taken meanwhile, or can't be read: said on the
      // custom time, which asks again.
      final customGone =
          custom != null &&
          (code == 'slot_not_offered' || code == 'book_custom_time');
      if (customGone) {
        setState(() {
          _sending = false;
          _step = _Step.custom;
          _byCustom = false;
          _refusal = (message: refusalMessage(e), at: BookingAt.custom);
        });
        await _readCustom(custom.query);
        return;
      }
      setState(() {
        _sending = false;
        _refusal = (
          message: refusalMessage(e),
          at: code == 'slot_not_offered'
              ? BookingAt.times
              : _placeRefusals.contains(code)
              ? BookingAt.place
              : _childRefusals.contains(code)
              ? BookingAt.child
              : _promoRefusals.contains(code)
              ? BookingAt.promo
              : BookingAt.send,
        );
        // A card to add, or money owed, opens "Your card" by itself, below.
        _fixUrl = e is ApiError && !_cardRefusals.contains(code)
            ? e.details['web_url'] as String?
            : null;
        if (code == 'slot_not_offered') {
          // A start went meanwhile: the times are read again, with others
          // near it.
          _step = _Step.times;
          _wanted = [for (final p in _picked) p.startsAt].join(',');
          _picked = const [];
          ref.invalidate(bookingScreenProvider(_key));
        }
        if (_placeRefusals.contains(code)) form.open = BookingRow.place;
        // The code stays in its row, opened to fix it or take it out.
        if (_promoRefusals.contains(code)) form.open = BookingRow.promo;
      });
      // The new price or rule shows, with everything else as it was typed; on
      // the times and the custom time too, for who goes back.
      if (code == 'book_price_changed' || code == shownChanged) {
        ref.invalidate(bookingScreenProvider(_key));
        if (custom != null) await _readCustom(custom.query);
        if (mounted && _step == _Step.details) await _readDetails(screen);
        return;
      }
      if (e is! ApiError || !_cardRefusals.contains(code)) return;
      // "Your card", to add a card or pay what is owed. A card saved there
      // sends this same booking (Joshua, 22 Dec 2026: "Pick time first");
      // back without one, or after paying, the person sends it again.
      _asking = true;
      final asking = e.details['asking'] == null
          ? null
          : AskingCard.fromJson(jsonMap(e.details, 'asking'));
      final saved = await context.push<bool>(Routes.studentCard, extra: asking);
      if (!mounted) return;
      setState(() => _asking = false);
      if (saved != true) return;
      _cardAdded = true;
      _askedSteps = asking?.steps;
      // "Your card" said what is held once it is sent.
      await _send(screen, shown: asking?.shownCents ?? shown, rules: rules);
    }
  }

  /// "Your card", to change the one that was declined. With another saved, the
  /// booking is as it was, to send again.
  Future<void> _changeCard(String url) async {
    final saved = await openFix(
      GoRouter.of(context),
      ref.read(sharingProvider),
      url,
    );
    if (saved && mounted) setState(() => _refusal = null);
  }

  void _sent(BookingScreen screen, BookingSent sent) {
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    messenger.hideCurrentSnackBar();
    // The bank's step belongs to the other parent: no screen opens for it here.
    if (sent.approve case (:final line, lessonId: null)?) {
      messenger.showSnackBar(SnackBar(content: Text(line)));
    }
    final landsOn = switch (sent) {
      BookingSent(lessonId: final id?) => Routes.studentLesson(id),
      BookingSent(weeklyRequestId: final id?) => Routes.studentWeeklyRequest(
        id,
      ),
      _ => Routes.studentLessons,
    };
    final iphone = ref.read(phoneCalendarProvider).available;
    ref.read(afterBookingProvider.notifier).hold((
      at: landsOn,
      sent: (
        title: sent.sent.title,
        line: sent.sent.line,
        steps: _steps(screen),
      ),
      offer: sent.calendarOffer?.wordsFor(iphone: iphone),
    ));
    moveOn(context, () {
      router.go(Routes.studentLessons);
      if (landsOn != Routes.studentLessons) router.push(landsOn);
      // The bank wants to approve the hold: its approval screen, over the
      // lesson's page, which is read again once it is approved.
      if (sent.approve?.lessonId case final id?) {
        router.push(Routes.studentLessonPayment(id));
      }
    });
  }

  /// "Your card" in the app, then the screen read again (it may be open
  /// now); anything else on hicoach.app.
  Future<void> _open(String url) async {
    _refusal = null; // the screen is shut for it, and is read again
    await openFix(GoRouter.of(context), ref.read(sharingProvider), url);
    if (mounted) ref.invalidate(bookingScreenProvider(_key));
  }

  @override
  Widget build(BuildContext context) {
    followOthers();
    final c = context.colors;
    final state = ref.watch(bookingScreenProvider(_key));
    final screen = state.isLoading && !_quiet ? null : state.value;
    final details = _step == _Step.details ? _details : null;
    final custom = _step == _Step.custom ? _custom : null;
    return PopScope(
      canPop: _step == _Step.times && !form.typed && !nothingUnder(context),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_sending) _back();
      },
      child: Scaffold(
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
                foot: screen != null && screen.open
                    ? _foot(screen, custom)
                    : null,
                page: (end) => StudentList(
                  // Each step opens at its top, where its heading is.
                  key: ValueKey(_step),
                  end: end,
                  onRefresh: () async {
                    if (_step == _Step.details && screen != null) {
                      return _readDetails(screen);
                    }
                    if (_step == _Step.custom) {
                      return _readCustom(_customQuery);
                    }
                    final key = _key;
                    final now = await ref.refresh(
                      bookingScreenProvider(key).future,
                    );
                    // A time picked can have gone meanwhile.
                    if (mounted && key == _key && now.open) _dropTaken(now);
                  },
                  padding: EdgeInsets.zero,
                  children: [
                    _Band(
                      slug: widget.slug,
                      screen: screen,
                      title: details?.title ?? custom?.title,
                      line: details?.line ?? custom?.withLine,
                      onBack: _sending ? null : _back,
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        HiCoachShape.space20,
                        HiCoachShape.space20,
                        HiCoachShape.space20,
                        HiCoachShape.space32,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: HiCoachShape.space20,
                        children: [
                          if (screen != null && screen.open)
                            BookingSteps(
                              steps: _steps(screen),
                              at: _step != _Step.details && _picked.isEmpty
                                  ? 0
                                  : _cardAdded
                                  ? _steps(screen).length - 1
                                  : 1,
                            ),
                          if (screen != null && screen.open)
                            ?singaporeTimeLine(ref),
                          ...screen == null
                              ? [
                                  StudentNotLoaded(
                                    state: state,
                                    failed: state.error is ApiError
                                        ? refusalMessage(state.error!)
                                        : "Couldn't load the times.",
                                    // A coach who isn't there: another one,
                                    // as on hicoach.app.
                                    wayOnLabel: 'Find a coach',
                                    wayOn: Routes.studentFind,
                                    onRetry: () => ref.invalidate(
                                      bookingScreenProvider(_key),
                                    ),
                                  ),
                                ]
                              : !screen.open
                              ? [
                                  ..._shut(screen),
                                  ..._classes(screen),
                                  ..._about(screen),
                                  ..._reviews(screen),
                                  ..._reportCoach(screen),
                                ]
                              : _step == _Step.custom
                              ? _customStep()
                              : _step == _Step.details
                              ? [
                                  BookingDetailsStep(
                                    screen: screen,
                                    form: form,
                                    weekly: _customTime == null,
                                    enabled: !_sending,
                                    refusal: _refusal,
                                    onPickPlace: _pickPlace,
                                    onChanged: () => setState(() {}),
                                    onRequestChanged: () =>
                                        _readDetails(screen),
                                    onPromoTyped: () => _promoTyped(screen),
                                    promoRefusal: _details?.promoRefusal,
                                  ),
                                  _MoneyLine(
                                    // What the code typed does, then the money
                                    // line, as hicoach.app joins them. Why it
                                    // can't be used is said under its box
                                    // while the row is open.
                                    line: [
                                      if (_details?.promoRefusal == null ||
                                          form.open != BookingRow.promo)
                                        ?_details?.promoLine,
                                      _details?.moneyLine ?? screen.moneyLine,
                                    ].join(' '),
                                    failed: _detailsFailed,
                                    onRetry: () => _readDetails(
                                      screen,
                                      costBefore: _costBefore,
                                    ),
                                  ),
                                  if (_details?.weatherLine ??
                                          screen.weatherLine
                                      case final line?)
                                    Text(
                                      line,
                                      style: HiCoachText.label.copyWith(
                                        color: context.colors.grey,
                                      ),
                                    ),
                                  if (_cardLine(screen) case final line?
                                      when !_cardAdded)
                                    Text(
                                      line,
                                      style: HiCoachText.label.copyWith(
                                        color: context.colors.grey,
                                      ),
                                    ),
                                ]
                              : [
                                  ..._classes(screen),
                                  ..._times(screen),
                                  ..._about(screen),
                                  ..._reviews(screen),
                                  ..._reportCoach(screen),
                                ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _foot(BookingScreen screen, BookingCustom? custom) => switch (_step) {
    _Step.details => _AskFooter(
      button: screen.button,
      sendingLabel: _sending ? screen.sendingLabel : null,
      refusal: switch (_refusal) {
        (:final message, at: BookingAt.send || BookingAt.promo) => message,
        _ => null,
      },
      onChangeCard: switch (_fixUrl) {
        final url? when _refusal != null => () => _changeCard(url),
        _ => null,
      },
      onAsk:
          _sending ||
              _detailsLoading ||
              _detailsFailed ||
              (_picked.isEmpty && _customTime == null)
          ? null
          : () => _ask(screen),
    ),
    _Step.custom => switch (custom) {
      null => const SizedBox.shrink(),
      final custom => _NextFooter(
        spans: [custom.span],
        priceLines: custom.priceLines,
        label: custom.nextLabel,
        // Only while the coach is free at the time shown.
        onNext:
            custom.free &&
                !_customLoading &&
                _customError == null &&
                _customPicked == null
            ? () => _next(screen, byCustom: true)
            : null,
      ),
    },
    _Step.times => _NextFooter(
      spans: [for (final p in _picked) p.span],
      // The price is one lesson's.
      priceLines: [
        for (final line in screen.lengthPriceLines)
          _picked.length > 1 ? '$line each' : line,
      ],
      label: 'Next',
      onNext: _picked.isEmpty ? null : () => _next(screen),
    ),
  };

  /// `closed`, `stopped`, `owes` or `card`: the API's line in place of the
  /// form, and for a card its button to "Your card".
  List<Widget> _shut(BookingScreen screen) => [
    if (screen.stateLine case final line?)
      Text(
        SgFormat.wholeTimes(line),
        style: HiCoachText.bodyText.copyWith(color: context.colors.ink),
      ),
    if ((screen.webLabel, screen.webUrl) case (final label?, final url?))
      FilledButton(onPressed: () => _open(url), child: Text(label)),
  ];

  /// The coach's group classes over the times, as on hicoach.app: the first
  /// few, and the rest once "Show 2 more classes" is tapped.
  List<Widget> _classes(BookingScreen screen) {
    final classes = screen.classes;
    if (classes == null) return const [];
    final more = _allClasses ? null : classes.moreLabel;
    return [
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space8,
        children: [
          HcSectionLabel(classes.heading),
          for (final row
              in more == null ? classes.rows : classes.rows.take(classes.shown))
            ClassRowView(row),
          if (more != null)
            TextButton(
              onPressed: () => setState(() => _allClasses = true),
              child: Text(more),
            ),
        ],
      ),
    ];
  }

  /// What the coach wrote about themselves, after the times as on hicoach.app:
  /// it can be long.
  List<Widget> _about(BookingScreen screen) => [
    if (screen.coachAbout case (:final heading, :final text))
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space8,
        children: [
          HcSectionLabel(heading),
          Text(
            text,
            style: HiCoachText.bodyText.copyWith(color: context.colors.ink),
          ),
        ],
      ),
  ];

  /// The newest reviews after the times, so they don't push booking down,
  /// with "Show all reviews" while more show in all. With none there is no
  /// section: the rating under the name says "No reviews yet".
  List<Widget> _reviews(BookingScreen screen) {
    final reviews = screen.reviews;
    if (reviews == null || reviews.newest.isEmpty) return const [];
    return [
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space12,
        children: [
          Semantics(
            header: true,
            child: Text(
              reviews.heading,
              style: HiCoachText.labelStrong.copyWith(
                color: context.colors.grey,
              ),
            ),
          ),
          for (final review in reviews.newest)
            ReportableReview(
              review,
              slug: widget.slug,
              words: screen.reportReview,
            ),
          if (reviews.more)
            OutlinedButton(
              onPressed: () => context.push(Routes.studentReviews(widget.slug)),
              child: Text(reviews.allLabel),
            ),
        ],
      ),
    ];
  }

  /// "Report this coach", last, as on hicoach.app. Not on one's own page.
  List<Widget> _reportCoach(BookingScreen screen) => [
    if (screen.reportCoach case final words?)
      ReportLink(
        path: '/api/v1/student/coaches/${widget.slug}/report',
        words: words,
        reportedLine: screen.coachReportedLine,
      ),
  ];

  /// The custom time: loading and failed until its first answer, then the
  /// day, start and end with the answer.
  List<Widget> _customStep() {
    final custom = _custom;
    if (custom == null) {
      final error = _customError;
      return [
        StudentNotLoaded(
          state: error == null
              ? const AsyncLoading<void>()
              : AsyncError<void>(error, StackTrace.empty),
          failed: error is ApiError
              ? refusalMessage(error)
              : "Couldn't load the custom time.",
          onRetry: () => _readCustom(_customQuery),
        ),
      ];
    }
    return [
      BookingCustomStep(
        custom: custom,
        asked: _customPicked ?? custom.time,
        failed: _customError != null,
        refusal: _refusal?.at == BookingAt.custom ? _refusal!.message : null,
        enabled: !_sending,
        onPick: _pickCustom,
        onRetry: () => _readCustom(_customQuery),
      ),
    ];
  }

  List<Widget> _times(BookingScreen screen) {
    final c = context.colors;
    final days = screen.days;
    final shown = _shown(days);
    final anyBusy = days.any(
      (d) => d.parts.any((p) => p.starts.any((s) => s.busy)),
    );
    return [
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Semantics(
            header: true,
            child: Text(
              screen.lengthLabel,
              style: HiCoachText.label.copyWith(color: c.ink),
            ),
          ),
          HcSegmentedControl(
            segments: [for (final l in screen.lengths) HcSegment(l.label)],
            selectedIndex: screen.lengths.indexWhere((l) => l.current),
            onChanged: (i) => _pickLength(screen.lengths[i].minutes),
          ),
        ],
      ),
      if (screen.suggested case (:final name, :final starts)?)
        _group(screen, name, starts, dated: true),
      if (screen.noneLine case final none?)
        Text(none, style: HiCoachText.bodyStrong.copyWith(color: c.ink)),
      // Seven days to a row, as on hicoach.app, or fewer where "2 Jan" would
      // be drawn too small to read. A short last row keeps the days the width
      // of the others.
      if (days.isNotEmpty)
        LayoutBuilder(
          builder: (context, box) {
            const gap = HiCoachShape.space4;
            final least = 40 * HcLayout.textSizeOf(context);
            final row = ((box.maxWidth + gap) / (least + gap)).floor().clamp(
              1,
              7,
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: HiCoachShape.space8,
              children: [
                for (var from = 0; from < days.length; from += row)
                  _week(screen, days, from, row, shown, box.maxWidth),
              ],
            );
          },
        ),
      if (shown != null)
        ..._starts(screen, days[shown])
      else if (_day case final day? when days.isNotEmpty)
        Semantics(
          liveRegion: true,
          child: Text(
            'No free ${screen.lengths.firstWhere((l) => l.current).label} '
            'times on ${day.label}. Pick another day.',
            style: HiCoachText.bodyStrong.copyWith(color: c.ink),
          ),
        ),
      if (screen.busyLine case final line? when anyBusy)
        Text(line, style: HiCoachText.label.copyWith(color: c.grey)),
      // Only while the coach takes custom times. Under the starts it is a text
      // link, so it is never taken for the button that goes on with the start
      // picked (Joshua, 23 Dec 2026); with no free start it is a button.
      if (screen.customLabel case final label?)
        if (days.isEmpty)
          OutlinedButton(
            onPressed: _sending ? null : () => _openCustom(screen),
            child: Text(label),
          )
        else
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                alignment: Alignment.centerLeft,
              ),
              onPressed: _sending ? null : () => _openCustom(screen),
              child: Text(label),
            ),
          ),
      if (_refusal case (:final message, at: BookingAt.times))
        StudentRefusal(message),
    ];
  }

  Widget _week(
    BookingScreen screen,
    List<BookingDay> days,
    int from,
    int row,
    int? shown,
    double width,
  ) {
    const gap = HiCoachShape.space4;
    final count = (days.length - from).clamp(1, row);
    final day = (width - gap * (row - 1)) / row;
    final last = days[from + count - 1];
    return SizedBox(
      width: day * count + gap * (count - 1),
      child: HcDayStrip(
        label: count == 1
            ? days[from].label
            : '${days[from].label} to ${last.label}',
        days: [
          for (final (i, d) in days.indexed.skip(from).take(row))
            HcDayStripDay(
              name: d.name,
              date: d.number,
              label: d.label,
              newMonth:
                  i > 0 &&
                  HcDayStripDay.monthChanges(days[i - 1].label, d.label),
            ),
        ],
        selectedIndex: shown != null && shown >= from && shown < from + row
            ? shown - from
            : null,
        onSelected: (i) => setState(() {
          _day = days[from + i];
          _said = null;
        }),
      ),
    );
  }

  /// Starts under their heading: a part of the day, or the suggested ones
  /// ([dated]: each says its day, so it needs more room).
  Widget _group(
    BookingScreen screen,
    String name,
    List<BookingStart> starts, {
    bool dated = false,
  }) {
    final c = context.colors;
    final full = _picked.length >= screen.maxTimes;
    SlotChipState stateOf(BookingStart s) {
      if (!s.free) return SlotChipState.blocked;
      if (_picked.any((p) => p.startsAt == s.startsAt)) {
        return SlotChipState.chosen;
      }
      if (full || _picked.any(s.overlaps)) return SlotChipState.off;
      return SlotChipState.free;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space8,
      children: [
        Semantics(
          header: true,
          child: Text(
            name,
            style: HiCoachText.labelStrong.copyWith(color: c.grey),
          ),
        ),
        LayoutBuilder(
          builder: (context, box) {
            const gap = HiCoachShape.space8;
            // Room for "Chosen" or "Busy for you" under a time: three
            // to a row on a phone, as on the move screen (the drawing
            // has four), fewer with larger text. With their day, two on an
            // iPad as well, as on the move screen.
            final least = (dated ? 152 : 96) * HcLayout.textSizeOf(context);
            final columns = ((box.maxWidth + gap) / (least + gap))
                .floor()
                .clamp(1, dated ? 2 : 4);
            final width = (box.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final s in starts)
                  SizedBox(
                    width: width,
                    child: HcSlotChip(
                      time: s.label,
                      state: stateOf(s),
                      freeNote: s.busy ? screen.busyLabel : null,
                      semanticLabel: switch (stateOf(s)) {
                        SlotChipState.blocked => '${s.label}, not free',
                        SlotChipState.chosen => '${s.span}, chosen',
                        _ when s.busy => '${s.span}, ${screen.busyLabel}',
                        _ => s.span,
                      },
                      onTap: _sending ? null : () => _tapStart(screen, s),
                      onTapBlocked: s.takenLine == null
                          ? null
                          : () => setState(() => _said = s.takenLine),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  List<Widget> _starts(BookingScreen screen, BookingDay day) {
    return [
      for (final part in day.parts)
        if (part.starts.isNotEmpty) _group(screen, part.name, part.starts),
      if (_said case final said?)
        Semantics(
          liveRegion: true,
          child: Text(
            said,
            style: HiCoachText.bodyStrong.copyWith(color: context.colors.ink),
          ),
        ),
    ];
  }
}

/// The heading a step opens with. "Next" went with the step before, so for
/// someone on a keyboard the focus goes here, and Tab on from it.
class _StepHeading extends StatefulWidget {
  const _StepHeading({required this.child});

  final Widget child;

  @override
  State<_StepHeading> createState() => _StepHeadingState();
}

class _StepHeadingState extends State<_StepHeading> {
  final _focus = FocusNode(skipTraversal: true);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && keyboardIsNowhere) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Focus(focusNode: _focus, child: widget.child);
}

/// The dark top: Back, and the coach with their price, badge and tags and
/// the button to their video (as on hicoach.app's booking page), or the
/// request's heading on the details step once the API has it. The heart sits
/// at the right of the coach, as on hicoach.app's booking page.
class _Band extends StatelessWidget {
  const _Band({
    required this.slug,
    required this.screen,
    required this.title,
    required this.line,
    required this.onBack,
  });

  final String slug;
  final BookingScreen? screen;
  final String? title;
  final String? line;
  final VoidCallback? onBack;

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
            child: IconButton(
              tooltip: 'Back',
              onPressed: onBack,
              icon: Icon(Symbols.chevron_left_rounded, color: c.paper),
            ),
          ),
          if (title case final title?)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                // Said as Next opens the step: no new page opens.
                HcTold(
                  child: _StepHeading(
                    child: HcPageName(
                      child: HcWholeWords(
                        SgFormat.wholeTimes(title),
                        style: HiCoachText.title1.copyWith(color: c.paper),
                      ),
                    ),
                  ),
                ),
                if (line case final line?)
                  Text(
                    SgFormat.wholeTimes(line),
                    style: HiCoachText.bodyText.copyWith(color: c.greyOnDark),
                  ),
              ],
            )
          else if (screen != null)
            Row(
              // The photo and the heart stay by the name when a badge and
              // tags make the words tall, as on hicoach.app.
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: HiCoachShape.space12,
              children: [
                HcAvatar(
                  name: screen.coachName,
                  photoUrl: screen.coachPhotoUrl,
                  size: 48,
                ),
                Expanded(
                  // One group, so the name is read before the rating under
                  // it, and the heart after both.
                  child: Semantics(
                    container: true,
                    explicitChildNodes: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        HcPageName(
                          child: HcWholeWords(
                            'Book ${screen.coachName}',
                            style: HiCoachText.title2.copyWith(color: c.paper),
                          ),
                        ),
                        // Under the heading, as on hicoach.app's booking page.
                        if (screen.reviews case final reviews?)
                          RatingLine(reviews.rating, onDark: true),
                        for (final line in [
                          ...screen.priceLines,
                          ...screen.creditLines,
                        ])
                          Text(
                            line,
                            style: HiCoachText.label.copyWith(
                              color: c.greyOnDark,
                            ),
                          ),
                        if (screen.coachBadge case final badge?)
                          CoachBadgeButton(badge: badge),
                        if (screen.coachTags.isNotEmpty)
                          CoachTagChips(tags: screen.coachTags),
                        if (screen.replyLine case final line?)
                          Text(
                            line,
                            style: HiCoachText.label.copyWith(
                              color: c.greyOnDark,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (screen.coachHeart case final heart?)
                  FavouriteHeart(
                    slug: slug,
                    on: heart.on,
                    label: heart.label,
                    onDark: true,
                  ),
              ],
            ),
          if (title == null &&
              (screen?.coachVideo != null ||
                  screen?.messageLabel != null ||
                  screen?.packages != null))
            Wrap(
              spacing: HiCoachShape.space8,
              runSpacing: HiCoachShape.space8,
              children: [
                // Only behind its button: nothing of the video loads before.
                if (screen?.coachVideo case final video?)
                  OutlinedButton.icon(
                    style: inkFocusRing(c, rest: BorderSide(color: c.line)),
                    onPressed: () => openCoachVideo(context, url: video.url),
                    icon: const Icon(Symbols.play_arrow_rounded, size: 20),
                    label: HcWholeWords(video.label),
                  ),
                // The lines for no free times and for a coach who isn't
                // taking bookings say to message them: this is where.
                if (screen?.messageLabel case final label?)
                  OutlinedButton.icon(
                    style: inkFocusRing(c, rest: BorderSide(color: c.line)),
                    onPressed: () => context.push(Routes.studentChat(slug)),
                    icon: const Icon(Symbols.chat_bubble_rounded, size: 20),
                    label: HcWholeWords(label),
                  ),
                // Its own way in beside booking (Joshua, 21 Dec 2026): the
                // coach's packages on offer. Booking below stays as it is.
                if (screen?.packages case final label?)
                  OutlinedButton(
                    style: inkFocusRing(c, rest: BorderSide(color: c.line)),
                    onPressed: () =>
                        context.push(Routes.studentCoachPackages(slug)),
                    child: HcWholeWords(label),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// The money line above the button, as the API last wrote it.
class _MoneyLine extends StatelessWidget {
  const _MoneyLine({
    required this.line,
    required this.failed,
    required this.onRetry,
  });

  final String line;
  final bool failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (failed) {
      return Row(
        spacing: HiCoachShape.space8,
        children: [
          Expanded(
            child: Text(
              "Couldn't load the price.",
              style: HiCoachText.labelStrong.copyWith(color: c.danger),
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      );
    }
    return Semantics(
      liveRegion: true,
      child: Text(line, style: HiCoachText.label.copyWith(color: c.grey)),
    );
  }
}

/// The starts picked and the price of one lesson of the length, or the
/// custom time and its price, then Next.
class _NextFooter extends StatelessWidget {
  const _NextFooter({
    required this.spans,
    required this.priceLines,
    required this.label,
    required this.onNext,
  });

  final List<String> spans;
  final List<String> priceLines;
  final String label;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final picked = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          // Many starts scroll here, so the price and the button stay in sight.
          // One is always whole, as large text may need more for it: a bar too
          // tall for that goes to the end of the page (HcPageFoot).
          constraints: BoxConstraints(
            maxHeight: spans.length == 1
                ? double.infinity
                : MediaQuery.sizeOf(context).height / 5,
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final span in spans)
                  Text(
                    SgFormat.wholeTimes(span),
                    style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                  ),
              ],
            ),
          ),
        ),
        for (final price in priceLines)
          Text(price, style: HiCoachText.label.copyWith(color: c.grey)),
      ],
    );
    // One piece, so the price is read with its times and before the button,
    // and said again when another length or time changes it.
    final said = Semantics(
      container: true,
      liveRegion: true,
      label: [...spans, ...priceLines].join('\n'),
      excludeSemantics: true,
      child: picked,
    );
    final next = FilledButton(onPressed: onNext, child: Text(label));
    return _Foot(
      // Beside the button, large text would leave a start no room to be read.
      child: HcLayout.largeTextOf(context)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              spacing: HiCoachShape.space12,
              children: [said, next],
            )
          : Row(
              spacing: HiCoachShape.space16,
              children: [
                Expanded(child: said),
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 88),
                  child: next,
                ),
              ],
            ),
    );
  }
}

/// A refusal that belongs to the request as a whole, with "Change your card"
/// for a declined one, then the API's button.
class _AskFooter extends StatelessWidget {
  const _AskFooter({
    required this.button,
    required this.sendingLabel,
    required this.refusal,
    required this.onChangeCard,
    required this.onAsk,
  });

  final String button;

  /// The button's words with a spinner while the request is on its way; null
  /// when it isn't.
  final String? sendingLabel;
  final String? refusal;
  final VoidCallback? onChangeCard;
  final VoidCallback? onAsk;

  @override
  Widget build(BuildContext context) => _Foot(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space12,
      children: [
        if (refusal case final refusal?) StudentRefusal(refusal),
        if (onChangeCard case final change?)
          OutlinedButton(
            onPressed: change,
            child: const Text('Change your card', textAlign: TextAlign.center),
          ),
        FilledButton(
          onPressed: onAsk,
          child: switch (sendingLabel) {
            final label? => StudentSending(label: label),
            null => Text(button),
          },
        ),
      ],
    ),
  );
}

class _Foot extends StatelessWidget {
  const _Foot({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      decoration: BoxDecoration(
        color: c.paper,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            HiCoachShape.space20,
            HiCoachShape.space16,
            HiCoachShape.space20,
            HiCoachShape.space16,
          ),
          child: child,
        ),
      ),
    );
  }
}
