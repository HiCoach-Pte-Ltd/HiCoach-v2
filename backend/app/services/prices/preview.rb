module Prices
  # What the price sheet shows while the coach types a new rate for one of their sports, before
  # anything changes: the ways to apply it, each weekly lesson with what the new rate does to it,
  # the earliest day a rise can start, and lines for the lessons that keep their price. starts_on
  # (optional) shows a later start for a rise.
  class Preview
    CHOICES = [
      { key: "new_bookings", label: "New bookings only" },
      { key: "all_series", label: "All weekly lessons and new bookings" },
      { key: "some_series", label: "Some weekly lessons and new bookings" }
    ].freeze

    def initialize(coach_profile, coach_sport, params, now:)
      @plan = Plan.new(coach_profile, coach_sport, params.slice(:hourly_rate_cents, :starts_on), now: now)
    end

    def call
      names = Copy.line_names(@plan.series.map { _1.learner.name })
      { sport: { id: @plan.coach_sport.id, name: @plan.sport_name },
        hourly_rate_cents: @plan.rate_cents, rate_label: Lines.rate(@plan.rate_cents),
        previous_rate_label: @plan.previous_rate_cents && Lines.rate(@plan.previous_rate_cents),
        earliest_rise_on: @plan.earliest_rise_on.iso8601, rises_from_on: @plan.rises_from.to_date.iso8601,
        choices: CHOICES,
        series: @plan.series.map { series_row(_1, names) },
        shown: @plan.shown,
        lines: lines }
    end

    private

    def series_row(series, names)
      kind = @plan.kind(series)
      { id: series.id, student: names.fetch(series.learner.name), when: Lines.series_when(series),
        rate_label: Lines.rate(series.rate_cents), change: kind, line: Lines.series_line(kind, @plan),
        planned_line: series.next_rate_from && Lines.planned(series.next_rate_cents, series.next_rate_from) }
    end

    def lines
      kinds = @plan.series.map { @plan.kind(_1) }
      [ ("Students in a weekly lesson you pick are told today. A rise reaches their lessons from " \
         "#{Copy.day(@plan.rises_from)}, and they can cancel the weekly lesson free. " \
         "Only a lesson already inside your cancellation window is still charged." if kinds.include?("rise")),
        ("Students in a weekly lesson you don't pick are told the new rate isn't for them." if kinds.include?("rise") && @plan.rise_for_new_bookings?),
        ("A lower price reaches a weekly lesson you pick from its next lesson." if kinds.include?("drop")),
        Lines.one_offs_keep(@plan.one_off_lessons.size, told: @plan.rise_for_new_bookings?),
        *Lines.packages(packages_that_follow),
        "Lesson links already sent keep their price." ].compact
    end

    # What Package.follow_rate! then changes, when the rate does.
    def packages_that_follow
      return 0 if @plan.rate_cents == @plan.previous_rate_cents

      Package.kept.where(coach_profile_id: @plan.coach_sport.coach_profile_id, sport_id: @plan.coach_sport.sport_id)
             .where.not(discount_percent: nil).count
    end
  end
end
