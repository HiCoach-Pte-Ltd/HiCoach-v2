module Coach
  # The coach's Reviews screen in the app (slice 11, piece 6b; spec, "Find a coach, 14 Dec 2026"): the
  # rating and the reviews about them as students see them (Reviews::Shown: hidden ones and those of
  # switched-off authors left out, so only staff see that a review was hidden), the last changed first, 20 a
  # page. Each has its Report button, or the reported line while the coach's own report on it is open. There
  # is no reply: the coach can't answer a review. Every sentence is written here; the app shows it as given.
  class ReviewsScreen
    TITLE = "Reviews".freeze
    EMPTY_LINE = "No reviews yet. Students who have had a lesson with you can rate you from their lesson.".freeze
    REPORT_LABEL = "Report".freeze
    REPORTED_LINE = "You reported this review. HiCoach will look at it.".freeze
    REPORT_TITLE = "Report this review".freeze
    REPORT_HINT = "Tell HiCoach why, if you like. Up to #{ReviewReport::REASON_MAX} characters.".freeze
    REPORT_SEND = "Send report".freeze

    # What a review shows once the coach has reported it, in the list and in the report's answer.
    REPORTED = { line: REPORTED_LINE }.freeze

    # page: from 1; anything else is the first.
    def initialize(coach, page:, now:)
      @coach = coach
      @page = page.to_s.to_i.clamp(1, Student::ReviewsPage::MAX_PAGE)
      @now = now
    end

    def call
      rating = Reviews::Rating.for(@coach)
      reviews = Reviews::Shown.list(@coach, now: @now, limit: Reviews::Shown::PER_PAGE, offset: (@page - 1) * Reviews::Shown::PER_PAGE)
      reported = ReviewReport.open.where(review_id: reviews.map(&:id), reporter_id: @coach.user_id).pluck(:review_id).to_set
      { title: TITLE, rating: { line: rating.line, spoken: rating.spoken, count: rating.count },
        reviews: reviews.map { _1.to_h.merge(report: (REPORTED if reported.include?(_1.id))) },
        page: @page, next_page: (@page + 1 if rating.count > @page * Reviews::Shown::PER_PAGE),
        older_label: Student::ReviewsPage::OLDER_LABEL, empty_line: EMPTY_LINE,
        report_label: REPORT_LABEL, report_title: REPORT_TITLE, report_hint: REPORT_HINT, report_send: REPORT_SEND,
        reason_max: ReviewReport::REASON_MAX }
    end
  end
end
