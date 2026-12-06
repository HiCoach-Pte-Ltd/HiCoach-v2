module Coach
  # The reschedule picker's sentences (Reschedule-pick board). Formats come from Copy.
  module RescheduleLines
    # What moving one lesson of a series leaves alone: "The series stays on Saturdays at 11:00 am."
    # nil for a one-off lesson.
    def self.scope_line(lesson)
      series = lesson.recurring_series
      return unless series

      usual_time = lesson.starts_at.in_time_zone.beginning_of_day + series.start_minute.minutes
      "The series stays on #{Copy.weekday_plural(series.weekday)} at #{Copy.time(usual_time)}."
    end
  end
end
