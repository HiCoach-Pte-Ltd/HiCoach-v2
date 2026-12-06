# Weather stopping a lesson (spec, "Weather"): the time played is the minutes from the start to when
# play stopped, rounded up to the coach's step and never more than the lesson's length; the student
# gets credit for the rest. A coach can report weather from the start until the lesson's end.
module Weather
  DEFAULT_STEP_MINUTES = 15
  # The times a coach can pick are every 5 minutes.
  STOP_INTERVAL_MINUTES = 5

  # The coach's step (15, 20, 30 or 60 minutes). The setting comes with coach settings; until then
  # every coach has the spec's default. The one method that changes then.
  def self.step_minutes_for(_coach_profile)
    DEFAULT_STEP_MINUTES
  end

  # Minutes played if play stopped at stopped_at: from the start, rounded up to the step, at most the
  # lesson's length (a time before the start is nothing played).
  def self.played_minutes(lesson, stopped_at:, step_minutes:)
    elapsed = [ ((stopped_at - lesson.starts_at) / 60.0).ceil, 0 ].max
    [ (elapsed.fdiv(step_minutes).ceil * step_minutes), lesson.duration_minutes ].min
  end

  # Refuses (not_reportable) unless the lesson is confirmed, has not ended and has no report.
  def self.check_open!(lesson, now:)
    return if lesson.status == "confirmed" && now < lesson.ends_at && lesson.weather_report.nil?

    raise Requests::Refused.new("not_reportable", Copy.refusal("not_reportable"))
  end

  # The times play could have stopped, every 5 minutes from the start to the earlier of now and the
  # end, keeping those that leave credit to give back: [{stopped_at:, played_minutes:, unplayed_minutes:}].
  # None before the start.
  def self.stop_times(lesson, now:, step_minutes:)
    last = [ now, lesson.ends_at ].min
    times = (0..).lazy.map { lesson.starts_at + (_1 * STOP_INTERVAL_MINUTES).minutes }.take_while { _1 <= last }
    times.to_a.filter_map do |time|
      played = played_minutes(lesson, stopped_at: time, step_minutes: step_minutes)
      next if played >= lesson.duration_minutes

      { stopped_at: time, played_minutes: played, unplayed_minutes: lesson.duration_minutes - played }
    end
  end
end
