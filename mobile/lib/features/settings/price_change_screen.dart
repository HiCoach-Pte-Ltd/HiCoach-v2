import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/format/sg_format.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/page_band.dart';
import '../../core/widgets/price_advice.dart';
import '../../core/widgets/radio_row.dart';
import '../../core/widgets/refusal.dart';
import '../../core/widgets/told.dart';
import '../../core/widgets/waiting.dart';
import '../links/link_models.dart';
import '../setup/setup_controller.dart';
import '../setup/setup_models.dart';
import 'price_controller.dart';
import 'price_models.dart';
import 'rates_screen.dart' show SettingsPage;

/// The price sheet: a new rate for one of the coach's sports (spec, "New
/// prices, Joshua's answers of 8 Dec 2026"). The coach types the rate, sees
/// what it does to each recurring class, picks which classes it reaches and,
/// for a rise, when it starts. Pops with the API's sentences once saved.
class PriceChangeScreen extends ConsumerStatefulWidget {
  const PriceChangeScreen({super.key, required this.sportId});

  /// The coach's sport.
  final String sportId;

  @override
  ConsumerState<PriceChangeScreen> createState() => _PriceChangeScreenState();
}

class _PriceChangeScreenState extends ConsumerState<PriceChangeScreen> {
  final _rate = TextEditingController();
  bool _filled = false;
  String? _rateError;
  bool _checking = false;
  PricePreview? _preview;

  /// `new_bookings`, `all_series` or `some_series`; chosen by the coach when
  /// the sport has recurring classes.
  String? _appliesTo;
  final _picked = <String>{};

