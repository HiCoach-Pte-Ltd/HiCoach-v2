import '../../core/models/json_fields.dart';

// Rating a coach and reading their reviews (docs/api/README.md, "Rating a
// coach"; slice 11, piece 6a). Every word is the backend's and is shown as it
// is: the app works out no rule, rating or sentence of its own.

/// "Rate Daniel", or "Change your review", on a taught lesson and on the
/// coach's card on Home; it opens the rate screen of coach [slug].
class ReviewLink {
  ReviewLink.fromJson(Map<String, dynamic> j)
    : label = jsonString(j, 'label'),
      slug = jsonString(j, 'slug');

  final String label;
  final String slug;

  /// The `review` of [j]: null while the login can't rate the coach, and from
  /// a server older than slice 11's piece 6a.
  static ReviewLink? of(Map<String, dynamic> j) {
    if (!j.containsKey('review')) return null;
    final review = jsonOptMap(j, 'review');
    return review == null ? null : ReviewLink.fromJson(review);
  }
}

/// The coach a review screen is about.
typedef ReviewCoach = ({String slug, String name, String? photoUrl});

ReviewCoach _coach(Map<String, dynamic> j) => (
  slug: jsonString(j, 'slug'),
  name: jsonString(j, 'name'),
  photoUrl: jsonOptString(j, 'photo_url'),
);

/// `GET /api/v1/student/coaches/:slug/review`: the stars and the words, or
/// why the login can't rate the coach yet.
class ReviewScreen {
  ReviewScreen.fromJson(Map<String, dynamic> j)
    : title = jsonString(j, 'title'),
      coach = _coach(jsonMap(j, 'coach')),
      refusal = switch (jsonOptMap(j, 'refusal')) {
        final r? => (
          line: jsonString(r, 'line'),
          bookLabel: jsonString(r, 'book_label'),
          booking: jsonString(r, 'booking'),
        ),
        null => null,
      },
      review = switch (jsonOptMap(j, 'review')) {
        final r? => (
          stars: jsonInt(r, 'stars'),
          words: jsonOptString(r, 'words'),
          anonymous: jsonBool(r, 'anonymous'),
          writtenLine: jsonString(r, 'written_line'),
        ),
        null => null,
      },
      starsLegend = jsonString(j, 'stars_legend'),
      starChoices = jsonList(
        j,
        'star_choices',
        (s) => (value: jsonInt(s, 'value'), spoken: jsonString(s, 'spoken')),
      ),
      wordsLabel = jsonString(j, 'words_label'),
      wordsHint = jsonString(j, 'words_hint'),
      wordsMax = jsonInt(j, 'words_max'),
      anonymousLabel = jsonString(j, 'anonymous_label'),
      anonymousHint = jsonString(j, 'anonymous_hint'),
      saveLabel = jsonString(j, 'save_label'),
      deleteLabel = jsonString(j, 'delete_label'),
      deleteQuestion = j.containsKey('delete_question')
          ? jsonString(j, 'delete_question')
          : null,
      deleteLine = j.containsKey('delete_line')
          ? jsonString(j, 'delete_line')
          : null;

  /// "Rate Daniel".
  final String title;
  final ReviewCoach coach;

  /// Shown in place of the form: "You can rate Daniel once a lesson with
  /// Daniel has been taught." and "Book a lesson", which opens the booking
  /// screen of coach [booking]. Null while there is a form.
  final ({String line, String bookLabel, String booking})? refusal;

  /// The login's own review; "You rated Daniel 4 stars. Last changed Mon 14
  /// Dec." above the form.
  final ({int stars, String? words, bool anonymous, String writtenLine})?
  review;

  /// "Your rating".
  final String starsLegend;

  /// 1 to 5, each with its words for a screen reader ("4 stars").
  final List<({int value, String spoken})> starChoices;
  final String wordsLabel;

  /// "Up to 600 characters."
  final String wordsHint;
  final int wordsMax;

  /// "Post anonymously", and who still sees the name.
  final String anonymousLabel;
  final String anonymousHint;
  final String saveLabel;
  final String deleteLabel;

  /// Asked before deleting: "Delete your review?" and what it does. Null from
  /// a server older than 23 Dec 2026; the sheet then asks "Delete review?".
  final String? deleteQuestion;
  final String? deleteLine;
}

