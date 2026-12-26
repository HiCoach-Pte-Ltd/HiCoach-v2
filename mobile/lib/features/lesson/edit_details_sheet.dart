import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/push_opening.dart' show readAfterLostAnswer;
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/models/json_fields.dart';
import '../../core/models/short_name.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/price_advice.dart';
import '../../core/widgets/refusal.dart';
import '../../core/widgets/segmented_control.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/whole_text.dart';
import '../home/home_controller.dart';
import '../links/link_models.dart';
import '../places/place_field.dart';
import '../schedule/schedule_controller.dart';
import 'lesson_controller.dart';
import 'lesson_details.dart';
import 'series_scope_sheet.dart';

/// Change a lesson's title, notes, place and who books the court (spec,
/// "Class title and notes"). For a lesson of a running series the coach
/// first picks this lesson or all later ones, as for a reschedule.
Future<void> showEditDetails(
  BuildContext context,
  LessonDetails details,
) async {
  var scope = SeriesScope.thisLesson;
  if (details.edit?.allLater ?? false) {
    final chosen = await showSeriesScopeSheet(
      context,
      kind: SeriesSheetKind.edit,
      details: details,
    );
    if (chosen == null || !context.mounted) return;
    scope = chosen;
  }
  await showLessonSheet<void>(
    context,
    (_) => EditDetailsSheet(details: details, scope: scope),
  );
}

/// The answer of `POST /api/v1/coach/lessons/:id/place_charge`.
class _PlaceCharge {
  const _PlaceCharge({this.line, this.choice, this.seen});

  factory _PlaceCharge.fromJson(Map<String, dynamic> j) {
    final choice = jsonOptMap(j, 'choice');
    return _PlaceCharge(
      line: jsonOptString(j, 'line'),
      choice: choice == null
          ? null
          : (
              label: jsonString(choice, 'label'),
              line: jsonString(choice, 'line'),
              onLine: jsonString(choice, 'on_line'),
              offLine: jsonString(choice, 'off_line'),
            ),
      seen: jsonOptString(j, 'seen'),
    );
  }

  final String? line;

  /// Whether anyone else pays the charge, for the coach to decide: somebody's
  /// card was already charged for the lesson link.
  final ({String label, String line, String onLine, String offLine})? choice;

  /// Goes back with the save, so the server can tell whether this still holds.
  final String? seen;

  String? get shownLine => choice?.line ?? line;
}

class EditDetailsSheet extends ConsumerStatefulWidget {
  const EditDetailsSheet({
    super.key,
    required this.details,
    required this.scope,
  });

  final LessonDetails details;
  final SeriesScope scope;

  @override
  ConsumerState<EditDetailsSheet> createState() => _EditDetailsSheetState();
}

class _EditDetailsSheetState extends ConsumerState<EditDetailsSheet> {
  late final _title = TextEditingController(text: _ownTitle);
  late final _place = PlaceFieldController(
    name: widget.details.card.locationName ?? '',
    placeId: widget.details.place.id,
    detail: widget.details.place.detail ?? '',
  );
  late final _forStudent = TextEditingController(
    text: widget.details.notes.forStudent ?? '',
  );
  late final _private = TextEditingController(
    text: widget.details.notes.private ?? '',
  );

  /// The lesson's price an hour, while the coach can lower it: one lesson at a
  /// time.
  late final int? _rateNow = widget.scope == SeriesScope.thisLesson
      ? widget.details.edit?.rateCents
      : null;
  late final _rate = TextEditingController(
    text: _rateNow == null ? '' : rateBoxText(_rateNow),
  );
  String? _rateError;
  late CourtBooker? _courtBooker = widget.details.courtBooker;

  /// The notes as this sheet last showed them: what the boxes were filled
  /// with, or the note there is now once a save was refused.
  late String _forStudentShown = widget.details.notes.forStudent ?? '';
  late String _privateShown = widget.details.notes.private ?? '';
  bool _forStudentNewer = false;
  bool _privateNewer = false;

  bool _saving = false;
  String? _error;

  /// The place last asked about, and what it does to the distance charge: the
  /// server's answer, or why the place can't be saved.
  late (String, String?) _asked = (_place.name, _place.placeId);
  bool _asking = false;
  _PlaceCharge? _charge;

  /// The coach's answer, where [_charge] has a choice.
  bool _chargeDistance = true;

  @override
  void initState() {
    super.initState();
    _place.addListener(_placeChanged);
    _place.text.addListener(_placeChanged);
  }

  /// Asks once a place is picked, or the box is emptied. A place only typed
  /// has no distance to measure.
  Future<void> _placeChanged() async {
    final now = (_place.name, _place.placeId);
    if (now == _asked) return;
    _asked = now;
    final d = widget.details;
    final same = now == (d.card.locationName?.trim() ?? '', d.place.id);
    final ask = !same && (_place.placeId != null || _place.name.isEmpty);
    setState(() {
      _asking = ask;
      _charge = null;
      _chargeDistance = true;
    });
    if (ask) await _askCharge();
  }