  /// A rise's start; null is the earliest day.
  DateTime? _startsOn;
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _rate.dispose();
    super.dispose();
  }

  CoachSport? _sport(CoachSports? sports) =>
      sports?.sports.where((s) => s.id == widget.sportId).firstOrNull;

  void _edited() {
    if (_preview == null && _rateError == null) return;
    setState(() {
      _preview = null;
      _rateError = null;
      _appliesTo = null;
      _picked.clear();
      _startsOn = null;
      _error = null;
    });
  }

  Future<void> _check() async {
    final cents = parseRateCents(_rate.text);
    if (cents == null) {
      setState(() => _rateError = 'Type a rate up to S\$1,000.');
      return;
    }
    await _load(cents);
    // The rate now is still new to a weekly lesson the coach kept at another.
    if (mounted &&
        stillOpen(this) &&
        _isNow(cents) &&
        (_preview?.series.every((s) => s.stays) ?? false)) {
      // Nothing to save: back to the rates, as after a save.
      setState(() => _preview = null);
      leaveSaved(context, Routes.settingsRates);
    }
  }

  bool _isNow(int cents) =>
      cents == _sport(ref.read(sportsProvider).value)?.hourlyRateCents;

  Future<void> _load(int cents) async {
    setState(() {
      _checking = true;
      _rateError = null;
      _error = null;
    });
    try {
      final preview = await fetchPricePreview(
        ref.read(apiClientProvider),
        sportId: widget.sportId,
        cents: cents,
        startsOn: _startsOn,
      );
      if (mounted) setState(() => _preview = preview);
    } on ApiError catch (e) {
      if (mounted) setState(() => _rateError = e.message);
    } on FormatException {
      if (mounted) setState(() => _rateError = unreadableAnswer);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  /// A rise reaches at least one of the classes chosen.
  bool _riseReached(PricePreview p) => switch (_appliesTo) {
    'all_series' => p.series.any((s) => s.rises),
    'some_series' => p.series.any((s) => s.rises && _picked.contains(s.id)),
    _ => false,
  };

  Future<void> _pickStart(PricePreview p) async {
    final picked = await pickDay(
      context,
      now: ref.read(clockProvider)(),
      initial: p.risesFromOn,
      first: p.earliestRiseOn,
      last: p.earliestRiseOn.add(const Duration(days: 365)),
      helpText: 'Rise starts',
    );
    if (picked == null || !mounted) return;
    _startsOn = picked;
    await _load(p.hourlyRateCents);
  }

  String? get _missing {
    final p = _preview;
    if (p == null) return null;
    if (p.series.isEmpty) return null;
    if (_appliesTo == null) return 'Choose which lessons the new rate reaches.';
    if (_appliesTo == 'some_series' && _picked.isEmpty) {
      return 'Tick the lessons the new rate reaches.';
    }
    return null;
  }

  Future<void> _save(PricePreview p) async {
    setState(() {
      _sending = true;
      _error = null;
    });
    final appliesTo = p.series.isEmpty ? 'new_bookings' : _appliesTo!;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final lines = await changeRate(
        ProviderScope.containerOf(context),
        sportId: widget.sportId,
        cents: p.hourlyRateCents,
        appliesTo: appliesTo,
        seriesIds: [
          for (final s in p.series)
            if (_picked.contains(s.id)) s.id,
        ],
        startsOn: _riseReached(p) ? p.risesFromOn : null,
        shown: p.shown,
      );
      if (!mounted || !stillOpen(this)) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(lines.join(' '))));
        return;
      }
      leaveSaved(context, Routes.settingsRates, lines);
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      // The list as it is now, under the refusal: one more press does it.
      if (e is ApiError && e.code == shownChanged) {
        await _load(p.hourlyRateCents);
        if (!mounted) return;
      }
      setState(() => _error = refusalMessage(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final sports = ref.watch(sportsProvider);
    final sport = _sport(sports.value);
    if (sport == null) {
      return SettingsPage(
        title: 'New rate',
        children: [
          // Still loading once it failed: it is tried again by itself.
          if (sports.isLoading && !sports.hasError)
            const Center(child: HcWaiting())
          else ...[
            HcTold(
              child: Text(
                sports.hasError
                    ? "Couldn't load your sports."
                    : "This sport isn't one you teach.",
                style: HiCoachText.bodyStrong.copyWith(color: c.ink),
              ),
            ),
            if (sports.hasError) ...[
              const SizedBox(height: HiCoachShape.space8),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  onPressed: () => ref.invalidate(sportsProvider),
                  child: const Text('Try again'),
                ),
              ),
            ],
          ],
        ],
      );
    }
    final cents = sport.hourlyRateCents;
    if (!_filled && cents != null) {
      _filled = true;
      _rate.text = SgFormat.money(cents).substring(2);
    }
    final p = _preview;
    final missing = _missing;
    return SettingsPage(
      title: 'New rate for ${sport.name}',
      line: sport.rateLabel == null
          ? null
          : 'Now ${sport.rateLabel}. A new rate is for new bookings at once; '
                'you choose whether it reaches your weekly lessons too.',
      action: p == null
          ? FilledButton(
              onPressed: _checking ? null : _check,
              child: const Text('Continue'),
            )
          : FilledButton(
              onPressed: _sending || _checking || missing != null
                  ? null
                  : () => _save(p),
              child: const Text('Save new rate'),
            ),
      children: [
        HcTextField(
          key: const ValueKey('price-rate'),
          label: 'S\$ an hour',
          controller: _rate,
          enabled: !_sending && !_checking,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          errorText: _rateError,
          onChanged: (_) => _edited(),
          onSubmitted: (_) => _check(),
        ),
        RateAdvice(
          controller: _rate,
          enabled: !_sending && !_checking,
          onUse: (_) => _edited(),
        ),
        if (p != null) ...[
          const SizedBox(height: HiCoachShape.space24),
          if (p.series.isNotEmpty) ..._seriesPart(p),
          if (_riseReached(p)) ...[
            HcList(
              children: [
                HcListRow(
                  key: const ValueKey('price-start'),
                  icon: Symbols.calendar_today_rounded,
                  caption: 'Rises start',
                  title: SgFormat.day(p.risesFromOn),
                  sub:
                      'From ${SgFormat.day(p.earliestRiseOn)} at the '
                      'earliest, 14 days after students are told',
                  onTap: _sending || _checking ? null : () => _pickStart(p),
                ),
              ],
            ),
            const SizedBox(height: HiCoachShape.space16),
          ],
          for (final line in p.lines)
            Padding(
              padding: const EdgeInsets.only(bottom: HiCoachShape.space8),
              child: Text(
                line,
                style: HiCoachText.label.copyWith(color: c.grey),
              ),
            ),
          if (missing != null && _appliesTo != null)
            Text(missing, style: HiCoachText.label.copyWith(color: c.grey)),
          if (_error != null) ...[
            const SizedBox(height: HiCoachShape.space8),
            HcRefusal(_error!),
          ],
        ],
      ],
    );
  }

  List<Widget> _seriesPart(PricePreview p) {
    final c = context.colors;
    return [
      const HcSectionLabel('Your weekly lessons'),
      const SizedBox(height: HiCoachShape.space8),
      HcRadioList(
        label: 'Which lessons the new rate reaches',
        children: [
          for (final choice in p.choices)
            // Nothing changes for new bookings at the rate they have.
            if (choice.key != 'new_bookings' || !_isNow(p.hourlyRateCents))
              HcRadioRow(
                key: ValueKey('applies-${choice.key}'),
                label: choice.label,
                selected: _appliesTo == choice.key,
                onTap: _sending
                    ? null
                    : () => setState(() => _appliesTo = choice.key),
              ),
        ],
      ),
      const SizedBox(height: HiCoachShape.space16),
      HcList(
        children: [
          for (final s in p.series)
            if (_appliesTo == 'some_series')
              // Its own Material: a ListTile can't draw its ink through the
              // list's coloured box.
              Material(
                type: MaterialType.transparency,
                child: CheckboxListTile(
                  key: ValueKey('series-${s.id}'),
                  value: _picked.contains(s.id),
                  onChanged: _sending
                      ? null
                      : (on) => setState(
                          () => on == true
                              ? _picked.add(s.id)
                              : _picked.remove(s.id),
                        ),
                  controlAffinity: ListTileControlAffinity.leading,
                  activeColor: c.emerald700,
                  title: Text(
                    '${s.student}, ${s.when}',
                    style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                  ),
                  subtitle: _seriesLines(s),
                ),
              )
            else
              Padding(
                key: ValueKey('series-${s.id}'),
                padding: const EdgeInsets.symmetric(
                  horizontal: HiCoachShape.space16,
                  vertical: HiCoachShape.space12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${s.student}, ${s.when}',
                      style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                    ),
                    _seriesLines(s),
                  ],
                ),
              ),
        ],
      ),
      const SizedBox(height: HiCoachShape.space16),
    ];
  }

  /// Whether the new rate reaches class [s] as chosen; null before a choice.
  bool? _reaches(PriceSeries s) => switch (_appliesTo) {
    null => null,
    'all_series' => true,
    'some_series' => _picked.contains(s.id),
    _ => false,
  };

  /// A class's rate now, what the new rate does to it, and the rise it
  /// replaces. A class it doesn't reach keeps its planned rise too.
  Widget _seriesLines(PriceSeries s) {
    final c = context.colors;
    final style = HiCoachText.label.copyWith(color: c.grey);
    final reaches = _reaches(s) ?? true;
    final planned = s.plannedLine;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(switch (reaches) {
          true => 'Now ${s.rateLabel}. ${s.line}',
          false when planned != null => 'Now ${s.rateLabel}.',
          false => 'Keeps ${s.rateLabel}.',
        }, style: style),
        if (planned != null)
          Text(
            '${reaches ? 'Replaces' : 'Still planned'}: $planned',
            style: style,
          ),
      ],
    );
  }
}
