import 'dart:async';
import 'dart:convert';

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
import '../../core/api/send_once.dart';
import '../../core/format/sg_format.dart';
import '../../core/models/lesson_card.dart' show LessonStatus;
import '../../core/models/line_names.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/empty_state_card.dart';
import '../../core/widgets/focus_ring.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/page_band.dart';
import '../../core/widgets/price_advice.dart';
import '../../core/widgets/refusal.dart';
import '../../core/widgets/segmented_control.dart';
import '../../core/widgets/side_by_side.dart';
import '../../core/widgets/whole_text.dart';
import '../chat/chat_controller.dart';
import '../home/home_controller.dart';
import '../packages/send_package_form.dart';
import '../places/place_field.dart';
import '../schedule/schedule_controller.dart';
import '../schedule/week_view.dart' show sgDay;
import '../settings/settings_sheets.dart' show PickTripsStart;
import '../setup/setup_controller.dart';
import '../setup/setup_models.dart' show CoachSport, CoachSports;
import '../setup/setup_steps_card.dart' show setupStepAction, setupStepRoute;
import '../students/students_controller.dart';
import 'book_confirmed_sheet.dart';
import 'group_class_form.dart';
import 'link_form_widgets.dart';
import 'link_models.dart';
import 'link_times.dart';

const _weekdays = [
  'Mondays',
  'Tuesdays',
  'Wednesdays',
  'Thursdays',
  'Fridays',
  'Saturdays',
  'Sundays',
];

/// New lesson (design/canvas/project/New-lesson): who it's for, when, where,
/// who books the court, a title and notes, and the price, then "Send lesson
/// link". The rate box starts with the coach's rate; a different rate is for
/// this link only (spec, 8 Dec 2026). "Group class" at the top swaps the form
/// for [GroupClassForm]: one link that many students join. "Package" swaps
/// it for [SendPackageForm]: one of the coach's packages, sent as a link.
/// A coach of several sports picks the sport at the top of the form.
///
/// Opened from a chat ([chatId]) it sends the lesson into that chat as a card
/// for the person in it (docs/requirements.md, "Chat, 8 Dec 2026"): the
/// students offered are the ones that person books for, and there is no
/// group class or package.
class NewLessonScreen extends ConsumerStatefulWidget {
  const NewLessonScreen({
    super.key,
    this.tabIndex = 0,
    this.chatId,
    this.learnerId,
    this.payerId,
    this.sportId,
    this.length,
    this.date,
    this.start,
  });

  /// The tab to go back to.
  final int tabIndex;

  /// The chat the lesson is sent into, when opened from one.
  final String? chatId;

  /// The student already chosen, when opened from the Students tab: the
  /// learner and who pays for them.
  final String? learnerId;
  final String? payerId;

  /// The sport, length, Singapore day and start (minutes into it) to begin
  /// with, from a lesson that stays cancelled after a holiday. Each is used
  /// only when the form offers it, and the day only when it is not past. A day
  /// without a start is a free day tapped on Schedule.
  final String? sportId;
  final int? length;
  final DateTime? date;
  final int? start;

  @override
  ConsumerState<NewLessonScreen> createState() => _NewLessonScreenState();
}

class _NewLessonScreenState extends ConsumerState<NewLessonScreen> {
  final _once = SendOnce();

  final _query = TextEditingController();
  final _place = PlaceFieldController();
  final _title = TextEditingController();
  final _note = TextEditingController();
  final _private = TextEditingController();
  final _rate = TextEditingController();

  /// The coach's sports; empty until they are read.
  List<CoachSport> _sports = const [];

  /// The sport picked, for a coach of several. Null with one sport: the API
  /// then needs no telling.
  String? _sportId;

  /// The set-up step a link or a class can't be made without: "sport" for a
  /// coach who teaches none yet, "rate" when no sport has a rate. Null when
  /// neither is missing, or the sports couldn't be read.
  String? _stepFirst;

  Timer? _searchTimer;
  Timer? _rateTimer;

  /// The coach's rate for the sport, from its first check.
  int? _usualRate;
  bool _rateEdited = false;
  String? _rateError;

  AsyncValue<List<StudentOption>> _students = const AsyncLoading();
  StudentOption? _chosen;
  bool _newStudent = false;
  bool _forChild = false;

  /// From a chat: the students of the person in it have been asked for.
  bool _askedForChat = false;

  late DateTime _date;
  int _start = 9 * 60;
  int _length = 60;
  bool _repeats = false;

  /// The coach has changed the date, time or length, so the next free time
  /// no longer moves it.
  bool _timePicked = false;

  bool _studentChoosesPlace = false;

