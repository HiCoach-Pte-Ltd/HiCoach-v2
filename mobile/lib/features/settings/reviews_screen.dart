import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/widgets/hc_text_field.dart';
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;
import '../student_side/review_widgets.dart';
import '../student_side/student_page.dart' show refusalMessage;
import 'coach_reviews.dart';

/// The coach's "Reviews" (slice 11, piece 6b), from "Your profile and
/// settings" and from a new review's notice: the rating, then what students
/// wrote, the last changed first, 20 at a time with "Older reviews". Each
/// review has Report, which opens a sheet for an optional reason; once sent,
/// the review says it was reported in place of the button. The coach can't
/// reply, so there is no reply anywhere. Every word but Back and the loading
/// failure is the API's.
class ReviewsScreen extends ConsumerStatefulWidget {
  const ReviewsScreen({super.key});

  @override
  ConsumerState<ReviewsScreen> createState() => _ReviewsScreenState();
}

class _ReviewsScreenState extends ConsumerState<ReviewsScreen> {
  bool _loadingMore = false;
  String? _moreFailed;

  Future<void> _more() async {
    if (_loadingMore) return;
    setState(() {
      _loadingMore = true;
      _moreFailed = null;
    });
    try {
      await ref.read(coachOwnReviewsProvider.notifier).showMore();
    } on Object catch (e) {
      if (mounted) setState(() => _moreFailed = refusalMessage(e));
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _report(CoachReviewsPage page, CoachReview review) async {
    final line = await showLessonSheet<String>(
      context,
      (_) => _ReportSheet(page: page, reviewId: review.review.id),
    );
    if (line == null || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(line)));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = ref.watch(coachOwnReviewsProvider);
    final page = state.value;
    final error = state.error;
    return Scaffold(
      backgroundColor: c.paper2,
      body: SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            // On a computer the list keeps a readable width.
            constraints: BoxConstraints(
              maxWidth: HcLayout.wideOf(context) ? 720 : double.infinity,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    HiCoachShape.space8,
                    HiCoachShape.space4,
                    HiCoachShape.space20,
                    HiCoachShape.space8,
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Back',
                        onPressed: () => context.canPop()
                            ? context.pop()
                            : context.go(Routes.settings),
                        icon: Icon(Symbols.chevron_left_rounded, color: c.ink),
                      ),
                      const SizedBox(width: HiCoachShape.space4),
                      if (page != null)
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: Text(
                              page.title,
                              style: HiCoachText.title1.copyWith(color: c.ink),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: RefreshIndicator(
                    color: c.emerald700,
                    backgroundColor: c.paper,
                    onRefresh: () =>
                        ref.refresh(coachOwnReviewsProvider.future),
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(
                        HiCoachShape.space20,
                        HiCoachShape.space8,
                        HiCoachShape.space20,
                        HiCoachShape.space32,
                      ),
                      children: [
                        if (page != null)
                          ..._list(page)
                        else if (error != null)
                          ..._failed(error)
                        else
                          Padding(
                            padding: const EdgeInsets.only(
                              top: HiCoachShape.space40,
                            ),
                            child: Center(
                              child: CircularProgressIndicator(
                                color: c.emerald700,
                                semanticsLabel: 'Loading your reviews',
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _list(CoachReviewsPage page) {
    final c = context.colors;
    return [
      // With none, the empty line below says so itself.
      if (page.reviews.isNotEmpty) ...[
        RatingLine(page.rating),
        const SizedBox(height: HiCoachShape.space16),
      ],
      if (page.reviews.isEmpty)
        Text(
          page.emptyLine,
          key: const ValueKey('reviews-empty'),
          style: HiCoachText.bodyText.copyWith(color: c.ink),
        ),
      for (final review in page.reviews) ...[
        ReviewCard(
          review.review,
          key: ValueKey('review-${review.review.id}'),
          footer: switch (review.reportedLine) {
            final line? => Text(
              line,
              key: ValueKey('review-reported-${review.review.id}'),
              style: HiCoachText.label.copyWith(color: c.grey),
            ),
            null => Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: ValueKey('review-report-${review.review.id}'),
                onPressed: () => _report(page, review),
                icon: const Icon(Symbols.flag_rounded, size: 18),
                label: Text(page.reportLabel),
              ),
            ),
          },
        ),
        const SizedBox(height: HiCoachShape.space12),
      ],
      if (_moreFailed case final failed?) ...[
        Text(failed, style: HiCoachText.label.copyWith(color: c.danger)),
        const SizedBox(height: HiCoachShape.space8),
      ],
      if (page.nextPage != null)
        OutlinedButton(
          key: const ValueKey('reviews-older'),
          onPressed: _loadingMore ? null : _more,
          child: Text(page.olderLabel),
        ),
    ];
  }

  /// A refusal (not a coach, no profile yet) says the API's words with no
  /// Try again, as asking again changes nothing; any other failure has it.
  /// A 401 shows nothing: the app is leaving for sign-in.
  List<Widget> _failed(Object error) {
    final c = context.colors;
    if (error is ApiError && error.status == 401) return const [];
    final refused =
        error is ApiError && (error.status == 403 || error.status == 404);
    return [
      const SizedBox(height: HiCoachShape.space40),
      Text(
        refused ? error.message : "Couldn't load your reviews.",
        key: const ValueKey('reviews-failed'),
        textAlign: TextAlign.center,
        style: HiCoachText.bodyStrong.copyWith(color: c.ink),
      ),
      if (!refused) ...[
        const SizedBox(height: HiCoachShape.space16),
        Center(
          child: OutlinedButton(
            key: const ValueKey('reviews-retry'),
            onPressed: () => ref.invalidate(coachOwnReviewsProvider),
            child: const Text('Try again'),
          ),
        ),
      ],
    ];
  }
}

/// "Report this review": a reason, if the coach wants, then "Send report".
/// It pops with the server's line; a refusal stays in the sheet, with what
/// was typed kept.
class _ReportSheet extends ConsumerStatefulWidget {
  const _ReportSheet({required this.page, required this.reviewId});

  final CoachReviewsPage page;
  final String reviewId;

  @override
  ConsumerState<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends ConsumerState<_ReportSheet> {
  final _reason = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final line = await ref
          .read(coachOwnReviewsProvider.notifier)
          .report(widget.reviewId, _reason.text);
      if (mounted) Navigator.of(context).pop(line);
    } on Object catch (e) {
      if (mounted) {
        setState(
          () => _error = e is ApiError
              ? e.message
              : "Couldn't send. Check your connection and try again.",
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final page = widget.page;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          HiCoachShape.space20,
          HiCoachShape.space8,
          HiCoachShape.space20,
          HiCoachShape.space24 + MediaQuery.viewInsetsOf(context).bottom,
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
                page.reportTitle,
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            HcTextField(
              key: const ValueKey('report-reason'),
              label: page.reportHint,
              controller: _reason,
              enabled: !_sending,
              maxLength: page.reasonMax,
              maxLines: 4,
              keyboardType: TextInputType.multiline,
              textCapitalization: TextCapitalization.sentences,
            ),
            if (_error case final error?)
              Semantics(
                liveRegion: true,
                child: Text(
                  error,
                  key: const ValueKey('report-error'),
                  style: HiCoachText.label.copyWith(color: c.danger),
                ),
              ),
            FilledButton(
              key: const ValueKey('report-send'),
              onPressed: _sending ? null : _send,
              child: Text(page.reportSend),
            ),
          ],
        ),
      ),
    );
  }
}
