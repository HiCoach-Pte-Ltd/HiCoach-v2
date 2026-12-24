import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/api/send_once.dart';
import '../../core/auth/session_controller.dart';
import '../../core/auth/token_store.dart';
import '../../core/format/sg_format.dart';
import '../../core/offline/last_loaded.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/page_band.dart';
import '../../core/widgets/refusal.dart';
import '../../core/widgets/side_by_side.dart';
import '../home/home_controller.dart';
import '../places/place_field.dart';
import '../schedule/schedule_controller.dart';
import '../schedule/week_view.dart' show sgDay;
import 'class_rate_boxes.dart';
import 'group_class_models.dart';
import 'link_form_widgets.dart';
import 'link_models.dart';
import 'link_times.dart';
import 'who_can_find.dart';

/// New lesson's "Group class" side: when and where, how many students, what
/// each pays an hour by how many join, and what the class is about, then
/// "Create class link". One link is shared with everyone; a one-off class
/// takes the time once the first student joins (spec, Group classes, 8 Dec
/// 2026). With "Repeats" on, the class runs every week until the coach stops
/// it or its end date, and holds its time every week from the day it is made
/// (spec, Weekly classes). The rates start from the coach's usual ones in
/// Settings, or else their last class's.
///
/// A phone can close the app while the coach looks something up in another one.
/// What they wrote about the class is then in its boxes when they open this
/// form again within a day. Only those words, which are for students to read:
/// never the place, the rates or anybody's name.
class GroupClassForm extends ConsumerStatefulWidget {
  const GroupClassForm({super.key, this.sportId, this.sportChoice});

  /// The sport the class is for, from a coach of several. Null with one
  /// sport: the API then needs no telling.
  final String? sportId;

  /// Where the coach picks [sportId]; null with one sport.
  final Widget? sportChoice;

  @override
  ConsumerState<GroupClassForm> createState() => _GroupClassFormState();
}

class _GroupClassFormState extends ConsumerState<GroupClassForm> {
  final _once = SendOnce();

  final _place = PlaceFieldController();
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _prerequisite = TextEditingController();

  /// One rate box for each class size the coach has looked at.
  final _rates = <int, TextEditingController>{};

  /// What the sport's own rates put in each box. A box that still says so
  /// takes the next sport's rate; one the coach typed in keeps theirs.
  final _usual = <int, String>{};

  /// The sizes whose rate is missing or not a rate, after "Create class link".
  Set<int> _badRates = const {};

  late DateTime _date;
  int _start = 9 * 60;
  int _length = 60;

  /// The coach has changed the date, time or length, so the next free time
  /// no longer moves it.
  bool _timePicked = false;

  /// The class runs every week, until [_endsOn] when the coach set one.
  bool _repeats = false;
  DateTime? _endsOn;

  /// Anyone can find the class, not only people with the link.
  bool _listed = false;

  int _capacity = firstClassSize;
  int _minimum = 1;

  /// The coach has picked a size, so the last class's size no longer applies.
  bool _sizePicked = false;

  AsyncValue<ClassCheck>? _check;
  int _checkSeq = 0;
  bool _sending = false;
  String? _error;

  late final TokenStore _kept;
  late final AppLifecycleListener _hiding;

  /// The boxes hold what was written before the phone closed the app.
  bool _broughtBack = false;

  Map<String, TextEditingController> get _words => {
    'title': _title,
    'description': _description,
    'prerequisite': _prerequisite,
  };

  @override
  void initState() {
    super.initState();
    _kept = ref.read(classWordsStoreProvider);
    _hiding = AppLifecycleListener(onHide: _keepWords);
    _bringBack();
    _date = sgDay(ref.read(clockProvider)()).add(const Duration(days: 1));
    _loadDefaults();
    _runCheck();
    _startAtNextFree();
  }

  String? get _login => switch (ref.read(sessionControllerProvider)) {
    SignedIn(:final user) => user.id,
    _ => null,
  };

  Future<void> _keepWords() async {
    final login = _login;
    final words = {
      for (final e in _words.entries)
        if (e.value.text.trim().isNotEmpty) e.key: e.value.text,
    };
    // One on its way may be made: with its words back it could be made twice.
    if (login == null || words.isEmpty || _sending) return _forgetWords();
    await LastLoaded.keep(
      _kept,
      userId: login,
      json: words,
      at: ref.read(clockProvider)(),
    );
  }

  Future<void> _forgetWords() async {
    try {
      await _kept.clear();
    } on Object {
      // Kept with its login, and for a day at most.
    }
  }

