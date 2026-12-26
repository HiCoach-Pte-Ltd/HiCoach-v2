import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/format/sg_format.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/refusal.dart';
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;
import '../places/place_field.dart';
import 'class_rate_boxes.dart';
import 'group_class_controller.dart';
import 'group_class_models.dart';
import 'link_form_widgets.dart';
import 'link_models.dart';
import 'link_times.dart';

/// "Change price or place" of a weekly class, for every class from a date.
Future<void> showClassTermsSheet(
  BuildContext context,
  GroupClassDetails details,
) => showLessonSheet<void>(
  context,
  (_) => _ClassTermsSheet(id: details.id, terms: details.changeTerms!),
);

class _ClassTermsSheet extends ConsumerStatefulWidget {
  const _ClassTermsSheet({required this.id, required this.terms});

  final String id;
  final ClassTerms terms;

  @override
  ConsumerState<_ClassTermsSheet> createState() => _ClassTermsSheetState();
}

class _ClassTermsSheetState extends ConsumerState<_ClassTermsSheet> {
  late final _rates = {
    for (final e in widget.terms.rates.entries)
      e.key: TextEditingController(text: rateBoxText(e.value)),
  };
  late final _place = PlaceFieldController(
    name: widget.terms.locationName,
    placeId: widget.terms.placeId,
    detail: widget.terms.locationDetail ?? '',
  );

  /// The day the coach picked or planned before, else the earliest.
  late DateTime _startsOn = switch (widget.terms.startsOn) {
    final planned? when planned.isAfter(widget.terms.earliestOn) => planned,
    _ => widget.terms.earliestOn,
  };

  /// The place as it was read, and whether the coach picked a day: only what
  /// they changed is sent, so an old screen can't undo another phone's change. Once an
  /// answer was lost the change may be saved, so all of it is sent.
  late final Map<String, dynamic> _placeWas;
  bool _dayPicked = false;
  bool _answerLost = false;
  Set<int> _badRates = const {};
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _placeWas = _place.toJson();
  }

  @override
  void dispose() {
    for (final c in _rates.values) {
      c.dispose();
    }
    _place.dispose();
    super.dispose();
  }

  Future<void> _pickStart() async {
    final picked = await pickDay(
      context,
      now: ref.read(clockProvider)(),
      initial: _startsOn,
      first: widget.terms.earliestOn,
      last: widget.terms.earliestOn.add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _startsOn = picked;
      _dayPicked = true;
    });
  }

  Future<void> _save() async {
    final cents = {
      for (final e in _rates.entries) e.key: parseRateCents(e.value.text),
    };
    final bad = {
      for (final e in cents.entries)
        if (e.value == null) e.key,
    };
    final missing = _place.name.isEmpty
        ? 'Type the place.'
        : bad.isNotEmpty
        ? 'Type a rate for every class size.'
        : null;
    setState(() {
      _badRates = bad;
      _error = missing;
      _saving = missing == null;
    });
    if (missing != null) return;
    final rates = [
      for (final MapEntry(key: size, value: rate) in cents.entries)
        if (_answerLost || rate != widget.terms.rates[size])
          {'students': size, 'hourly_rate_cents': rate},
    ];
    final messenger = ScaffoldMessenger.of(context);
    final provider = groupClassProvider(widget.id);
    final it = ref.read(provider.notifier);
    try {
      await keepUntilDone(
        context,
        provider,
        () => it.changeTerms({
          'rates': rates,
          ..._place.toJson(),
          'starts_on': sgDateIso(_startsOn),
          if (!_answerLost)
            'changed': [
              if (rates.isNotEmpty) 'rates',
              if (!mapEquals(_place.toJson(), _placeWas)) 'place',
              if (_dayPicked) 'starts_on',
            ],
        }),
      );
      if (mounted) closeLessonSheet<void>(context);
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      setState(() {
        _answerLost |= answerLost(e);
        _error = refusalMessage(e);
      });
      // The class may have started or been cancelled meanwhile.
      if (e is ApiError && const {404, 409}.contains(e.status)) {
        ref.invalidate(provider);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final planned = widget.terms.line;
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
                'Change price or place',
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            if (planned != null) LinkNotice(text: planned),
            Text(
              r'What each student pays an hour (S$), by how many have joined '
              'when the class starts.',
              style: HiCoachText.label.copyWith(color: c.grey),
            ),
            ClassRateBoxes(
              sizes: _rates.keys,
              controllerFor: (n) => _rates[n]!,
              badSizes: _badRates,
              onTyped: (n) =>
                  setState(() => _badRates = {..._badRates}..remove(n)),
              enabled: !_saving,
            ),
            HcPlaceField(controller: _place, enabled: !_saving),
            LinkFieldButton(
              label: 'A higher price or another place starts from',
              value: SgFormat.day(_startsOn),
              icon: Symbols.calendar_today_rounded,
              onTap: _saving ? () {} : _pickStart,
            ),
            Text(
              'That is at least 14 days after your students are told. A '
              'lower price starts with the next class no card is held for '
              "yet. Everyone is told, and whoever doesn't want it can leave.",
              style: HiCoachText.caption.copyWith(color: c.grey),
            ),
            if (_error != null) HcRefusal(_error!),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Saving…' : 'Save and tell students'),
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
