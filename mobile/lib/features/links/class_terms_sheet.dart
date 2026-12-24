import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/format/sg_format.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/focus_ring.dart';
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
  Set<int> _badRates = const {};
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final c in _rates.values) {
      c.dispose();
    }
    _place.dispose();
    super.dispose();
  }

  Future<void> _pickStart() async {
    final picked = await showDatePicker(
      context: context,
      dayBuilder: hcCalendarDay,
      initialDate: _startsOn,
      firstDate: widget.terms.earliestOn,
      lastDate: widget.terms.earliestOn.add(const Duration(days: 365)),
      builder: calendarThatFits,
    );
    if (picked == null || !mounted) return;
    setState(
      () => _startsOn = DateTime.utc(picked.year, picked.month, picked.day),
    );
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
    final messenger = ScaffoldMessenger.of(context);
    final provider = groupClassProvider(widget.id);
    final it = ref.read(provider.notifier);
    try {
      await keepUntilDone(
        context,
        provider,
        () => it.changeTerms({
          'rates': [
            for (final e in cents.entries)
              {'students': e.key, 'hourly_rate_cents': e.value},
          ],
          ..._place.toJson(),
          'starts_on': sgDateIso(_startsOn),
        }),
      );
      if (mounted) closeLessonSheet<void>(context);
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      setState(() => _error = refusalMessage(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final planned = widget.terms.line;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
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
              if (planned != null) LinkNotice(text: 'Planned: $planned'),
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
                "lower price starts with the next class that hasn't been held "
                "on anyone's card. Everyone is told, and whoever doesn't want "
                'it can leave.',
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
      ),
    );
  }
}