  Future<void> _bringBack() async {
    final login = _login;
    if (login == null) return;
    final kept = await LastLoaded.read(_kept, login);
    if (kept == null || !mounted) return;
    final age = ref.read(clockProvider)().difference(kept.savedAt);
    if (age > const Duration(days: 1)) return _forgetWords();
    setState(() {
      for (final e in _words.entries) {
        final words = kept.json[e.key];
        if (words is String && e.value.text.isEmpty) {
          e.value.text = words;
          _broughtBack = true;
        }
      }
    });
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

  @override
  void didUpdateWidget(GroupClassForm old) {
    super.didUpdateWidget(old);
    if (old.sportId == widget.sportId) return;
    for (final e in _usual.entries) {
      if (_rate(e.key).text == e.value) _rate(e.key).clear();
    }
    _usual.clear();
    _badRates = const {};
    if (!_sizePicked) {
      _capacity = firstClassSize;
      _minimum = 1;
    }
    _loadDefaults();
    _runCheck();
  }

  @override
  void dispose() {
    _hiding.dispose();
    // Made, or left on purpose.
    _forgetWords();
    _place.dispose();
    for (final c in [_title, _description, _prerequisite, ..._rates.values]) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _rate(int students) =>
      _rates.putIfAbsent(students, TextEditingController.new);

  /// Starts the form from the coach's usual rates. When this fails the boxes
  /// stay empty and the coach types the rates.
  Future<void> _loadDefaults() async {
    final sportId = widget.sportId;
    try {
      final json = await ref
          .read(apiClientProvider)
          .get(
            '/api/v1/coach/group_classes/defaults',
            query: {'sport_id': ?sportId},
          );
      final defaults = ClassDefaults.fromJson(json);
      // Another sport was picked meanwhile.
      if (!mounted || sportId != widget.sportId) return;
      setState(() {
        final capacity = defaults.capacity;
        if (!_sizePicked &&
            capacity != null &&
            capacity >= minClassSize &&
            capacity <= maxClassSize) {
          _capacity = capacity;
          _minimum = defaults.minStudents.clamp(1, capacity).toInt();
        }
        for (final e in defaults.rates.entries) {
          final box = _rate(e.key);
          if (box.text.isEmpty) {
            box.text = _usual[e.key] = rateBoxText(e.value);
          }
        }
      });
    } on ApiError {
      // The coach types the rates.
    } on FormatException {
      // The coach types the rates.
    }
  }

  /// What "Needs at least" means at this time.
  String _minimumLine() {
    // A class for 1 or more is checked too: with nobody in it, it is cancelled.
    final few = _minimum == 1
        ? 'nobody has joined'
        : 'fewer than $_minimum have joined';
    final free = _minimum == 1 ? '' : ' and nobody is charged';
    final check = _check?.value;
    final by = check == null ? '8 pm the night before' : check.tooFewCheck;
    if (_repeats) {
      return 'Each week, if $few by 8 pm the night before, '
          "that week's class is cancelled$free."
          '${by == null ? " It's too late to check the first class, so it runs "
                    'with however many join.' : ''}';
    }
    if (by == null) {
      return "It's too late to check for too few students, so this class runs "
          'with however many join.';
    }
    return 'If $few by $by, the class is cancelled$free.';
  }

  /// Reads what the API says about the time (a refusal, warnings).
  Future<void> _runCheck() async {
    final seq = ++_checkSeq;
    setState(() => _check = const AsyncLoading());
    try {
      final json = await ref
          .read(apiClientProvider)
          .get(
            '/api/v1/coach/group_classes/check',
            query: {
              'starts_at': sgStartsAt(_date, _start),
              'duration_minutes': '$_length',
              'sport_id': ?widget.sportId,
              if (_repeats) 'repeats': 'true',
              if (_repeats && _endsOn != null) 'ends_on': sgDateIso(_endsOn!),
            },
          );
      if (mounted && seq == _checkSeq) {
        setState(() => _check = AsyncData(ClassCheck.fromJson(json)));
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
  /// next free time (Repeats, clearing the end date).
  void _setTime(void Function() change, {bool picksTime = true}) {
    setState(() {
      change();
      if (picksTime) _timePicked = true;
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
      _setTime(() {
        _date = picked;
        // An end date before the first class no longer makes sense.
        if (_endsOn != null && _endsOn!.isBefore(_date)) _endsOn = null;
      });
    }
  }

  /// The last day the weekly class runs: from the first class, up to 2 years
  /// on. Starts 12 weeks after the first class.
  Future<void> _pickEndDate() async {
    final picked = await pickDay(
      context,
      now: ref.read(clockProvider)(),
      initial: _endsOn ?? _date.add(const Duration(days: 7 * 12)),
      first: _date,
      last: _date.add(const Duration(days: 730)),
    );
    if (picked != null) {
      _setTime(() => _endsOn = picked);
    }
  }

  /// The class sizes that need a rate: from the fewest the class runs with to
  /// the most it takes.
  Iterable<int> get _sizes sync* {
    for (var n = _minimum; n <= _capacity; n++) {
      yield n;
    }
  }

  Future<void> _create() async {
    final bad = {
      for (final n in _sizes)
        if (parseRateCents(_rate(n).text) == null) n,
    };
    final missing = _place.name.isEmpty
        ? 'Type the place.'
        : bad.isNotEmpty
        ? 'Type a rate for every class size.'
        : null;
    setState(() {
      _badRates = bad;
      _error = missing;
    });
    if (missing != null) return;
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context);
    try {
      final api = container.read(apiClientProvider);
      final form = {
        'sport_id': ?widget.sportId,
        'starts_at': sgStartsAt(_date, _start),
        'duration_minutes': _length,
        if (_repeats) 'repeats': true,
        if (_repeats && _endsOn != null) 'ends_on': sgDateIso(_endsOn!),
        ..._place.toJson(),
        'capacity': _capacity,
        'min_students': _minimum,
        'rates': [
          for (final n in _sizes)
            {'students': n, 'hourly_rate_cents': parseRateCents(_rate(n).text)},
        ],
        'title': _title.text.trim(),
        'description': _description.text.trim(),
        'prerequisite': _prerequisite.text.trim(),
        'listed': _listed,
      };
      final id = await _once(
        jsonEncode(form),
        before: null,
        now: () => scheduledAt(
          api,
          form['starts_at']! as String,
          (s) => [for (final g in s.groupClasses) (g.id, g.startsAt)],
        ),
        send: () async => GroupClassDetails.fromJson(
          await api.post('/api/v1/coach/group_classes', body: form),
        ).id,
      );
      // A weekly class takes its time at once: the requests for it are declined.
      container
        ..invalidate(scheduleProvider)
        ..invalidate(requestsProvider)
        ..invalidate(homeControllerProvider);
      if (mounted && stillOpen(this)) {
        openSaved(context, Routes.groupClassShare(id! as String));
      } else {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text(
                'Your class is ready. Open it on Schedule to share its link.',
              ),
            ),
          );
      }
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      setState(() => _error = refusalMessage(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final refusal = _check?.value?.refusal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space20,
      children: [
        if (_broughtBack)
          const LinkNotice(
            text:
                'What you wrote about the class is still here, further down. '
                'Choose the time, place, class size and rates again.',
          ),
        ?widget.sportChoice,
        LinkSection(title: 'When', children: _when(context)),
        LinkSection(
          title: 'Place',
          children: [HcPlaceField(controller: _place, enabled: !_sending)],
        ),
        LinkSection(title: 'Class size', children: _size(context)),
        LinkSection(title: 'Rates', children: _rateBoxes(context)),
        LinkSection(title: 'About the class', children: _about(context)),
        if (_error != null) HcRefusal(_error!),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HiCoachShape.space8,
          children: [
            FilledButton.icon(
              onPressed: _sending || refusal != null ? null : _create,
              icon: const Icon(Symbols.link_rounded, size: 18),
              label: Text(_sending ? 'Creating…' : 'Create class link'),
            ),
            Text(
              'Next, choose where to share it, such as WhatsApp.',
              textAlign: TextAlign.center,
              style: HiCoachText.caption.copyWith(color: c.grey),
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _when(BuildContext context) {
    final c = context.colors;
    final endsOn = _endsOn;
    return [
      LinkFieldButton(
        label: _repeats ? 'First class' : 'Date',
        value: SgFormat.day(_date),
        icon: Symbols.calendar_today_rounded,
        onTap: _pickDate,
      ),
      HcSideBySide(
        children: [
          LinkDropdown<int>(
            label: 'Start',
            value: _start,
            items: {for (final m in linkStartMinutes) m: clock(m)},
            onChanged: (v) => _setTime(() => _start = v),
          ),
          LinkDropdown<int>(
            label: 'Length',
            value: _length,
            items: {
              for (final m in linkLengths)
                m: SgFormat.length(Duration(minutes: m)),
            },
            onChanged: (v) => _setTime(() => _length = v),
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
        onChanged: (v) => _setTime(() => _repeats = v, picksTime: false),
        title: Text(
          'Repeats',
          style: HiCoachText.bodyStrong.copyWith(color: c.ink),
        ),
        subtitle: Text(
          _repeats
              ? 'Every week on ${weekdayPlurals[_date.weekday - 1]}, '
                    'from ${SgFormat.day(_date)}.'
              : 'Off: one class.',
          style: HiCoachText.caption.copyWith(color: c.grey),
        ),
      ),
      if (_repeats) ...[
        LinkFieldButton(
          label: 'Ends',
          value: endsOn == null
              ? 'No end date'
              : '${SgFormat.day(endsOn)} ${endsOn.year}',
          icon: Symbols.calendar_today_rounded,
          onTap: _pickEndDate,
        ),
        if (endsOn == null)
          Text(
            'The class runs every week until you stop it.',
            style: HiCoachText.caption.copyWith(color: c.grey),
          )
        else
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => _setTime(() => _endsOn = null, picksTime: false),
              child: const Text('Remove the end date'),
            ),
          ),
      ],
      _timeCheck(context),
    ];
  }

  /// What the API says about the time, under the time itself.
  Widget _timeCheck(BuildContext context) {
    final c = context.colors;
    final state = _check;
    if (state == null || state.isLoading) {
      return const LinearProgressIndicator();
    }
    final check = state.value;
    if (state.hasError || check == null) {
      return LinkCheckFailed(error: state.error, onRetry: _runCheck);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space8,
      children: [
        if (check.refusal != null)
          LinkNotice(text: check.refusal!, danger: true),
        for (final w in check.warnings) LinkNotice(text: w),
        if (check.refusal == null)
          Text(
            _repeats
                ? 'This time is held for the class every week, so nobody '
                      'else can book it.'
                : 'Other students can still book this time until the first '
                      'student joins the class.',
            style: HiCoachText.caption.copyWith(color: c.grey),
          ),
      ],
    );
  }

  List<Widget> _size(BuildContext context) {
    final c = context.colors;
    return [
      HcSideBySide(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LinkDropdown<int>(
            // A new key when the last class's size arrives, so the box
            // shows it.
            key: ValueKey('most-$_capacity'),
            label: 'Most students',
            value: _capacity,
            items: {for (var n = minClassSize; n <= maxClassSize; n++) n: '$n'},
            onChanged: (v) => setState(() {
              _sizePicked = true;
              _capacity = v;
              if (_minimum > v) _minimum = v;
            }),
          ),
          LinkDropdown<int>(
            key: ValueKey('least-$_capacity-$_minimum'),
            label: 'Needs at least',
            value: _minimum,
            items: {for (var n = 1; n <= _capacity; n++) n: '$n'},
            onChanged: (v) => setState(() {
              _sizePicked = true;
              _minimum = v;
            }),
          ),
        ],
      ),
      Text(_minimumLine(), style: HiCoachText.caption.copyWith(color: c.grey)),
    ];
  }

  List<Widget> _rateBoxes(BuildContext context) {
    final c = context.colors;
    return [
      Text(
        r'What each student pays an hour (S$), by how many have joined when '
        'the class starts.',
        style: HiCoachText.label.copyWith(color: c.grey),
      ),
      ClassRateBoxes(
        sizes: _sizes,
        controllerFor: _rate,
        badSizes: _badRates,
        onTyped: _rateTyped,
        enabled: !_sending,
      ),
    ];
  }

  /// The rate for [n] students changed: its "type a rate" error goes.
  void _rateTyped(int n) {
    if (_badRates.contains(n)) {
      setState(() => _badRates = {..._badRates}..remove(n));
    }
  }

  List<Widget> _about(BuildContext context) {
    final c = context.colors;
    return [
      HcTextField(
        label: 'Title',
        controller: _title,
        saved: '',
        enabled: !_sending,
        maxLength: 60,
        textCapitalization: TextCapitalization.sentences,
      ),
      Text(
        'Such as "Beginners\' clinic". Students see it on the class page.',
        style: HiCoachText.caption.copyWith(color: c.grey),
      ),
      HcTextField(
        label: 'What the class covers',
        controller: _description,
        saved: '',
        enabled: !_sending,
        maxLength: 600,
        maxLines: 5,
        textCapitalization: TextCapitalization.sentences,
      ),
      const SizedBox(height: HiCoachShape.space4),
      Text(
        'Who can find it?',
        style: HiCoachText.bodyStrong.copyWith(color: c.ink),
      ),
      WhoCanFind(
        listed: _listed,
        onChanged: (v) => setState(() => _listed = v),
      ),
      HcTextField(
        label: 'What students need first',
        controller: _prerequisite,
        saved: '',
        enabled: !_sending,
        maxLength: 300,
        maxLines: 3,
        textCapitalization: TextCapitalization.sentences,
      ),
      Text(
        _listed
            ? 'Such as "Can hit 10 rallies in a row". Students read it before '
                  "they join; HiCoach doesn't check it."
            : 'Such as a level, or what to bring. Leave it empty if it suits '
                  'everyone.',
        style: HiCoachText.caption.copyWith(color: c.grey),
      ),
    ];
  }
}
