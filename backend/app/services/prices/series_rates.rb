module Prices
  # Changing one recurring class's rate (Prices::Change and calling a rise off, Prices::Planned). Only
  # lessons not yet held change: booked lessons of the series still to come.
  module SeriesRates
    # Tells the series a rise is coming: lessons starting from `from` take the new rate, the ones
    # already created now and the ones created later (RecurringSeries#rate_for).
    def self.plan_rise(series, rate_cents, from, price_change)
      series.update!(next_rate_cents: rate_cents, next_rate_from: from, price_change: price_change)
      booked(series).where("starts_at >= ?", from).where.not(id: lowered).update_all(rate_cents: rate_cents, updated_at: Time.current)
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

      booked(series).where("starts_at >= ?", series.next_rate_from).where(rate_cents: series.next_rate_cents).where.not(id: lowered)
                    .update_all(rate_cents: series.rate_cents, updated_at: Time.current)
      series.update!(next_rate_cents: nil, next_rate_from: nil, price_change: nil)
    end

    # A week the coach lowered by itself never goes up again, since its student was told that price, but it never costs
    # more than the weekly lesson does then either: lowered from a planned S$90 to S$85, it is S$80 once the rise is off.
    # Called after a change, so a rise that replaces another leaves it at S$85.
    def self.cap_lowered(series, now)
      booked(series).where(id: lowered).where("starts_at > ?", now).find_each do |lesson|
        most = series.rate_for(lesson.starts_at)
        lesson.update!(rate_cents: most) if lesson.rate_cents > most
      end
    end

    # The lessons whose own price was lowered (Lessons::LowerPrice): their payers were told.
    def self.lowered = Notification.where(kind: "lesson_price_lowered").where.not(lesson_id: nil).select(:lesson_id)
    private_class_method :lowered

    def self.booked(series)
      Lesson.where(recurring_series: series, status: "confirmed")
    end
    private_class_method :booked
  end
end
