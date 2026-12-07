import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/format/sg_format.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/segmented_control.dart';
import '../home/home_controller.dart';
import '../schedule/schedule_controller.dart';
import '../schedule/week_view.dart' show sgDay;
import 'link_models.dart';

/// The lengths a lesson link can have: 30 minutes to 3 hours.
const linkLengths = [30, 60, 90, 120, 150, 180];

/// The start times offered: on the hour and half hour, 5:00 am to 10:30 pm.
final linkStartMinutes = [for (var m = 5 * 60; m <= 22 * 60 + 30; m += 30) m];

/// "2026-12-16T08:00:00+08:00" for a Singapore date and a time of day.
String sgStartsAt(DateTime day, int minutes) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${day.year}-${two(day.month)}-${two(day.day)}'
      'T${two(minutes ~/ 60)}:${two(minutes % 60)}:00+08:00';
}

const _weekdays = [
  'Mondays',
  'Tuesdays',
  'Wednesdays',
  'Thursdays',
  'Fridays',
  'Saturdays',
  'Sundays',
];

/// "8:00 am" for minutes after midnight.
String clock(int minutes) =>
    SgFormat.time(DateTime.utc(2000, 1, 1, minutes ~/ 60, minutes % 60));

/// New lesson (design/canvas/project/New-lesson): who it's for, when, where,
/// who books the court, a title and notes, and the price, then "Send lesson
/// link". Package stays hidden until packages are built (spec, 7 Dec 2026).
/// The rate box starts with the coach's rate; a different rate is for this
/// link only (spec, 8 Dec 2026).
class NewLessonScreen extends ConsumerStatefulWidget {
  const NewLessonScreen({super.key, this.tabIndex = 0});

  /// The tab to go back to.
  final int tabIndex;

  @override
  ConsumerState<NewLessonScreen> createState() => _NewLessonScreenState();
}

class _NewLessonScreenState extends ConsumerState<NewLessonScreen> {
  final _query = TextEditingController();
  final _place = TextEditingController();
  final _title = TextEditingController();
  final _note = TextEditingController();
  final _private = TextEditingController();
  final _rate = TextEditingController();

  Timer? _searchTimer;
  Timer? _rateTimer;

  /// The coach's rate for the sport, from the first check.
  int? _usualRate;
  bool _rateEdited = false;
  String? _rateError;

  AsyncValue<List<StudentOption>> _students = const AsyncLoading();
  StudentOption? _chosen;
  bool _newStudent = false;
  bool _forChild = false;

  late DateTime _date;
  int _start = 9 * 60;
  int _length = 60;
  bool _repeats = false;

  bool _studentChoosesPlace = false;
  String _courtBooker = 'student';