  /// The picked place the last check was asked about: the price includes
  /// the distance charge for it.
  String? _checkedPlace;

  String? get _placeForCheck => _studentChoosesPlace ? null : _place.placeId;
  String _courtBooker = 'student';

  AsyncValue<LinkCheck>? _check;
  int _checkSeq = 0;
  bool _sending = false;

  /// The group class is being sent, which can be from behind this form.
  bool _classSending = false;
  String? _error;

  /// "Lesson" (both false), "Group class" or "Package".
  bool _groupClass = false;
  bool _package = false;

  /// The class form stays built once opened, so switching back and forth
  /// keeps what was typed in it.
  bool _classOpened = false;

  @override
  void initState() {
    super.initState();
    final today = sgDay(ref.read(clockProvider)());
    _date = today.add(const Duration(days: 1));
    _sportId = widget.sportId;
    final length = widget.length;
    if (length != null && linkLengths.contains(length)) _length = length;
    final date = widget.date;
    final start = widget.start;
    if (date != null &&
        !date.isBefore(today) &&
        start != null &&
        linkStartMinutes.contains(start)) {
      _date = date;
      _start = start;
      _timePicked = true;
    } else if (date != null && start == null && date.isAfter(today)) {
      _date = date;
      _timePicked = true;
    }
    _startAtNextFree();
    final chatId = widget.chatId;
    final learnerId = widget.learnerId;
    final payerId = widget.payerId;
    if (chatId == null && learnerId != null && payerId != null) {
      _loadStudent(learnerId, payerId);
    } else if (chatId == null) {
      _search('');
    } else {
      // From a chat the list is who that person books for, so it waits for
      // the chat to say who they are.
      ref.listenManual(chatThreadProvider(chatId), (_, next) {
        final person = next.value?.personId;
        if (person == null || _askedForChat) return;
        _askedForChat = true;
        _loadFor(person);
      }, fireImmediately: true);
    }
    _place.addListener(_placeChanged);
    _place.text.addListener(_placeTyped);
    ref.listenManual(
      sportsProvider,
      (_, next) => _sportsRead(next),
      fireImmediately: true,
    );
  }

  /// The first check waits for the sports, since it needs to say which. When
  /// they can't be read it goes without, which is all a coach of one needs.
  void _sportsRead(AsyncValue<CoachSports> read) {
    if (!read.hasValue && !read.hasError) return;
    final sports = read.value?.sports ?? const [];
    final had = _sportId;
    setState(() {
      _sports = sports;
      _stepFirst = !read.hasValue
          ? null
          : sports.isEmpty
          ? 'sport'
          : sports.every((s) => s.hourlyRateCents == null)
          ? 'rate'
          : null;
      if (sports.length < 2) {
        _sportId = null;
      } else if (!sports.any((s) => s.sportId == had)) {
        _sportId = sports
            .firstWhere(
              (s) => s.hourlyRateCents != null,
              orElse: () => sports.first,
            )
            .sportId;
      }
    });
    if (_stepFirst != null) return;
    if (_sportId != had || _check == null || _check!.hasError) _runCheck();
  }

  /// The next check brings the sport's own rate. A rate typed for this link
  /// stays.
  void _pickSport(String sportId) {
    if (sportId == _sportId) return;
    if (_customRate == null) {
      _rateEdited = false;
      _rateError = null;
      _rate.clear();
    }
    _usualRate = null;
    _sportId = sportId;
    _runCheck();
  }

  /// "Type the place" doesn't stay beside a typed place.
  void _placeTyped() {
    if (_error != null && _place.name.isNotEmpty) setState(() => _error = null);
  }

  /// A place picked, or a picked place typed over, changes the price.
  void _placeChanged() {
    if (_placeForCheck != _checkedPlace) _runCheck();
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _rateTimer?.cancel();
    for (final c in [_query, _title, _note, _private, _rate]) {
      c.dispose();
    }
    _place.dispose();
    super.dispose();
  }

  /// Who the messages and labels name: the payer's first name, "the student"
  /// for a new student.
  String get _who {
    if (_chosen != null) return firstNameOf(_chosen!.name);
    return 'the student';
  }

  /// The rate typed for this link, in cents, when it differs from the
  /// coach's rate; null for the coach's rate.
  int? get _customRate {
    if (!_rateEdited) return null;
    final cents = parseRateCents(_rate.text);
    return cents == null || cents == _usualRate ? null : cents;
  }

  void _onRate(String text) {
    _rateEdited = true;
    _rateTimer?.cancel();
    final valid = parseRateCents(text) != null;
    setState(
      () => _rateError = valid
          ? null
          : r'Type a rate up to S$1,000 an hour, such as 80.',
    );
    if (valid) {
      _rateTimer = Timer(const Duration(milliseconds: 400), _runCheck);
    }
  }

