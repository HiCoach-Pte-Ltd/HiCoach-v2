import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_theme.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/price_advice.dart';
import 'group_class_models.dart';

/// One hourly rate box for each class size in [sizes], for a group class and
/// for the usual rates in Settings. The box the coach is in, or was in last,
/// says what they receive.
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
    spacing: HiCoachShape.space12,
    children: [
      for (final n in widget.sizes)
        // Hears the box inside it take the keyboard: that row shows what the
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
              HcTextField(
                label: studentsLabel(n),
                controller: widget.controllerFor(n),
                enabled: widget.enabled,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                errorText: widget.badSizes.contains(n)
                    ? r'Type a rate up to S$1,000 an hour, such as 60.'
                    : null,
                onChanged: (_) => widget.onTyped(n),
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
