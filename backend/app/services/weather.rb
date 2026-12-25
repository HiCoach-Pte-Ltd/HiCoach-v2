# Weather stopping a lesson (spec, "Weather"): the time played is the minutes from the start to when
# play stopped, rounded up to the coach's step and never more than the lesson's length; the student
# gets credit for the rest. A coach can report weather from the start until the lesson's end. The same
# sums serve a group class (GroupClasses::WeatherStop), which has a start, an end and a length too.
module Weather
  # The times a coach can pick are every 5 minutes.
  STOP_INTERVAL_MINUTES = 5

  # The lesson's step (15, 20, 30 or 60 minutes, or WeatherReport::WHOLE_LESSON): the coach's setting when it was booked, which the
  # lesson keeps (rule 11 of the plan review, 5 Dec 2026).
  def self.step_minutes_for(lesson)
    lesson.weather_step_minutes
  end

  # Minutes played if play stopped at stopped_at: from the start, rounded up to the step, at most the
  # lesson's length (a time before the start is nothing played).
  # With the whole-lesson choice, any stop counts the whole lesson as played, even 1 minute in.
  def self.played_minutes(lesson, stopped_at:, step_minutes:)
    return lesson.duration_minutes if step_minutes == WeatherReport::WHOLE_LESSON

    elapsed = [ ((stopped_at - lesson.starts_at) / 60.0).ceil, 0 ].max
    [ (elapsed.fdiv(step_minutes).ceil * step_minutes), lesson.duration_minutes ].min
  end

  # What counts as played, after the time weather stopped play: ": 30 min played.", ": nothing played.", or for a coach who
  # counts the whole lesson ". The whole lesson counts as played.", as nobody played an hour by 9:20 am.
  def self.played_words(played_minutes, unplayed_minutes)
    return ". The whole lesson counts as played." if unplayed_minutes.zero?

    ": #{played_minutes.zero? ? 'nothing' : Copy.duration(played_minutes)} played."
  end

  # How time played is rounded, for the coach: what is "lesson" or "class".
  def self.step_line(step_minutes, what)
    return "You count the whole #{what} as played when weather stops it." if step_minutes == WeatherReport::WHOLE_LESSON

    "Time played rounds up to the next #{step_minutes} minutes."
  end

  # The same for the student or parent, before they book (spec, "Weather"). what: "the lesson", "a lesson" or "a class". A
  # stopped lesson gives credit for the rest; a class gives none, so less is paid for it. pays: "Lisa pays"
  # to the parent who doesn't.
  def self.booking_line(step_minutes, what, pays: "you pay")
    noun = what.split.last
    # Stopped before it starts, none of it counts, also by the whole-lesson rule.
    if step_minutes == WeatherReport::WHOLE_LESSON
      outcome = noun == "class" ? "the price stays the same" : "no credit comes back"
      return "If weather stops #{what} once it has started, the whole #{noun} counts as played, so #{outcome}."
    end

    step = step_minutes == 60 ? "hour" : "#{step_minutes} minutes"
    rule = if noun == "class" then "#{pays} for the time played, rounded up to the next #{step}"
    else "time played rounds up to the next #{step} and the rest comes back as credit"
    end
    "If weather stops #{what}, #{rule}."
  end

  # Refuses (not_reportable) unless the lesson is confirmed, has not ended and has no report. A
  # student's report the coach hasn't answered counts: the coach answers it instead (spec, "Weather
  # reports, coach no-show and contests"), and so does their report that the coach didn't show up.
  def self.check_open!(lesson, now:)
    why = if lesson.status != "confirmed" || now >= lesson.ends_at || lesson.weather_report then "not_reportable"
    elsif student_report_waiting?(lesson) then "answer_weather_first"
    elsif NoShows.waiting?(lesson) then "answer_no_show_first"
    end
    raise Requests::Refused.new("not_reportable", Copy.refusal(why)) if why
  end

  # Whether a student's weather report on the lesson, or for the place in a class, waits for the coach's answer.
  def self.student_report_waiting?(subject) = StudentWeatherReport.waiting.about(subject).exists?

  # The times play could have stopped, every 5 minutes from the start to the earlier of now and the
  # end, keeping those that leave credit to give back (with the whole-lesson choice none do, so every
  # time is kept and the report gives nothing back): [{stopped_at:, played_minutes:, unplayed_minutes:}].
  # None before the start.
  def self.stop_times(lesson, now:, step_minutes:)
    last = [ now, lesson.ends_at ].min
    times = (0..).lazy.map { lesson.starts_at + (_1 * STOP_INTERVAL_MINUTES).minutes }.take_while { _1 <= last }
    times.to_a.filter_map do |time|
      played = played_minutes(lesson, stopped_at: time, step_minutes: step_minutes)
      next if played >= lesson.duration_minutes && step_minutes != WeatherReport::WHOLE_LESSON

      { stopped_at: time, played_minutes: played, unplayed_minutes: lesson.duration_minutes - played }
    end
  end
end