  void _onQuery(String text) {
    _searchTimer?.cancel();
    _searchTimer = Timer(
      const Duration(milliseconds: 300),
      () => _search(text.trim()),
    );
  }

  Future<void> _search(String query) async {
    // An answer to words since typed over is dropped, a failed one too.
    bool stale() => !mounted || _query.text.trim() != query;
    try {
      final json = await findStudents(
        ref.read(apiClientProvider),
        query,
        forLesson: true,
      );
      if (stale()) return;
      setState(() => _students = AsyncData(StudentOption.listFromJson(json)));
    } on ApiError catch (e, s) {
      if (!stale()) setState(() => _students = AsyncError(e, s));
    } on FormatException catch (e, s) {
      if (!stale()) setState(() => _students = AsyncError(e, s));
    }
  }

  /// From the Students tab: picks the student [learnerId] that [payerId]
  /// pays for. The list to pick from is all the coach's students, as usual,
  /// so Change, or a student no longer found, offers every one.
  Future<void> _loadStudent(String learnerId, String payerId) async {
    try {
      final json = await ref
          .read(apiClientProvider)
          .get(
            '/api/v1/coach/students',
            query: {'payer_id': payerId, 'for_lesson': 'true'},
          );
      if (!mounted) return;
      final all = StudentOption.listFromJson(json);
      final match = all
          .where((s) => s.learnerId == learnerId && s.payerId == payerId)
          .firstOrNull;
      if (_chosen == null && !_newStudent && match != null) {
        setState(() => _chosen = match);
        _studentChanged();
      }
    } on ApiError {
      // The coach picks from the list instead.
    } on FormatException {
      // The coach picks from the list instead.
    }
    if (mounted) await _search(_query.text.trim());
  }

  /// From a chat: the students [person] books for. The student is picked for
  /// the coach when there is nothing to choose: the only one they book for,
  /// or "Someone new" when they book for nobody yet. With several, the coach
  /// picks (docs/requirements.md, "Details of the cards").
  Future<void> _loadFor(String person) async {
    try {
      final json = await ref
          .read(apiClientProvider)
          .get(
            '/api/v1/coach/students',
            query: {'payer_id': person, 'for_lesson': 'true'},
          );
      if (!mounted) return;
      final all = StudentOption.listFromJson(json);
      final theirs = [
        for (final s in all)
          if (s.payerId == person) s,
      ];
      setState(() {
        _students = AsyncData(all);
        if (_chosen != null || _newStudent) return;
        if (theirs.length == 1) {
          _chosen = theirs.single;
        } else if (theirs.isEmpty) {
          _newStudent = true;
        }
      });
      _studentChanged();
    } on ApiError catch (e, s) {
      if (mounted) setState(() => _students = AsyncError(e, s));
    } on FormatException catch (e, s) {
      if (mounted) setState(() => _students = AsyncError(e, s));
    }
  }

  /// The check also says whether the lesson can be booked as confirmed for
  /// the student picked, so it is asked again when the student changes. The
  /// first check waits for the sports.
  void _studentChanged() {
    if (_check != null) _runCheck();
  }

  /// Reads what the API says about the time and the place (refusal,
  /// warnings, and the price with any distance charge), and about booking
  /// it as confirmed for the student picked.
  Future<void> _runCheck() async {
    final seq = ++_checkSeq;
    final place = _checkedPlace = _placeForCheck;
    final chosen = _chosen;
    setState(() => _check = const AsyncLoading());
    try {
      final json = await ref
          .read(apiClientProvider)
          .get(
            '/api/v1/coach/lesson_links/check',
            query: {
              'starts_at': sgStartsAt(_date, _start),
              'duration_minutes': '$_length',
              'repeats': '$_repeats',
              'sport_id': ?_sportId,
              if (_customRate != null) 'hourly_rate_cents': '$_customRate',
              'place_chosen_by': _studentChoosesPlace ? 'student' : 'coach',
              'place_id': ?place,
              if (chosen != null) ...{
                'student[learner_id]': chosen.learnerId,
                'student[payer_id]': chosen.payerId,
              },
            },
          );
      if (mounted && seq == _checkSeq) {
        final check = LinkCheck.fromJson(json);
        setState(() {
          _check = AsyncData(check);
          _usualRate = check.usualHourlyRateCents;
          if (!_rateEdited) {
            _rate.text = rateBoxText(check.usualHourlyRateCents);
          }
        });
      }
    } on ApiError catch (e, s) {
      if (mounted && seq == _checkSeq) {
        setState(() => _check = AsyncError(e, s));
      }
    } on FormatException catch (e, s) {
      if (mounted && seq == _checkSeq) {
        setState(() => _check = AsyncError(e, s));
      }
    }
  }

