module Reviews
  # Staff hide a review (spec, "Find a coach, 14 Dec 2026"; the admin panel's screens are piece 5b's): it
  # leaves the rating and every page at once (Review.shown). The reason is needed, up to 300 characters.
  # Who, when and why stay on the review until it is shown again (Show), and in its moderations for good.
  # Any open report of it closes as "hidden". A review already hidden is left as it is.
  module Hide
    REASON_NEEDED = "Type why the review is hidden.".freeze

    def self.call(review:, staff:, reason:, now:)
      reason = Reviews.reason(reason)
      raise Requests::Refused.new("review_reason", REASON_NEEDED) unless reason

      Review.transaction do
        review.lock!
        next review if review.hidden?

        # The review's last-changed day is its author's: staff's hiding doesn't move it.
        review.assign_attributes(hidden_at: now, hidden_by: staff, hidden_reason: reason)
        review.save!(touch: false)
        review.moderations.create!(author_id: review.author_id, coach_profile_id: review.coach_profile_id,
                                   staff: staff, action: "hidden", reason: reason, created_at: now)
        review.reports.open.update_all(handled_at: now, handled_by_id: staff.id, outcome: "hidden", updated_at: now)
        review
      end
    end
  end
end
