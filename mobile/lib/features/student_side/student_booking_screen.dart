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
import '../../core/api/api_error.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/day_strip.dart';
import '../../core/widgets/ink_band.dart';
import '../../core/widgets/segmented_control.dart';
import '../../core/widgets/slot_chip.dart';
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;
import '../places/place_models.dart';
import 'booking_details.dart';
import 'booking_models.dart';
import 'student_page.dart';
import 'student_providers.dart';

const _placeRefusals = {
  'place_pick',
  'place_not_found',
  'places_unavailable',
  'link_distance_unmeasured',
  'book_charge_changed',
  'book_class_place',
};
const _childRefusals = {'child_name', 'child_birth_year'};
const _cardRefusals = {'card_needed', 'payment_owed'};

/// Asking coach [slug] for lessons (piece A6; design/student, Book-times,
/// Book-details and Book-weekly): the length and the starts, then who it is
/// for, the place, the court and a note, with the money line the API works
/// out as the request changes. Every word and amount is the API's.
class StudentBookingScreen extends ConsumerStatefulWidget {
  const StudentBookingScreen({super.key, required this.slug});

  final String slug;

  @override
  ConsumerState<StudentBookingScreen> createState() => _BookingState();
}

class _BookingState extends ConsumerState<StudentBookingScreen> {
  /// The length asked for; null opens on the API's 1 h.
  int? _minutes;
  bool _onDetails = false;

  /// The day shown, an index into the screen's days.
  int? _day;

  /// The starts picked, in time order.
  List<BookingStart> _picked = const [];

  /// A taken start's sentence, said once it is tapped.
  String? _said;

  late final form = BookingForm(onPlaceChanged: _placeChanged);

  BookingDetails? _details;
  bool _detailsLoading = false;
  bool _detailsFailed = false;
  int _detailsAsked = 0;

  /// The request is on its way: everything is off until it lands.
  bool _sending = false;
  ({String message, BookingAt at})? _refusal;

  late final AppLifecycleListener _resumed;

  ({String slug, int? minutes}) get _key =>
      (slug: widget.slug, minutes: _minutes);

  @override
  void initState() {
    super.initState();
    _resumed = AppLifecycleListener(onResume: _readAgainIfShut);
  }