  /// [picksTime]: false for a change that leaves the date and time to the
  /// next free time (Repeats, who chooses the place).
  void _setTime(void Function() change, {bool picksTime = true}) {
    setState(() {
      change();
      if (picksTime) _timePicked = true;
    });
    _runCheck();
  }

  /// Moves the time to the coach's next free one (issue #261), unless the
  /// coach has picked a time first.
  Future<void> _startAtNextFree() async {
    final next = await nextFreeTime(ref.read(apiClientProvider), _length);
    if (next == null || !mounted || _timePicked || _sending) return;
    setState(() {
      _date = next.$1;
      _start = next.$2;
    });
    _runCheck();
  }

  Future<void> _pickDate() async {
    final today = sgDay(ref.read(clockProvider)());
    final picked = await pickDay(
      context,
      now: ref.read(clockProvider)(),
      initial: _date,
      first: today,
      last: today.add(const Duration(days: 365)),
    );
    if (picked != null) {
      _setTime(() => _date = picked);
    }
  }

  String? get _missing {
    if (_chosen == null && !_newStudent) return 'Choose the student.';
    if (!_studentChoosesPlace && _place.name.isEmpty) {
      return 'Type the place, or leave it to the student.';
    }
    if (_rateError != null) return _rateError;
    return null;
  }

  /// What the form sends, for a lesson link and for a lesson booked as
  /// confirmed alike.
  Map<String, dynamic> _formBody() {
    final chosen = _chosen;
    return {
      'student': chosen == null
          ? {'new': true, 'for_child': _forChild}
          : {'learner_id': chosen.learnerId, 'payer_id': chosen.payerId},
      'sport_id': ?_sportId,
      'starts_at': sgStartsAt(_date, _start),
      'duration_minutes': _length,
      'repeats': _repeats,
      'place_chosen_by': _studentChoosesPlace ? 'student' : 'coach',
      if (_studentChoosesPlace) 'location_name': '' else ..._place.toJson(),
      'court_booker': _courtBooker,
      'title': _title.text.trim(),
      'note_for_student': _note.text.trim(),
      'private_note': _private.text.trim(),
      'hourly_rate_cents': ?_customRate,
    };
  }

  /// The price and weeks on the form, to send back with the lesson. Nothing
  /// while they are asked for again, or still those of the rate or place before.
  Map<String, String> get _shown {
    final check = _check?.value;
    final shown = check?.shown;
    return {
      if (check != null &&
          shown != null &&
          _placeForCheck == _checkedPlace &&
          check.hourlyRateCents == (_customRate ?? check.usualHourlyRateCents))
        'shown': shown,
    };
  }

  /// Another price or other weeks since: the form shows them under the refusal,
  /// and one more press sends the lesson.
  void _refused(ScaffoldMessengerState messenger, ApiError e) {
    if (mounted && e.code == shownChanged) _runCheck();
    _failed(messenger, e.message);
  }

