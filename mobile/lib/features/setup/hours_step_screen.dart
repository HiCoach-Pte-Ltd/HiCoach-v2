import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../app/providers.dart';
import '../../core/auth/token_store.dart';
import '../../core/offline/keeps_unfinished.dart';
import '../../core/widgets/leave_unsaved.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/phone_back.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/refusal.dart';
import '../../core/widgets/side_by_side.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/whole_text.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/widgets/label_and_value.dart';
import '../lesson/series_scope_sheet.dart';
import '../links/link_form_widgets.dart' show LinkNotice;
import 'setup_controller.dart';
import 'setup_models.dart';
import 'setup_scaffold.dart';

/// What a day's sheet answers on its button: the day's hours, and the places
/// in the week of the other days that get the same hours.
typedef _DayChange = ({List<HoursBlock> blocks, Set<int> alsoDays});

/// Whether Weekly hours may close: with hours changed and not saved, the coach
/// is asked first.
FutureOr<bool> mayLeaveHours(BuildContext context) => mayLeaveUnsaved(
  context,
  unsaved: (container) => container.read(weeklyHoursProvider.notifier).unsaved,
  what: "The hours you changed aren't saved yet.",
  stay: 'Keep editing',
);

/// Step 5, the weekly hours (design Setup-hours): each day's times, a day
/// tapped to change them or to give its hours to other days
/// (docs/requirements.md, "The same hours on several days"), and the whole
/// week saved at once. The API checks
/// the times (on the hour or half hour, an hour or more, not overlapping) and
/// its message says what to fix.
class HoursStepScreen extends ConsumerStatefulWidget {
  const HoursStepScreen({super.key});

  @override
  ConsumerState<HoursStepScreen> createState() => _HoursStepScreenState();
}

