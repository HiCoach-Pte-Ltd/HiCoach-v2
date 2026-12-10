import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/format/sg_format.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/price_advice.dart';
import '../../core/widgets/radio_row.dart';
import '../settings/rates_screen.dart' show SettingsPage;
import '../setup/setup_scaffold.dart' show SetupLoading;
import 'package_controller.dart';
import 'package_models.dart';

const _notUnderstood = 'The server sent something the app does not understand.';

/// A new package, or one of the coach's packages to change ([packageId]).
/// The coach fills it in, taps Continue to see what it says and what they
/// receive, then saves. A saved package keeps its sport and hours; it can be
/// paused, put back on offer, or deleted here.
class PackageFormScreen extends ConsumerStatefulWidget {
  const PackageFormScreen({super.key, this.packageId});

  /// Null for a new package.
  final String? packageId;

  @override
  ConsumerState<PackageFormScreen> createState() => _PackageFormScreenState();
}

class _PackageFormScreenState extends ConsumerState<PackageFormScreen> {
  final _hoursBox = TextEditingController();
  final _price = TextEditingController();
  final _weeks = TextEditingController();
  bool _filled = false;

  String? _sportId;

  /// One of the sizes offered; null with [_otherHours] for a typed number.
  int? _hours;
  bool _otherHours = false;
  String _payout = payoutPerLesson;

  String? _sportError;
  String? _hoursError;
  String? _priceError;
  String? _weeksError;
  String? _error;

  bool _checking = false;
  bool _sending = false;
  PackagePreview? _preview;

  @override
  void dispose() {
    _hoursBox.dispose();
    _price.dispose();
    _weeks.dispose();
    super.dispose();
  }

  bool get _busy => _checking || _sending;

  void _fill(CoachPackages data, CoachPackage? package) {
    if (_filled) return;
    _filled = true;
    _weeks.text = '${package?.expiryWeeks ?? data.expiryWeeks}';
    if (package != null) {
      _price.text = SgFormat.money(package.priceCents).substring(2);
      _payout = package.payout;
    } else if (data.sports.length == 1) {
      _sportId = data.sports.single.sportId;
    }
  }

  /// Something changed: what Continue showed no longer holds.
  void _edited([VoidCallback? change]) {
    setState(() {
      change?.call();
      _preview = null;
      _sportError = null;
      _hoursError = null;
      _priceError = null;
      _weeksError = null;
      _error = null;
    });
  }

  /// The hours of the package being made or changed, or null with the error
  /// shown.
  int? _readHours(CoachPackage? package) {
    if (package != null) return package.hours;
    final hours = _otherHours ? parsePackageHours(_hoursBox.text) : _hours;
    if (hours == null) {
      _hoursError = _otherHours
          ? 'Type a whole number of hours, 2 to 100.'
          : 'Choose how many hours.';
    }
    return hours;
  }

