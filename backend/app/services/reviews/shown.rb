module Reviews
  # The reviews of a coach as other people see them (spec, "Find a coach, 14 Dec 2026"): only those that
  # show (Review.shown), the last changed first. Each says no more of its author than the first name and
  # the first letter of the last name ("Lisa M."): no photo, no full name, no child's name.
  module Shown
    # author: "Lisa M."; stars_spoken: "4 out of 5 stars" for a screen reader; words: nil when there are
    # none; changed: the day it was last changed, "Mon 14 Dec", with the year when it isn't this year's.
    Item = Data.define(:id, :author, :stars, :stars_spoken, :words, :changed)

    # The booking page's and the app's booking screen's share; then "Show all reviews".
    NEWEST = 5
    # The reviews page, a page at a time.
    PER_PAGE = 20

    def self.list(coach, now:, limit:, offset: 0)
      Review.shown.where(coach_profile_id: coach.id).includes(:author)
            .order(updated_at: :desc, id: :desc).limit(limit).offset(offset)
            .map { item(_1, now) }
    end

    def self.item(review, now)
      Item.new(id: review.id, author: author(review.author.name), stars: review.stars,
               stars_spoken: "#{review.stars} out of 5 stars", words: review.words, changed: changed(review.updated_at, now))
    end

    # "Lisa Moh" is "Lisa M.", "Mary Ann Tan" is "Mary T."; a one-word name stays as it is.
    def self.author(name)
      parts = name.to_s.split
      parts.size < 2 ? parts.first.to_s : "#{parts.first} #{parts.last[0]}."
    end

    def self.changed(time, now)
      day = time.in_time_zone.to_date
      day.year == now.in_time_zone.year ? Copy.day(day) : "#{Copy.day(day)} #{day.year}"
    end
    private_class_method :item, :changed
  end
end