  /// Books the lesson as confirmed, paid with the student's credit
  /// (docs/requirements.md, "Lessons the coach confirms"), once the coach
  /// has said yes to the sheet. The API decides whether it can be, and says
  /// what the student was told.
  Future<void> _bookConfirmed(ConfirmOffer offer) async {
    final missing = _missing;
    if (missing != null) {
      setState(() => _error = missing);
      return;
    }
    final sure = await showBookConfirmedSheet(context, offer);
    if (sure != true || !mounted) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    final container = ProviderScope.containerOf(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final json = await container
          .read(apiClientProvider)
          .post('/api/v1/coach/lessons', body: {..._formBody(), ..._shown});
      final lessonId = json['lesson_id'];
      final notice = json['notice'];
      if (lessonId is! String || notice is! String) {
        throw const FormatException('lesson_id or notice is missing');
      }
      container
        ..invalidate(scheduleProvider)
        // Other requests for this time are now declined.
        ..invalidate(requestsProvider)
        ..invalidate(homeControllerProvider)
        ..invalidate(studentsOverviewProvider);
      if (mounted) openSaved(context, Routes.lesson(lessonId));
      // Told wherever the coach is now: the lesson is booked all the same.
      messenger.showSnackBar(SnackBar(content: Text(notice)));
    } on ApiError catch (e) {
      if (e.status != 401) _refused(messenger, e);
    } on FormatException {
      _failed(messenger, unreadableAnswer);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// Says what went wrong: over the button, or in a snackbar once the coach
  /// has left this page.
  void _failed(ScaffoldMessengerState messenger, String message) {
    if (stillOpen(this)) {
      setState(() => _error = message);
    } else {
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _send() async {
    if (_sending) return;
    final missing = _missing;
    if (missing != null) {
      setState(() => _error = missing);
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    final chatId = widget.chatId;
    final form = _formBody();
    final body = {...form, ..._shown};
    final container = ProviderScope.containerOf(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (chatId != null) {
        // The card lands in the chat, which is the screen under this one.
        await container
            .read(chatThreadProvider(chatId).notifier)
            .sendLesson(body);
        container
          ..invalidate(scheduleProvider)
          ..invalidate(homeControllerProvider);
        if (mounted && stillOpen(this)) {
          leaveSaved(context, Routes.chat(chatId));
        }
        return;
      }
      final api = container.read(apiClientProvider);
      final lessonId = await _once(
        jsonEncode(form),
        before: null,
        now: () => scheduledAt(
          api,
          form['starts_at'] as String,
          (s) => [
            for (final l in s.lessons)
              if (l.status == LessonStatus.waitingForStudent)
                (l.id, l.startsAt),
          ],
        ),
        send: () async => (await api.post(
          '/api/v1/coach/lesson_links',
          body: body,
        ))['lesson_id'],
      );
      if (lessonId is! String) {
        throw const FormatException('lesson_id is missing');
      }
      container
        ..invalidate(scheduleProvider)
        ..invalidate(homeControllerProvider);
      if (mounted) {
        openSaved(context, Routes.lessonShare(lessonId));
      } else {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Your lesson link is ready. Open the lesson on Schedule to '
              'share it.',
            ),
          ),
        );
      }
    } on ApiError catch (e) {
      if (e.status != 401) _refused(messenger, e);
    } on FormatException {
      _failed(messenger, unreadableAnswer);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final chatId = widget.chatId;
    return HcInnerPage(
      band: HcPageBand(
        onBack: () => leavePage(
          context,
          chatId == null ? Routes.forTab(widget.tabIndex) : Routes.chat(chatId),
        ),
        title: _groupClass
            ? 'Create a group class'
            : _package
            ? 'Send a package link'
            : _offer?.heading ??
                  (chatId == null
                      ? 'Send a lesson link'
                      : 'Send a lesson in the chat'),
        // A group class or a package isn't sent into a chat.
        below: chatId != null
            ? null
            : HcSegmentedControl(
                segments: const [
                  HcSegment('Lesson'),
                  HcSegment('Group class'),
                  HcSegment('Package'),
                ],
                selectedIndex: _package
                    ? 2
                    : _groupClass
                    ? 1
                    : 0,
                onChanged: (i) => setState(() {
                  _groupClass = i == 1;
                  _package = i == 2;
                  _classOpened = _classOpened || _groupClass;
                }),
                onDark: HcPageBand.darkOf(context),
              ),
      ),
      children: [
        // One child holding both forms, each with a key, so the class form
        // keeps its place (and what was typed) when the lesson form comes and
        // goes above it.
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_stepFirst case final step? when !_package)
              HcEmptyStateCard(
                icon: Symbols.sports_tennis_rounded,
                title: step == 'sport'
                    ? 'First, add your sport'
                    : 'First, set your hourly rate',
                text: 'Students see the sport and the price before they book.',
                actionLabel: setupStepAction(step),
                onAction: () =>
                    context.push(Routes.fromSettings(setupStepRoute(step)!)),
              )
            else if (!_groupClass && !_package)
              KeyedSubtree(
                key: const ValueKey('lesson-form'),
                child: _lessonForm(context),
              ),
            if (_package) const SendPackageForm(key: ValueKey('package-form')),
            if (_classOpened && _stepFirst == null)
              Visibility(
                key: const ValueKey('class-form'),
                visible: _groupClass,
                maintainState: true,
                child: GroupClassForm(
                  sportId: _sportId,
                  sportChoice: _sportChoice,
                  onSending: (on) => setState(() => _classSending = on),
                ),
              ),
          ],
        ),
      ],
    );
  }

  /// The offer to book it as confirmed, only for the student the check was
  /// asked about.
  ConfirmOffer? get _offer => _chosen == null ? null : _check?.value?.confirm;

  /// Which sport it is for, on both forms: off while either is being sent.
  /// Nothing for a coach of one.
  Widget? get _sportChoice => _sportId == null
      ? null
      : LinkDropdown<String>(
          label: 'Sport',
          value: _sportId!,
          items: {for (final s in _sports) s.sportId: s.name},
          onChanged: _sending || _classSending ? null : _pickSport,
        );

