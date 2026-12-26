module Prices
  # The wording of price changes: the price sheet (Prices::Preview), what a change did, and the
  # rises planned (Prices::Planned).
  module Lines
    # 9000 -> "S$90 an hour".
    def self.rate(cents)
      "#{Copy.money(cents)} an hour"
    end

    # "Saturdays at 11:00 am"; the new day and time once the weekly lesson has moved for good.
    def self.series_when(series)
      at = Series::Occurrences.new(series).lasting_start
      "#{Copy.weekday_plural(at.to_date.cwday)} at #{Copy.time(at)}"
    end

    # What the new rate does to one weekly lesson.
    def self.series_line(kind, plan)
      case kind
      when "rise" then "Goes up to #{rate(plan.rate_cents)} from #{Copy.day(plan.rises_from)}."
      when "drop" then "Goes down to #{rate(plan.rate_cents)} from the next lesson."
      else "Already #{rate(plan.rate_cents)}."
      end
    end

    # "A rise to S$85 an hour starts on Sun 27 Dec."
    def self.planned(rate_cents, from)
      "A rise to #{rate(rate_cents)} starts on #{Copy.day(from)}."
    end

    # "2 one-off lessons booked or asked for keep their price." told: their students hear of the rise.
    def self.one_offs_keep(count, told:)
      return if count.zero?

      text = count == 1 ? "1 one-off lesson booked or asked for keeps its price." : "#{count} one-off lessons booked or asked for keep their price."
      told ? "#{text} Their students are told the new rate is for new bookings." : text
    end

    # "2 weekly lessons aren't changed. Their students have been told."
    def self.kept(count)
      return if count.zero?

      count == 1 ? "1 weekly lesson isn't changed. Its student has been told." : "#{count} weekly lessons aren't changed. Their students have been told."
    end

    # A weekly lesson that began after the coach saw the list: [] or a line each.
    def self.unlisted(series)
      names = Copy.line_names(series.map { _1.learner.name })
      series.map do |it|
        "#{names.fetch(it.learner.name)}'s weekly lesson, #{series_when(it)}, wasn't on the list you saw, so it keeps #{rate(it.rate_cents)}. " \
          "To change it too, set the rate again and pick it."
      end
    end

    # The packages priced as a discount off the rate, which follow it: [] or one line.
    def self.packages(count)
      return [] if count.zero?

      [ count == 1 ? "Your package priced as a discount off your rate follows it." : "Your #{count} packages priced as a discount off your rate follow it." ]
    end

    # What a change did, for the coach. counts: how many weekly lessons each kind reached.
    def self.done(sport_name, rate_cents, counts:, rises_from:, one_offs:, kept:, told:)
      [ "#{sport_name} is now #{rate(rate_cents)} for new bookings.",
        (classes_line(counts["rise"], "go up", "goes up", rate_cents) + " from #{Copy.day(rises_from)}. Their students have been told." if counts["rise"].positive?),
        (classes_line(counts["drop"], "go down", "goes down", rate_cents) + " from the next lesson. Their students have been told." if counts["drop"].positive?),
        kept(kept), one_offs_keep(one_offs, told: told) ].compact
    end

    # "2 weekly lessons go up to S$90 an hour".
    def self.classes_line(count, plural_verb, singular_verb, rate_cents)
      count == 1 ? "1 weekly lesson #{singular_verb} to #{rate(rate_cents)}" : "#{count} weekly lessons #{plural_verb} to #{rate(rate_cents)}"
    end
    private_class_method :classes_line
  end
end