/// A coach's rating: "4.8 (12 reviews)" or "No reviews yet", and what a
/// screen reader hears ("Rated 4.8 out of 5 from 12 reviews").
class CoachRating {
  CoachRating.fromJson(Map<String, dynamic> j)
    : line = jsonString(j, 'line'),
      spoken = jsonString(j, 'spoken'),
      count = jsonInt(j, 'count');

  final String line;
  final String spoken;
  final int count;
}

/// One review as others see it.
class ShownReview {
  ShownReview.fromJson(Map<String, dynamic> j)
    : id = jsonString(j, 'id'),
      author = jsonString(j, 'author'),
      stars = jsonInt(j, 'stars'),
      starsSpoken = jsonString(j, 'stars_spoken'),
      words = jsonOptString(j, 'words'),
      changed = jsonString(j, 'changed'),
      canReport = j.containsKey('can_report') && jsonBool(j, 'can_report'),
      reportedLine = j.containsKey('reported_line')
          ? jsonOptString(j, 'reported_line')
          : null;

  final String id;

  /// "Lisa M."; "A student" on an anonymous review.
  final String author;
  final int stars;

  /// "4 out of 5 stars".
  final String starsSpoken;
  final String? words;

  /// The day it was last changed: "Mon 14 Dec".
  final String changed;

  /// Whether the person can report it to HiCoach: not their own, and not one
  /// they have reported, which has [reportedLine] instead. Neither is sent
  /// with a coach's own reviews or by a server older than 23 Dec 2026.
  final bool canReport;

  /// "You reported this review. HiCoach will look at it."
  final String? reportedLine;
}

/// The words of "Report" and of the sheet it opens, for a review or for a
/// coach's profile.
typedef ReportWords = ({
  String label,
  String title,
  String hint,
  String send,
  int reasonMax,
});

/// The `report` of a booking screen or of all reviews: [kind] is `review` or
/// `profile`. Null where there is nothing to report (the person's own
/// profile), and from a server older than 23 Dec 2026.
ReportWords? reportWords(Map<String, dynamic> j, String kind) {
  if (!j.containsKey('report')) return null;
  final words = jsonOptMap(jsonMap(j, 'report'), kind);
  if (words == null) return null;
  return (
    label: jsonString(words, 'label'),
    title: jsonString(words, 'title'),
    hint: jsonString(words, 'hint'),
    send: jsonString(words, 'send'),
    reasonMax: jsonInt(words, 'reason_max'),
  );
}

/// `GET /api/v1/student/coaches/:slug/reviews`: one page of 20, or several
/// once "Older reviews" has added the next.
class ReviewsPage {
  const ReviewsPage({
    required this.heading,
    required this.coach,
    required this.rating,
    required this.reviews,
    required this.nextPage,
    required this.olderLabel,
    required this.report,
  });

  ReviewsPage.fromJson(Map<String, dynamic> j)
    : heading = jsonString(j, 'heading'),
      coach = _coach(jsonMap(j, 'coach')),
      rating = CoachRating.fromJson(jsonMap(j, 'rating')),
      reviews = jsonList(j, 'reviews', ShownReview.fromJson),
      nextPage = jsonOptInt(j, 'next_page'),
      olderLabel = jsonString(j, 'older_label'),
      report = reportWords(j, 'review');

  /// "Reviews".
  final String heading;
  final ReviewCoach coach;
  final CoachRating rating;
  final List<ShownReview> reviews;

  /// The page "Older reviews" opens; null on the last.
  final int? nextPage;
  final String olderLabel;

  /// The words for reporting a review.
  final ReportWords? report;

  /// With [older] under it. A review already shown is left out: one changed
  /// since this page was read moves the rest down.
  ReviewsPage followedBy(ReviewsPage older) {
    final shown = {for (final r in reviews) r.id};
    return ReviewsPage(
      heading: older.heading,
      coach: older.coach,
      rating: older.rating,
      reviews: [
        ...reviews,
        ...older.reviews.where((r) => !shown.contains(r.id)),
      ],
      nextPage: older.nextPage,
      olderLabel: older.olderLabel,
      report: older.report,
    );
  }
}
