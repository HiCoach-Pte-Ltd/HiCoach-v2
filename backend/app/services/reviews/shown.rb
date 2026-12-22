module Reviews
  # The reviews of a coach as other people see them (spec, "Find a coach, 14 Dec 2026"): only those that
  # show (Review.shown), the last changed first. Each says no more of its author than the first name and
  # the first letter of the last name ("Lisa M."): no photo, no full name, no child's name. An anonymous one
  # says nothing of its author ("A student"), and no caller is told more: the coach reads this list too.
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

    # One review, as a page about it alone shows it (Web::ReportsController).
    def self.one(review, now:) = item(review, now)

    # In place of the name of an author who closed their own account (Recommended: Claude's choice,
    # 22 Dec 2026): the review stays, and says no more of who wrote it.
    FORMER = "A former student".freeze

    # In place of the name on an anonymous review (Joshua, 21 Dec 2026; the words are Recommended: Claude's
    # choice, 22 Dec 2026). It stays when the author closes their account: FORMER would tell the coach who
    # had just left. A login moved from the old app without a name reads the same until its owner gives one:
    # its name until then is the start of its email.
    ANONYMOUS = "A student".freeze

    def self.item(review, now)
      Item.new(id: review.id, author: shown_author(review), stars: review.stars,
               stars_spoken: "#{review.stars} out of 5 stars", words: review.words, changed: changed(review.updated_at, now))
    end

    def self.shown_author(review)
      return ANONYMOUS if review.anonymous? || review.author.name_needed

      Identity::Access.closed?(review.author) ? FORMER : author(review.author.name)
    end

    # "Lisa Moh" is "Lisa M.", "Mary Ann Tan" is "Mary T.": the first word and the first letter of the last
    # word with a letter in it ("Lisa Moh (mum)" is "Lisa M."). A one-word name of letters (hyphen and
    # apostrophe allowed) stays as it is; any other one word, such as the start of an email social sign-in
    # fell back to ("ana.lim1990"), is only its first letter, "A." (Recommended: Claude's choice, 14 Dec 2026).
    def self.author(name)
      first, *rest = name.to_s.split
      last = rest.reverse.find { _1.match?(/\p{L}/) }
      return "#{first} #{initial(last)}" if last
      return first.to_s if first.nil? || first.match?(/\A[\p{L}\p{M}'’-]+\z/)

      initial(first)
    end

    def self.initial(word) = "#{(word[/\p{L}/] || word[0]).upcase}."

    def self.changed(time, now)
      day = time.in_time_zone.to_date
      day.year == now.in_time_zone.year ? Copy.day(day) : "#{Copy.day(day)} #{day.year}"
    end
    private_class_method :item, :shown_author, :changed, :initial
  end
end