  /// Without an answer, what was last shown for this place stays.
  Future<void> _askCharge() async {
    final now = _asked;
    final d = widget.details;
    var charge = _charge;
    setState(() => _asking = true);
    try {
      final json = await ref
          .read(apiClientProvider)
          .post(
            '/api/v1/coach/lessons/${d.card.id}/place_charge',
            body: {
              'scope': widget.scope.wire,
              'location_name': _place.name,
              'place_id': ?_place.placeId,
            },
          );
      charge = _PlaceCharge.fromJson(json);
    } on ApiError catch (e) {
      // The server's own reason. Without an answer, saving says what's wrong.
      if (e.status == 409 || e.status == 422) {
        charge = _PlaceCharge(line: e.message);
      }
    } on FormatException {
      // As without an answer.
    }
    if (!mounted || now != _asked) return;
    setState(() {
      _asking = false;
      _charge = charge;
    });
  }

  /// The lesson's own title; "Tennis lesson" is the default, not a title.
  String get _ownTitle {
    final d = widget.details;
    return d.title == '${d.sportName} lesson' ? '' : d.title;
  }

  /// "Lisa" from "Lisa Moh". A lesson link's "New student" is a placeholder,
  /// so it reads "the student".
  String get _student {
    final card = widget.details.card;
    final name = (card.payerName ?? card.learnerName).trim();
    return name == 'New student' ? 'the student' : shortName(name);
  }

  /// [_student] at the start of a label: "The student".
  String get _studentLabel =>
      _student == 'the student' ? 'The student' : _student;

