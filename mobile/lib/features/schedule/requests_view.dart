import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/format/sg_format.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/empty_state_card.dart';
import '../../core/widgets/lesson_card.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/status_chip.dart';
import 'schedule_models.dart';

/// Everything waiting for the coach's answer
/// (design/canvas/project/Requests.dc.html). Accept and Decline are drawn but
/// do nothing until the journeys slice.
class RequestsView extends StatelessWidget {
  const RequestsView({super.key, required this.requests});

  final List<CoachRequest> requests;

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        0,
        HiCoachShape.space20,
        HiCoachShape.space16,
      ),
      children: [
        if (requests.isEmpty)
          HcEmptyStateCard(
            icon: Icons.inbox_outlined,
            title: 'All caught up',
            text: 'Share your booking page so students can ask for times.',
            actionLabel: 'Share your booking page',
            onAction: () => context.go(Routes.inviteFrom(1)),
          )
        else
          for (var i = 0; i < requests.length; i++) ...[
            if (i > 0) const SizedBox(height: HiCoachShape.space12),
            _RequestCard(request: requests[i]),
          ],
      ],
    );
  }
}

String _firstName(String name) => name.trim().split(RegExp(r'\s+')).first;

/// "A", "A and B", "A, B and C".
String _names(List<String> names) => names.length == 1
    ? names.first
    : '${names.take(names.length - 1).join(', ')} and ${names.last}';

class _RequestCard extends StatelessWidget {
  const _RequestCard({required this.request});

  final CoachRequest request;

  String get _ariaKind => switch (request.kind) {
    CoachRequestKind.booking => 'Booking request',
    CoachRequestKind.series => 'Series request',
    CoachRequestKind.reschedule => 'Reschedule request',
  };

  /// "Priya Lim also asked for this time. If you accept James, Priya is told
  /// and shown your other open times."
  String get _sameTime {
    final others = request.alsoRequestedBy;
    final first = _firstName(request.lesson.learnerName);
    final told = others.length == 1
        ? '${_firstName(others.first)} is'
        : 'they are';
    return '${_names(others)} also asked for this time. If you accept '
        '$first, $told told and shown your other open times.';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lesson = request.lesson;
    final start = SgFormat.toSingapore(lesson.startsAt);
    final length = SgFormat.length(lesson.duration);
    final place = lesson.locationName;
    final note = request.studentNote;
    final series = request.series;
    final reschedule = lesson.reschedule;
    // A series request has no lesson yet (its card carries the series id), so
    // only a booking or a reschedule request opens a lesson.
    return HcPressable(
      onTap: request.kind == CoachRequestKind.series
          ? null
          : () => context.push(Routes.lesson(lesson.id)),
      builder: (context, pressed) => Semantics(
        container: true,
        label: '$_ariaKind from ${lesson.learnerName}',
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(
            horizontal: HiCoachShape.space16,
            vertical: 14,
          ),
          decoration: BoxDecoration(
            color: pressed ? c.emerald50 : c.paper,
            border: Border.all(color: pressed ? c.emerald600 : c.line),
            borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: HiCoachShape.space8,
            children: [
              Row(
                children: [
                  HcAvatar(
                    name: lesson.learnerName,
                    photoUrl: request.learnerPhotoUrl,
                  ),
                  const SizedBox(width: HiCoachShape.space12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            lesson.learnerName,
                            style: HiCoachText.bodyStrong.copyWith(
                              color: c.ink,
                            ),
                          ),
                        ),
                        HcStatusChip.forLesson(lesson),
                      ],
                    ),
                  ),
                ],
              ),
              if (series != null)
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: HiCoachShape.space8,
                  children: [
                    HcSeriesMark(weekday: series.weekday),
                    Text(
                      '${SgFormat.time(start)} · $length, from '
                      '${SgFormat.day(start)}',
                      style: HiCoachText.label.copyWith(color: c.ink),
                    ),
                  ],
                )
              else if (reschedule == null)
                _Line(
                  icon: Icons.event_outlined,
                  text:
                      '${SgFormat.day(start)}, ${SgFormat.time(start)} · '
                      '$length',
                ),
              if (place != null) _Line(icon: Icons.place_outlined, text: place),
              if (reschedule != null) ...[
                _Times(
                  booked: '${SgFormat.day(start)}, ${SgFormat.time(start)}',
                  fresh: () {
                    final next = SgFormat.toSingapore(reschedule.newStartsAt);
                    final len = SgFormat.length(
                      reschedule.newEndsAt.difference(reschedule.newStartsAt),
                    );
                    return '${SgFormat.day(next)}, ${SgFormat.time(next)} · '
                        '$len';
                  }(),
                ),
                Text(
                  'The ${SgFormat.time(start)} lesson stands unless you accept.',
                  style: HiCoachText.caption.copyWith(color: c.grey),
                ),
              ],
              if (note != null && note.isNotEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: HiCoachShape.space12,
                    vertical: HiCoachShape.space8,
                  ),
                  decoration: BoxDecoration(
                    color: c.paper2,
                    borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(
                        "${_firstName(lesson.learnerName)}'s note",
                        style: HiCoachText.caption.copyWith(color: c.grey),
                      ),
                      Text(
                        note,
                        style: HiCoachText.label.copyWith(color: c.ink),
                      ),
                    ],
                  ),
                ),
              if (request.alsoRequestedBy.isNotEmpty)
                Text(
                  _sameTime,
                  style: HiCoachText.caption.copyWith(color: c.grey),
                ),
              const SizedBox(height: HiCoachShape.space4),
              Row(
                spacing: HiCoachShape.space8,
                children: [
                  Expanded(
                    flex: 10,
                    child: const _SoonButton(label: 'Decline', accept: false),
                  ),
                  Expanded(
                    flex: 16,
                    child: _SoonButton(
                      label: series == null
                          ? 'Accept'
                          : 'Accept ${SgFormat.everyWeekday(series.weekday).replaceFirst('Every', 'every')}',
                      accept: true,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 16, color: c.grey),
        ),
        const SizedBox(width: HiCoachShape.space8),
        Expanded(
          child: Text(text, style: HiCoachText.label.copyWith(color: c.ink)),
        ),
      ],
    );
  }
}

