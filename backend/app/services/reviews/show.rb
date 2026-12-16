module Reviews
  # Staff show a hidden review again (the admin panel's screens are piece 5b's): it is back in the rating
  # and on the pages at once. The hiding's who, when and why go from the review; its moderations keep them,
  # with who showed it again and when. A review that isn't hidden is left as it is.
  module Show
    def self.call(review:, staff:, now:)
      Review.transaction do
        review.lock!
        next review unless review.hidden?

        # The review's last-changed day is its author's: showing it again doesn't move it.
        review.assign_attributes(hidden_at: nil, hidden_by: nil, hidden_reason: nil)
        review.save!(touch: false)
        review.moderations.create!(author_id: review.author_id, coach_profile_id: review.coach_profile_id,
                                   staff: staff, action: "shown", created_at: now)
        review
      end
    end
  end
end
