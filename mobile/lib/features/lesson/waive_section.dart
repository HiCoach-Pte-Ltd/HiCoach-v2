import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/widgets/sheet_answers.dart';
import '../../core/widgets/stepper.dart';
import '../home/home_controller.dart';
import '../schedule/schedule_controller.dart';
import 'lesson_controller.dart';
import 'lesson_details.dart';
import 'series_scope_sheet.dart';

/// "How much to give back?" for a charged cancellation or a weather report: a
/// stepper over the API's `waiver.options`, with the sentences and the button
/// of the option shown. It starts at the amount already given
/// (`current_minutes`), else at the whole amount (the last option), and works
/// out no amount, maximum or sentence of its own. [framed] draws it as the
/// Emerald 50 card of the Late-cancel-waive board, headed "Make an exception
/// for [name]"; unframed it sits in a sheet. [onFinished] is called when the
/// call ends, whether it worked or was refused.
class WaiveSection extends StatefulWidget {
  const WaiveSection({
    super.key,
    required this.lessonId,
    required this.name,
    required this.waiver,
    this.framed = true,
    this.onFinished,
  });

  final String lessonId;

  /// The person who gets the credit back, by first name.
  final String name;
  final WaiverInfo waiver;
  final bool framed;
  final VoidCallback? onFinished;

  @override
  State<WaiveSection> createState() => _WaiveSectionState();
}

class _WaiveSectionState extends State<WaiveSection> {
  late int _index = _start(widget.waiver);

  /// The call is on its way: the button is off until it lands.
  bool _sending = false;

  static int _start(WaiverInfo w) {
    final at = w.options.indexWhere((o) => o.minutes == w.currentMinutes);
    return at >= 0 ? at : w.options.length - 1;
  }

  @override
  void didUpdateWidget(WaiveSection old) {
    super.didUpdateWidget(old);
    // The lesson was read again with other options or another amount given.
    if (old.waiver != widget.waiver && _index >= widget.waiver.options.length) {
      _index = _start(widget.waiver);
    }
    if (old.waiver.currentMinutes != widget.waiver.currentMinutes) {
      _index = _start(widget.waiver);
    }
  }

  Future<void> _waive(WaiverOption option) async {
    if (_sending) return;
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context);
    final id = widget.lessonId;
    try {
      final json = await container
          .read(apiClientProvider)
          .post(
            '/api/v1/coach/lessons/$id/waiver',
            body: {'minutes': option.minutes},
          );
      final details = LessonDetails.fromJson(json);
      container.read(lessonDetailsProvider(id).notifier).replace(details);
      // The lesson's credit line changes on Schedule and Home too.
      container
        ..invalidate(scheduleProvider)
        ..invalidate(homeControllerProvider);
      _done();
    } on ApiError catch (e) {
      if (e.status == 401) return;
      _failed(messenger, container, e.message);
    } on FormatException {
      _failed(
        messenger,
        container,
        'The server sent something the app does not understand.',
      );
    }
  }

  void _done() {
    if (!mounted) return;
    setState(() => _sending = false);
    widget.onFinished?.call();
  }

  void _failed(
    ScaffoldMessengerState messenger,
    ProviderContainer container,
    String message,
  ) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    // What can be given back may have changed under the coach.
    container.invalidate(lessonDetailsProvider(widget.lessonId));
    _done();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final options = widget.waiver.options;
    if (options.isEmpty) return const SizedBox.shrink();
    final index = _index.clamp(0, options.length - 1);
    final option = options[index];
    final button = option.button;
    final given = widget.waiver.currentMinutes;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space12,
      children: [
        if (widget.framed)
          Semantics(
            header: true,
            child: Text(
              'Make an exception for ${widget.name}',
              style: HiCoachText.title2.copyWith(color: c.ink),
            ),
          ),
        Text(
          'How much to give back?',
          style: widget.framed
              ? HiCoachText.label.copyWith(color: c.grey)
              : HiCoachText.title2.copyWith(color: c.ink),
        ),
        HcStepper(
          value: option.label,
          sub: widget.waiver.ofLine,
          lessLabel: 'Give back less',
          moreLabel: 'Give back more',
          onLess: _sending || index == 0
              ? null
              : () => setState(() => _index = index - 1),
          onMore: _sending || index == options.length - 1
              ? null
              : () => setState(() => _index = index + 1),
        ),
        for (final line in option.lines)
          Text(line, style: HiCoachText.label.copyWith(color: c.ink)),
        FilledButton(
          onPressed: _sending || button == null || option.minutes == given
              ? null
              : () => _waive(option),
          // The amount already given has no button text from the API: it reads
          // as the change to it, and stays off.
          child: Text(button ?? 'Change to ${option.label}'),
        ),
      ],
    );
    if (!widget.framed) return content;
    return Container(
      padding: const EdgeInsets.all(HiCoachShape.space16),
      decoration: BoxDecoration(
        color: c.emerald50,
        border: Border.all(color: c.emerald100),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
      ),
      child: content,
    );
  }
}

/// The picker on its own, to change what was given (or to give credit back on
/// a weather report). Closes when the call ends; answers nothing: the lesson
/// is read from the lesson provider.
Future<void> showWaiveSheet(
  BuildContext context, {
  required String lessonId,
  required String name,
  required WaiverInfo waiver,
}) {
  return showLessonSheet<void>(
    context,
    (sheet) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          HiCoachShape.space20,
          HiCoachShape.space8,
          HiCoachShape.space20,
          HiCoachShape.space24,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HiCoachShape.space16,
          children: [
            const SheetGrabber(),
            WaiveSection(
              lessonId: lessonId,
              name: name,
              waiver: waiver,
              framed: false,
              onFinished: () => closeLessonSheet<void>(sheet),
            ),
            TextButton(
              onPressed: () => Navigator.of(sheet).pop(),
              child: Text(
                'Go back',
                style: HiCoachText.bodyStrong.copyWith(color: sheet.colors.ink),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
