module Prices
  # Changing one recurring class's rate (Prices::Change and calling a rise off, Prices::Planned). Only
  # lessons not yet held change: booked lessons of the series still to come.
  module SeriesRates
    # Tells the series a rise is coming: lessons starting from `from` take the new rate, the ones
    # already created now and the ones created later (RecurringSeries#rate_for).
    def self.plan_rise(series, rate_cents, from, price_change)
      series.update!(next_rate_cents: rate_cents, next_rate_from: from, price_change: price_change)
      # Not one the coach lowered by itself (Lessons::LowerPrice): its student was told that price.
      booked(series).where("starts_at >= ?", from).where("rate_cents >= ?", series.rate_cents).update_all(rate_cents: rate_cents, updated_at: Time.current)
    end

    # A lower rate, from the series' next lesson.
    def self.drop(series, rate_cents, now)
      series.update!(rate_cents: rate_cents)
      booked(series).where("starts_at > ?", now).where("rate_cents > ?", rate_cents)
                    .update_all(rate_cents: rate_cents, updated_at: Time.current)
    end

    # Takes back a planned rise: its lessons go back to the series' rate.
    def self.undo_rise(series)
      return unless series.next_rate_from

      booked(series).where("starts_at >= ?", series.next_rate_from).where(rate_cents: series.next_rate_cents)
                    .update_all(rate_cents: series.rate_cents, updated_at: Time.current)
      series.update!(next_rate_cents: nil, next_rate_from: nil, price_change: nil)
    end

    def self.booked(series)
      Lesson.where(recurring_series: series, status: "confirmed")
    end
    private_class_method :booked
  end
end