/// "Booked" (struck through) and "New time".
class _Times extends StatelessWidget {
  const _Times({required this.booked, required this.fresh});

  final String booked;
  final String fresh;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final caption = HiCoachText.caption.copyWith(color: c.grey);
    return Table(
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      defaultColumnWidth: const IntrinsicColumnWidth(),
      columnWidths: const {1: FlexColumnWidth()},
      children: [
        TableRow(
          children: [
            Padding(
              padding: const EdgeInsets.only(right: HiCoachShape.space12),
              child: Text('Booked', style: caption),
            ),
            Text(
              booked,
              style: HiCoachText.label.copyWith(
                color: c.grey,
                decoration: TextDecoration.lineThrough,
              ),
            ),
          ],
        ),
        TableRow(
          children: [
            Padding(
              padding: const EdgeInsets.only(right: HiCoachShape.space12),
              child: Text('New time', style: caption),
            ),
            Text(
              fresh,
              style: HiCoachText.label.copyWith(
                color: c.ink,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Accept or Decline, drawn but off: screen readers hear "Coming soon".
class _SoonButton extends StatelessWidget {
  const _SoonButton({required this.label, required this.accept});

  final String label;
  final bool accept;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Absorbs the tap: a button that is off does nothing, and must not pass
    // the tap on to the card behind it (which opens the lesson).
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      child: Semantics(
        button: true,
        enabled: false,
        label: '$label, Coming soon',
        excludeSemantics: true,
        child: OutlinedButton(
          onPressed: null,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(
              horizontal: HiCoachShape.space12,
              vertical: HiCoachShape.space12,
            ),
            side: BorderSide(color: accept ? c.emerald700 : c.line),
            disabledForegroundColor: accept ? c.emerald800 : c.grey,
          ),
          child: Text(label, textAlign: TextAlign.center),
        ),
      ),
    );
  }
}
