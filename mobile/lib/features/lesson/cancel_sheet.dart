import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/format/sg_format.dart';
import '../../core/widgets/eyebrow.dart';
import '../../core/widgets/radio_row.dart';
import '../home/home_controller.dart';
import '../schedule/schedule_controller.dart';
import 'cancellation_preview.dart';
import 'lesson_controller.dart';
import 'lesson_details.dart';
import 'series_scope_sheet.dart';

/// The reasons the API takes today: its `reason` code and the words shown.
const _reasons = [
  ('weather', 'Weather'),
  ('student_asked', 'The student asked'),
  ('other', 'Other'),
];

/// "Why are you cancelling?" (design/canvas/project/Cancel-reason-sheet): the
/// reasons, what each would do in the API's own lines, then "Cancel lesson"
/// (destructive) and "Keep the lesson". [scope] is `thisLesson` or `allLater`.
/// [reason] (`weather`, `student_asked` or `other`) chooses one to start with
/// (Other when null). Answers the lesson as it now stands once cancelled
/// (already shown on the lesson screen, with Schedule and Home read again), or
/// null when the coach keeps it.
Future<LessonDetails?> showCancelSheet(
  BuildContext context,
  LessonDetails details,
  SeriesScope scope, {
  String? reason,
}) {
  assert(
    scope != SeriesScope.until,
    'a lesson is cancelled whole or from here',
  );
  return showLessonSheet<LessonDetails>(
    context,
    (_) => _CancelSheet(details: details, scope: scope, reason: reason),
  );
}

class _CancelSheet extends ConsumerStatefulWidget {
  const _CancelSheet({
    required this.details,
    required this.scope,
    required this.reason,
  });

  final LessonDetails details;
  final SeriesScope scope;
  final String? reason;

  @override
  ConsumerState<_CancelSheet> createState() => _CancelSheetState();
}

class _CancelSheetState extends ConsumerState<_CancelSheet> {
  late String _reason = widget.reason ?? 'other';

  /// The call is on its way: every button is off until it lands.
  bool _sending = false;

  String get _id => widget.details.card.id;

  CancellationPreviewKey get _key =>
      (id: _id, reason: _reason, scope: widget.scope.wire);

  Future<void> _cancel() async {
    if (_sending) return;
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final container = ProviderScope.containerOf(context);
    try {
      final json = await container
          .read(apiClientProvider)
          .post(
            '/api/v1/coach/lessons/$_id/cancellation',
            body: {'reason': _reason, 'scope': widget.scope.wire},
          );
      final details = LessonDetails.fromJson(json);
      container.read(lessonDetailsProvider(_id).notifier).replace(details);
      // The lesson leaves Schedule and Home.
      container
        ..invalidate(scheduleProvider)
        ..invalidate(homeControllerProvider);
      navigator.pop(details);
    } on ApiError catch (e) {
      if (e.status == 401) return;
      _failed(messenger, navigator, container, e.message);
    } on FormatException {
      _failed(
        messenger,
        navigator,
        container,
        'The server sent something the app does not understand.',
      );
    }
  }

  /// Says what went wrong and reads the lesson again: it may already be
  /// cancelled or have started. The sheet's question is stale, so it closes.
  void _failed(
    ScaffoldMessengerState messenger,
    NavigatorState navigator,
    ProviderContainer container,
    String message,
  ) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    container.invalidate(lessonDetailsProvider(_id));
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final card = widget.details.card;
    final start = SgFormat.toSingapore(card.startsAt);
    final preview = ref.watch(cancellationPreviewProvider(_key));
    final ready = preview.hasValue && !preview.isLoading;
    return SafeArea(
      child: Padding(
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
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: HiCoachShape.space16,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        'Why are you cancelling?',
                        style: HiCoachText.title2.copyWith(color: c.ink),
                      ),
                    ),
                    Text(
                      '${card.learnerName} · ${SgFormat.day(start)}, '
                      '${SgFormat.time(start)}',
                      style: HiCoachText.bodyText.copyWith(color: c.grey),
                    ),
                    HcRadioList(
                      label: 'Reason',
                      children: [
                        for (final (code, label) in _reasons)
                          HcRadioRow(
                            label: label,
                            selected: _reason == code,
                            onTap: _sending
                                ? null
                                : () => setState(() => _reason = code),
                          ),
                      ],
                    ),
                    _WhatHappens(
                      preview: preview,
                      onRetry: () =>
                          ref.invalidate(cancellationPreviewProvider(_key)),
                    ),
                  ],
                ),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: HiCoachShape.space4,
              children: [
                // The outcome is shown above the button before it is tapped.
                OutlinedButton(
                  onPressed: ready && !_sending ? _cancel : null,
                  style: OutlinedButton.styleFrom(
                    backgroundColor: c.paper,
                    foregroundColor: c.danger,
                    disabledForegroundColor: c.grey,
                    disabledBackgroundColor: c.paper2,
                    side: BorderSide(
                      color: ready && !_sending ? c.danger : c.line,
                      width: 1.5,
                    ),
                  ),
                  child: const Text('Cancel lesson'),
                ),
                TextButton(
                  onPressed: _sending
                      ? null
                      : () => Navigator.of(context).pop(),
                  child: const Text('Keep the lesson'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The "What happens" box: the API's lines for the reason chosen.
class _WhatHappens extends StatelessWidget {
  const _WhatHappens({required this.preview, required this.onRetry});

  final AsyncValue<CancellationPreview> preview;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lines = preview.value?.outcome;
    final Widget body;
    if (preview.isLoading || (lines == null && !preview.hasError)) {
      body = Center(
        child: SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2, color: c.emerald500),
        ),
      );
    } else if (lines == null) {
      final error = preview.error;
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            error is ApiError ? error.message : "Couldn't load what happens.",
            style: HiCoachText.label.copyWith(color: c.ink),
          ),
          TextButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: HiCoachShape.space8,
        children: [
          for (final line in lines)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: HiCoachShape.space8,
              children: [
                ExcludeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(Icons.chevron_right, size: 18, color: c.grey),
                  ),
                ),
                Expanded(
                  child: Text(
                    line,
                    style: HiCoachText.label.copyWith(color: c.ink),
                  ),
                ),
              ],
            ),
        ],
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: HiCoachShape.space16,
        vertical: HiCoachShape.space12,
      ),
      decoration: BoxDecoration(
        color: c.paper2,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: HiCoachShape.space8,
        children: [const HcEyebrow('What happens'), body],
      ),
    );
  }
}
