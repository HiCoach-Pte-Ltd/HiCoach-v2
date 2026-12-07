# The cancellation window a lesson or series was booked with (spec, "Cancellations" and "Coach set-up,
# 7 Dec 2026"): a number of hours before the start, or a time the night before
# (cancellation_night_before_minute, minutes after midnight, Singapore time), which then replaces the
# hours. A lesson keeps the window it was booked with when the coach changes theirs (rule 11 of the
# plan review).
module CancellationWindow
  extend ActiveSupport::Concern

  MINUTES_IN_DAY = 24 * 60

  included do
    validates :cancellation_window_hours, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
    validates :cancellation_night_before_minute, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than: MINUTES_IN_DAY },
                                                 allow_nil: true
  end

  # When the window closes for a lesson that starts at starts_at: after it, cancelling is late.
  def cancellation_window_closes_before(starts_at)
    CancellationWindow.closes_at(starts_at, hours: cancellation_window_hours, night_before_minute: cancellation_night_before_minute)
  end

  # How a sentence names the window: "24-hour cancellation window", or "cancellation window (from
  # 8 pm the night before)".
  def cancellation_window_name
    if cancellation_night_before_minute
      "cancellation window (from #{CancellationWindow.clock(cancellation_night_before_minute)} the night before)"
    else
      "#{cancellation_window_hours}-hour cancellation window"
    end
  end

  def self.closes_at(starts_at, hours:, night_before_minute:)
    return starts_at - hours.hours unless night_before_minute

    (starts_at.in_time_zone.to_date - 1).in_time_zone + night_before_minute.minutes
  end

  # 1200 -> "8 pm", 1230 -> "8:30 pm", 0 -> "12 am".
  def self.clock(minute)
    time = Date.new(2026, 1, 1).in_time_zone + minute.minutes
    time.min.zero? ? time.strftime("%-l %P") : time.strftime("%-l:%M %P")
  end
end
