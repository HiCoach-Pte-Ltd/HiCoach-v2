import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/format/sg_format.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/radio_row.dart';
import '../home/home_controller.dart';
import '../schedule/schedule_controller.dart';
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
/// "Keep the lesson". The student asked, and the coach not able to make it,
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
    final navigator = Navigator.of(context);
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
                      '${card.learnerName} · ${SgFormat.day(start)}, '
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
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: HiCoachShape.space8,
                        children: [
                          Text(
                            'Why? (optional)',
                            style: HiCoachText.label.copyWith(color: c.ink),
                          ),
                          Wrap(
                            spacing: HiCoachShape.space8,
                            runSpacing: HiCoachShape.space8,
                            children: [
                              for (final MapEntry(:key, :value)
                                  in details.entries)
                                _DetailChip(
                                  key: ValueKey('cancel-detail-$key'),
                                  label: value,
                                  chosen: _detail == key,
                                  onTap: _sending
                                      ? null
                                      : () => setState(
                                          () => _detail = _detail == key
                                              ? null
                                              : key,
                                        ),
                                ),
                            ],
                          ),
                          Text(
                            'Your student and HiCoach see this.',
                            style: HiCoachText.caption.copyWith(color: c.grey),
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
                  child: Text(
                    _withdraw ? 'Cancel lesson link' : 'Cancel lesson',
                  ),
                ),
                TextButton(
                  onPressed: _sending
                      ? null
                      : () => Navigator.of(context).pop(),
                  child: Text(_withdraw ? 'Keep the link' : 'Keep the lesson'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// One why to pick: a pill, with a tick and semibold words when chosen
/// (never colour alone). Tapping a chosen one unpicks it.
class _DetailChip extends StatelessWidget {
  const _DetailChip({
    super.key,
    required this.label,
    required this.chosen,
    required this.onTap,
  });

  final String label;
  final bool chosen;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HcPressable(
      onTap: onTap,
      builder: (context, pressed) => Semantics(
        button: true,
        selected: chosen,
        excludeSemantics: true,
        label: label,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(
            horizontal: HiCoachShape.space12,
            vertical: HiCoachShape.space8,
          ),
          decoration: BoxDecoration(
            color: chosen || pressed ? c.emerald50 : c.paper,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: chosen ? c.emerald700 : c.line,
              width: chosen ? 1.5 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: HiCoachShape.space4,
            children: [
              if (chosen)
                Icon(Symbols.check_rounded, size: 16, color: c.emerald700),
              // A long why wraps on a narrow phone rather than overflowing.
              Flexible(
                child: Text(
                  label,
                  style:
                      (chosen ? HiCoachText.bodyStrong : HiCoachText.bodyText)
                          .copyWith(color: c.ink),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _firstName(String name) => name.trim().split(RegExp(r'\s+')).first;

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
        children: [const HcSectionLabel('What happens'), body],
      ),
    );
  }
}