  Widget _lessonForm(BuildContext context) {
    final c = context.colors;
    final check = _check?.value;
    final refusal = check?.refusal;
    final offer = _offer;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space20,
      children: [
        ?_sportChoice,
        LinkSection(title: 'Student', children: [_studentPicker(context)]),
        LinkSection(title: 'When', children: _when(context)),
        LinkSection(
          title: 'Place and court',
          children: _placeAndCourt(context),
        ),
        LinkSection(
          title: 'Title and notes',
          children: _titleAndNotes(context),
        ),
        LinkSection(
          title: 'Price',
          children: [..._rateBox(context), _price(context, check)],
        ),
        if (_error != null) HcRefusal(_error!),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HiCoachShape.space8,
          children: [
            FilledButton.icon(
              onPressed: _sending || refusal != null ? null : _send,
              icon: const Icon(Symbols.send_rounded, size: 18),
              label: Text(
                _sending
                    ? 'Sending…'
                    : widget.chatId == null
                    ? 'Send lesson link'
                    : 'Send in chat',
              ),
            ),
            Text(
              widget.chatId == null
                  ? 'Next, choose where to send it, such as WhatsApp.'
                  : 'It appears in the chat as a card they can accept.',
              textAlign: TextAlign.center,
              style: HiCoachText.caption.copyWith(color: c.grey),
            ),
          ],
        ),
        if (offer != null)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: HiCoachShape.space8,
            children: [
              Text(
                offer.line,
                style: HiCoachText.label.copyWith(
                  color: offer.allowed ? c.ink : c.grey,
                ),
              ),
              if (offer.allowed)
                OutlinedButton(
                  onPressed: _sending ? null : () => _bookConfirmed(offer),
                  child: Text(offer.button ?? ''),
                ),
            ],
          ),
      ],
    );
  }

  Widget _studentPicker(BuildContext context) {
    final c = context.colors;
    final chosen = _chosen;
    if (chosen != null || _newStudent) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space12,
        children: [
          _ChoiceTile(
            title: chosen == null
                ? (widget.chatId == null ? 'New student' : 'Someone new')
                : (widget.chatId != null && chosen.forChild
                      ? chosen.learnerName
                      : chosen.name),
            subtitle: chosen == null
                ? (widget.chatId == null
                      ? 'No account yet. They add their name when they open the link.'
                      : 'They add the name when they accept.')
                : (widget.chatId != null && chosen.forChild
                      ? chosen.learnerAge
                      : chosen.detail),
            face: widget.chatId != null && (chosen?.forChild ?? false)
                ? chosen!.learnerName
                : chosen?.name,
            selected: true,
            trailing: TextButton(
              onPressed: _sending
                  ? null
                  : () {
                      setState(() {
                        _chosen = null;
                        _newStudent = false;
                        _forChild = false;
                      });
                      _studentChanged();
                    },
              child: const HcWholeWords(
                'Change',
                semanticsLabel: 'Change student',
              ),
            ),
          ),
          if (_newStudent)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _forChild,
              onChanged: _sending ? null : (v) => setState(() => _forChild = v),
              title: Text(
                'For a child',
                style: HiCoachText.bodyStrong.copyWith(color: c.ink),
              ),
              subtitle: Text(
                _forChild
                    ? 'On: the parent accepts and pays.'
                    : 'Off: the student accepts and pays.',
                style: HiCoachText.caption.copyWith(color: c.grey),
              ),
            ),
        ],
      );
    }
    final chatId = widget.chatId;
    // From a chat: only the students the person in it books for.
    final person = chatId == null
        ? null
        : ref.watch(chatThreadProvider(chatId)).value?.personId;
    final students = chatId != null && person == null
        ? const AsyncLoading<List<StudentOption>>()
        : _students;
    final found = chatId == null && students.hasValue ? students.value : null;
    final listLine = found == null
        ? null
        : studentListLine(found: found.length, name: _query.text);
    final large = HcLayout.largeTextOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space8,
      children: [
        if (chatId == null)
          // The box's name for a screen reader once something is typed: the
          // example text, read until then, is gone.
          // A container, so the box stays the same one when the name comes: a
          // browser would empty it at each letter.
          Semantics(
            container: true,
            label: _query.text.isEmpty ? null : 'Search your students',
            child: TextField(
              controller: _query,
              onChanged: _onQuery,
              decoration: InputDecoration(
                hintText: large ? null : 'Search your students',
                // Whole with large text, on as many lines as it needs.
                hint: large
                    ? HcWholeWords(
                        'Search your students',
                        style: HiCoachText.bodyText.copyWith(color: c.grey),
                      )
                    : null,
                hintMaxLines: 2,
                prefixIcon: const Icon(Symbols.search_rounded),
              ),
            ),
          ),
        if (students.isLoading)
          const LinearProgressIndicator(semanticsLabel: 'Loading')
        else if (students.hasError)
          Row(
            children: [
              Expanded(
                child: Text(
                  "Couldn't load your students.",
                  style: HiCoachText.label.copyWith(color: c.danger),
                ),
              ),
              TextButton(
                onPressed: () {
                  setState(() => _students = const AsyncLoading());
                  person == null
                      ? _search(_query.text.trim())
                      : _loadFor(person);
                },
                child: const Text('Try again'),
              ),
            ],
          )
        else
          for (final s
              in chatId == null
                  ? students.value!.take(studentsShown)
                  : students.value!.where((s) => s.payerId == person))
            _ChoiceTile(
              title: chatId != null && s.forChild ? s.learnerName : s.name,
              subtitle: chatId != null && s.forChild ? s.learnerAge : s.detail,
              face: chatId != null && s.forChild ? s.learnerName : s.name,
              selected: false,
              onTap: () {
                setState(() {
                  _chosen = s;
                  _error = null;
                });
                _studentChanged();
              },
            ),
        if (listLine != null)
          Text(listLine, style: HiCoachText.caption.copyWith(color: c.grey)),
        _ChoiceTile(
          title: chatId == null ? 'New student' : 'Someone new',
          subtitle: chatId == null
              ? 'Anyone not on your list yet, even if you invited them. '
                    'They add their name when they open the link.'
              : 'They add the name when they accept.',
          selected: false,
          icon: Symbols.person_add_rounded,
          onTap: () => setState(() {
            _newStudent = true;
            _error = null;
          }),
        ),
      ],
    );
  }

  List<Widget> _when(BuildContext context) {
    final c = context.colors;
    return [
      LinkFieldButton(
        label: 'Date',
        value: SgFormat.day(_date),
        icon: Symbols.calendar_today_rounded,
        onTap: _sending ? null : _pickDate,
      ),
      HcSideBySide(
        children: [
          LinkDropdown<int>(
            label: 'Start',
            value: _start,
            items: {for (final m in linkStartMinutes) m: clock(m)},
            onChanged: _sending ? null : (v) => _setTime(() => _start = v),
          ),
          LinkDropdown<int>(
            label: 'Length',
            value: _length,
            items: {
              for (final m in linkLengths)
                m: SgFormat.length(Duration(minutes: m)),
            },
            onChanged: _sending ? null : (v) => _setTime(() => _length = v),
          ),
        ],
      ),
      Text(
        clockTimes(_start, _length),
        style: HiCoachText.label.copyWith(color: c.grey),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: _repeats,
        onChanged: _sending
            ? null
            : (v) => _setTime(() => _repeats = v, picksTime: false),
        title: Text(
          'Repeats',
          style: HiCoachText.bodyStrong.copyWith(color: c.ink),
        ),
        subtitle: Text(
          _repeats
              ? 'Every week on ${_weekdays[_date.weekday - 1]}, '
                    'from ${SgFormat.day(_date)}.'
              : 'Off: one lesson.',
          style: HiCoachText.caption.copyWith(color: c.grey),
        ),
      ),
    ];
  }

  List<Widget> _placeAndCourt(BuildContext context) {
    final c = context.colors;
    return [
      Text(
        'Who chooses the place',
        style: HiCoachText.label.copyWith(color: c.ink),
      ),
      HcSegmentedControl(
        segments: [
          HcSegment('You enter it', enabled: !_sending),
          HcSegment('Leave it to the student', enabled: !_sending),
        ],
        selectedIndex: _studentChoosesPlace ? 1 : 0,
        onChanged: (i) =>
            _setTime(() => _studentChoosesPlace = i == 1, picksTime: false),
      ),
      if (!_studentChoosesPlace)
        HcPlaceField(controller: _place, enabled: !_sending),
      Text(
        'Who books the court',
        style: HiCoachText.label.copyWith(color: c.ink),
      ),
      HcSegmentedControl(
        segments: [
          HcSegment('You', enabled: !_sending),
          HcSegment(
            _chosen == null ? 'The student' : sentenceCase(_who),
            enabled: !_sending,
          ),
        ],
        selectedIndex: _courtBooker == 'coach' ? 0 : 1,
        onChanged: (i) =>
            setState(() => _courtBooker = i == 0 ? 'coach' : 'student'),
      ),
    ];
  }

  List<Widget> _titleAndNotes(BuildContext context) {
    final c = context.colors;
    final sport =
        _sports
            .where((s) => _sportId == null || s.sportId == _sportId)
            .firstOrNull
            ?.name ??
        'Tennis';
    return [
      HcTextField(
        label: 'Title',
        controller: _title,
        enabled: !_sending,
        maxLength: 60,
        textCapitalization: TextCapitalization.sentences,
      ),
      Text(
        'Shows in both calendars. Leave it empty for "$sport lesson".',
        style: HiCoachText.caption.copyWith(color: c.grey),
      ),
      HcTextField(
        label: _chosen == null ? 'Note for the student' : 'Note for $_who',
        controller: _note,
        enabled: !_sending,
        maxLength: 300,
        textCapitalization: TextCapitalization.sentences,
      ),
      Text(
        _chosen == null
            ? 'The student sees this.'
            : '${sentenceCase(_who)} sees this.',
        style: HiCoachText.caption.copyWith(color: c.grey),
      ),
      HcTextField(
        label: 'Your private note',
        controller: _private,
        enabled: !_sending,
        maxLength: 300,
        textCapitalization: TextCapitalization.sentences,
      ),
      Text(
        'Only you see this.',
        style: HiCoachText.caption.copyWith(color: c.grey),
      ),
    ];
  }

  /// The hourly rate for this link: the coach's, or one for this link only.
  List<Widget> _rateBox(BuildContext context) {
    final c = context.colors;
    final usual = _usualRate;
    final custom = _customRate != null;
    return [
      // One child, so the section adds no gap while the advice is empty.
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HcTextField(
            label: r'Hourly rate (S$)',
            controller: _rate,
            enabled: !_sending,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            errorText: _rateError,
            onChanged: _onRate,
          ),
          RateAdvice(controller: _rate, enabled: !_sending, onUse: _onRate),
        ],
      ),
      if (usual != null)
        Text(
          custom
              ? 'For this link only. Your usual rate is '
                    '${SgFormat.money(usual)} an hour.'
              : 'Your usual rate. Change it for this link only.',
          style: HiCoachText.caption.copyWith(color: c.grey),
        ),
    ];
  }

  Widget _price(BuildContext context, LinkCheck? check) {
    final c = context.colors;
    final state = _check;
    if (state == null || state.isLoading) {
      return const LinearProgressIndicator(semanticsLabel: 'Loading');
    }
    if (state.hasError || check == null) {
      return LinkCheckFailed(error: state.error, onRetry: _runCheck);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: HiCoachShape.space8,
      children: [
        // Said when the length, the place or the rate changes it.
        Semantics(
          container: true,
          liveRegion: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: HiCoachShape.space8,
            children: [
              Text(
                _repeats ? '${check.price} a lesson' : check.price,
                style: HiCoachText.price.copyWith(color: c.ink),
              ),
              Text(
                check.priceLine,
                style: HiCoachText.label.copyWith(color: c.grey),
              ),
            ],
          ),
        ),
        if (check.pickStart) PickTripsStart(onClosed: _runCheck),
        Text(
          _chosen == null
              ? 'The student sees the price before they accept.'
              : check.confirm?.priceNote ??
                    '${sentenceCase(_who)} sees the price before accepting.',
          style: HiCoachText.caption.copyWith(color: c.grey),
        ),
        if (check.refusal != null)
          LinkNotice(text: check.refusal!, danger: true),
        for (final w in check.warnings) LinkNotice(text: w),
      ],
    );
  }
}

