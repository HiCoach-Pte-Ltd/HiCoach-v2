import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/radio_row.dart';
import '../../core/widgets/refusal.dart';
import '../../core/widgets/segmented_control.dart';
import '../../core/widgets/side_by_side.dart';
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;
import '../places/place_field.dart';
import 'settings_controller.dart';
import 'settings_models.dart';

/// The lesson rules picked from a list of choices.
enum RuleKind {
  cancellation('Cancellation window', Symbols.event_busy_rounded),
  minimumNotice('Minimum booking notice', Symbols.hourglass_empty_rounded),
  travel('Travel time between lessons', Symbols.directions_walk_rounded),
  weatherStep('Weather step', Symbols.cloud_rounded),
  rescheduleTimes('Reschedule requests', Symbols.swap_horiz_rounded);

  const RuleKind(this.title, this.icon);

  final String title;
  final IconData icon;

  List<RuleChoice> choices(CoachSettings s) => switch (this) {
    cancellation => s.cancellation,
    minimumNotice => s.minimumNotice,
    travel => s.travel,
    weatherStep => s.weatherStep,
    rescheduleTimes => s.rescheduleTimes,
  };

  /// The API's sentence for the value in use.
  String line(CoachSettings s) => switch (this) {
    cancellation => s.lines.cancellation,
    minimumNotice => s.lines.minimumNotice,
    travel => s.lines.travel,
    weatherStep => s.lines.weatherStep,
    rescheduleTimes => s.lines.rescheduleTimes,
  };

  /// What the rule is for, above its choices.
  String get question => switch (this) {
    cancellation => 'Until when can students cancel for free?',
    minimumNotice => 'How soon before a lesson can students book it?',
    travel => 'How long do you need between lessons to travel?',
    weatherStep =>
      'When weather stops a lesson, what does the time played round up to?',
    rescheduleTimes =>
      'How many new times can a student offer when asking to move a lesson?',
  };
}

/// One lesson rule's sheet: a choice saves at once, and the sheet stays open
/// with the API's sentence for it, until Done.
Future<void> showRuleSheet(BuildContext context, RuleKind kind) =>
    showLessonSheet<void>(context, (_) => _RuleSheet(kind: kind));

class _RuleSheet extends ConsumerStatefulWidget {
  const _RuleSheet({required this.kind});

  final RuleKind kind;

  @override
  ConsumerState<_RuleSheet> createState() => _RuleSheetState();
}

class _RuleSheetState extends ConsumerState<_RuleSheet> {
  bool _sending = false;
  String? _error;

  /// The cancellation window's first choice: hours before the lesson, or a
  /// time the night before (spec: chosen first, then the hours or the time).
  late bool _nightBefore =
      ref.read(settingsProvider).value?.nightBefore ?? false;

