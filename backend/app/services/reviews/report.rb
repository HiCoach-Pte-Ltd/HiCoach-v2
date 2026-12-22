module Reviews
  # Someone asks HiCoach to look at a review: the coach it is about (spec, "Find a coach, 14 Dec 2026"), or a
  # student or parent who read it ("Reporting a review or a coach's profile"), with a reason if they want
  # (Reviews.reason: up to 300 characters). Which review is the caller's to check. Nobody is told: staff see
  # the open reports in the admin panel (piece 5b).
  #
  # One open report for each person and review. Sent again while their earlier one is open, it answers that
  # report and stores nothing new; the partial unique index decides between two sent at once.
  # A review staff already hid stores nothing (report nil), and the person reads the same line, as only
  # staff see that a review is hidden. The review's row lock keeps a report from opening on a review that
  # Hide is hiding at that moment.
  module Report
    Reported = Data.define(:report, :line)
    LINE = "Thanks. HiCoach will look at this review.".freeze

    def self.call(review:, reporter:, reason:, now:)
      reason = Reviews.reason(reason)
      Review.transaction do
        review.lock!
        next Reported.new(report: nil, line: LINE) if review.hidden?

        report = ReviewReport.create_or_find_by!(review_id: review.id, reporter_id: reporter.id, handled_at: nil) do |made|
          made.reason = reason
          made.created_at = now
          made.updated_at = now
        end
        Reported.new(report: report, line: LINE)
      end
    end
  end
end
