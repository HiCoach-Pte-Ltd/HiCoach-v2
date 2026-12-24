module Prices
  # The price rises a coach has told students of that haven't started yet, and calling one off: its
  # classes keep their rate, and their students are told the rise is off. The rate for new bookings
  # stays as it is; the coach sets it again to change it.
  class Planned
    def initialize(coach_profile, now:)
      @coach = coach_profile
      @now = now
    end

    def call
      changes = PriceChange.where(coach_profile: @coach, cancelled_at: nil).where("rises_from > ?", @now)
                           .includes(:sport, waiting_series: :learner).order(:rises_from, :created_at)
      { price_changes: changes.filter_map { summary(_1) } }
    end

    # Returns call.
    def cancel!(id)
      CoachLock.with(@coach) do
        change = PriceChange.find_by(id: id.to_s, coach_profile: @coach) ||
                 raise(::Requests::Refused.new("not_found", "That price rise isn't yours."))
        # Called off already (a second press after a lost answer): its students have been told.
        next if change.cancelled_at

        waiting = change.waiting_series.where("next_rate_from > ?", @now).to_a
        raise ::Requests::Refused.new("not_planned", Copy.refusal("not_planned")) if waiting.empty?

        told = waiting.map do |series|
          planned_rate = series.next_rate_cents
          SeriesRates.undo_rise(series)
          SeriesRates.cap_lowered(series, @now)
          Notify.record(user: series.payer, kind: "price_rise_cancelled", series: series,
                        data: { rate_cents: series.rate_cents, cancelled_rate_cents: planned_rate })
        end
        change.update!(cancelled_at: @now)
        Emails::PriceChange.send_for(@coach, change.sport, told)
      end
      call
    end

    private

    def summary(change)
      series = change.waiting_series.sort_by { [ _1.weekday, _1.start_minute ] }
      return if series.empty?

      names = Copy.line_names(series.map { _1.learner.name })
      { id: change.id, sport: change.sport.name, hourly_rate_cents: change.rate_cents, rate_label: Lines.rate(change.rate_cents),
        starts_on: change.rises_from.to_date.iso8601, line: Lines.planned(change.rate_cents, change.rises_from),
        series: series.map { { id: _1.id, student: names.fetch(_1.learner.name), when: Lines.series_when(_1) } } }
    end
  end
end
