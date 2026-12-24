import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/format/sg_format.dart';
import '../../core/models/short_name.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/radio_row.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/why_picker.dart';
import '../home/home_controller.dart';
import '../schedule/schedule_controller.dart';
import '../students/students_controller.dart';
import 'cancellation_preview.dart';
import 'lesson_controller.dart';
import 'lesson_details.dart';
import 'series_scope_sheet.dart';

/// The words shown for each `reason` code the API can offer. `other` is the
/// coach's own cancellation (Joshua, 9 Dec 2026).
const _reasonLabels = {
  'weather': 'Weather',
  'student_asked': 'The student asked to cancel',
  'other': "I'm not able to make it",
};

/// Why, optional, for the two reasons that take it: the API's `detail` codes
/// and their words, in the sheet's order.
const _detailLabels = {
  'student_asked': {
    'cant_make_it': "Can't make it anymore",
    'family_emergency': 'Family emergency',
    'unwell': 'Feeling unwell',
  },
  'other': {
    'unwell': 'Sick',
    'family_emergency': 'Family emergency',
    'cant_make_it': 'No longer able to make it',
  },
};

/// "Why are you cancelling?" (design/canvas/project/Cancel-reason-sheet): the
/// reasons the API offers for this lesson and [scope] (`details.cancel`:
/// Weather only for one lesson, from 2 hours before it starts), what each
/// would do in the API's own lines, then "Cancel lesson" (destructive) and
/// "Keep the lesson" ("Cancel weekly lesson" and "Keep the weekly lesson" for
/// this and all future lessons). The student asked, and the coach not able to make it,
/// offer an optional why ("Feeling unwell", "Sick"...), which the student and
/// HiCoach see. A lesson link the student has not accepted has no reasons: the
/// sheet asks "Cancel this lesson link?" and takes it back. [scope] is
/// `thisLesson` or `allLater`. [reason] chooses one to start with when it is
/// offered (else Other). Answers the lesson as it now stands once cancelled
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
  /// A lesson link the student has not accepted: no reason to pick.
  late final bool _withdraw = widget.details.cancel?.withdraw ?? false;

  /// This and all future lessons: the weekly lesson itself stops.
  bool get _weekly => widget.scope == SeriesScope.allLater;

  /// The reasons offered, in the API's order. A lesson read before the API
  /// said which (no `cancel`) is offered them all; the API still checks.
  late final List<String> _offered = [
    if (!_withdraw)
      for (final code
          in widget.details.cancel?.reasonsFor(widget.scope.wire) ??
              _reasonLabels.keys)
        if (_reasonLabels.containsKey(code)) code,
  ];

  late String? _reason = _offered.isEmpty
      ? null
      : _offered.contains(widget.reason)
      ? widget.reason
      : _offered.contains('other')
      ? 'other'
      : _offered.last;

  /// The why picked for [_reason], or null.
  String? _detail;

  /// The call is on its way: every button is off until it lands.
  bool _sending = false;

  String get _id => widget.details.card.id;

  /// The whys [_reason] offers: none for weather.
  Map<String, String> get _details => _detailLabels[_reason] ?? const {};

  CancellationPreviewKey get _key =>
      (id: _id, reason: _reason, scope: widget.scope.wire);

  Future<void> _cancel() async {
    if (_sending) return;
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context);
    try {
      final json = await container
          .read(apiClientProvider)
          .post(
            '/api/v1/coach/lessons/$_id/cancellation',
            body: {
              'reason': ?_reason,
              'scope': widget.scope.wire,
              if (_details.containsKey(_detail)) 'detail': _detail,
            },
          );
      final details = LessonDetails.fromJson(json);
      container.read(lessonDetailsProvider(_id).notifier).replace(details);
      // The lesson leaves Schedule and Home, and a request to move it goes too.
      container
        ..invalidate(scheduleProvider)
        ..invalidate(requestsProvider)
        ..invalidate(homeControllerProvider)
        ..invalidate(studentsOverviewProvider);
      if (mounted) closeLessonSheet(context, details);
    } on ApiError catch (e) {
      if (e.status == 401) return;
      _failed(messenger, container, e.message);
    } on FormatException {
      _failed(messenger, container, unreadableAnswer);
    }
  }

  /// Says what went wrong and reads the lesson again: it may already be
  /// cancelled or have started. The sheet's question is stale, so it closes.
  void _failed(
    ScaffoldMessengerState messenger,
    ProviderContainer container,
    String message,
  ) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    container.invalidate(lessonDetailsProvider(_id));
    if (mounted) closeLessonSheet<LessonDetails>(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final card = widget.details.card;
    final start = SgFormat.toSingapore(card.startsAt);
    // Cancelled or started since: the lesson's page is as old.
    ref.listen(cancellationPreviewProvider(_key), (_, next) {
      if (refused(next.error)) ref.invalidate(lessonDetailsProvider(_id));
    });
    final preview = ref.watch(cancellationPreviewProvider(_key));
    final ready = preview.hasValue && !preview.isLoading;
    final details = _details;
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
                        _withdraw
                            ? 'Cancel this lesson link?'
                            : 'Why are you cancelling?',
                        style: HiCoachText.title2.copyWith(color: c.ink),
                      ),
                    ),
                    Text(
                      '${card.learnerName} · ${_weekly ? 'from ' : ''}'
                      '${SgFormat.day(start)}, '
                      '${SgFormat.time(start)}',
                      style: HiCoachText.bodyText.copyWith(color: c.grey),
                    ),
                    if (_withdraw)
                      Text(
                        "${_firstName(card.payerName ?? card.learnerName)} hasn't "
                        'accepted this lesson yet, so you can take it back.',
                        style: HiCoachText.bodyText.copyWith(color: c.ink),
                      ),
                    if (_offered.isNotEmpty)
                      HcRadioList(
                        label: 'Reason',
                        children: [
                          for (final code in _offered)
                            HcRadioRow(
                              label: _reasonLabels[code]!,
                              selected: _reason == code,
                              onTap: _sending
                                  ? null
                                  : () => setState(() {
                                      if (_reason != code) _detail = null;
                                      _reason = code;
                                    }),
                            ),
                        ],
                      ),
                    if (details.isNotEmpty)
                      HcWhyPicker(
                        whys: details,
                        chosen: _detail,
                        caption: 'Your student and HiCoach see this.',
                        onChanged: _sending
                            ? null
                            : (why) => setState(() => _detail = why),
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
                  style:
                      OutlinedButton.styleFrom(
                        backgroundColor: c.paper,
                        foregroundColor: c.danger,
                        disabledForegroundColor: c.grey,
                        disabledBackgroundColor: c.paper2,
                      ).copyWith(
                        side: hcButtonSide(
                          c,
                          rest: BorderSide(
                            color: ready && !_sending ? c.danger : c.line,
                            width: 1.5,
                          ),
                        ),
                      ),
                  child: Text(
                    _withdraw
                        ? 'Cancel lesson link'
                        : _weekly
                        ? 'Cancel weekly lesson'
                        : 'Cancel lesson',
                    textAlign: TextAlign.center,
                  ),
                ),
                TextButton(
                  onPressed: _sending
                      ? null
                      : () => Navigator.of(context).pop(),
                  child: Text(
                    // Cancelled or started since: nothing is left to keep.
                    refused(preview.error)
                        ? 'Back to the lesson'
                        : _withdraw
                        ? 'Keep the link'
                        : _weekly
                        ? 'Keep the weekly lesson'
                        : 'Keep the lesson',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// "Lisa" from "Lisa Moh". A lesson link's "New student" is a placeholder,
/// not a name, so it reads "The student" (it opens the sentence).
String _firstName(String name) =>
    name == 'New student' ? 'The student' : shortName(name);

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
          child: CircularProgressIndicator(strokeWidth: 2, color: c.emerald700),
        ),
      );
    } else if (lines == null) {
      final error = preview.error;
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            container: true,
            liveRegion: true,
            child: Text(
              error is ApiError ? error.message : "Couldn't load what happens.",
              style: HiCoachText.label.copyWith(color: c.ink),
            ),
          ),
          if (!refused(error))
            TextButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      );
    } else {
      body = HappensLines(lines);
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
        children: [const HcSectionLabel('What happens'), body],
      ),
    );
  }
}

/// What cancelling does, for a lesson or a class: the API's [lines]. A screen
/// reader is told them again when another reason changes who pays what.
class HappensLines extends StatelessWidget {
  const HappensLines(this.lines, {super.key});

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Column(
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
                    child: Icon(
                      Symbols.chevron_right_rounded,
                      size: 18,
                      color: c.grey,
                    ),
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
      ),
    );
  }
}
