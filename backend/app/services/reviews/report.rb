module Reviews
  # A coach asks HiCoach to look at a review about them (spec, "Find a coach, 14 Dec 2026"), with a reason
  # if they want (Reviews.reason: up to 300 characters). Which review is the caller's to check: only one
  # about the coach signing in. Nobody is told: staff see the open reports in the admin panel (piece 5b).
  #
  # One open report for each review. Sent again, by the same coach or while an earlier one is open, it
  # answers that report and stores nothing new; the partial unique index decides between two sent at once.
  # A review staff already hid stores nothing (report nil), and the coach reads the same line, as only
  # staff see that a review is hidden. The review's row lock keeps a report from opening on a review that
  # Hide is hiding at that moment.
  module Report
    Reported = Data.define(:report, :line)
    LINE = "Thanks. HiCoach will look at this review.".freeze

    def self.call(review:, coach:, reason:, now:)
      reason = Reviews.reason(reason)
      Review.transaction do
        review.lock!
        next Reported.new(report: nil, line: LINE) if review.hidden?

        report = ReviewReport.create_or_find_by!(review_id: review.id, handled_at: nil) do |made|
          made.reporter = coach.user
          made.reason = reason
          made.created_at = now
          made.updated_at = now
        end
        Reported.new(report: report, line: LINE)
      end
    end
  end
end