  @override
  void dispose() {
    _title.dispose();
    _place.dispose();
    _forStudent.dispose();
    _private.dispose();
    _rate.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final d = widget.details;
    final rateNow = _rateNow;
    final rate = rateNow == null ? null : parseRateCents(_rate.text);
    if (rateNow != null && (rate == null || rate > rateNow)) {
      setState(
        () => _rateError =
            'Type a price up to S\$${rateBoxText(rateNow)}. It can only go '
            'down.',
      );
      return;
    }
    // New words, or the same words now picked as a place, send the whole
    // place; the "Court or meeting point" line can change on its own.
    final placeMoved =
        _place.name != (d.card.locationName ?? '') ||
        _place.placeId != d.place.id;
    final forStudent = _forStudent.text.trim() != _forStudentShown.trim();
    final private = _private.text.trim() != _privateShown.trim();
    final charge = placeMoved ? _charge : null;
    final body = <String, dynamic>{
      'scope': widget.scope.wire,
      if (_title.text.trim() != _ownTitle) 'title': _title.text.trim(),
      if (placeMoved)
        ..._place.toJson()
      else if (_place.detailText != (d.place.detail ?? ''))
        'location_detail': _place.detailText,
      if (charge?.choice != null) 'charge_distance': _chargeDistance,
      if (forStudent) 'note_for_student': _forStudent.text.trim(),
      if (private) 'private_note': _private.text.trim(),
      if (forStudent || private || charge?.seen != null)
        'shown': {
          if (forStudent) 'note_for_student': _forStudentShown,
          if (private) 'private_note': _privateShown,
          'place_charge': ?charge?.seen,
        },
      if (_courtBooker != null && _courtBooker != d.courtBooker)
        'court_booker': _courtBooker!.wire,
      if (rate != rateNow) 'hourly_rate_cents': rate,
    };
    setState(() {
      _saving = true;
      _error = null;
    });
    // Kept apart from this sheet's `ref`: it may be closed while the call is on
    // its way, and the answer still belongs on the lesson.
    final container = ProviderScope.containerOf(context);
    final messenger = ScaffoldMessenger.of(context);
    void failed(String message) {
      if (saidOnceClosed(this, messenger, message) || !mounted) return;
      setState(() => _error = message);
    }

    try {
      final json = await container
          .read(apiClientProvider)
          .patch('/api/v1/coach/lessons/${d.card.id}', body: body);
      final updated = LessonDetails.fromJson(json);
      container
          .read(lessonDetailsProvider(d.card.id).notifier)
          .replace(updated);
      container
        ..invalidate(scheduleProvider)
        ..invalidate(homeControllerProvider);
      if (mounted) closeLessonSheet<void>(context);
    } on ApiError catch (e) {
      if (e.status == 401) return;
      final notes = e.details['notes'];
      if (e.code == 'note_changed' && notes is Map<String, dynamic>) {
        // The lesson under this sheet shows the older note too.
        container.invalidate(lessonDetailsProvider(d.card.id));
        if (mounted) return _showNotes(notes);
      }
      // Nothing was saved: somebody accepted the link since, say.
      if (e.code == 'place_charge_changed') {
        container.invalidate(lessonDetailsProvider(d.card.id));
        if (mounted) unawaited(_askCharge());
      }
      failed(e.message);
    } on FormatException {
      readAfterLostAnswer(container);
      failed(unreadableAnswer);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Nothing was saved: a note was rewritten on another phone since.
  void _showNotes(Map<String, dynamic> now) => setState(() {
    if (now.containsKey('note_for_student')) {
      _forStudentShown = now['note_for_student'] as String? ?? '';
      _forStudentNewer = true;
    }
    if (now.containsKey('private_note')) {
      _privateShown = now['private_note'] as String? ?? '';
      _privateNewer = true;
    }
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final all = widget.scope == SeriesScope.allLater;
    return SafeArea(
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
                'Edit details',
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            Text(
              all ? 'This and all future lessons.' : 'This lesson only.',
              style: HiCoachText.label.copyWith(color: c.grey),
            ),
            HcTextField(
              label: 'Title',
              controller: _title,
              enabled: !_saving,
              maxLength: 60,
              textCapitalization: TextCapitalization.sentences,
            ),
            Text(
              'Leave it empty for "${widget.details.sportName} lesson".',
              style: HiCoachText.caption.copyWith(color: c.grey),
            ),
            HcPlaceField(controller: _place, enabled: !_saving),
            if (_asking || _charge?.shownLine != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  _asking
                      ? 'Working out the distance charge…'
                      : _charge!.shownLine!,
                  style: HiCoachText.label.copyWith(color: c.grey),
                ),
              ),
            if (_charge?.choice case final choice? when !_asking)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _chargeDistance,
                onChanged: _saving
                    ? null
                    : (v) => setState(() => _chargeDistance = v),
                title: HcWholeWords(
                  choice.label,
                  style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                ),
                subtitle: HcWholeWords(
                  _chargeDistance ? choice.onLine : choice.offLine,
                  style: HiCoachText.label.copyWith(color: c.grey),
                ),
              ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Text(
                  'Who books the court',
                  style: HiCoachText.label.copyWith(color: c.ink),
                ),
                HcSegmentedControl(
                  segments: [const HcSegment('You'), HcSegment(_studentLabel)],
                  selectedIndex: switch (_courtBooker) {
                    CourtBooker.coach => 0,
                    CourtBooker.student => 1,
                    null => null,
                  },
                  onChanged: (i) => setState(
                    () => _courtBooker = i == 0
                        ? CourtBooker.coach
                        : CourtBooker.student,
                  ),
                ),
                if (_courtBooker == null)
                  Text(
                    'Not decided yet.',
                    style: HiCoachText.caption.copyWith(color: c.grey),
                  ),
              ],
            ),
            HcTextField(
              // A note carried from the previous lesson is filled in and
              // becomes this lesson's own only when its text is changed.
              label: widget.details.notes.forStudentFrom == null
                  ? 'Note for $_student'
                  : 'Previous note for $_student',
              controller: _forStudent,
              enabled: !_saving,
              maxLength: 300,
              textCapitalization: TextCapitalization.sentences,
            ),
            if (_forStudentNewer) HcNoteNow(_forStudentShown),
            HcTextField(
              label: widget.details.notes.privateFrom == null
                  ? 'Your private note'
                  : 'Your previous note',
              controller: _private,
              enabled: !_saving,
              maxLength: 300,
              textCapitalization: TextCapitalization.sentences,
            ),
            if (_privateNewer) HcNoteNow(_privateShown),
            if (_rateNow != null)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  HcTextField(
                    label: 'S\$ an hour',
                    controller: _rate,
                    enabled: !_saving,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    errorText: _rateError,
                    onChanged: (_) {
                      if (_rateError == null) return;
                      setState(() => _rateError = null);
                    },
                  ),
                  RateAdvice(
                    controller: _rate,
                    lessonId: widget.details.card.id,
                  ),
                  if (widget.details.edit?.priceHint case final hint?)
                    Padding(
                      padding: const EdgeInsets.only(top: HiCoachShape.space8),
                      child: Text(
                        hint,
                        style: HiCoachText.caption.copyWith(color: c.grey),
                      ),
                    ),
                ],
              ),
            if (_error != null) HcRefusal(_error!),
            FilledButton(
              onPressed: _saving || _asking ? null : _save,
              child: Text(_saving ? 'Saving…' : 'Save'),
            ),
            TextButton(
              onPressed: _saving
                  ? null
                  : () => Navigator.of(context).maybePop(),
              child: const Text('Go back'),
            ),
          ],
        ),
      ),
    );
  }
}