  Future<void> _check(CoachPackage? package) async {
    final sportId = package?.sportId ?? _sportId;
    final hours = _readHours(package);
    final cents = hours == null
        ? null
        : parsePackagePriceCents(_price.text, hours);
    final weeks = parsePackageWeeks(_weeks.text);
    setState(() {
      _sportError = sportId == null ? 'Choose the sport.' : null;
      _priceError = hours != null && cents == null
          ? 'Type a price up to '
                '${SgFormat.money(hours * maxPackageCentsAnHour)}.'
          : null;
      _weeksError = weeks == null
          ? 'Type a whole number of weeks, 4 to 104.'
          : null;
      _error = null;
    });
    if (sportId == null || hours == null || cents == null || weeks == null) {
      return;
    }
    setState(() => _checking = true);
    try {
      final preview = await fetchPackagePreview(
        ref.read(apiClientProvider),
        id: package?.id,
        sportId: package == null ? sportId : null,
        hours: package == null ? hours : null,
        priceCents: cents,
        expiryWeeks: weeks,
        payout: _payout,
      );
      if (mounted) setState(() => _preview = preview);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on FormatException {
      if (mounted) setState(() => _error = _notUnderstood);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  /// "Use S$784": the suggested price goes in the box, written as a saved
  /// package's price is, and the package is checked again with it.
  void _useSuggested(CoachPackage? package, int cents) {
    _price.text = SgFormat.money(cents).substring(2);
    _edited();
    _check(package);
  }

  /// Runs [call], then goes back to the list. Shows the API's refusal.
  Future<void> _send(Future<void> Function() call) async {
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await call();
      if (mounted) context.pop();
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on FormatException {
      if (mounted) setState(() => _error = _notUnderstood);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _save(CoachPackage? package) {
    final notifier = ref.read(packagesProvider.notifier);
    final hours = package?.hours ?? _readHours(null)!;
    final cents = parsePackagePriceCents(_price.text, hours)!;
    final weeks = parsePackageWeeks(_weeks.text)!;
    return _send(
      () => package == null
          ? notifier.add(
              sportId: _sportId!,
              hours: hours,
              priceCents: cents,
              expiryWeeks: weeks,
              payout: _payout,
            )
          : notifier.change(
              package.id,
              priceCents: cents,
              expiryWeeks: weeks,
              payout: _payout,
            ),
    );
  }

  Future<void> _delete(CoachPackage package) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this package?'),
        content: Text(
          'No one can buy ${package.title} again. Students who already '
          'bought it keep their credit.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep it'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await _send(() => ref.read(packagesProvider.notifier).remove(package.id));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = ref.watch(packagesProvider);
    final data = state.value;
    final id = widget.packageId;
    if (data == null) {
      return SettingsPage(
        title: id == null ? 'New package' : 'Package',
        children: [
          SetupLoading(
            error: state.error,
            onRetry: () => ref.invalidate(packagesProvider),
          ),
        ],
      );
    }
    final package = id == null ? null : data.find(id);
    if (id != null && package == null) {
      return SettingsPage(
        title: 'Package',
        children: [
          Text(
            "This package isn't on your list any more.",
            style: HiCoachText.bodyStrong.copyWith(color: c.ink),
          ),
        ],
      );
    }
    _fill(data, package);
    final preview = _preview;
    final upfrontOpen = data.upfrontAllowed || (package?.upfront ?? false);
    return SettingsPage(
      title: package?.title ?? 'New package',
      line: package == null
          ? 'Hours of one sport for one price.'
          : 'A change is for students who buy from now on. Credit already '
                'bought stays as it is.',
      action: preview == null
          ? FilledButton(
              onPressed: _busy ? null : () => _check(package),
              child: const Text('Continue'),
            )
          : FilledButton(
              onPressed: _busy ? null : () => _save(package),
              child: Text(package == null ? 'Add package' : 'Save changes'),
            ),
      children: [
        if (package == null) ..._sportAndHours(data),
        HcTextField(
          key: const ValueKey('package-price'),
          label: 'Price, S\$',
          controller: _price,
          enabled: !_busy,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          errorText: _priceError,
          onChanged: (_) => _edited(),
        ),
        const SizedBox(height: HiCoachShape.space16),
        HcTextField(
          key: const ValueKey('package-weeks'),
          label: 'Weeks the credit lasts',
          controller: _weeks,
          enabled: !_busy,
          keyboardType: TextInputType.number,
          errorText: _weeksError,
          onChanged: (_) => _edited(),
        ),
        const SizedBox(height: HiCoachShape.space8),
        Text(
          'Counted from the day a student buys. 52 weeks is recommended.',
          style: HiCoachText.label.copyWith(color: c.grey),
        ),
        const SizedBox(height: HiCoachShape.space24),
        const HcSectionLabel('When you are paid'),
        const SizedBox(height: HiCoachShape.space8),
        HcRadioList(
          label: 'When you are paid',
          children: [
            HcRadioRow(
              key: const ValueKey('payout-per_lesson'),
              label: 'Paid per lesson',
              selected: _payout == payoutPerLesson,
              onTap: _busy
                  ? null
                  : () => _edited(() => _payout = payoutPerLesson),
            ),
            HcRadioRow(
              key: const ValueKey('payout-upfront'),
              label: 'Paid upfront',
              selected: _payout == payoutUpfront,
              onTap: _busy || !upfrontOpen
                  ? null
                  : () => _edited(() => _payout = payoutUpfront),
            ),
          ],
        ),
        const SizedBox(height: HiCoachShape.space8),
        Text(
          'Per lesson: the money reaches your wallet as each hour is used. '
          'Upfront: all of it when the student buys.',
          style: HiCoachText.label.copyWith(color: c.grey),
        ),
        if (!upfrontOpen && data.upfrontLine != null) ...[
          const SizedBox(height: HiCoachShape.space4),
          Text(
            data.upfrontLine!,
            style: HiCoachText.label.copyWith(color: c.grey),
          ),
        ],
        if (preview != null) ...[
          const SizedBox(height: HiCoachShape.space24),
          _PreviewBox(
            preview: preview,
            onUse: _busy ? null : (cents) => _useSuggested(package, cents),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: HiCoachShape.space12),
          Text(_error!, style: HiCoachText.label.copyWith(color: c.danger)),
        ],
        if (package != null) ...[
          const SizedBox(height: HiCoachShape.space32),
          OutlinedButton(
            key: const ValueKey('package-pause'),
            onPressed: _busy
                ? null
                : () => _send(
                    () => ref
                        .read(packagesProvider.notifier)
                        .change(
                          package.id,
                          status: package.paused ? 'active' : 'paused',
                        ),
                  ),
            child: Text(
              package.paused ? 'Put back on offer' : 'Pause this package',
            ),
          ),
          const SizedBox(height: HiCoachShape.space4),
          Text(
            package.paused
                ? 'Paused: no one can buy it until you put it back.'
                : 'Pausing stops new purchases. You can put it back any '
                      'time.',
            style: HiCoachText.label.copyWith(color: c.grey),
          ),
          const SizedBox(height: HiCoachShape.space8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('package-delete'),
              onPressed: _busy ? null : () => _delete(package),
              style: TextButton.styleFrom(foregroundColor: c.danger),
              child: const Text('Delete this package'),
            ),
          ),
        ],
      ],
    );
  }

  List<Widget> _sportAndHours(CoachPackages data) {
    final c = context.colors;
    return [
      if (data.sports.length > 1) ...[
        const HcSectionLabel('Sport'),
        const SizedBox(height: HiCoachShape.space8),
        HcRadioList(
          label: 'Sport',
          children: [
            for (final s in data.sports)
              HcRadioRow(
                key: ValueKey('package-sport-${s.sportId}'),
                label: s.name,
                selected: _sportId == s.sportId,
                onTap: _busy ? null : () => _edited(() => _sportId = s.sportId),
              ),
          ],
        ),
        if (_sportError != null) ...[
          const SizedBox(height: HiCoachShape.space4),
          Text(
            _sportError!,
            style: HiCoachText.label.copyWith(color: c.danger),
          ),
        ],
        const SizedBox(height: HiCoachShape.space24),
      ],
      const HcSectionLabel('Hours'),
      const SizedBox(height: HiCoachShape.space8),
      HcRadioList(
        label: 'Hours',
        children: [
          for (final h in data.hoursChoices)
            HcRadioRow(
              key: ValueKey('package-hours-$h'),
              label: '$h hours',
              selected: !_otherHours && _hours == h,
              onTap: _busy
                  ? null
                  : () => _edited(() {
                      _hours = h;
                      _otherHours = false;
                    }),
            ),
          HcRadioRow(
            key: const ValueKey('package-hours-other'),
            label: 'Another number',
            selected: _otherHours,
            onTap: _busy
                ? null
                : () => _edited(() {
                    _hours = null;
                    _otherHours = true;
                  }),
          ),
        ],
      ),
      if (_otherHours) ...[
        const SizedBox(height: HiCoachShape.space12),
        HcTextField(
          key: const ValueKey('package-hours-box'),
          label: 'Hours, 2 to 100',
          controller: _hoursBox,
          enabled: !_busy,
          keyboardType: TextInputType.number,
          errorText: _hoursError,
          onChanged: (_) => _edited(),
        ),
      ] else if (_hoursError != null) ...[
        const SizedBox(height: HiCoachShape.space4),
        Text(_hoursError!, style: HiCoachText.label.copyWith(color: c.danger)),
      ],
      const SizedBox(height: HiCoachShape.space24),
    ];
  }
}

/// What the package says to a student, what the coach receives and the
/// price to charge to receive the price typed, in the API's sentences.
class _PreviewBox extends StatelessWidget {
  const _PreviewBox({required this.preview, required this.onUse});

  final PackagePreview preview;

  /// Takes the suggested price, in cents; null while it can't be changed.
  final ValueChanged<int>? onUse;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final suggestion = preview.suggestion;
    final onUse = this.onUse;
    return Container(
      key: const ValueKey('package-preview'),
      width: double.infinity,
      padding: const EdgeInsets.all(HiCoachShape.space16),
      decoration: BoxDecoration(
        color: c.emerald50,
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: HiCoachShape.space8,
        children: [
          Text(
            preview.title,
            style: HiCoachText.bodyStrong.copyWith(color: c.ink),
          ),
          for (final line in [
            preview.priceLine,
            preview.termsLine,
            preview.receiveLine,
          ])
            Text(line, style: HiCoachText.bodyText.copyWith(color: c.ink)),
          if (suggestion != null)
            PriceSuggestionLine(
              suggestion: suggestion,
              style: HiCoachText.bodyText.copyWith(color: c.ink),
              onUse: onUse == null ? null : () => onUse(suggestion.cents),
            ),
        ],
      ),
    );
  }
}
