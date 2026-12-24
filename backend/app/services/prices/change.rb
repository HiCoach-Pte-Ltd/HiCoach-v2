module Prices
  # The coach sets a new hourly rate for one of their sports and picks the recurring classes it
  # reaches (Prices::Plan says what it does). Every student whose class changes is told: a rise with
  # the day it starts (and they can cancel the series free, as always), a drop at once, and a rise
  # that a new change replaces or takes back. A rise for new bookings is also told to the students
  # of one-off lessons already booked, whose lessons keep their price, and of recurring classes it
  # doesn't reach, whose price the coach kept. A new change for a class replaces the rise planned for
  # it; one already waiting for this same rise is left as it is and its student isn't told again, so the
  # same change sent twice (its answer was lost) tells everyone once. Everything but a drop is also
  # emailed, one email a person (Emails::PriceChange).
  #
  # Setting a sport's first rate (the set-up path's Rate step) reaches nothing else.
  class Change
    def initialize(coach_profile, coach_sport_id, params, now:)
      @coach = coach_profile
      @coach_sport_id = coach_sport_id.to_s
      @params = params
      @now = now
      @told = []
    end

    # The coach's lines saying what changed.
    def call
      CoachLock.with(@coach) do
        coach_sport = @coach.coach_sports.includes(:sport).find_by(id: @coach_sport_id) ||
                      raise(::Requests::Refused.new("not_found", "That isn't one of your sports."))
        plan = Plan.new(@coach, coach_sport, @params, now: @now)
        # A rise that has started is the class's rate by now, whether or not the nightly job has run.
        plan.series.each { _1.settle_rate!(@now) }
        change = record(plan)
        coach_sport.update!(hourly_rate_cents: plan.rate_cents)
        # A package priced as a discount off the rate follows it (Joshua, 20 Dec 2026).
        packages = Package.follow_rate!(coach_sport)
        if change.nil? && plan.chosen.empty?
          next [ "#{plan.sport_name} is now #{Lines.rate(plan.rate_cents)} for new bookings.", *Lines.packages(packages) ]
        end

        counts = Hash.new(0)
        plan.chosen.each { counts[reach(plan, change, _1)] += 1 }
        if plan.rise_for_new_bookings?
          tell_one_off_students(plan)
          plan.kept.each { tell_kept(plan, _1) }
        end
        Emails::PriceChange.send_for(@coach, coach_sport.sport, @told)
        Lines.done(plan.sport_name, plan.rate_cents, counts: counts, rises_from: plan.rises_from,
                   one_offs: plan.one_off_lessons.size, kept: plan.rise_for_new_bookings? ? plan.kept.size : 0, told: plan.rise_for_new_bookings?) +
          Lines.packages(packages)
      end
    end

    private

    def record(plan)
      changed = plan.chosen.reject { waiting_for_it?(plan, _1) || (plan.kind(_1) == "same" && !_1.next_rate_cents) }
      return if changed.empty? && [ nil, plan.rate_cents ].include?(plan.previous_rate_cents)

      rises = changed.any? { plan.kind(_1) == "rise" }
      PriceChange.create!(coach_profile: @coach, sport: plan.coach_sport.sport, rate_cents: plan.rate_cents,
                          previous_rate_cents: plan.previous_rate_cents, applies_to: plan.applies_to,
                          rises_from: (plan.rises_from if rises))
    end

    # Told already: the series waits for this rate from this day.
    def waiting_for_it?(plan, series)
      series.next_rate_cents == plan.rate_cents && series.next_rate_from == plan.rises_from
    end

    # What reaching the series was: "rise", "drop" or "same".
    def reach(plan, change, series)
      return "rise" if waiting_for_it?(plan, series)

      planned_rate = series.next_rate_cents
      SeriesRates.undo_rise(series)
      rate = series.rate_cents
      kind = plan.kind(series)
      taken_back = { cancelled_rate_cents: planned_rate }.compact
      case kind
      when "rise"
        SeriesRates.plan_rise(series, plan.rate_cents, plan.rises_from, change)
        tell(series, "price_rise", rate_cents: plan.rate_cents, previous_rate_cents: rate, starts_on: plan.rises_from.to_date.iso8601, **taken_back)
      when "drop"
        SeriesRates.drop(series, plan.rate_cents, @now)
        tell(series, "price_drop", rate_cents: plan.rate_cents, previous_rate_cents: rate, **taken_back)
      else
        tell(series, "price_rise_cancelled", rate_cents: rate, **taken_back) if planned_rate
      end
      SeriesRates.cap_lowered(series, @now)
      kind
    end

    def tell(series, kind, data)
      @told << Notify.record(user: series.payer, kind: kind, series: series, data: data)
    end

    # The coach's rate went up for new bookings and this class keeps its own, or has an earlier rise
    # still to come.
    def tell_kept(plan, series)
      tell(series, "price_rise_kept", rate_cents: series.rate_cents, new_booking_rate_cents: plan.rate_cents,
                                      previous_new_booking_rate_cents: plan.previous_rate_cents,
                                      next_rate_cents: series.next_rate_cents, next_rate_on: series.next_rate_from&.to_date&.iso8601)
    end

    # One notification per payer, with the lessons that keep their price.
    def tell_one_off_students(plan)
      plan.one_off_lessons.select(&:payer).group_by(&:payer).each do |payer, lessons|
        @told << Notify.record(user: payer, kind: "rate_rise_for_new_bookings",
                               data: { sport_id: plan.coach_sport.sport_id, rate_cents: plan.rate_cents,
                                       previous_rate_cents: plan.previous_rate_cents,
                                       lessons: lessons.map { { lesson_id: _1.id, starts_at: _1.starts_at.iso8601, rate_cents: _1.rate_cents } } })
      end
    end
  end
end
