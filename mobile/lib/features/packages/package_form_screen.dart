import 'dart:async';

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
import '../../core/sharing/sharing.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/link_line.dart';
import '../../core/widgets/page_band.dart';
import '../../core/widgets/price_advice.dart';
import '../../core/widgets/radio_row.dart';
import '../../core/widgets/refusal.dart';
import '../../core/widgets/whole_text.dart';
import '../settings/rates_screen.dart' show SettingsPage;
import '../setup/setup_scaffold.dart' show SetupLoading;
import 'package_controller.dart';
import 'package_models.dart';

/// How long typing pauses before the line under the price is asked for
/// again, as on the rate screen.
const packageLiveDelay = Duration(milliseconds: 400);

/// Under the price while its line is on its way.
const packageWorkingOut = 'Working out what you receive…';

/// A new package, or one of the coach's packages to change ([packageId]).
/// The coach types a price, or a discount off their hourly rate that the API
/// turns into the price (Joshua, 20 Dec 2026), and the line under the price
/// says what they receive as they type. Continue shows what the package says,
/// then they save. A saved package keeps its sport and hours; it can be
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
  final _discount = TextEditingController();
  final _price = TextEditingController();
  final _weeks = TextEditingController();
  bool _filled = false;

  /// What the package would be as the form stands, asked for after typing
  /// pauses: its receive line goes under the price, and a discount's price
  /// goes in the price box. [_liveAsk] drops an answer to an older ask.
  Timer? _liveTimer;
  int _liveAsk = 0;
  bool _liveWaiting = false;
  PackagePreview? _live;
  String? _liveError;

  String? _sportId;

  /// One of the sizes offered; null with [_otherHours] for a typed number.
  int? _hours;
  bool _otherHours = false;
  String _payout = payoutPerLesson;

  /// The package as the form was filled from it: only what the coach changed
  /// is sent, so an old screen can't undo another phone's change.
  /// Null for a new package, and once an answer was lost: the change may be
  /// saved, so all of it is sent.
  CoachPackage? _opened;

  String? _sportError;
  String? _hoursError;
  String? _discountError;
  String? _priceError;
  String? _weeksError;
  String? _error;

  bool _checking = false;
  bool _sending = false;
  PackagePreview? _preview;

  /// Where Continue scrolls to: the summary is below a phone's screen.
  final _summary = GlobalKey();

  @override
  void dispose() {
    _liveTimer?.cancel();
    _hoursBox.dispose();
    _discount.dispose();
    _price.dispose();
    _weeks.dispose();
    super.dispose();
  }

  bool get _busy => _checking || _sending;

  /// A discount is typed: it sets the price, so the price box only shows it.
  bool get _discounted => _discount.text.trim().isNotEmpty;

  CoachPackage? get _package => widget.packageId == null
      ? null
      : ref.read(packagesProvider).value?.find(widget.packageId!);

  void _fill(CoachPackages data, CoachPackage? package) {
    if (_filled) return;
    _filled = true;
    _opened = package;
    _weeks.text = '${package?.expiryWeeks ?? data.expiryWeeks}';
    if (package != null) {
      _price.text = SgFormat.money(package.priceCents).substring(2);
      if (package.discountPercent case final percent?) {
        _discount.text = '$percent';
      }
      _payout = package.payout;
      // A saved package's line shows from the start.
      WidgetsBinding.instance.addPostFrameCallback((_) => _askLive());
    } else if (data.sports.length == 1) {
      _sportId = data.sports.single.sportId;
    }
  }

  /// Something changed: what Continue showed no longer holds, and the line
  /// under the price is asked for again once typing pauses.
  void _edited([VoidCallback? change]) {
    setState(() {
      change?.call();
      _preview = null;
      _sportError = null;
      _hoursError = null;
      _discountError = null;
      _priceError = null;
      _weeksError = null;
      _error = null;
    });
    _liveTimer?.cancel();
    _liveTimer = Timer(packageLiveDelay, _askLive);
  }

  /// The price as the form has it: the discount when one is typed, else the
  /// price typed; null when the box in use doesn't hold one.
  PackagePrice? _readPrice(int hours) {
    if (_discounted) {
      final percent = parsePackageDiscount(_discount.text);
      return percent == null ? null : DiscountPrice(percent);
    }
    final cents = parsePackagePriceCents(_price.text, hours);
    return cents == null ? null : TypedPrice(cents);
  }

  /// What of the form was changed ([_opened]), null for what stays.
  PackagePrice? _changedPrice(PackagePrice price) {
    final same = switch ((price, _opened)) {
      (_, null) => false,
      (DiscountPrice(:final percent), final was?) =>
        percent == was.discountPercent,
      (TypedPrice(:final cents), final was?) =>
        was.discountPercent == null && cents == was.priceCents,
    };
    return same ? null : price;
  }

  int? _changedWeeks(int weeks) => weeks == _opened?.expiryWeeks ? null : weeks;
  String? get _changedPayout => _payout == _opened?.payout ? null : _payout;

  /// Asks what the package would be as the form stands, for the line under
  /// the price. Nothing is asked, and no line shows, until the sport, the
  /// hours and a price or discount are there.
  Future<void> _askLive() async {
    if (!mounted) return;
    final package = _package;
    final sportId = package?.sportId ?? _sportId;
    final hours =
        package?.hours ??
        (_otherHours ? parsePackageHours(_hoursBox.text) : _hours);
    final price = hours == null ? null : _readPrice(hours);
    final ask = ++_liveAsk;
    if (sportId == null || hours == null || price == null) {
      setState(() {
        _live = null;
        _liveError = null;
        _liveWaiting = false;
      });
      return;
    }
    setState(() => _liveWaiting = true);
    PackagePreview? live;
    String? error;
    try {
      live = await fetchPackagePreview(
        ref.read(apiClientProvider),
        id: package?.id,
        sportId: package == null ? sportId : null,
        hours: package == null ? hours : null,
        price: _changedPrice(price),
        expiryWeeks: _changedWeeks(
          parsePackageWeeks(_weeks.text) ?? minPackageWeeks,
        ),
        payout: _changedPayout,
      );
    } on ApiError catch (e) {
      error = e.message;
    } on FormatException {
      error = unreadableAnswer;
    }
    if (!mounted || ask != _liveAsk) return;
    setState(() {
      _liveWaiting = false;
      _live = live;
      _liveError = error;
      if (live != null && _discounted) {
        _price.text = SgFormat.money(live.priceCents).substring(2);
      }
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
    final price = hours == null ? null : _readPrice(hours);
    final weeks = parsePackageWeeks(_weeks.text);
    setState(() {
      _sportError = sportId == null ? 'Choose the sport.' : null;
      _discountError = hours != null && price == null && _discounted
          ? 'Type a whole number from 1 to 99.'
          : null;
      _priceError = hours != null && price == null && !_discounted
          ? 'Type a price up to '
                '${SgFormat.money(hours * maxPackageCentsAnHour)}.'
          : null;
      _weeksError = weeks == null
          ? 'Type a whole number of weeks, 4 to 104.'
          : null;
      _error = null;
    });
    if (sportId == null || hours == null || price == null || weeks == null) {
      return;
    }
    setState(() => _checking = true);
    try {
      final preview = await fetchPackagePreview(
        ref.read(apiClientProvider),
        id: package?.id,
        sportId: package == null ? sportId : null,
        hours: package == null ? hours : null,
        price: _changedPrice(price),
        expiryWeeks: _changedWeeks(weeks),
        payout: _changedPayout,
      );
      if (!mounted) return;
      setState(() => _preview = preview);
      bringIntoView(() => _summary.currentContext);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on FormatException {
      if (mounted) setState(() => _error = unreadableAnswer);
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
  Future<void> _send(
    CoachPackage? package,
    Future<void> Function() call,
  ) async {
    setState(() {
      _sending = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await call();
      if (!mounted || !stillOpen(this)) return;
      leaveSaved(context, Routes.settingsPackages);
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      // The package at its price now, under the refusal: one more press saves it.
      if (e is ApiError && e.code == shownChanged) {
        await _check(package);
        if (!mounted) return;
      }
      setState(() {
        if (answerLost(e)) _opened = null;
        _error = refusalMessage(e);
      });
      // Changed or deleted on another phone; the fields stay as typed.
      if (e is ApiError && const {404, 409}.contains(e.status)) {
        ref.invalidate(packagesProvider);
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _save(CoachPackage? package) {
    final notifier = ref.read(packagesProvider.notifier);
    final hours = package?.hours ?? _readHours(null)!;
    final price = _readPrice(hours)!;
    final weeks = parsePackageWeeks(_weeks.text)!;
    final shown = _preview?.shown;
    return _send(
      package,
      () => package == null
          ? notifier.add(
              sportId: _sportId!,
              hours: hours,
              price: price,
              expiryWeeks: weeks,
              payout: _payout,
              shown: shown,
            )
          : notifier.change(
              package.id,
              price: _changedPrice(price),
              expiryWeeks: _changedWeeks(weeks),
              payout: _changedPayout,
              shown: shown,
            ),
    );
  }

  Future<void> _delete(CoachPackage package, {required bool renewals}) async {
    final sure = await showHcDialog<bool>(
      context,
      (context) => AlertDialog(
        scrollable: true,
        title: const HcDialogWords('Delete this package?'),
        content: HcDialogWords(
          'No one can buy ${package.title} again'
          '${renewals ? ', and it stops renewing by itself' : ''}. '
          'Students who already bought it keep their credit.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep it'),
          ),
          const HcDangerAnswer('Delete'),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await _send(
      package,
      () => ref.read(packagesProvider.notifier).remove(package.id),
    );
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
          : !data.renewalsOn
          ? 'A change is for students who buy from now on. Credit already '
                'bought stays as it is.'
          : 'A change is for students who buy from now on, and for packages '
                'that renew by themselves. If the price goes up or the credit '
                'lasts shorter, those students are asked first. Credit '
                'already bought stays as it is.',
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
          key: const ValueKey('package-discount'),
          label: 'Discount off your hourly rate, %',
          controller: _discount,
          enabled: !_busy,
          keyboardType: TextInputType.number,
          errorText: _discountError,
          onChanged: (_) => _edited(),
        ),
        const SizedBox(height: HiCoachShape.space8),
        Text(
          _live?.discountLine ??
              'Optional. Your rate times the hours, less this percentage. '
                  'Leave it empty to type your own price.',
          key: const ValueKey('package-discount-line'),
          style: HiCoachText.label.copyWith(color: c.grey),
        ),
        const SizedBox(height: HiCoachShape.space16),
        HcTextField(
          key: const ValueKey('package-price'),
          label: 'Price, S\$',
          controller: _price,
          // A discount sets the price; the box shows what it works out.
          enabled: !_busy && !_discounted,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          errorText: _priceError,
          onChanged: (_) => _edited(),
        ),
        if (_liveLine() case final line?) ...[
          const SizedBox(height: HiCoachShape.space8),
          line,
        ],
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
        HcWholeWords(
          'Counted from the day a student buys. 52 weeks is recommended.',
          style: HiCoachText.label.copyWith(color: c.grey),
        ),
        const SizedBox(height: HiCoachShape.space24),
        const HcSectionLabel('When you are paid'),
        const SizedBox(height: HiCoachShape.space8),
        HcRadioList(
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
          if (data.getChecked case final checked?) ...[
            const SizedBox(height: HiCoachShape.space12),
            Text(
              checked.title,
              style: HiCoachText.bodyStrong.copyWith(color: c.ink),
            ),
            Text(
              checked.line,
              style: HiCoachText.label.copyWith(color: c.grey),
            ),
            HcLinkLine(
              key: const ValueKey('get-checked'),
              icon: Symbols.chat_rounded,
              label: checked.button,
              onTap: () =>
                  ref.read(sharingProvider).open(Uri.parse(checked.url)),
            ),
          ],
        ],
        if (preview != null) ...[
          const SizedBox(height: HiCoachShape.space24),
          _PreviewBox(
            key: _summary,
            preview: preview,
            onUse: _busy ? null : (cents) => _useSuggested(package, cents),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: HiCoachShape.space12),
          HcRefusal(_error!),
        ],
        if (package != null) ...[
          const SizedBox(height: HiCoachShape.space32),
          OutlinedButton(
            key: const ValueKey('package-pause'),
            onPressed: _busy
                ? null
                : () => _send(
                    package,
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
                : !data.renewalsOn
                ? 'Pausing stops new purchases. You can put it back any time.'
                : 'Pausing stops new purchases, and packages that renew by '
                      'themselves. You can put it back any time.',
            style: HiCoachText.label.copyWith(color: c.grey),
          ),
          const SizedBox(height: HiCoachShape.space8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('package-delete'),
              onPressed: _busy
                  ? null
                  : () => _delete(package, renewals: data.renewalsOn),
              style: TextButton.styleFrom(foregroundColor: c.danger),
              child: const Text('Delete this package'),
            ),
          ),
        ],
      ],
    );
  }

  /// The small line under the price: what the coach receives after the fee,
  /// "Working out what you receive…" while that is on its way, or why the
  /// price can't be (Joshua, 20 Dec 2026: "a small line below the input
  /// box"). Null until there is a price to ask about.
  Widget? _liveLine() {
    final c = context.colors;
    // After Continue the same refusal shows lower down; once is enough.
    final error = _liveError == _error ? null : _liveError;
    final (text, color) = switch ((_liveWaiting, error, _live)) {
      (true, _, _) => (packageWorkingOut, c.grey),
      (_, final error?, _) => (error, c.danger),
      (_, _, final live?) => (live.receiveLine, c.ink2),
      _ => (null, c.grey),
    };
    if (text == null) return null;
    return Semantics(
      liveRegion: true,
      child: Text(
        text,
        key: const ValueKey('package-receive-line'),
        style: HiCoachText.label.copyWith(color: color),
      ),
    );
  }

  List<Widget> _sportAndHours(CoachPackages data) {
    final c = context.colors;
    return [
      if (data.sports.length > 1) ...[
        const HcSectionLabel('Sport'),
        const SizedBox(height: HiCoachShape.space8),
        HcRadioList(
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
          Semantics(
            container: true,
            liveRegion: true,
            child: Text(
              _sportError!,
              style: HiCoachText.label.copyWith(color: c.danger),
            ),
          ),
        ],
        const SizedBox(height: HiCoachShape.space24),
      ],
      const HcSectionLabel('Hours'),
      const SizedBox(height: HiCoachShape.space8),
      HcRadioList(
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
        Semantics(
          container: true,
          liveRegion: true,
          child: Text(
            _hoursError!,
            style: HiCoachText.label.copyWith(color: c.danger),
          ),
        ),
      ],
      const SizedBox(height: HiCoachShape.space24),
    ];
  }
}

/// What the package says to a student and the price to charge to receive
/// the price typed, in the API's sentences.
class _PreviewBox extends StatelessWidget {
  const _PreviewBox({super.key, required this.preview, required this.onUse});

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
          // What the coach receives stays under the price, where it was
          // read while typing.
          for (final line in [preview.priceLine, preview.termsLine])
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
