import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/models/json_fields.dart';
import '../student_side/review_models.dart';

// The coach's Reviews screen (docs/api/README.md, "GET /api/v1/coach/reviews";
// slice 11, piece 6b). Every word is the backend's and is shown as it is.

/// One review about the coach, as students see it, with [reportedLine] in
/// place of the Report button while the coach's report on it is open.
class CoachReview {
  CoachReview.fromJson(Map<String, dynamic> j)
    : review = ShownReview.fromJson(j),
      reportedLine = switch (jsonOptMap(j, 'report')) {
        final r? => jsonString(r, 'line'),
        null => null,
      };

  const CoachReview._(this.review, this.reportedLine);

  final ShownReview review;

  /// "You reported this review. HiCoach will look at it."
  final String? reportedLine;

  CoachReview reported(String line) => CoachReview._(review, line);
}

/// `GET /api/v1/coach/reviews`: one page of 20, or several once "Older
/// reviews" has added the next.
class CoachReviewsPage {
  const CoachReviewsPage({
    required this.title,
    required this.rating,
    required this.reviews,
    required this.nextPage,
    required this.olderLabel,
    required this.emptyLine,
    required this.reportLabel,
    required this.reportTitle,
    required this.reportHint,
    required this.reportSend,
    required this.reasonMax,
  });

  CoachReviewsPage.fromJson(Map<String, dynamic> j)
    : title = jsonString(j, 'title'),
      rating = CoachRating.fromJson(jsonMap(j, 'rating')),
      reviews = jsonList(j, 'reviews', CoachReview.fromJson),
      nextPage = jsonOptInt(j, 'next_page'),
      olderLabel = jsonString(j, 'older_label'),
      emptyLine = jsonString(j, 'empty_line'),
      reportLabel = jsonString(j, 'report_label'),
      reportTitle = jsonString(j, 'report_title'),
      reportHint = jsonString(j, 'report_hint'),
      reportSend = jsonString(j, 'report_send'),
      reasonMax = jsonInt(j, 'reason_max');

  /// "Reviews".
  final String title;
  final CoachRating rating;
  final List<CoachReview> reviews;

  /// The page "Older reviews" opens; null on the last.
  final int? nextPage;
  final String olderLabel;

  /// Under "No reviews yet": "Students who have had a lesson with you can
  /// rate you from their lesson."
  final String emptyLine;
  final String reportLabel;
  final String reportTitle;
  final String reportHint;
  final String reportSend;
  final int reasonMax;

  CoachReviewsPage _with(List<CoachReview> reviews, {int? nextPage}) =>
      CoachReviewsPage(
        title: title,
        rating: rating,
        reviews: reviews,
        nextPage: nextPage,
        olderLabel: olderLabel,
        emptyLine: emptyLine,
        reportLabel: reportLabel,
        reportTitle: reportTitle,
        reportHint: reportHint,
        reportSend: reportSend,
        reasonMax: reasonMax,
      );

  /// With [older] under it, leaving out a review already shown (one changed
  /// since this page was read moves the rest down).
  CoachReviewsPage followedBy(CoachReviewsPage older) {
    final shown = {for (final r in reviews) r.review.id};
    return older._with([
      ...reviews,
      ...older.reviews.where((r) => !shown.contains(r.review.id)),
    ], nextPage: older.nextPage);
  }

  CoachReviewsPage reported(String id, String line) => _with([
    for (final r in reviews) r.review.id == id ? r.reported(line) : r,
  ], nextPage: nextPage);
}

final coachOwnReviewsProvider =
    AsyncNotifierProvider.autoDispose<CoachReviewsController, CoachReviewsPage>(
      CoachReviewsController.new,
      // A failure shows Try again rather than retrying unseen.
      retry: (_, _) => null,
    );

class CoachReviewsController extends AsyncNotifier<CoachReviewsPage> {
  static const _path = '/api/v1/coach/reviews';

  /// Read again, the list keeps as many reviews as were shown.
  @override
  Future<CoachReviewsPage> build() async {
    final shown = state.value?.reviews.length ?? 0;
    var list = await _page(1);
    while (list.reviews.length < shown) {
      final next = list.nextPage;
      if (next == null) break;
      list = list.followedBy(await _page(next));
    }
    return list;
  }

  /// "Older reviews": adds the next 20 to the ones shown.
  Future<void> showMore() async {
    final next = state.value?.nextPage;
    if (next == null) return;
    final older = await _page(next);
    final shown = ref.mounted ? state.value : null;
    // Read again from the start meanwhile: this page may not follow on.
    if (shown == null || shown.nextPage != next) return;
    state = AsyncData(shown.followedBy(older));
  }

  /// Reports review [id] with [reason] (empty sends none). Returns the
  /// server's line, "Thanks. HiCoach will look at this review."; the review
  /// then shows the answer's reported line, with no second read. Throws
  /// ApiError when it is refused.
  Future<String> report(String id, String reason) async {
    final answer = await ref
        .read(apiClientProvider)
        .post(
          '$_path/$id/report',
          body: {if (reason.trim().isNotEmpty) 'reason': reason},
        );
    final line = jsonString(answer, 'line');
    final reported = jsonString(jsonMap(answer, 'report'), 'line');
    final shown = ref.mounted ? state.value : null;
    if (shown != null) state = AsyncData(shown.reported(id, reported));
    return line;
  }

  Future<CoachReviewsPage> _page(int page) async => CoachReviewsPage.fromJson(
    await ref.read(apiClientProvider).get(_path, query: {'page': '$page'}),
  );
}