  Future<void> _pick(RuleChoice choice) async {
    setState(() {
      _sending = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(settingsProvider.notifier).change(choice.body);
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
    final kind = widget.kind;
    final s = ref.watch(settingsProvider).value;
    if (s == null) return const SizedBox.shrink();
    final choices = [
      for (final choice in kind.choices(s))
        if (kind != RuleKind.cancellation || choice.nightBefore == _nightBefore)
          choice,
    ];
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
                kind.title,
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            Text(
              kind.question,
              style: HiCoachText.bodyText.copyWith(color: c.ink),
            ),
            if (kind == RuleKind.cancellation)
              HcSegmentedControl(
                segments: const [
                  HcSegment('Hours before'),
                  HcSegment('The night before'),
                ],
                selectedIndex: _nightBefore ? 1 : 0,
                onChanged: (i) => setState(() => _nightBefore = i == 1),
              ),
            HcRadioList(
              children: [
                for (final choice in choices)
                  HcRadioRow(
                    key: ValueKey('choice-${choice.label}'),
                    label: choice.label,
                    selected: choice.selected,
                    // The one in use stays as it is when tapped again.
                    onTap: _sending
                        ? null
                        : () {
                            if (!choice.selected) _pick(choice);
                          },
                  ),
              ],
            ),
            Text(
              kind.line(s),
              key: const ValueKey('rule-line'),
              style: HiCoachText.label.copyWith(color: c.grey),
            ),
            if (_error != null) HcRefusal(_error!),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }
}

/// "About you": what the coach's page says about them, to change or empty.
Future<void> showAboutSheet(BuildContext context, AboutYou about) =>
    showLessonSheet<void>(context, (_) => _AboutSheet(about: about));

class _AboutSheet extends ConsumerStatefulWidget {
  const _AboutSheet({required this.about});

  final AboutYou about;

  @override
  ConsumerState<_AboutSheet> createState() => _AboutSheetState();
}

class _AboutSheetState extends ConsumerState<_AboutSheet> {
  late final _words = TextEditingController(text: widget.about.text ?? '');
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _sending = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(settingsProvider.notifier).change({'about': _words.text});
      if (mounted) closeLessonSheet<void>(context);
      messenger.showSnackBar(const SnackBar(content: Text('About you saved.')));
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
    final (:text, :max) = widget.about;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          HiCoachShape.space20,
          HiCoachShape.space8,
          HiCoachShape.space20,
          HiCoachShape.space24 + MediaQuery.viewInsetsOf(context).bottom,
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
                'About you',
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            HcTextField(
              key: const ValueKey('about-words'),
              label: 'Your playing and coaching, in your own words',
              controller: _words,
              enabled: !_sending,
              keyboardType: TextInputType.multiline,
              // One moved from the old app can be longer than the limit. The
              // field would cut its end off at the first letter typed, so
              // there the server says how much too long it is.
              maxLength: (text?.length ?? 0) > max ? null : max,
              maxLines: 10,
              textCapitalization: TextCapitalization.sentences,
            ),
            Text(
              'Anyone who opens your booking page can read this. Leave it '
              'empty to show nothing.',
              style: HiCoachText.caption.copyWith(color: c.grey),
            ),
            if (_error != null) HcRefusal(_error!),
            FilledButton(
              onPressed: _sending ? null : _save,
              child: Text(_sending ? 'Saving…' : 'Save'),
            ),
            TextButton(
              onPressed: _sending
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

/// The distance surcharges: up to 5 distances with their charge, where the
/// coach's trips start, and whether it is charged when no trip happens.
/// Saved together with Save.
Future<void> showSurchargeSheet(BuildContext context) =>
    showLessonSheet<void>(context, (_) => const _SurchargeSheet());

/// "Pick where your trips start", under a line that says it is missing: opens
/// the distance surcharges where the coach is, then calls [onClosed].
class PickTripsStart extends ConsumerWidget {
  const PickTripsStart({super.key, required this.onClosed});

  final VoidCallback onClosed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The sheet starts from the settings and saves them all, so it never opens
    // before they are read. Watching keeps them while it is open.
    final settings = ref.watch(settingsProvider);
    return TextButton(
      style: TextButton.styleFrom(padding: EdgeInsets.zero),
      onPressed: () async {
        if (settings.hasError) ref.invalidate(settingsProvider);
        try {
          await ref.read(settingsProvider.future);
        } on Object catch (e) {
          if (!context.mounted) return;
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(refusalMessage(e))));
          return;
        }
        if (!context.mounted) return;
        await showSurchargeSheet(context);
        if (context.mounted) onClosed();
      },
      child: const Text('Pick where your trips start'),
    );
  }
}

/// Up to this many distances (spec, "Coach set-up, 7 Dec 2026").
const maxSurchargeTiers = 5;

class _SurchargeSheet extends ConsumerStatefulWidget {
  const _SurchargeSheet();

  @override
  ConsumerState<_SurchargeSheet> createState() => _SurchargeSheetState();
}

class _TierBoxes {
  _TierBoxes([SurchargeTier? tier])
    : km = TextEditingController(text: tier?.km.toString()),
      dollars = TextEditingController(text: tier?.dollars.toString());

  final TextEditingController km;
  final TextEditingController dollars;

  bool get blank => km.text.trim().isEmpty && dollars.text.trim().isEmpty;

  void dispose() {
    km.dispose();
    dollars.dispose();
  }
}

class _SurchargeSheetState extends ConsumerState<_SurchargeSheet> {
  final _tiers = <_TierBoxes>[];

  /// Where the trips start: searched and picked like a lesson's place, so it
  /// has a map position to measure distances from.
  late final PlaceFieldController _start;
  late String _startWas;

  /// The settings as the sheet was filled from them: only what the coach
  /// changed is sent, so an old screen can't undo another phone's change.
  /// Null once an answer was lost: the change may be saved, so all of it is sent.
  CoachSettings? _opened;
  bool _whenNoTrip = false;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final s = _opened = ref.read(settingsProvider).value;
    _start = PlaceFieldController(
      name: s?.tripsStartFrom ?? '',
      placeId: s?.tripsStartPlaceId,
      address: s?.tripsStartAddress,
    );
    if (s != null) {
      _tiers.addAll(s.surchargeTiers.map(_TierBoxes.new));
      _whenNoTrip = s.surchargeWhenNoTrip;
    }
    if (_tiers.isEmpty) _tiers.add(_TierBoxes());
    _startWas = _start.name;
    _start.text.addListener(_startEdited);
  }

  @override
  void dispose() {
    for (final t in _tiers) {
      t.dispose();
    }
    _start.dispose();
    super.dispose();
  }

  /// What was refused has been changed: the refusal no longer holds.
  void _edited() {
    if (_error != null) setState(() => _error = null);
  }

  /// The box also tells of a tap that only moves the cursor.
  void _startEdited() {
    if (_start.name == _startWas) return;
    _startWas = _start.name;
    _edited();
  }

  void _remove(int i) {
    final gone = _tiers[i];
    setState(() {
      _tiers.removeAt(i);
      _error = null;
    });
    // Once its boxes have left the screen.
    WidgetsBinding.instance.addPostFrameCallback((_) => gone.dispose());
  }