  @override
  void dispose() {
    _resumed.dispose();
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

  void _back() {
    if (!_onDetails) return _leave();
    setState(() {
      _onDetails = false;
      _refusal = null;
    });
  }

  void _pickLength(int minutes) => setState(() {
    _minutes = minutes;
    _picked = const [];
    _said = null;
    _refusal = null;
  });

  void _tapStart(BookingStart start) => setState(() {
    _said = null;
    _refusal = null;
    final picked = _picked.any((p) => p.startsAt == start.startsAt);
    _picked = picked
        ? [..._picked.where((p) => p.startsAt != start.startsAt)]
        : ([..._picked, start]..sort((a, b) => a.from.compareTo(b.from)));
  });

  int _length(BookingScreen screen) =>
      screen.lengths.firstWhere((l) => l.current).minutes;

  void _next(BookingScreen screen) {
    setState(() {
      _onDetails = true;
      _refusal = null;
      form.startFor(screen);
    });
    _readDetails(screen);
  }

  /// The money line, the heading and the weekly question for the request as
  /// it stands. A late answer to an older request is dropped.
  Future<void> _readDetails(BookingScreen screen) async {
    final asked = ++_detailsAsked;
    setState(() {
      _detailsLoading = true;
      _detailsFailed = false;
    });
    try {
      final json = await ref
          .read(apiClientProvider)
          .get(
            '${bookingPath(widget.slug)}/details',
            query: {
              'times[]': [for (final p in _picked) p.startsAt],
              'length': '${_length(screen)}',
              ...form.detailsQuery(),
            },
          );
      final details = BookingDetails.fromJson(json);
      if (!mounted || asked != _detailsAsked) return;
      setState(() {
        _details = details;
        _detailsLoading = false;
      });
    } on Object catch (e) {
      if (!mounted || asked != _detailsAsked) return;
      if (e is ApiError && e.status == 401) return;
      setState(() {
        _detailsLoading = false;
        _detailsFailed = true;
      });
    }
  }

  void _placeChanged() {
    final screen = ref.read(bookingScreenProvider(_key)).value;
    if (screen != null && _onDetails) _readDetails(screen);
  }

  /// The place picked from the suggestions: the coach's distance charge for
  /// it, before anything is asked. The ticket is what the place box keeps.
  Future<String> _pickPlace(PlaceSuggestion suggestion, String session) async {
    final ticket = suggestion.ticket;
    if (ticket == null) {
      throw const ApiError(
        'unexpected_response',
        'The server sent something the app does not understand.',
        0,
      );
    }
    final json = await ref
        .read(apiClientProvider)
        .post(
          '${bookingPath(widget.slug)}/place',
          body: {'ticket': ticket, 'session': session},
        );
    form.picked = PickedPlace.fromJson(json, ticket: ticket, session: session);
    _placeChanged();
    return ticket;
  }

  Future<void> _ask(BookingScreen screen) async {
    if (_sending || _detailsLoading) return;
    if (_details?.weekly case final weekly? when !form.repeat) {
      final yes = await _askWeekly(weekly);
      // Closed without an answer: nothing is sent.
      if (yes == null || !mounted) return;
      if (yes) setState(() => form.repeat = true);
    }
    await _send(screen);
  }

  Future<bool?> _askWeekly(
    ({String question, List<String> lines, String yesLabel, String noLabel})
    weekly,
  ) => showLessonSheet<bool>(context, (sheet) {
    final c = sheet.colors;
    return SafeArea(
      child: Padding(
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
            // Book-weekly).
            for (final (i, line) in weekly.lines.indexed)
              Text(
                line,
                style: i == weekly.lines.length - 1 && i > 0
                    ? HiCoachText.label.copyWith(color: c.grey)
                    : HiCoachText.bodyText.copyWith(color: c.ink),
              ),
            const SizedBox(height: HiCoachShape.space8),
            FilledButton(
              onPressed: () => Navigator.of(sheet).pop(true),
              child: Text(weekly.yesLabel),
            ),
            OutlinedButton(
              onPressed: () => Navigator.of(sheet).pop(false),
              child: Text(weekly.noLabel),
            ),
          ],
        ),
      ),
    );
  });

  /// Sends the request. The body is made from the form alone, so a retry
  /// after a dropped connection sends the very same request, which the
  /// server answers as the first.
  Future<void> _send(BookingScreen screen) async {
    setState(() {
      _sending = true;
      _refusal = null;
    });
    final body = {
      'times': [for (final p in _picked) p.startsAt],
      'length': _length(screen),
      ...form.body(),
    };
    try {
      final json = await ref
          .read(apiClientProvider)
          .post(bookingPath(widget.slug), body: body);
      final sent = BookingSent.fromJson(json);
      if (!mounted) return;
      _sent(sent);
    } on Object catch (e) {
      if (!mounted || (e is ApiError && e.status == 401)) return;
      final code = e is ApiError ? e.code : '';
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
              : BookingAt.send,
        );
        if (code == 'slot_not_offered') {
          // A start went meanwhile: the times are read again.
          _onDetails = false;
          _picked = const [];
          ref.invalidate(bookingScreenProvider(_key));
        }
        if (_placeRefusals.contains(code)) form.open = BookingRow.place;
      });
      // hicoach.app's card page, until the app has its own (piece A5).
      if (e is ApiError && _cardRefusals.contains(code)) {
        if (e.details['web_url'] case final String url) _open(url);
      }
    }
  }

  void _sent(BookingSent sent) {
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    ref
      ..invalidate(studentHomeProvider)
      ..invalidate(comingUpProvider);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text([sent.notice, ?sent.approve?.line].join('\n'))),
      );
    if (sent.approve case final approve?) _open(approve.webUrl);
    router.go(Routes.studentLessons);
    if (sent.lessonId case final id?) router.push(Routes.studentLesson(id));
  }

  void _open(String url) {
    final uri = Uri.tryParse(url);
    if (uri != null) ref.read(sharingProvider).open(uri);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = ref.watch(bookingScreenProvider(_key));
    final screen = state.isLoading ? null : state.value;
    final details = _onDetails ? _details : null;
    return PopScope(
      canPop: !_onDetails,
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
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: StudentList(
                  onRefresh: () async {
                    if (_onDetails && screen != null) {
                      return _readDetails(screen);
                    }
                    return ref.refresh(bookingScreenProvider(_key).future);
                  },
                  padding: EdgeInsets.zero,
                  children: [
                    _Band(
                      screen: screen,
                      title: details?.title,
                      line: details?.line,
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
                        children: screen == null
                            ? [
                                StudentNotLoaded(
                                  state: state,
                                  failed: state.error is ApiError
                                      ? refusalMessage(state.error!)
                                      : "Couldn't load the times.",
                                  onRetry: () => ref.invalidate(
                                    bookingScreenProvider(_key),
                                  ),
                                ),
                              ]
                            : !screen.open
                            ? _shut(screen)
                            : _onDetails
                            ? [
                                BookingDetailsStep(
                                  screen: screen,
                                  form: form,
                                  enabled: !_sending,
                                  refusal: _refusal,
                                  onPickPlace: _pickPlace,
                                  onChanged: () => setState(() {}),
                                  onRequestChanged: () => _readDetails(screen),
                                ),
                                _MoneyLine(
                                  line: _details?.moneyLine ?? screen.moneyLine,
                                  failed: _detailsFailed,
                                  onRetry: () => _readDetails(screen),
                                ),
                              ]
                            : _times(screen),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (screen != null && screen.open)
              _onDetails
                  ? _AskFooter(
                      button: screen.button,
                      refusal: _refusal?.at == BookingAt.send
                          ? _refusal!.message
                          : null,
                      onAsk:
                          _sending ||
                              _detailsLoading ||
                              _detailsFailed ||
                              _picked.isEmpty
                          ? null
                          : () => _ask(screen),
                    )
                  : _NextFooter(
                      spans: [for (final p in _picked) p.span],
                      priceLines: screen.lengthPriceLines,
                      onNext: _picked.isEmpty ? null : () => _next(screen),
                    ),
          ],
        ),
      ),
    );
  }

  /// `closed`, `stopped`, `owes` or `card`: the API's line in place of the
  /// form, and for a card its button to hicoach.app.
  List<Widget> _shut(BookingScreen screen) => [
    if (screen.stateLine case final line?)
      Text(
        line,
        style: HiCoachText.bodyText.copyWith(color: context.colors.ink),
      ),
    if ((screen.webLabel, screen.webUrl) case (final label?, final url?))
      FilledButton(onPressed: () => _open(url), child: Text(label)),
  ];

  List<Widget> _times(BookingScreen screen) {
    final c = context.colors;
    final days = screen.days;
    final firstFree = days.indexWhere((d) => d.free);
    final shown = switch (_day) {
      final i? when i < days.length && days[i].free => i,
      _ => firstFree < 0 ? null : firstFree,
    };
    final anyBusy = days.any(
      (d) => d.parts.any((p) => p.starts.any((s) => s.busy)),
    );
    return [
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Text(
            screen.lengthLabel,
            style: HiCoachText.label.copyWith(color: c.ink),
          ),
          HcSegmentedControl(
            segments: [for (final l in screen.lengths) HcSegment(l.label)],
            selectedIndex: screen.lengths.indexWhere((l) => l.current),
            onChanged: (i) => _pickLength(screen.lengths[i].minutes),
          ),
        ],
      ),
      if (screen.noneLine case final none?)
        Text(none, style: HiCoachText.bodyStrong.copyWith(color: c.ink)),
      // Seven days to a row, starting today, as on hicoach.app. A short last
      // row keeps the days the width of the others.
      if (days.isNotEmpty)
        LayoutBuilder(
          builder: (context, box) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: HiCoachShape.space8,
            children: [
              for (var from = 0; from < days.length; from += 7)
                _week(screen, days, from, shown, box.maxWidth),
            ],
          ),
        ),
      if (shown != null) ..._starts(screen, days[shown]),
      if (screen.busyLine case final line? when anyBusy)
        Text(line, style: HiCoachText.label.copyWith(color: c.grey)),
      if (_refusal case (:final message, at: BookingAt.times))
        StudentRefusal(message),
    ];
  }

  Widget _week(
    BookingScreen screen,
    List<BookingDay> days,
    int from,
    int? shown,
    double width,
  ) {
    const gap = HiCoachShape.space4;
    final count = (days.length - from).clamp(1, 7);
    final day = (width - gap * 6) / 7;
    final last = days[from + count - 1];
    return SizedBox(
      width: day * count + gap * (count - 1),
      child: HcDayStrip(
        label: count == 1
            ? days[from].label
            : '${days[from].label} to ${last.label}',
        days: [
          for (final d in days.skip(from).take(7))
            HcDayStripDay(
              name: d.name,
              date: d.number,
              label: d.free ? d.label : '${d.label}, no times',
              off: !d.free,
              offNote: null,
            ),
        ],
        selectedIndex: shown != null && shown >= from && shown < from + 7
            ? shown - from
            : null,
        onSelected: (i) => setState(() {
          _day = from + i;
          _said = null;
        }),
      ),
    );
  }

  List<Widget> _starts(BookingScreen screen, BookingDay day) {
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

    return [
      for (final part in day.parts)
        if (part.starts.isNotEmpty)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: HiCoachShape.space8,
            children: [
              Semantics(
                header: true,
                child: Text(
                  part.name,
                  style: HiCoachText.labelStrong.copyWith(color: c.grey),
                ),
              ),
              LayoutBuilder(
                builder: (context, box) {
                  const gap = HiCoachShape.space8;
                  // Room for "Chosen" or "Busy for you" under a time: three
                  // to a row on a phone, as on the move screen (the drawing
                  // has four), fewer with larger text.
                  final least = MediaQuery.textScalerOf(context).scale(96);
                  final columns = ((box.maxWidth + gap) / (least + gap))
                      .floor()
                      .clamp(1, 4);
                  final width = (box.maxWidth - gap * (columns - 1)) / columns;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      for (final s in part.starts)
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
                            onTap: _sending ? null : () => _tapStart(s),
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
          ),
      if (_said case final said?)
        Semantics(
          liveRegion: true,
          child: Text(
            said,
            style: HiCoachText.bodyStrong.copyWith(color: c.ink),
          ),
        ),
    ];
  }
}

/// The dark top: Back, and the coach with their price, or the request's
/// heading on the details step once the API has it.
class _Band extends StatelessWidget {
  const _Band({
    required this.screen,
    required this.title,
    required this.line,
    required this.onBack,
  });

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
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: HiCoachText.title1.copyWith(color: c.paper),
                  ),
                ),
                if (line case final line?)
                  Text(
                    line,
                    style: HiCoachText.bodyText.copyWith(color: c.greyOnDark),
                  ),
              ],
            )
          else if (screen != null)
            Row(
              spacing: HiCoachShape.space12,
              children: [
                HcAvatar(
                  name: screen.coachName,
                  photoUrl: screen.coachPhotoUrl,
                  size: 48,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          'Book ${screen.coachName}',
                          style: HiCoachText.title2.copyWith(color: c.paper),
                        ),
                      ),
                      for (final price in screen.priceLines)
                        Text(
                          price,
                          style: HiCoachText.label.copyWith(
                            color: c.greyOnDark,
                          ),
                        ),
                    ],
                  ),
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