class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({
    required this.title,
    required this.subtitle,
    required this.selected,
    this.onTap,
    this.trailing,
    this.icon = Symbols.person_rounded,
    this.face,
  });

  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback? onTap;
  final Widget? trailing;
  final IconData icon;

  /// Whose initial stands in for the icon, as on Students. The API sends no
  /// photo here.
  final String? face;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tile = Material(
      color: selected ? c.emerald50 : c.paper,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: selected ? c.emerald700 : c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: HiCoachShape.space16,
            vertical: HiCoachShape.space12,
          ),
          child: Row(
            spacing: HiCoachShape.space12,
            children: [
              if (face case final name?)
                HcAvatar(name: name, photoUrl: null)
              else
                Icon(icon, color: selected ? c.emerald800 : c.grey),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    HcWholeWords(
                      title,
                      style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                    ),
                    if (subtitle != null)
                      HcWholeWords(
                        subtitle!,
                        style: HiCoachText.caption.copyWith(color: c.grey),
                      ),
                    // Under the words with large text, which need its room.
                    if (HcLayout.largeTextOf(context)) ?trailing,
                  ],
                ),
              ),
              if (!HcLayout.largeTextOf(context)) ?trailing,
            ],
          ),
        ),
      ),
    );
    // A tile that takes no tap may hold a button, which has a ring of its own.
    return onTap == null
        ? tile
        : HcFocusRing(
            radius: BorderRadius.circular(HiCoachShape.radiusMd),
            child: MergeSemantics(child: Semantics(button: true, child: tile)),
          );
  }
}
