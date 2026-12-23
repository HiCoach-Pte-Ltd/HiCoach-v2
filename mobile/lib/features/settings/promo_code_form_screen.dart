import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/format/sg_format.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/leave_unsaved.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/milestone_row.dart' show HcList;
import '../../core/widgets/radio_row.dart';
import '../../core/widgets/section_label.dart';
import '../lesson/reschedule_options.dart' show isoDate;
import '../links/link_form_widgets.dart' show LinkFieldButton;
import '../links/link_models.dart' show parsePriceCents;
import '../packages/package_form_screen.dart'
    show packageLiveDelay, packageWorkingOut;
import '../schedule/week_view.dart' show sgDay;
import '../setup/setup_scaffold.dart' show SetupLoading;
import 'promo_codes.dart';
import 'rates_screen.dart' show SettingsPage;

/// The whole number typed in [text], or the text itself when it isn't one:
/// the API then refuses it in its own words.
Object _typed(String text) => int.tryParse(text.trim(), radix: 10) ?? text;

/// A new promo code (spec, "Promo codes"; slice 11, piece 12): the word, a
/// percentage or an amount off, what it works on, which lessons of a weekly
/// lesson get it, and its limits. Under the discount the API says what a
/// lesson then costs the student and brings the coach, as it is typed. The
/// app checks nothing: what the API can't take, it refuses in a sentence
/// that shows above Save. Every label and choice is the API's; the app's own
/// words are the last day's button ("No last day", "Remove the last day"),
/// the range after the weeks label and the line while the lesson's figures
/// are on their way.
class PromoCodeFormScreen extends ConsumerStatefulWidget {
  const PromoCodeFormScreen({super.key});

  @override
  ConsumerState<PromoCodeFormScreen> createState() =>
      _PromoCodeFormScreenState();
}

class _PromoCodeFormScreenState extends ConsumerState<PromoCodeFormScreen> {
  final _code = TextEditingController();
  final _value = TextEditingController();
  final _weeks = TextEditingController();
  final _maxUses = TextEditingController();

  /// The choice picked in each list; null until then, when the list's first
  /// (the smallest discount) counts.
  String? _kind;
  bool _packages = false;
  String? _weekly;
  bool _newStudentsOnly = false;

  /// The last day, as midnight UTC of that date.
  DateTime? _endsOn;

