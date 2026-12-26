import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/page_band.dart';
import '../../core/widgets/refusal.dart';
import '../../core/widgets/told.dart';
import '../../core/widgets/waiting.dart';
import '../links/class_rate_boxes.dart';
import '../links/group_class_models.dart';
import '../links/link_form_widgets.dart';
import '../links/link_models.dart';
import '../setup/setup_controller.dart';
import '../setup/setup_models.dart';
import 'rates_screen.dart' show SettingsPage;

/// The coach's usual group class rates for one of their sports (spec, "Group
/// classes", "Where they are set"): the most students they take, and what
/// each pays an hour by how many are in the class. A new class starts with
/// them. One student pays the sport's hourly rate, so that isn't typed here.
class ClassRatesScreen extends ConsumerStatefulWidget {
  const ClassRatesScreen({super.key, required this.sportId});

  /// The coach's sport.
  final String sportId;

  @override
  ConsumerState<ClassRatesScreen> createState() => _ClassRatesScreenState();
}

class _ClassRatesScreenState extends ConsumerState<ClassRatesScreen> {
  /// One rate box for each class size the coach has looked at.
  final _rates = <int, TextEditingController>{};

  /// The rates the boxes were filled with, null until they are.
  Map<int, int>? _shown;
  int _most = minClassSize;
  Set<int> _badRates = const {};
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    for (final c in _rates.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _rate(int students) =>
      _rates.putIfAbsent(students, TextEditingController.new);

  void _fill(CoachSport sport) {
    if (_shown != null) return;
    _shown = sport.classRates;
    for (final e in sport.classRates.entries) {
      _rate(e.key).text = rateBoxText(e.value);
      if (e.key > _most) _most = e.key;
    }
  }

  Iterable<int> get _sizes => [for (var n = minClassSize; n <= _most; n++) n];

  Future<void> _save() async {
    final rates = {for (final n in _sizes) n: parseRateCents(_rate(n).text)};
    final bad = {
      for (final e in rates.entries)
        if (e.value == null) e.key,
    };
    setState(() {
      _badRates = bad;
      _error = bad.isEmpty ? null : 'Type a rate for every class size.';
    });
    if (bad.isEmpty) {
      final shown = _shown!;
      await _send(
        {for (final e in rates.entries) e.key: e.value!},
        changed: [
          for (final n in {...shown.keys, ...rates.keys})
            if (rates[n] != shown[n]) n,
        ],
      );
    }
  }

  Future<void> _remove() async {
    final sure = await showHcDialog<bool>(
      context,
      (context) => AlertDialog(
        scrollable: true,
        title: const HcDialogWords('Remove these rates?'),
        content: const HcDialogWords(
          "New classes will start with your last class's rates instead. "
          "Classes you've already made keep theirs.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep them'),
          ),
          const HcDangerAnswer('Remove'),
        ],
      ),
    );
    if (sure == true && mounted) await _send(const {});
  }

  Future<void> _send(Map<int, int> rates, {List<int>? changed}) async {
    setState(() {
      _sending = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(sportsProvider.notifier)
          .setClassRates(widget.sportId, rates, changed: changed);
      if (!mounted || !stillOpen(this)) return;
      leaveSaved(context, Routes.settingsRates);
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
    final sports = ref.watch(sportsProvider);
    final sport = sports.value?.sports
        .where((s) => s.id == widget.sportId)
        .firstOrNull;
    if (sport == null) {
      return SettingsPage(
        title: 'Group class rates',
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
    _fill(sport);
    final error = _error;
    return SettingsPage(
      title: 'Group class rates for ${sport.name}',
      line:
          'New classes start with these. You can change them for one class '
          "when you make it, and classes you've already made keep theirs.",
      action: FilledButton(
        onPressed: _sending ? null : _save,
        child: const Text('Save rates'),
      ),
      children: [
        LinkDropdown<int>(
          key: const ValueKey('class-rates-most'),
          label: 'Most students',
          value: _most,
          items: {for (var n = minClassSize; n <= maxClassSize; n++) n: '$n'},
          onChanged: (v) => setState(() => _most = v),
        ),
        const SizedBox(height: HiCoachShape.space20),
        Text(
          r'What each student pays an hour (S$), by how many are in the class '
          'when it starts.',
          style: HiCoachText.label.copyWith(color: c.grey),
        ),
        if (sport.rateLabel != null) ...[
          const SizedBox(height: HiCoachShape.space4),
          Text(
            'One student on their own pays your hourly rate, '
            '${sport.rateLabel}.',
            style: HiCoachText.label.copyWith(color: c.grey),
          ),
        ],
        const SizedBox(height: HiCoachShape.space12),
        ClassRateBoxes(
          sizes: _sizes,
          controllerFor: _rate,
          badSizes: _badRates,
          enabled: !_sending,
          onTyped: (n) {
            if (_badRates.contains(n)) {
              setState(() => _badRates = {..._badRates}..remove(n));
            }
          },
        ),
        if (error != null) ...[
          const SizedBox(height: HiCoachShape.space12),
          HcRefusal(error),
        ],
        if (sport.classRates.isNotEmpty) ...[
          const SizedBox(height: HiCoachShape.space16),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: _sending ? null : _remove,
              child: const Text('Remove these rates'),
            ),
          ),
        ],
      ],
    );
  }
}
