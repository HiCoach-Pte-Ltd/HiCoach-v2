import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/widgets/milestone_row.dart';
import '../lesson/series_scope_sheet.dart';
import 'setup_controller.dart';
import 'setup_models.dart';
import 'setup_scaffold.dart';

/// Step 5, the weekly hours (design Setup-hours): each day's times, a day
/// tapped to change them, and the whole week saved at once. The API checks
/// the times (on the hour or half hour, an hour or more, not overlapping) and
/// its message says what to fix.
class HoursStepScreen extends ConsumerStatefulWidget {
  const HoursStepScreen({super.key});

  @override
  ConsumerState<HoursStepScreen> createState() => _HoursStepScreenState();
}

class _HoursStepScreenState extends ConsumerState<HoursStepScreen> {
  /// The week as the coach is changing it; null until they change a day.
  List<HoursDay>? _days;
  bool _sending = false;
  String? _error;

  Future<void> _editDay(List<HoursDay> days, int index) async {
    final blocks = await showLessonSheet<List<HoursBlock>>(
      context,
      (_) => _DaySheet(day: days[index]),
    );
    if (blocks == null || !mounted) return;
    setState(() {
      _days = [
        for (var i = 0; i < days.length; i++)
          i == index ? days[i].withBlocks(blocks) : days[i],
      ];
      _error = null;
    });
  }

  Future<void> _save(WeeklyHours week, List<HoursDay> days) async {
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await ref
          .read(weeklyHoursProvider.notifier)
          .save(
            WeeklyHours(
              days: days,
              line: week.line,
              calendarConnected: week.calendarConnected,
            ),
          );
      if (mounted) setupStepSaved(context, ref, 'Weekly hours saved');
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on FormatException {
      if (mounted) {
        setState(
          () =>
              _error = 'The server sent something the app does not understand.',
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = ref.watch(weeklyHoursProvider);
    final week = state.value;
    final days = _days ?? week?.days;
    final anyHours = days?.any((d) => d.blocks.isNotEmpty) ?? false;
    return SetupStepScaffold(
      stepNumber: 5,
      title: 'Weekly hours',
      line: week?.line,
      action: week == null || days == null
          ? null
          : FilledButton(
              onPressed: _sending || !anyHours ? null : () => _save(week, days),
              child: const Text('Save and continue'),
            ),
      children: days == null
          ? [
              SetupLoading(
                error: state.error,
                onRetry: () => ref.invalidate(weeklyHoursProvider),
              ),
            ]
          : [
              HcList(
                children: [
                  for (var i = 0; i < days.length; i++)
                    _DayRow(
                      day: days[i],
                      onTap: _sending ? null : () => _editDay(days, i),
                    ),
                ],
              ),
              if (!anyHours) ...[
                const SizedBox(height: HiCoachShape.space12),
                Text(
                  'Add hours to at least one day so students can book you.',
                  style: HiCoachText.label.copyWith(color: c.grey),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: HiCoachShape.space12),
                Text(
                  _error!,
                  style: HiCoachText.label.copyWith(color: c.danger),
                ),
              ],
            ],
    );
  }
}

class _DayRow extends StatelessWidget {
  const _DayRow({required this.day, required this.onTap});

  final HoursDay day;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final off = day.blocks.isEmpty;
    final lines = off
        ? [day.line ?? 'Day off']
        : [for (final b in day.blocks) b.label];
    return Semantics(
      button: true,
      label: '${day.name}, ${lines.join(', ')}',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: HiCoachShape.space16,
            vertical: HiCoachShape.space12,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 48,
                child: Text(
                  day.name,
                  style: HiCoachText.bodyStrong.copyWith(
                    color: off ? c.grey : c.ink,
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final l in lines)
                      Text(
                        l,
                        style: HiCoachText.bodyText.copyWith(
                          color: off ? c.grey : c.ink,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, size: 20, color: c.grey),
            ],
          ),
        ),
      ),
    );
  }
}

/// Every half hour of the day, as minutes after midnight (24:00 included, for
/// an end time).
final _halfHours = [for (var m = 0; m <= 24 * 60; m += 30) m];

/// One day's times: change a start or end, add a stretch, or make it a day
/// off. Answers the new blocks, or null when closed without "Done".
class _DaySheet extends StatefulWidget {
  const _DaySheet({required this.day});

  final HoursDay day;

  @override
  State<_DaySheet> createState() => _DaySheetState();
}

/// One stretch being changed; its identity keys its row, so removing one
/// doesn't hand its pickers to the next.
class _Stretch {
  _Stretch(this.start, this.end);

  int start;
  int end;
}

class _DaySheetState extends State<_DaySheet> {
  late final _blocks = [
    for (final b in widget.day.blocks) _Stretch(b.startMinute, b.endMinute),
  ];

  void _add() {
    // After the last stretch when there is room, else the morning.
    final last = _blocks.isEmpty ? null : _blocks.last.end;
    final start = last != null && last + 60 <= 24 * 60 ? last : 9 * 60;
    final end = (start + 3 * 60).clamp(start + 60, 24 * 60);
    setState(() => _blocks.add(_Stretch(start, end)));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          HiCoachShape.space20,
          HiCoachShape.space12,
          HiCoachShape.space20,
          HiCoachShape.space16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetGrabber(),
            Semantics(
              header: true,
              child: Text(
                widget.day.name,
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            const SizedBox(height: HiCoachShape.space12),
            if (_blocks.isEmpty)
              Text(
                'Day off',
                style: HiCoachText.bodyText.copyWith(color: c.grey),
              ),
            for (final b in _blocks)
              Padding(
                key: ObjectKey(b),
                padding: const EdgeInsets.only(bottom: HiCoachShape.space8),
                child: Row(
                  spacing: HiCoachShape.space8,
                  children: [
                    Expanded(
                      child: _TimePick(
                        label: 'From',
                        value: b.start,
                        times: _halfHours.where((m) => m < 24 * 60),
                        onChanged: (m) => setState(() => b.start = m),
                      ),
                    ),
                    Expanded(
                      child: _TimePick(
                        label: 'To',
                        value: b.end,
                        times: _halfHours.where((m) => m > 0),
                        onChanged: (m) => setState(() => b.end = m),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove these hours',
                      onPressed: () => setState(() => _blocks.remove(b)),
                      icon: Icon(Icons.close, color: c.grey),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: HiCoachShape.space8),
            Row(
              spacing: HiCoachShape.space8,
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _blocks.length >= 6 ? null : _add,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add hours'),
                  ),
                ),
                if (_blocks.isNotEmpty)
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => setState(_blocks.clear),
                      child: const Text('Day off'),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: HiCoachShape.space16),
            FilledButton(
              onPressed: () => Navigator.of(context).pop([
                for (final b in _blocks) HoursBlock.fromMinutes(b.start, b.end),
              ]),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }
}

class _TimePick extends StatelessWidget {
  const _TimePick({
    required this.label,
    required this.value,
    required this.times,
    required this.onChanged,
  });

  final String label;
  final int value;
  final Iterable<int> times;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final options = times.toList();
    // A saved time that isn't on the half hour still shows.
    if (!options.contains(value)) options.add(value);
    return DropdownButtonFormField<int>(
      initialValue: value,
      decoration: InputDecoration(labelText: label),
      isExpanded: true,
      items: [
        for (final m in options)
          DropdownMenuItem(
            value: m,
            child: Text(m == 24 * 60 ? 'Midnight' : hoursLabel(m)),
          ),
      ],
      onChanged: (m) {
        if (m != null) onChanged(m);
      },
    );
  }
}
