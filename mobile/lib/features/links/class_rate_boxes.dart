import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/format/sg_format.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/price_advice.dart';
import '../../core/widgets/side_by_side.dart';
import 'group_class_models.dart';
import 'link_models.dart';

/// The hourly rate for each class size in [sizes], for a group class and for
/// the usual rates in Settings. The coach types what each student pays or what
/// the whole class pays, and the other box fills in (Decided, Joshua, 1 Jan
/// 2027). The size the coach is in, or was in last, says what they receive.
class ClassRateBoxes extends StatefulWidget {
  const ClassRateBoxes({
    super.key,
    required this.sizes,
    required this.controllerFor,
    required this.badSizes,
    required this.onTyped,
    this.enabled = true,
  });

  final Iterable<int> sizes;

  /// What each student pays an hour: the rate that is sent.
  final TextEditingController Function(int students) controllerFor;

  /// The sizes whose rate is missing or not a rate.
  final Set<int> badSizes;

  /// The rate for a size changed.
  final ValueChanged<int> onTyped;
  final bool enabled;

  @override
  State<ClassRateBoxes> createState() => _ClassRateBoxesState();
}

class _ClassRateBoxesState extends State<ClassRateBoxes> {
  int? _adviceFor;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: HiCoachShape.space20,
    children: [
      Text(
        'Type the price for each student or for the whole class. The other '
        'one fills in by itself.',
        style: HiCoachText.label.copyWith(color: context.colors.grey),
      ),
      for (final n in widget.sizes)
        // Hears a box inside it take the keyboard: that size shows what the
        // coach receives.
        Focus(
          key: ValueKey('class-rate-$n'),
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (has) {
            if (has && _adviceFor != n) setState(() => _adviceFor = n);
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SizeRate(
                students: n,
                each: widget.controllerFor(n),
                bad: widget.badSizes.contains(n),
                enabled: widget.enabled,
                onTyped: () => widget.onTyped(n),
              ),
              if (_adviceFor == n)
                RateAdvice(
                  controller: widget.controllerFor(n),
                  perStudent: true,
                  enabled: widget.enabled,
                  onUse: (_) => widget.onTyped(n),
                ),
            ],
          ),
        ),
    ],
  );
}

/// One class size: what each student pays beside what the whole class pays.
/// Only [each] is sent. The whole class is there to type and to read: it is
/// [each] times [students], and no fee or charge is worked out from it.
class _SizeRate extends StatefulWidget {
  const _SizeRate({
    required this.students,
    required this.each,
    required this.bad,
    required this.enabled,
    required this.onTyped,
  });

  final int students;
  final TextEditingController each;
  final bool bad;
  final bool enabled;
  final VoidCallback onTyped;

  @override
  State<_SizeRate> createState() => _SizeRateState();
}

class _SizeRateState extends State<_SizeRate> {
  final _whole = TextEditingController();

  /// What [_SizeRate.each] held last: a moved cursor tells listeners too.
  String? _eachWas;

  /// What the page put in, not the coach: anything else isn't saved yet,
  /// whichever of the two boxes it was typed in.
  String _filled = '';

  @override
  void initState() {
    super.initState();
    widget.each.addListener(_eachChanged);
    _eachChanged();
  }

  @override
  void didUpdateWidget(_SizeRate old) {
    super.didUpdateWidget(old);
    if (old.each == widget.each) return;
    old.each.removeListener(_eachChanged);
    widget.each.addListener(_eachChanged);
    _eachChanged();
  }

  @override
  void dispose() {
    widget.each.removeListener(_eachChanged);
    _whole.dispose();
    super.dispose();
  }

  /// Typed, filled in by the page, or put there by "Use S$85".
  void _eachChanged() {
    if (widget.each.text == _eachWas) return;
    _eachWas = widget.each.text;
    // The size's own Focus: neither box, nor "Use S$85", has the keyboard.
    if (!(Focus.maybeOf(context, createDependency: false)?.hasFocus ?? false)) {
      _filled = widget.each.text;
    }
    final cents = parsePriceCents(widget.each.text);
    _whole.text = cents == null ? '' : rateBoxText(cents * widget.students);
  }

  /// Each pays the same whole cents, never more in all than was typed.
  void _wholeTyped(String text) {
    final cents = parsePriceCents(text);
    _eachWas = cents == null ? '' : rateBoxText(cents ~/ widget.students);
    widget.each.text = _eachWas!;
    widget.onTyped();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final n = widget.students;
    final error = widget.bad
        ? r'Type a rate up to S$1,000 an hour, such as 60.'
        : null;
    const keyboard = TextInputType.numberWithOptions(decimal: true);
    if (n == 1) {
      return HcTextField(
        label: studentsLabel(n),
        controller: widget.each,
        enabled: widget.enabled,
        keyboardType: keyboard,
        errorText: error,
        onChanged: (_) => widget.onTyped(),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Each box says the size to a screen reader.
        ExcludeSemantics(
          child: Text(
            studentsLabel(n),
            style: HiCoachText.bodyStrong.copyWith(color: c.ink),
          ),
        ),
        const SizedBox(height: HiCoachShape.space8),
        HcSideBySide(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            HcTextField(
              label: 'Each student',
              spoken: '${studentsLabel(n)}, each student',
              controller: widget.each,
              saved: _filled,
              enabled: widget.enabled,
              keyboardType: keyboard,
              errorText: error,
              onChanged: (_) => widget.onTyped(),
            ),
            HcTextField(
              label: 'Whole class',
              spoken: '${studentsLabel(n)}, whole class',
              controller: _whole,
              // Each student's box counts for both.
              search: true,
              enabled: widget.enabled,
              keyboardType: keyboard,
              onChanged: _wholeTyped,
            ),
          ],
        ),
        ListenableBuilder(
          listenable: Listenable.merge([widget.each, _whole]),
          builder: (context, _) {
            final whole = parsePriceCents(_whole.text);
            final each = parseRateCents(widget.each.text);
            if (whole == null || each == null || each * n == whole) {
              return const SizedBox.shrink();
            }
            return Padding(
              padding: const EdgeInsets.only(top: HiCoachShape.space8),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  "${SgFormat.money(whole)} doesn't split evenly. Each student "
                  'pays ${SgFormat.money(each)}, so the class pays '
                  '${SgFormat.money(each * n)}.',
                  style: HiCoachText.label.copyWith(color: c.grey),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