/// The starts picked and the price of one lesson of the length, then Next.
class _NextFooter extends StatelessWidget {
  const _NextFooter({
    required this.spans,
    required this.priceLines,
    required this.onNext,
  });

  final List<String> spans;
  final List<String> priceLines;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return _Foot(
      child: Row(
        spacing: HiCoachShape.space16,
        children: [
          Expanded(
            child: ConstrainedBox(
              // Many starts scroll here, so the button stays in reach.
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height / 4,
              ),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final span in spans)
                      Text(
                        span,
                        style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                      ),
                    for (final price in priceLines)
                      Text(
                        price,
                        style: HiCoachText.label.copyWith(color: c.grey),
                      ),
                  ],
                ),
              ),
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 88),
            child: FilledButton(onPressed: onNext, child: const Text('Next')),
          ),
        ],
      ),
    );
  }
}

/// A refusal that belongs to the request as a whole, then the API's button.
class _AskFooter extends StatelessWidget {
  const _AskFooter({
    required this.button,
    required this.refusal,
    required this.onAsk,
  });

  final String button;
  final String? refusal;
  final VoidCallback? onAsk;

  @override
  Widget build(BuildContext context) => _Foot(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space12,
      children: [
        if (refusal case final refusal?) StudentRefusal(refusal),
        FilledButton(onPressed: onAsk, child: Text(button)),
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
