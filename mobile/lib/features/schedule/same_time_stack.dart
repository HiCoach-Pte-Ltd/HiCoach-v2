import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/models/line_names.dart';
import '../../core/widgets/focus_ring.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/whole_text.dart';
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;
import 'schedule_controller.dart' show joinNames;
import 'schedule_models.dart';

/// Requests from two or more students for the same time, as a stack of cards
/// (spec, Joshua, 11 Dec 2026; design/canvas Phone-swipe): the front card is
/// a whole request card, the others peek out behind it. A swipe, or a name
/// chip, brings the next one to the front, so the coach can compare them one
/// at a time and answer the one they want.
class SameTimeStack extends StatefulWidget {
  const SameTimeStack({
    super.key,
    required this.requests,
    required this.nameOf,
    required this.cardFor,
  });

  /// The competing requests, oldest first.
  final List<CoachRequest> requests;

  /// How a screen reader names a student: in short over the lock screen.
  final String Function(String name) nameOf;

  /// The request card for one of them.
  final Widget Function(CoachRequest request) cardFor;

  @override
  State<SameTimeStack> createState() => _SameTimeStackState();
}

class _SameTimeStackState extends State<SameTimeStack>
    with SingleTickerProviderStateMixin {
  /// How far a card moves before a swipe counts.
  static const _swipeDistance = 60.0;

  /// How fast a short flick has to be to count.
  static const _flingSpeed = 600.0;

  late final _fly = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );

  int _front = 0;

  /// The card flying off, and which way (1 right, -1 left), while [_fly] runs.
  int? _leaving;
  double _direction = 1;

  /// How far the front card has been dragged.
  double _drag = 0;

  int get _count => widget.requests.length;

  @override
  void didUpdateWidget(SameTimeStack old) {
    super.didUpdateWidget(old);
    // A request answered or withdrawn while the stack is open: stay on the
    // same student if they are still here.
    final shown = old.requests[_front].id;
    final at = widget.requests.indexWhere((r) => r.id == shown);
    _front = at >= 0 ? at : math.min(_front, _count - 1);
    if (_leaving != null && _leaving! >= _count) _leaving = null;
  }

  @override
  void dispose() {
    _fly.dispose();
    super.dispose();
  }

  /// Brings [index] to the front. The card that was there flies off in
  /// [direction] (left for the next, right for the one before), unless the
  /// phone asks for less motion: then it just changes.
  void _show(int index, {double? direction}) {
    if (index == _front) return;
    final still = MediaQuery.disableAnimationsOf(context);
    setState(() {
      _direction = direction ?? (index > _front ? -1 : 1);
      _leaving = still ? null : _front;
      _front = index;
      _drag = 0;
    });
    if (!still) _fly.forward(from: 0).whenComplete(_landed);
  }

  void _landed() {
    if (mounted) setState(() => _leaving = null);
  }

  void _dragged(DragUpdateDetails d) {
    if (_leaving != null) return;
    setState(() => _drag += d.delta.dx);
  }

  void _let(DragEndDetails d) {
    final speed = d.primaryVelocity ?? 0;
    final next = _drag < -_swipeDistance || speed < -_flingSpeed;
    final back = _drag > _swipeDistance || speed > _flingSpeed;
    if (next) {
      _show((_front + 1) % _count, direction: -1);
    } else if (back) {
      _show((_front - 1 + _count) % _count, direction: 1);
    } else {
      setState(() => _drag = 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // A first name fits a phone.
    final names = lineNames([for (final r in widget.requests) r.learnerName]);
    final behind = math.min(_count - 1, 2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space8,
      children: [
        Semantics(
          header: true,
          child: Text(
            '$_count students asked for this time',
            style: HiCoachText.bodyStrong.copyWith(color: c.ink),
          ),
        ),
        Text(
          'Swipe or pick a name to see each one. Accepting one declines the '
          'others.',
          style: HiCoachText.label.copyWith(color: c.grey),
        ),
        Row(
          spacing: HiCoachShape.space8,
          children: [
            Expanded(
              child: Wrap(
                spacing: HiCoachShape.space8,
                runSpacing: HiCoachShape.space8,
                children: [
                  for (var i = 0; i < _count; i++)
                    _NameChip(
                      key: ValueKey('stack-name-${widget.requests[i].id}'),
                      name: names[widget.requests[i].learnerName]!,
                      fullName: widget.nameOf(widget.requests[i].learnerName),
                      selected: i == _front,
                      onTap: () => _show(i),
                    ),
                ],
              ),
            ),
            Text(
              '${_front + 1} of $_count',
              style: HiCoachText.label.copyWith(color: c.grey),
            ),
          ],
        ),
        const SizedBox(height: HiCoachShape.space4),
        GestureDetector(
          onHorizontalDragUpdate: _dragged,
          onHorizontalDragEnd: _let,
          child: AnimatedBuilder(
            animation: _fly,
            builder: (context, _) => _layers(context, behind),
          ),
        ),
      ],
    );
  }

  /// The cards behind (plain, peeking out below), the front card, and the
  /// card flying off on top while it leaves.
  Widget _layers(BuildContext context, int behind) {
    final c = context.colors;
    final t = Curves.easeOut.transform(_fly.value);
    final flying = _leaving != null;
    final front = widget.cardFor(widget.requests[_front]);
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        return Padding(
          padding: EdgeInsets.only(bottom: HiCoachShape.space8 * behind),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (var k = behind; k >= 1; k--)
                Positioned.fill(
                  child: ExcludeSemantics(
                    child: Transform.translate(
                      offset: Offset(0, HiCoachShape.space8 * k),
                      child: Transform.scale(
                        scale: 1 - 0.04 * k,
                        alignment: Alignment.bottomCenter,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: c.paper,
                            borderRadius: BorderRadius.circular(
                              HiCoachShape.radiusLg,
                            ),
                            border: Border.all(color: c.line),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              // The new front card grows into place as the old one leaves.
              Transform.translate(
                offset: Offset(_drag, 0),
                child: Transform.rotate(
                  angle: _drag / width * 0.12,
                  child: Transform.scale(
                    scale: flying ? 0.96 + 0.04 * t : 1,
                    child: KeyedSubtree(
                      key: ValueKey(
                        'stack-front-${widget.requests[_front].id}',
                      ),
                      child: front,
                    ),
                  ),
                ),
              ),
              if (_leaving case final gone?)
                Positioned.fill(
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      child: Opacity(
                        opacity: 1 - t,
                        child: Transform.translate(
                          offset: Offset(_direction * 1.2 * width * t, 0),
                          child: Transform.rotate(
                            angle: _direction * 0.2 * t,
                            child: OverflowBox(
                              alignment: Alignment.topCenter,
                              maxHeight: double.infinity,
                              child: widget.cardFor(widget.requests[gone]),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// A student's name above the stack; the one in front is selected.
class _NameChip extends StatelessWidget {
  const _NameChip({
    super.key,
    required this.name,
    required this.fullName,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final String fullName;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HcTapSemantics(
      button: true,
      selected: selected,
      label: 'Show $fullName',
      excludeSemantics: true,
      onTap: onTap,
      child: HcFocusRing(
        radius: BorderRadius.circular(HiCoachShape.radiusPill),
        child: Material(
          color: selected ? c.emerald50 : c.paper,
          shape: StadiumBorder(
            side: BorderSide(color: selected ? c.emerald700 : c.line),
          ),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: HiCoachShape.space16,
                ),
                child: Center(
                  widthFactor: 1,
                  child: HcWholeWords(
                    name,
                    style: HiCoachText.label.copyWith(
                      color: selected ? c.emerald800 : c.ink,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The coach's answer on the confirm sheet.
typedef SameTimeAnswer = ({bool dontAskAgain});

/// "Accept James?" before accepting one of several requests for a time,
/// because the others are declined. Answers null for Cancel (or a tap
/// outside, or a drag down).
Future<SameTimeAnswer?> showSameTimeConfirm(
  BuildContext context,
  CoachRequest request,
) => showLessonSheet<SameTimeAnswer>(
  context,
  (_) => _SameTimeConfirm(request: request),
);

class _SameTimeConfirm extends StatefulWidget {
  const _SameTimeConfirm({required this.request});

  final CoachRequest request;

  @override
  State<_SameTimeConfirm> createState() => _SameTimeConfirmState();
}

class _SameTimeConfirmState extends State<_SameTimeConfirm> {
  bool _dontAsk = false;

  /// Told to the coach, not asked of them: HiCoach does the rest.
  String get _whatHappens {
    final others = widget.request.alsoRequestedBy;
    final also =
        '${joinNames(others)} also asked for this time. You don\'t '
        'need to do anything else: HiCoach';
    if (others.length == 1) {
      final other = firstNameOf(others.first);
      return "$also declines $other's request, tells $other the time is "
          'taken and suggests your other open times.';
    }
    return '$also declines their requests, tells them the time is taken and '
        'suggests your other open times.';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final first = firstNameOf(widget.request.learnerName);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          HiCoachShape.space20,
          HiCoachShape.space8,
          HiCoachShape.space20,
          HiCoachShape.space24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HiCoachShape.space16,
          children: [
            const SheetGrabber(),
            Semantics(
              header: true,
              child: Text(
                'Accept ${widget.request.learnerName}?',
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            Container(
              padding: const EdgeInsets.all(HiCoachShape.space12),
              decoration: BoxDecoration(
                color: c.paper2,
                borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
              ),
              child: Text(
                _whatHappens,
                style: HiCoachText.bodyText.copyWith(color: c.ink),
              ),
            ),
            DontAskAgain(
              on: _dontAsk,
              onChanged: (on) => setState(() => _dontAsk = on),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: HiCoachShape.space12,
              children: [
                FilledButton(
                  key: const ValueKey('same-time-accept'),
                  onPressed: () =>
                      Navigator.of(context)
                          .pop<SameTimeAnswer>((dontAskAgain: _dontAsk)),
                  child: Text('Accept $first'),
                ),
                OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// "Don't ask me again", on the questions before Accept and Decline in a
/// stack: one setting for both, turned back on in Settings.
class DontAskAgain extends StatelessWidget {
  const DontAskAgain({super.key, required this.on, required this.onChanged});

  final bool on;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      type: MaterialType.transparency,
      child: CheckboxListTile(
        key: const ValueKey('same-time-dont-ask'),
        value: on,
        onChanged: (on) => onChanged(on == true),
        controlAffinity: ListTileControlAffinity.leading,
        contentPadding: EdgeInsets.zero,
        activeColor: c.emerald700,
        title: Text(
          "Don't ask me again",
          style: HiCoachText.bodyStrong.copyWith(color: c.ink),
        ),
        subtitle: on
            ? Text(
                'Next time several students ask for one time, Accept and '
                'Decline answer at once. You can turn this back on in '
                'Settings.',
                style: HiCoachText.label.copyWith(color: c.grey),
              )
            : null,
      ),
    );
  }
}