  /// The tiers typed, or null after saying what is wrong.
  List<SurchargeTier>? _read() {
    final tiers = <SurchargeTier>[];
    for (final t in _tiers) {
      if (t.blank) continue;
      final km = int.tryParse(t.km.text.trim());
      final dollars = int.tryParse(t.dollars.text.trim());
      if (km == null || dollars == null || km < 1) {
        _error =
            'Type each distance in whole km and each charge in whole dollars.';
        return null;
      }
      if (dollars < 1 || dollars > 500) {
        _error = 'Each charge is from S\$1 to S\$500.';
        return null;
      }
      if (tiers.any((other) => other.km == km)) {
        _error = 'Use a different distance for each charge.';
        return null;
      }
      tiers.add(SurchargeTier(km: km, dollars: dollars));
    }
    tiers.sort((a, b) => a.km.compareTo(b.km));
    return tiers;
  }

  Future<void> _save() async {
    final tiers = _read();
    if (tiers == null) {
      setState(() {});
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final was = _opened;
    String labels(List<SurchargeTier> tiers) =>
        tiers.map((t) => t.label).join(', ');
    try {
      await ref.read(settingsProvider.notifier).change({
        if (was == null || labels(tiers) != labels(was.surchargeTiers))
          'surcharge_tiers': [for (final t in tiers) t.toBody()],
        if (was == null ||
            _start.name != (was.tripsStartFrom ?? '') ||
            _start.placeId != was.tripsStartPlaceId) ...{
          'trips_start_from': _start.name,
          'trips_start_place_id': ?_start.placeId,
        },
        if (_whenNoTrip != was?.surchargeWhenNoTrip)
          'surcharge_when_no_trip': _whenNoTrip,
      });
      if (mounted) closeLessonSheet<void>(context);
      messenger.showSnackBar(
        const SnackBar(content: Text('Distance charge saved.')),
      );
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      setState(() {
        if (answerLost(e)) _opened = null;
        _error = refusalMessage(e);
      });
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = ref.watch(settingsProvider).value;
    final digits = [FilteringTextInputFormatter.digitsOnly];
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
                'Distance charge',
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            Text(
              'An extra charge for lessons further from where your trips '
              'start, once for each lesson, however long it is. For example, '
              '+S\$30 at 5 km and +S\$40 at 10 km.',
              style: HiCoachText.bodyText.copyWith(color: c.ink),
            ),
            if (s != null)
              Text(
                s.lines.surcharges,
                style: HiCoachText.label.copyWith(color: c.grey),
              ),
            // Before the distances: they are measured from it, and the row
            // "Where your trips start" opens this sheet for it.
            HcPlaceField(
              key: const ValueKey('surcharge-start'),
              label: 'Where your trips start (an address or postal code)',
              controller: _start,
              enabled: !_sending,
              withDetail: false,
              withRecent: false,
            ),
            // How Find a coach uses it (slice 11, piece 10), from the server.
            if (s?.tripsStartLine case final line?)
              Text(
                line,
                key: const ValueKey('surcharge-start-line'),
                style: HiCoachText.caption.copyWith(color: c.grey),
              ),
            for (var i = 0; i < _tiers.length; i++)
              Row(
                key: ObjectKey(_tiers[i]),
                crossAxisAlignment: CrossAxisAlignment.end,
                spacing: HiCoachShape.space12,
                children: [
                  Expanded(
                    child: HcSideBySide(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        HcTextField(
                          key: ValueKey('tier-$i-km'),
                          label: 'Distance, km',
                          controller: _tiers[i].km,
                          onChanged: (_) => _edited(),
                          enabled: !_sending,
                          keyboardType: TextInputType.number,
                          inputFormatters: digits,
                        ),
                        HcTextField(
                          key: ValueKey('tier-$i-dollars'),
                          label: 'Charge, S\$',
                          controller: _tiers[i].dollars,
                          onChanged: (_) => _edited(),
                          enabled: !_sending,
                          keyboardType: TextInputType.number,
                          inputFormatters: digits,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Remove this distance',
                    onPressed: _sending ? null : () => _remove(i),
                    icon: Icon(Symbols.close_rounded, color: c.grey),
                  ),
                ],
              ),
            if (_tiers.length < maxSurchargeTiers)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _sending
                      ? null
                      : () => setState(() => _tiers.add(_TierBoxes())),
                  icon: const Icon(Symbols.add_rounded, size: 18),
                  label: const Text('Add a distance'),
                ),
              ),
            SwitchListTile(
              key: const ValueKey('surcharge-no-trip'),
              contentPadding: EdgeInsets.zero,
              value: _whenNoTrip,
              onChanged: _sending
                  ? null
                  : (v) => setState(() => _whenNoTrip = v),
              title: Text(
                'Charge it when no trip happens',
                style: HiCoachText.bodyStrong.copyWith(color: c.ink),
              ),
              subtitle: Text(
                _whenNoTrip
                    ? 'On: a weather cancellation or a late cancellation '
                          'still pays it. An early cancellation never does.'
                    : 'Off: only lessons you travel to pay it.',
                style: HiCoachText.caption.copyWith(color: c.grey),
              ),
            ),
            if (_error != null) HcRefusal(_error!),
            FilledButton(
              onPressed: _sending ? null : _save,
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }
}
