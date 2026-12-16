module Reviews
  # A coach's rating (spec, "Find a coach, 14 Dec 2026"): the average stars of the reviews that show
  # (Review.shown: not hidden by staff, author not switched off), to one decimal (4.75 is 4.8), and how
  # many. "4.8 (12 reviews)", "5.0 (1 review)", or "No reviews yet"; a screen reader hears "Rated 4.8 out
  # of 5 from 12 reviews". average is nil with none.
  class Rating < Data.define(:average, :count)
    NONE = "No reviews yet".freeze

    # One coach.
    def self.for(coach) = many([ coach.id ]).fetch(coach.id)

    # coach id => Rating for each id, in one query, so a page of cards asks once.
    def self.many(coach_ids)
      found = Review.shown.where(coach_profile_id: coach_ids).group(:coach_profile_id)
                    .pluck(:coach_profile_id, Arel.sql("AVG(stars)"), Arel.sql("COUNT(*)"))
                    .to_h { |id, average, count| [ id, new(average: average.round(1), count: count) ] }
      coach_ids.index_with { found[_1] || new(average: nil, count: 0) }
    end

    def any? = count.positive?

    # "4.8", nil with none.
    def average_text = (format("%.1f", average) if any?)

    def count_words = "#{count} #{count == 1 ? 'review' : 'reviews'}"
    def line = any? ? "#{average_text} (#{count_words})" : NONE
    def spoken = any? ? "Rated #{average_text} out of 5 from #{count_words}" : NONE
  end
end