class _HoursStepScreenState extends ConsumerState<HoursStepScreen>
    with KeepsUnfinished {
  /// The days the coach has changed, by weekday; the others are the saved
  /// week's, also when that is read again.
  final _changed = <int, List<HoursBlock>>{};
  bool _sending = false;
  String? _error;

  /// Days in [_changed] are from before the phone closed the app.
  bool _broughtBack = false;

  @override
  Provider<TokenStore> get keptIn => changedHoursStoreProvider;

  @override
  Map<String, dynamic> toKeep() => {
    // With no signal the week isn't there to compare with.
    if (!_sending &&
        (ref.read(weeklyHoursProvider).value == null ||
            ref.read(weeklyHoursProvider.notifier).unsaved))
      for (final e in _changed.entries)
        '${e.key}': [
          for (final b in e.value) [b.startMinute, b.endMinute],
        ],
  };

  @override
  void bringBack(Map<String, dynamic> kept) {
    for (final e in kept.entries) {
      _changed.putIfAbsent(
        int.parse(e.key),
        () => [
          for (final b in (e.value as List).cast<List<dynamic>>())
            HoursBlock.fromMinutes(b[0] as int, b[1] as int),
        ],
      );
    }
    _broughtBack = true;
  }

  Future<void> _editDay(List<HoursDay> days, int index) async {
    final change = await showLessonSheet<_DayChange>(
      context,
      (_) => _DaySheet(days: days, index: index),
    );
    if (change == null || !mounted) return;
    setState(() {
      for (final i in {index, ...change.alsoDays}) {
        _changed[days[i].weekday] = change.blocks;
      }
      _error = null;
    });
  }

  Future<void> _save(WeeklyHours week, List<HoursDay> days) async {
    setState(() {
      _sending = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final notifier = ref.read(weeklyHoursProvider.notifier);
    try {
      await keepUntilDone(
        context,
        weeklyHoursProvider,
        () => notifier.save(
          WeeklyHours(
            days: days,
            line: week.line,
            calendarConnected: week.calendarConnected,
          ),
          changed: _changed.keys,
        ),
      );
      if (mounted) {
        // What the API answered is the week now, also when it put the hours
        // another way: nothing is left to ask about.
        setState(() {
          _changed.clear();
          _broughtBack = false;
        });
        ref.read(weeklyHoursProvider.notifier).unsaved = false;
        setupStepSaved(context, ref, 'Weekly hours saved.');
      } else {
        messenger.showSnackBar(
          const SnackBar(content: Text('Weekly hours saved.')),
        );
      }
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      setState(() => _error = refusalMessage(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _useUsual(OtherHours other) async {
    setState(() {
      _sending = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final notifier = ref.read(weeklyHoursProvider.notifier);
    try {
      await keepUntilDone(
        context,
        weeklyHoursProvider,
        () => notifier.useUsual(other),
      );
      messenger.showSnackBar(
        SnackBar(content: Text('${other.name} has your usual hours again.')),
      );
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
    final state = ref.watch(weeklyHoursProvider);
    final week = state.value;
    final days = [
      for (final day in week?.days ?? const <HoursDay>[])
        switch (_changed[day.weekday]) {
          final blocks? => day.withBlocks(blocks),
          null => day,
        },
    ];
    final anyHours = days.any((d) => d.blocks.isNotEmpty);
    final unsaved = !_sending && week != null && !week.sameHours(days);
    ref.read(weeklyHoursProvider.notifier).unsaved = unsaved;
    // The route asks (mayLeaveHours). This stops the iPhone's edge swipe, which
    // would slide the screen away before asking.
    return PopScope(
      canPop: !unsaved,
      onPopInvokedWithResult: (didPop, _) {
        // With nothing under the page its band answers Back (HcPhoneBack).
        if (!didPop && !nothingUnder(context)) leaveSetupStep(context);
      },
      child: SetupStepScaffold(
        title: 'Weekly hours',
        line: week?.line,
        action: week == null
            ? null
            : FilledButton(
                onPressed: _sending || !anyHours
                    ? null
                    : () => _save(week, days),
                child: Text(setupSaveLabel(context)),
              ),
        children: week == null
            ? [
                SetupLoading(
                  error: state.error,
                  onRetry: () => ref.invalidate(weeklyHoursProvider),
                ),
              ]
            : [
                if (_broughtBack && unsaved) ...[
                  const LinkNotice(
                    text:
                        "The hours you changed are still here. They aren't "
                        'saved yet.',
                  ),
                  const SizedBox(height: HiCoachShape.space12),
                ],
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
                if (week.otherDates.isNotEmpty) ...[
                  const SizedBox(height: HiCoachShape.space24),
                  const HcSectionLabel('Other hours on one date'),
                  const SizedBox(height: HiCoachShape.space8),
                  HcList(
                    children: [
                      for (final other in week.otherDates)
                        _OtherRow(
                          other: other,
                          onUsual: _sending ? null : () => _useUsual(other),
                        ),
                    ],
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: HiCoachShape.space12),
                  HcRefusal(_error!),
                ],
              ],
      ),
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
    final large = HcLayout.largeTextOf(context);
    final name = Text(
      day.name,
      style: HiCoachText.bodyStrong.copyWith(color: off ? c.grey : c.ink),
    );
    return HcTapSemantics(
      button: true,
      label: '${day.name}, ${lines.join(', ')}',
      excludeSemantics: true,
      onTap: onTap,
      child: HcPressable(
        onTap: onTap,
        builder: (context, pressed) => Container(
          color: pressed ? c.emerald50 : null,
          padding: const EdgeInsets.symmetric(
            horizontal: HiCoachShape.space16,
            vertical: HiCoachShape.space12,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // With large text the day goes above its hours: beside them,
              // "7:00 am" had room for two figures a line.
              if (!large)
                SizedBox(width: 48 * HcLayout.textSizeOf(context), child: name),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (large) name,
                    for (final l in lines)
                      HcWholeWords(
                        l,
                        style: HiCoachText.bodyText.copyWith(
                          color: off ? c.grey : c.ink,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                  ],
                ),
              ),
              Icon(Symbols.chevron_right_rounded, size: 20, color: c.grey),
            ],
          ),
        ),
      ),
    );
  }
}

/// A date with its own hours, and the button that gives it the usual ones.
class _OtherRow extends StatelessWidget {
  const _OtherRow({required this.other, required this.onUsual});

  final OtherHours other;
  final VoidCallback? onUsual;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space16,
        HiCoachShape.space12,
        HiCoachShape.space8,
        HiCoachShape.space4,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            other.name,
            style: HiCoachText.bodyStrong.copyWith(color: c.ink),
          ),
          Text(other.hours, style: HiCoachText.bodyText.copyWith(color: c.ink)),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: onUsual,
              child: Text(
                'Use usual hours',
                semanticsLabel: 'Use usual hours on ${other.name}',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Every half hour of the day, as minutes after midnight (24:00 included, for
/// an end time).
final _halfHours = [for (var m = 0; m <= 24 * 60; m += 30) m];

/// One day's times: change a start or end, add a stretch, or make it a day
/// off, and tick the other days that get the same. Answers the new blocks and
/// the days ticked, or null when closed without its button.
class _DaySheet extends StatefulWidget {
  const _DaySheet({required this.days, required this.index});

  /// The whole week, Monday first.
  final List<HoursDay> days;

  /// Which of [days] this sheet is for.
  final int index;

  HoursDay get day => days[index];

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

  /// The other days, as places in the week, that get this day's hours.
  final _also = <int>{};

  Iterable<int> get _others => [
    for (var i = 0; i < widget.days.length; i++)
      if (i != widget.index) i,
  ];

  /// Whether the other days are offered: a day off isn't, while every other
  /// day is off already (a new coach's first day).
  bool get _canCopy =>
      _blocks.isNotEmpty ||
      _also.isNotEmpty ||
      _others.any((i) => widget.days[i].blocks.isNotEmpty);

  bool get _everyDay => _also.length == widget.days.length - 1;

  String get _doneLabel {
    if (_also.isEmpty) return 'Done';
    if (_everyDay) return 'Set for every day';
    final more = _also.length == 1 ? '1 more day' : '${_also.length} more days';
    return 'Set for ${widget.day.name} and $more';
  }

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
      // Scrolls, so a day with many stretches still reaches its button on a
      // short screen.
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          HiCoachShape.space20,
          HiCoachShape.space12,
          HiCoachShape.space20,
          HiCoachShape.space16,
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
                      child: HcSideBySide(
                        spacing: HiCoachShape.space8,
                        children: [
                          _TimePick(
                            label: 'From',
                            value: b.start,
                            times: _halfHours.where((m) => m + 60 <= 24 * 60),
                            // A stretch is an hour or more: To moves along.
                            onChanged: (m) => setState(() {
                              b.start = m;
                              b.end = math.max(b.end, m + 60);
                            }),
                          ),
                          _TimePick(
                            label: 'To',
                            value: b.end,
                            times: _halfHours.where((m) => m >= b.start + 60),
                            onChanged: (m) => setState(() => b.end = m),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove these hours',
                      onPressed: () => setState(() => _blocks.remove(b)),
                      icon: Icon(
                        Symbols.close_rounded,
                        color: c.grey,
                        // Which, where a day has two.
                        semanticLabel:
                            '${hoursLabel(b.start)} – ${hoursLabel(b.end)}',
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: HiCoachShape.space8),
            HcSideBySide(
              spacing: HiCoachShape.space8,
              children: [
                OutlinedButton.icon(
                  onPressed: _blocks.length >= 6 ? null : _add,
                  icon: const Icon(Symbols.add_rounded, size: 18),
                  label: const Text('Add hours'),
                ),
                if (_blocks.isNotEmpty)
                  OutlinedButton(
                    onPressed: () => setState(_blocks.clear),
                    child: const Text('Day off'),
                  ),
              ],
            ),
            if (_canCopy) ...[
              const SizedBox(height: HiCoachShape.space12),
              HcLabelAndValue(
                oneStop: false,
                gap: 0,
                label: Semantics(
                  header: true,
                  child: Text(
                    _blocks.isEmpty ? 'Also a day off on' : 'Same hours on',
                    style: HiCoachText.label.copyWith(
                      color: c.grey,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                value: TextButton(
                  key: const ValueKey('hours-also-all'),
                  onPressed: () => setState(() {
                    final all = _everyDay;
                    _also.clear();
                    if (!all) _also.addAll(_others);
                  }),
                  child: Text(_everyDay ? 'Clear' : 'Every day'),
                ),
              ),
              LayoutBuilder(
                builder: (context, box) {
                  final others = _others.toList();
                  // One size for every day, as wide as a picked "Wed" needs.
                  final scaler = scalerToFit(
                    context,
                    others.map((i) => widget.days[i].name),
                    drawnStyle(
                      context,
                      DefaultTextStyle.of(context).style
                          .merge(HiCoachText.label)
                          .copyWith(fontWeight: FontWeight.w700),
                    ),
                    (box.maxWidth - 6 * (others.length - 1)) / others.length -
                        2,
                  );
                  return Row(
                    spacing: 6,
                    children: [
                      for (final i in others)
                        Expanded(
                          child: _DayPick(
                            key: ValueKey(
                              'hours-also-${widget.days[i].weekday}',
                            ),
                            name: widget.days[i].name,
                            scaler: scaler,
                            picked: _also.contains(i),
                            onTap: () => setState(() {
                              if (!_also.remove(i)) _also.add(i);
                            }),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
            const SizedBox(height: HiCoachShape.space16),
            FilledButton(
              onPressed: () => Navigator.of(context).pop<_DayChange>((
                blocks: [
                  for (final b in _blocks)
                    HoursBlock.fromMinutes(b.start, b.end),
                ],
                alsoDays: {..._also},
              )),
              child: Text(_doneLabel),
            ),
          ],
        ),
      ),
    );
  }
}

/// One other day to tick in a day's sheet. Ticked shows a check as well as
/// Emerald, so the state is never colour alone.
class _DayPick extends StatelessWidget {
  const _DayPick({
    super.key,
    required this.name,
    required this.scaler,
    required this.picked,
    required this.onTap,
  });

  /// "Tue".
  final String name;

  /// The size it shares with the other days.
  final TextScaler scaler;
  final bool picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HcTapSemantics(
      button: true,
      selected: picked,
      label: name,
      excludeSemantics: true,
      onTap: onTap,
      child: HcPressable(
        onTap: onTap,
        builder: (context, pressed) => Container(
          height: math.max(52, 52 * HcLayout.textSizeOf(context)),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: picked || pressed ? c.emerald50 : c.paper,
            border: Border.all(
              color: picked || pressed ? c.emerald600 : c.grey,
            ),
            borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (picked)
                Icon(Symbols.check_rounded, size: 16, color: c.emerald800),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  name,
                  textScaler: scaler,
                  maxLines: 1,
                  style: HiCoachText.label.copyWith(
                    color: picked ? c.emerald800 : c.ink,
                    fontWeight: picked ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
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
            // Drawn smaller at large text rather than "10:0 / 0 pm".
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(m == 24 * 60 ? 'Midnight' : hoursLabel(m)),
            ),
          ),
      ],
      onChanged: (m) {
        if (m != null) onChanged(m);
      },
    );
  }
}
