import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../features/links/link_models.dart'
    show parsePriceCents, parseRateCents, rateBoxText;
import '../api/api_client.dart';
import '../api/api_error.dart';
import '../models/price_advice.dart';

/// Asks about an hourly rate; [perStudent] for what each student pays in a
/// group class, [monthMinutes] for the price of a month of a weekly class of
/// that length. Throws ApiError (`422` for a price the API doesn't take).
Future<PriceAdvice> fetchPriceAdvice(
  ApiClient api, {
  required int rateCents,
  bool perStudent = false,
  int? monthMinutes,
}) async {
  final json = await api.get(
    '/api/v1/coach/price_advice',
    query: {
      'rate_cents': '$rateCents',
      if (perStudent) 'per': 'student',
      if (monthMinutes != null) ...{
        'per': 'month',
        'duration_minutes': '$monthMinutes',
      },
    },
  );
  return PriceAdvice.fromJson(json);
}

/// A suggestion's sentence, and a button that puts its price in the box.
class PriceSuggestionLine extends StatelessWidget {
  const PriceSuggestionLine({
    super.key,
    required this.suggestion,
    required this.onUse,
    this.style,
  });

  final PriceSuggestion suggestion;

  /// Null while the price can't be changed (something is being sent).
  final VoidCallback? onUse;

  /// The sentence's style; the helper style under a field when left out.
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // A Wrap: at large text sizes the button drops under the sentence.
    return Wrap(
      spacing: HiCoachShape.space12,
      runSpacing: HiCoachShape.space4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          suggestion.line,
          style: style ?? HiCoachText.label.copyWith(color: c.grey),
        ),
        OutlinedButton(onPressed: onUse, child: Text(suggestion.useLabel)),
      ],
    );
  }
}

/// Under an hourly rate box: what the coach receives from the rate in
/// [controller], and the rate to charge to receive that amount, each time
/// the rate changes. Nothing shows until the box holds a rate the API
/// accepts.
class RateAdvice extends ConsumerStatefulWidget {
  const RateAdvice({
    super.key,
    required this.controller,
    this.perStudent = false,
    this.monthMinutes,
    this.enabled = true,
    this.onUse,
  });

  /// The rate box's controller.
  final TextEditingController controller;

  /// The rate is what each student pays in a group class.
  final bool perStudent;

  /// The box holds the price of a month of a weekly class whose classes are
  /// this long, not an hourly rate. Null for a rate.
  final int? monthMinutes;

  /// False while the rate can't be changed.
  final bool enabled;

  /// Called with the box's new text after "Use S$85" filled it: setting a
  /// controller's text doesn't run the field's own `onChanged`.
  final ValueChanged<String>? onUse;

  @override
  ConsumerState<RateAdvice> createState() => _RateAdviceState();
}

class _RateAdviceState extends ConsumerState<RateAdvice> {
  Timer? _timer;

  /// Goes up with each change, so a late answer about an older rate is
  /// dropped.
  int _seq = 0;

  /// The rate in the box, as last read; null when it isn't a rate.
  int? _cents;
  PriceAdvice? _advice;

  /// The lines shown are about the rate before the last change.
  bool _waiting = false;
  bool _failed = false;

  int? get _typed => widget.monthMinutes == null
      ? parseRateCents(widget.controller.text)
      : parsePriceCents(widget.controller.text);

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onText);
    _read();
  }

  @override
  void didUpdateWidget(RateAdvice old) {
    super.didUpdateWidget(old);
    if (old.controller == widget.controller) {
      if (old.monthMinutes != widget.monthMinutes) _read();
      return;
    }
    old.controller.removeListener(_onText);
    widget.controller.addListener(_onText);
    _cents = null;
    _advice = null;
    _read();
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.controller.removeListener(_onText);
    super.dispose();
  }

  void _onText() {
    // The cursor moving tells listeners too: only a new rate asks again.
    if (_typed != _cents) setState(_read);
  }

  /// Reads the box and, for a rate, asks once the coach pauses typing.
  void _read() {
    _timer?.cancel();
    _seq++;
    _failed = false;
    final cents = _cents = _typed;
    _waiting = cents != null;
    if (cents == null) {
      _advice = null;
    } else {
      _timer = Timer(const Duration(milliseconds: 400), () => _ask(cents));
    }
  }

  Future<void> _ask(int cents) async {
    final seq = _seq;
    PriceAdvice? advice;
    var failed = false;
    try {
      advice = await fetchPriceAdvice(
        ref.read(apiClientProvider),
        rateCents: cents,
        perStudent: widget.perStudent,
        monthMinutes: widget.monthMinutes,
      );
    } on ApiError catch (e) {
      // 422: the API doesn't take this rate. The box shows its own error.
      failed = e.status != 422;
    } on FormatException {
      failed = true;
    }
    if (!mounted || seq != _seq) return;
    setState(() {
      _advice = advice;
      _failed = failed;
      _waiting = false;
    });
  }

  void _use(int cents) {
    final text = rateBoxText(cents);
    widget.controller.text = text;
    widget.onUse?.call(text);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final advice = _advice;
    final suggestion = advice?.suggestion;
    final Widget lines;
    if (_failed) {
      lines = Row(
        children: [
          Expanded(
            child: Text(
              "Couldn't load what you receive.",
              style: HiCoachText.label.copyWith(color: c.danger),
            ),
          ),
          TextButton(
            onPressed: () => setState(_read),
            child: const Text('Try again'),
          ),
        ],
      );
    } else if (advice == null) {
      return const SizedBox.shrink();
    } else {
      // While a new answer is on its way the old lines stay, dimmed and
      // unread by screen readers, so the form doesn't jump as the coach types.
      lines = ExcludeSemantics(
        excluding: _waiting,
        child: Opacity(
          opacity: _waiting ? 0.5 : 1,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: HiCoachShape.space4,
            children: [
              Text(
                advice.receiveLine,
                style: HiCoachText.label.copyWith(color: c.ink),
              ),
              if (suggestion != null)
                PriceSuggestionLine(
                  suggestion: suggestion,
                  onUse: widget.enabled && !_waiting
                      ? () => _use(suggestion.cents)
                      : null,
                ),
            ],
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: HiCoachShape.space8),
      // Read out when the answer arrives.
      child: Semantics(liveRegion: true, child: lines),
    );
  }
}