  AsyncValue<LinkCheck>? _check;
  int _checkSeq = 0;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _date = sgDay(ref.read(clockProvider)()).add(const Duration(days: 1));
    _search('');
    _runCheck();
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _rateTimer?.cancel();
    for (final c in [_query, _place, _title, _note, _private, _rate]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Who the messages and labels name: the payer's first name, "the student"
  /// for a new student.
  String get _who {
    if (_chosen != null) return _chosen!.name.trim().split(' ').first;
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
          : r'Type a rate from S$1.04 to S$1,000 an hour, such as 80.',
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
    try {
      final json = await ref
          .read(apiClientProvider)
          .get(
            '/api/v1/coach/students',
            query: {if (query.isNotEmpty) 'query': query},
          );
      if (!mounted || _query.text.trim() != query) return;
      setState(() => _students = AsyncData(StudentOption.listFromJson(json)));
    } on ApiError catch (e, s) {
      if (mounted) setState(() => _students = AsyncError(e, s));
    } on FormatException catch (e, s) {
      if (mounted) setState(() => _students = AsyncError(e, s));
    }
  }

  /// Reads what the API says about the time (refusal, warnings, price).
  Future<void> _runCheck() async {
    final seq = ++_checkSeq;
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
              if (_customRate != null) 'hourly_rate_cents': '$_customRate',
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

  void _setTime(void Function() change) {
    setState(change);
    _runCheck();
  }

  Future<void> _pickDate() async {
    final today = sgDay(ref.read(clockProvider)());
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365)),
    );
    if (picked != null) {
      _setTime(
        () => _date = DateTime.utc(picked.year, picked.month, picked.day),
      );
    }
  }

  String? get _missing {
    if (_chosen == null && !_newStudent) return 'Choose the student.';
    if (!_studentChoosesPlace && _place.text.trim().isEmpty) {
      return 'Type the place, or leave it to the student.';
    }
    if (_rateError != null) return _rateError;
    return null;
  }

  Future<void> _send() async {
    final missing = _missing;
    if (missing != null) {
      setState(() => _error = missing);
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    final chosen = _chosen;
    final rate = _customRate;
    try {
      final json = await ref
          .read(apiClientProvider)
          .post(
            '/api/v1/coach/lesson_links',
            body: {
              'student': chosen == null
                  ? {'new': true, 'for_child': _forChild}
                  : {
                      'learner_id': chosen.learnerId,
                      'payer_id': chosen.payerId,
                    },
              'starts_at': sgStartsAt(_date, _start),
              'duration_minutes': _length,
              'repeats': _repeats,
              'place_chosen_by': _studentChoosesPlace ? 'student' : 'coach',
              'location_name': _studentChoosesPlace ? '' : _place.text.trim(),
              'court_booker': _courtBooker,
              'title': _title.text.trim(),
              'note_for_student': _note.text.trim(),
              'private_note': _private.text.trim(),
              'hourly_rate_cents': ?rate,
            },
          );
      final lessonId = json['lesson_id'];
      if (lessonId is! String) {
        throw const FormatException('lesson_id is missing');
      }
      ref
        ..invalidate(scheduleProvider)
        ..invalidate(homeControllerProvider);
      if (mounted) context.go(Routes.lessonShare(lessonId));
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on FormatException {
      if (mounted) {
        setState(
          () =>
              _error = 'The server sent something the app does not understand.',
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final check = _check?.value;
    final refusal = check?.refusal;
    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        child: Column(
          children: [
            _Header(
              onBack: () => context.canPop()
                  ? context.pop()
                  : context.go(Routes.forTab(widget.tabIndex)),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  HiCoachShape.space20,
                  HiCoachShape.space8,
                  HiCoachShape.space20,
                  HiCoachShape.space24,
                ),
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: HiCoachShape.space20,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          'Send a lesson link',
                          style: HiCoachText.title1.copyWith(color: c.ink),
                        ),
                      ),
                      _Section(
                        title: 'Student',
                        children: [_studentPicker(context)],
                      ),
                      _Section(title: 'When', children: _when(context)),
                      _Section(
                        title: 'Place and court',
                        children: _placeAndCourt(context),
                      ),
                      _Section(
                        title: 'Title and notes',
                        children: _titleAndNotes(context),
                      ),
                      _Section(
                        title: 'Price',
                        children: [
                          ..._rateBox(context),
                          _price(context, check),
                        ],
                      ),
                      if (_error != null)
                        Text(
                          _error!,
                          style: HiCoachText.label.copyWith(color: c.danger),
                        ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: HiCoachShape.space8,
                        children: [
                          FilledButton.icon(
                            onPressed: _sending || refusal != null
                                ? null
                                : _send,
                            icon: const Icon(Icons.send_outlined, size: 18),
                            label: Text(
                              _sending ? 'Sending…' : 'Send lesson link',
                            ),
                          ),
                          Text(
                            'Next, choose where to send it, such as WhatsApp.',
                            textAlign: TextAlign.center,
                            style: HiCoachText.caption.copyWith(color: c.grey),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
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
            title: chosen?.name ?? 'New student',
            subtitle:
                chosen?.line ??
                (chosen == null
                    ? 'No account yet. They add their name when they open the link.'
                    : null),
            selected: true,
            trailing: TextButton(
              onPressed: () => setState(() {
                _chosen = null;
                _newStudent = false;
                _forChild = false;
              }),
              child: const Text('Change'),
            ),
          ),
          if (_newStudent)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _forChild,
              onChanged: (v) => setState(() => _forChild = v),
              title: Text(
                'For a child',
                style: HiCoachText.bodyStrong.copyWith(color: c.ink),
              ),
              subtitle: Text(
                _forChild
                    ? 'On: the parent confirms and pays.'
                    : 'Off: the student confirms and pays.',
                style: HiCoachText.caption.copyWith(color: c.grey),
              ),
            ),
        ],
      );
    }
    final students = _students;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space8,
      children: [
        TextField(
          controller: _query,
          onChanged: _onQuery,
          decoration: const InputDecoration(
            hintText: 'Search your students',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        if (students.isLoading)
          const LinearProgressIndicator()
        else if (students.hasError)
          Text(
            "Couldn't load your students.",
            style: HiCoachText.label.copyWith(color: c.danger),
          )
        else
          for (final s in students.value!.take(8))
            _ChoiceTile(
              title: s.name,
              subtitle: s.line,
              selected: false,
              onTap: () => setState(() {
                _chosen = s;
                _error = null;
              }),
            ),
        _ChoiceTile(
          title: 'New student',
          subtitle:
              'No account yet. They add their name when they open the link.',
          selected: false,
          icon: Icons.person_add_alt,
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
    final endLabel = clock(_start + _length);
    return [
      _FieldButton(
        label: 'Date',
        value: SgFormat.day(_date),
        icon: Icons.calendar_today_outlined,
        onTap: _pickDate,
      ),
      Row(
        spacing: HiCoachShape.space12,
        children: [
          Expanded(
            child: _Dropdown<int>(
              label: 'Start',
              value: _start,
              items: {for (final m in linkStartMinutes) m: clock(m)},
              onChanged: (v) => _setTime(() => _start = v),
            ),
          ),
          Expanded(
            child: _Dropdown<int>(
              label: 'Length',
              value: _length,
              items: {
                for (final m in linkLengths)
                  m: SgFormat.length(Duration(minutes: m)),
              },
              onChanged: (v) => _setTime(() => _length = v),
            ),
          ),
        ],
      ),
      Text(
        '${clock(_start)} to $endLabel',
        style: HiCoachText.label.copyWith(color: c.grey),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: _repeats,
        onChanged: (v) => _setTime(() => _repeats = v),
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
        segments: const [
          HcSegment('You enter it'),
          HcSegment('Leave it to the student'),
        ],
        selectedIndex: _studentChoosesPlace ? 1 : 0,
        onChanged: (i) => setState(() => _studentChoosesPlace = i == 1),
      ),
      if (!_studentChoosesPlace)
        HcTextField(
          label: 'Place',
          controller: _place,
          maxLength: 120,
          textCapitalization: TextCapitalization.sentences,
        ),
      Text(
        'Who books the court',
        style: HiCoachText.label.copyWith(color: c.ink),
      ),
      HcSegmentedControl(
        segments: [
          const HcSegment('You'),
          HcSegment(_chosen == null ? 'The student' : _who),
        ],
        selectedIndex: _courtBooker == 'coach' ? 0 : 1,
        onChanged: (i) =>
            setState(() => _courtBooker = i == 0 ? 'coach' : 'student'),
      ),
    ];
  }

  List<Widget> _titleAndNotes(BuildContext context) {
    final c = context.colors;
    return [
      HcTextField(
        label: 'Title',
        controller: _title,
        maxLength: 60,
        textCapitalization: TextCapitalization.sentences,
      ),
      Text(
        'Shows in both calendars. Leave it empty for "Tennis lesson".',
        style: HiCoachText.caption.copyWith(color: c.grey),
      ),
      HcTextField(
        label: _chosen == null ? 'Note for the student' : 'Note for $_who',
        controller: _note,
        maxLength: 300,
        textCapitalization: TextCapitalization.sentences,
      ),
      Text(
        _chosen == null ? 'The student sees this.' : '$_who sees this.',
        style: HiCoachText.caption.copyWith(color: c.grey),
      ),
      HcTextField(
        label: 'Your private note',
        controller: _private,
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
      HcTextField(
        label: r'Hourly rate (S$)',
        controller: _rate,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        errorText: _rateError,
        onChanged: _onRate,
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
      return const LinearProgressIndicator();
    }
    if (state.hasError || check == null) {
      return Row(
        children: [
          Expanded(
            child: Text(
              state.error is ApiError
                  ? (state.error! as ApiError).message
                  : "Couldn't check this time.",
              style: HiCoachText.label.copyWith(color: c.danger),
            ),
          ),
          TextButton(onPressed: _runCheck, child: const Text('Try again')),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: HiCoachShape.space8,
      children: [
        Text(
          _repeats ? '${check.price} a lesson' : check.price,
          style: HiCoachText.price.copyWith(color: c.ink),
        ),
        Text(check.priceLine, style: HiCoachText.label.copyWith(color: c.grey)),
        Text(
          _chosen == null
              ? 'The student sees the price before they confirm.'
              : '$_who sees the price before confirming.',
          style: HiCoachText.caption.copyWith(color: c.grey),
        ),
        if (check.refusal != null) _Notice(text: check.refusal!, danger: true),
        for (final w in check.warnings) _Notice(text: w),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space8,
        HiCoachShape.space4,
        HiCoachShape.space8,
        0,
      ),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            child: IconButton(
              tooltip: 'Back',
              onPressed: onBack,
              icon: Icon(Icons.chevron_left, color: c.ink),
            ),
          ),
          Expanded(
            child: Text(
              'New lesson',
              textAlign: TextAlign.center,
              style: HiCoachText.label.copyWith(color: c.grey),
            ),
          ),
          const SizedBox(width: 48),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space12,
      children: [
        Text(title, style: HiCoachText.title2.copyWith(color: c.ink)),
        ...children,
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
    this.icon = Icons.person_outline,
  });

  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback? onTap;
  final Widget? trailing;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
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
              Icon(icon, color: selected ? c.emerald800 : c.grey),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      title,
                      style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: HiCoachText.caption.copyWith(color: c.grey),
                      ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}

class _FieldButton extends StatelessWidget {
  const _FieldButton({
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Text(label, style: HiCoachText.label.copyWith(color: c.ink)),
        OutlinedButton.icon(
          onPressed: onTap,
          icon: Icon(icon, size: 18),
          label: Text(value),
          style: OutlinedButton.styleFrom(
            alignment: Alignment.centerLeft,
            minimumSize: const Size.fromHeight(HiCoachShape.tapTarget),
          ),
        ),
      ],
    );
  }
}

class _Dropdown<T> extends StatelessWidget {
  const _Dropdown({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String label;
  final T value;
  final Map<T, String> items;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Text(label, style: HiCoachText.label.copyWith(color: c.ink)),
        DropdownButtonFormField<T>(
          initialValue: value,
          isExpanded: true,
          items: [
            for (final e in items.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value)),
          ],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text, this.danger = false});

  final String text;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = danger ? c.danger : c.ink;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(HiCoachShape.space12),
      decoration: BoxDecoration(
        color: c.paper2,
        border: Border.all(color: danger ? c.danger : c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: HiCoachShape.space8,
        children: [
          Icon(
            danger ? Icons.block : Icons.info_outline,
            size: 18,
            color: color,
          ),
          Expanded(
            child: Text(text, style: HiCoachText.label.copyWith(color: color)),
          ),
        ],
      ),
    );
  }
}