  /// What the discount would bring, asked for after typing pauses.
  /// [_previewAsk] drops an answer to an older ask.
  Timer? _previewTimer;
  int _previewAsk = 0;
  bool _previewWaiting = false;
  PromoPreview? _preview;
  String? _previewRefusal;

  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _previewTimer?.cancel();
    _code.dispose();
    _value.dispose();
    _weeks.dispose();
    _maxUses.dispose();
    super.dispose();
  }

  /// The discount as the API takes it: `percent_off` in whole percent, or
  /// `amount_off_cents` for the dollars typed. What isn't a number goes as
  /// typed, for the API to refuse.
  MapEntry<String, Object> _discount(String kind) {
    final text = _value.text.trim();
    return kind == 'amount'
        ? MapEntry('amount_off_cents', parsePriceCents(text) ?? text)
        : MapEntry('percent_off', _typed(text.replaceFirst(RegExp(r'%$'), '')));
  }

  /// The discount changed: the lines under it no longer hold, and are asked
  /// for again once typing pauses.
  void _discountEdited(String kind) {
    setState(() {
      _kind = kind;
      _preview = null;
      _previewRefusal = null;
      _error = null;
    });
    _previewTimer?.cancel();
    _previewTimer = Timer(packageLiveDelay, () => _askPreview(kind));
  }

  /// Asks what the discount would bring. Nothing is asked, and nothing
  /// shows, until a number is typed.
  Future<void> _askPreview(String kind) async {
    if (!mounted) return;
    final ask = ++_previewAsk;
    final discount = _discount(kind);
    final value = discount.value;
    if (value is! int) {
      setState(() => _previewWaiting = false);
      return;
    }
    setState(() => _previewWaiting = true);
    PromoPreview? preview;
    String? refusal;
    try {
      preview = await fetchPromoPreview(
        ref.read(apiClientProvider),
        MapEntry(discount.key, value),
      );
    } on ApiError catch (e) {
      refusal = e.message;
    } on FormatException {
      refusal = unreadableAnswer;
    }
    if (!mounted || ask != _previewAsk) return;
    setState(() {
      _previewWaiting = false;
      _preview = preview;
      _previewRefusal = refusal;
    });
  }

  Future<void> _pickLastDay() async {
    if (_sending) return;
    final today = sgDay(ref.read(clockProvider)());
    final picked = await showDatePicker(
      context: context,
      initialDate: _endsOn ?? today,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _endsOn = DateTime.utc(picked.year, picked.month, picked.day);
      _error = null;
    });
  }

  Future<void> _save(String kind, String weekly) async {
    final discount = _discount(kind);
    setState(() {
      _sending = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(promoCodesProvider.notifier).add({
        'code': _code.text,
        discount.key: discount.value,
        'packages': _packages,
        'weekly': weekly,
        if (weekly == 'weeks') 'weeks': _typed(_weeks.text),
        'new_students_only': _newStudentsOnly,
        if (_maxUses.text.trim().isNotEmpty) 'max_uses': _typed(_maxUses.text),
        if (_endsOn case final day?) 'ends_on': isoDate(day),
      });
      if (!mounted || !stillOpen(this)) return;
      typedIsSaved(context);
      context.canPop() ? context.pop() : context.go(Routes.settingsPromoCodes);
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
    final state = ref.watch(promoCodesProvider);
    final form = state.value?.form;
    if (form == null) {
      return SettingsPage(
        title: form?.title ?? 'New code',
        children: [
          SetupLoading(
            // While Try again reads, the spinner is back.
            error: state.isLoading ? null : state.error,
            onRetry: () => ref.invalidate(promoCodesProvider),
          ),
        ],
      );
    }
    final kind = form.kinds.firstWhere(
      (k) => k.value == _kind,
      orElse: () => form.kinds.first,
    );
    final weekly = _weekly ?? form.weekly.first.value;
    final endsOn = _endsOn;
    void edited(VoidCallback change) => setState(() {
      change();
      _error = null;
    });
    return SettingsPage(
      title: form.title,
      // The refusal stays with Save, in view wherever the form is scrolled.
      action: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space8,
        children: [
          if (_error case final error?)
            Semantics(
              liveRegion: true,
              child: Text(
                error,
                key: const ValueKey('promo-error'),
                style: HiCoachText.label.copyWith(color: c.danger),
              ),
            ),
          FilledButton(
            key: const ValueKey('promo-save'),
            onPressed: _sending ? null : () => _save(kind.value, weekly),
            child: Text(form.saveLabel),
          ),
        ],
      ),
      children: [
        HcKeepTyped(
          boxes: [_code, _value, _weeks, _maxUses],
          typed: () =>
              !_sending &&
              [
                _code,
                _value,
                _weeks,
                _maxUses,
              ].any((box) => box.text.trim().isNotEmpty),
        ),
        HcTextField(
          key: const ValueKey('promo-code'),
          label: form.codeLabel,
          controller: _code,
          enabled: !_sending,
          textCapitalization: TextCapitalization.characters,
          // Capitals as typed: the code is kept that way.
          inputFormatters: [
            TextInputFormatter.withFunction(
              (_, typed) => typed.copyWith(text: typed.text.toUpperCase()),
            ),
          ],
          onChanged: (_) => edited(() {}),
        ),
        const SizedBox(height: HiCoachShape.space8),
        Text(form.codeHint, style: HiCoachText.label.copyWith(color: c.grey)),
        const SizedBox(height: HiCoachShape.space24),
        HcSectionLabel(form.kindLabel),
        const SizedBox(height: HiCoachShape.space8),
        HcRadioList(
          label: form.kindLabel,
          children: [
            for (final k in form.kinds)
              HcRadioRow(
                key: ValueKey('promo-kind-${k.value}'),
                label: k.label,
                selected: k.value == kind.value,
                onTap: _sending ? null : () => _discountEdited(k.value),
              ),
          ],
        ),
        const SizedBox(height: HiCoachShape.space12),
        HcTextField(
          key: const ValueKey('promo-value'),
          label: kind.valueLabel,
          controller: _value,
          enabled: !_sending,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => _discountEdited(kind.value),
        ),
        ..._previewLines(),
        const SizedBox(height: HiCoachShape.space24),
        HcSectionLabel(form.coversLabel),
        const SizedBox(height: HiCoachShape.space8),
        HcRadioList(
          label: form.coversLabel,
          children: [
            for (final cover in form.covers)
              HcRadioRow(
                key: ValueKey('promo-packages-${cover.packages}'),
                label: cover.label,
                selected: cover.packages == _packages,
                onTap: _sending
                    ? null
                    : () => edited(() => _packages = cover.packages),
              ),
          ],
        ),
        const SizedBox(height: HiCoachShape.space24),
        HcSectionLabel(form.weeklyLabel),
        const SizedBox(height: HiCoachShape.space8),
        HcRadioList(
          label: form.weeklyLabel,
          children: [
            for (final w in form.weekly)
              HcRadioRow(
                key: ValueKey('promo-weekly-${w.value}'),
                label: w.label,
                selected: w.value == weekly,
                onTap: _sending ? null : () => edited(() => _weekly = w.value),
              ),
          ],
        ),
        if (weekly == 'weeks') ...[
          const SizedBox(height: HiCoachShape.space12),
          HcTextField(
            key: const ValueKey('promo-weeks'),
            label: '${form.weeksLabel}, 1 to ${form.mostWeeks}',
            controller: _weeks,
            enabled: !_sending,
            keyboardType: TextInputType.number,
            // Typing stops at the most weeks a code can run.
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              TextInputFormatter.withFunction(
                (old, typed) => (int.tryParse(typed.text) ?? 0) > form.mostWeeks
                    ? old
                    : typed,
              ),
            ],
            onChanged: (_) => edited(() {}),
          ),
        ],
        const SizedBox(height: HiCoachShape.space24),
        HcList(
          children: [
            // Its own Material: a ListTile can't draw its ink through the
            // list's coloured box.
            Material(
              type: MaterialType.transparency,
              child: SwitchListTile(
                key: const ValueKey('promo-new-students'),
                value: _newStudentsOnly,
                onChanged: _sending
                    ? null
                    : (on) => edited(() => _newStudentsOnly = on),
                title: Text(
                  form.newStudentsLabel,
                  style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                ),
                subtitle: Text(
                  form.newStudentsHint,
                  style: HiCoachText.label.copyWith(color: c.grey),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: HiCoachShape.space24),
        HcTextField(
          key: const ValueKey('promo-max-uses'),
          label: form.maxUsesLabel,
          controller: _maxUses,
          enabled: !_sending,
          keyboardType: TextInputType.number,
          onChanged: (_) => edited(() {}),
        ),
        const SizedBox(height: HiCoachShape.space16),
        LinkFieldButton(
          key: const ValueKey('promo-ends-on'),
          label: form.endsOnLabel,
          value: endsOn == null
              ? 'No last day'
              : '${SgFormat.day(endsOn)} ${endsOn.year}',
          icon: Symbols.calendar_today_rounded,
          onTap: _pickLastDay,
        ),
        if (endsOn != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('promo-ends-on-clear'),
              onPressed: () => edited(() => _endsOn = null),
              child: const Text('Remove the last day'),
            ),
          ),
      ],
    );
  }

  /// Under the discount: what it takes off and what a lesson then brings, in
  /// the API's sentences; "Working out what you receive…" while they are on
  /// their way; or, in Grey, why the number can't be a discount. Nothing
  /// until a number is typed.
  List<Widget> _previewLines() {
    final c = context.colors;
    final preview = _preview;
    final lines = <(String, TextStyle)>[
      if (_previewWaiting)
        (packageWorkingOut, HiCoachText.label.copyWith(color: c.grey))
      else if (_previewRefusal case final refusal?)
        (refusal, HiCoachText.label.copyWith(color: c.grey))
      else if (preview != null) ...[
        (preview.discountLine, HiCoachText.bodyStrong.copyWith(color: c.ink)),
        if (preview.receiveLine case final line?)
          (line, HiCoachText.label.copyWith(color: c.ink2)),
      ],
    ];
    if (lines.isEmpty) return const [];
    return [
      const SizedBox(height: HiCoachShape.space8),
      Semantics(
        key: const ValueKey('promo-preview'),
        liveRegion: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: HiCoachShape.space4,
          children: [
            for (final (text, style) in lines) Text(text, style: style),
          ],
        ),
      ),
    ];
  }
}
