module Student
  # The page where a student asks to move a lesson, hicoach.app/home/lessons/<id>/move (spec,
  # "Rescheduling" and "Student side, 8 Dec 2026"). A lesson of a weekly series first asks what to
  # move (this lesson only, until a date, or this and all future lessons); "until a date" then asks
  # the date. Then the coach's free times, as long as the lesson and not sooner than the coach's
  # minimum notice, leaving the coach's travel time around other lessons:
  # - one lesson: suggestions first (Suggestions::OtherTimes: free times on the lesson's day, then its time on
  #   other days), then every day up to the last the coach's own picker shows; the student ticks one or
  #   more and the coach accepts one;
  # - a change to the weekly lesson: the days within 6 days of this week's usual one (a change moves
  #   each week by less than a week), one time to pick, each naming the later weeks it would leave
  #   out because the coach isn't free then.
  # Every sentence is written here; the view shows it as given.
  class MovePage
    Day = Data.define(:label, :slots)
    # value: what the form sends (ISO 8601). note: the weeks a weekly change at this time leaves out.
    # busy: the student's own calendar has something then (BusyTimes); it can still be picked.
    Slot = Data.define(:label, :value, :note, :busy)

    # What "Busy for you" means, while any of days has a time marked so; else nil.
    def self.busy_line(days, busy) = (busy.line if days.any? { |day| day.slots.any?(&:busy) })
    # A long list of days shows a few, and the rest behind a button that opens them in place: its first few
    # (SkippedWeekPage), or the ones around the lesson (this page). Every time stays in the form.
    FIRST_DAYS = 3

    # What folds a long list of days, for the app; nil when they all show. first: the index of the first day that
    # shows (first_shown), with the days before it behind earlier_label and the ones after behind later_label, each
    # nil when it has none. more_label counts both, for an app from before 23 Dec 2026: it starts at the first day.
    def self.fold(days, first: 0)
      return if days.size <= FIRST_DAYS

      later = days.size - first - FIRST_DAYS
      { first_shown: first, first_days: FIRST_DAYS, earlier_label: (earlier_days_label(first) if first.positive?),
        later_label: (more_days_label(later) if later.positive?), more_label: more_days_label(days.size - FIRST_DAYS),
        fewer_label: FEWER_DAYS_LABEL }
    end

    # "Show 1 more day", "Show 18 more days".
    def self.more_days_label(count) = "Show #{count} more #{'day'.pluralize(count)}"
    def self.earlier_days_label(count) = "Show #{count} earlier #{'day'.pluralize(count)}"
    # The same button once they are open.
    FEWER_DAYS_LABEL = "Show fewer days".freeze

    attr_reader :lesson, :scope, :until_on

    # user: who is asking, whose own calendar marks the times they are busy. scope: this_lesson, until or all_later; nil while a lesson of a weekly series hasn't picked.
    # until_on: the Date a change for a period ends on; nil until one of the choices is picked.
    def initialize(lesson, user, now:, scope: nil, until_on: nil)
      @lesson = lesson
      @user = user
      @busy = BusyTimes.new(user, now: now)
      @coach = lesson.coach_profile
      @now = now
      @scope = scope.presence_in(RescheduleRequest::SCOPES)
      @scope = "this_lesson" unless series?
      @until_on = until_on if @scope == "until" && until_dates.include?(until_on)
    end

    def coach_first_name = Copy.first_name(@coach.user.name)
    def lesson_path = "/home/lessons/#{@lesson.id}"
    def move_path = "#{lesson_path}/move"

    def shown = Reschedules::Ask.shown(@lesson)

    def series? = Reschedules::Ask.series?(@lesson)
    def series_change? = Reschedules::Ask::SERIES_SCOPES.include?(@scope)

    # A lesson of a weekly series first picks what to move.
    def ask_scope? = @scope.nil?

    def scope_question = "What do you want to move?"

    # [scope, label, what it means] for the three buttons.
    def scope_choices
      [ [ "this_lesson", "This lesson only", "The weekly lesson stays on #{weekly_time}." ],
        [ "until", "Until a date", "The lessons up to a date you pick move, then go back to #{weekly_time}." ],
        [ "all_later", "This and all future lessons", "The weekly lesson moves for good." ] ]
    end

    # A change for a period next picks the date it ends on.
    def ask_until? = @scope == "until" && @until_on.nil?

    def until_question = "Until when?"
    def until_label = "Last lesson to move"
    def continue_label = "Continue"
    def until_hint = "The lessons from #{Copy.day(@lesson.starts_at)} to the date you pick move. After it they go back to #{weekly_time}."

    # [what the form sends, label] for each date a period can end on.
    def until_choices = until_dates.map { [ _1.iso8601, week_day(_1) ] }

    def title
      case @scope
      when "all_later" then "Move every lesson from #{Copy.day(@lesson.starts_at)}"
      when "until" then @until_on ? "Move the lessons from #{Copy.day(@lesson.starts_at)} to #{week_day(@until_on)}" : until_question
      when nil then scope_question
      else "Move #{Copy.day_time(@lesson.starts_at)}"
      end
    end

    # The sentences under the title.
    def intro_lines
      return [ pick_line, "Until #{coach_first_name} accepts, the lesson stays on #{Copy.day_time(@lesson.starts_at)}. Moving a lesson is free.",
               late_line, card_first_line ].compact unless series_change?

      [ (ChangeLines.period(@lesson, @until_on) if @scope == "until"),
        "Pick the new time for #{Copy.day(@lesson.starts_at)}'s lesson: the later ones move with it. #{coach_first_name} accepts it, or declines.",
        "Until #{coach_first_name} accepts, the lessons stay on #{weekly_time}. Moving a lesson is free.",
        late_line, card_first_line ].compact
    end

    # One time only: the form shows round buttons instead of tick boxes.
    def one_time? = series_change? || limit == 1

    # The days with a free time, earliest first. For a change to the weekly lesson, raises
    # Requests::Refused when it can't be asked for now (another change is waiting on the series).
    def days
      @days ||= series_change? ? series_days : lesson_days
    end

    # Of days, the index of the first that shows at once: the day before the lesson's, so the days around it do.
    def first_shown
      after = days.index { |day| Time.zone.iso8601(day.slots.first.value) >= @lesson.starts_at.in_time_zone.beginning_of_day } || days.size
      (after - 1).clamp(0, [ days.size - FIRST_DAYS, 0 ].max)
    end

    # Free times near the lesson's, each with its day, as another time for a skipped week suggests them; none for a
    # change to the weekly lesson, which is picked within 6 days anyway, and none on a day the student is away.
    def suggestions
      return [] if series_change?

      @suggestions ||= begin
        free = days.flat_map(&:slots).map(&:value).to_set
        Suggestions::OtherTimes.new(@coach, starts_at: @lesson.starts_at, ends_at: @lesson.ends_at, now: @now,
                                            dates: StudentHolidays.at_home(dates, @lesson.learner, @coach),
                                            ignore_lesson: @lesson, diary: diary, travel_minutes: @coach.travel_minutes).call
                               .map { slot(Copy.day_time(_1.starts_at), _1.starts_at) }
                               .select { free.include?(_1.value) }
      end
    end

    # The suggestions as a day of their own, or nil.
    def suggested = (Day.new(label: SkippedWeekPage::SUGGESTED_LABEL, slots: suggestions) if suggestions.any?)

    def busy_line = self.class.busy_line(days, @busy)

    def none_line
      return "#{coach_first_name} has no free times that week. Message #{coach_first_name} to find a time." if series_change?

      "#{coach_first_name} has no free times before #{Copy.day(Coach::RescheduleOptions.last_date(@now) + 1)}. " \
        "Message #{coach_first_name} to find a time."
    end

    def chat_path = "/chat/#{@coach.slug}"
    def note_label = "Note for #{coach_first_name} (optional)"
    def note_max = Reschedules::Ask::NOTE_MAX_LENGTH
    def button = "Ask #{coach_first_name}"
    def keep_label = "Keep the lesson as it is"
    def message_label = "Message #{coach_first_name}"

    # What the lesson's page says once the request is sent.
    def self.sent_notice(lesson)
      coach = Copy.first_name(lesson.coach_profile.user.name)
      "#{coach} has your request. Until #{coach} accepts, the lesson stays on #{Copy.day_time(lesson.starts_at)}."
    end

    private

    # Both read off the times shown.
    def late_line = LateNewTime.line(@lesson, @user, starts, accepts: "#{coach_first_name} accepts", now: @now)
    def card_first_line = CardFirst.line(@lesson, @user, times_shown, accepts: "#{coach_first_name} accepts", now: @now)
    def starts = days.flat_map(&:slots).map { Time.zone.iso8601(_1.value) }
    def times_shown = starts.map { RescheduleRequest::OfferedTime.new(_1, _1 + @lesson.duration_minutes.minutes) }

    def limit = @coach.reschedule_times_limit
    def today = @now.in_time_zone.to_date
    def earliest = Reschedules::Ask.earliest(@coach, @now)
    def usual_on = @lesson.series_usual_starts_at.in_time_zone.to_date

    def until_dates
      @until_dates ||= series? ? Coach::SeriesChangeOptions.until_offered(@lesson) : []
    end

    def pick_line
      if one_time? then "Pick a time that suits you. #{coach_first_name} accepts it, or declines."
      elsif limit then "Pick up to #{limit} times that suit you. #{coach_first_name} accepts one of them, or declines."
      else "Pick one or more times that suit you. #{coach_first_name} accepts one of them, or declines."
      end
    end

    # "Fri 5 Feb": the day the week of a usual date has its lesson.
    def week_day(usual_on) = Copy.day(Coach::RescheduleLines.week_start(@lesson, usual_on))

    # "Saturdays at 11:00 am": where this week sits in the weekly lesson's pattern.
    def weekly_time
      pattern = Coach::RescheduleLines.pattern_start(@lesson)
      "#{Copy.weekday_plural(pattern.to_date.cwday)} at #{Copy.time(pattern)}"
    end

    def dates = today..Coach::RescheduleOptions.last_date(@now)
    def diary = @diary ||= Coach::FreeSlots::Diary.new(@coach, from: dates.first, to: dates.last)

    def lesson_days
      dates.filter_map do |date|
        slots = Coach::FreeSlots.new(@coach, date: date, length_minutes: @lesson.duration_minutes, now: @now,
                                             ignore_lesson: @lesson, diary: diary, travel_minutes: @coach.travel_minutes,
                                             step_minutes: Coach::FreeSlots::STUDENT_STEP).call[:slots]
        day(date, slots.select { _1[:state] == "free" }.map { [ Time.iso8601(_1[:starts_at]), nil ] })
      end
    end

    # The coach's series change picker (Coach::SeriesChangeOptions), a week at a time: only its free
    # times, each with the later weeks it would leave out.
    def series_days
      first = [ today, usual_on - (Coach::RescheduleOptions::DAYS - 1) ].max
      last = [ Coach::RescheduleOptions.last_date(@now), usual_on + (Coach::RescheduleOptions::DAYS - 1) ].min
      picker_days = first.step(last, Coach::RescheduleOptions::DAYS).flat_map do |from|
        Coach::SeriesChangeOptions.new(@coach, @lesson, scope: @scope, until_on: @until_on, from: from, now: @now,
                                        travel_minutes: @coach.travel_minutes, step_minutes: Coach::FreeSlots::STUDENT_STEP).call[:days]
      end
      picker_days.filter_map do |picker_day|
        date = Date.iso8601(picker_day[:date])
        free = picker_day[:slots].select { _1[:state] == "free" }
        day(date, free.map { [ Time.iso8601(_1[:starts_at]), left_out_line(_1[:taken_weeks], date) ] })
      end
    end

    # times: [[Time, note]]. nil when none is left after the coach's minimum notice.
    def day(date, times)
      times = times.select { |time, _| time >= earliest }
      return if times.empty?

      Day.new(label: Copy.day(date), slots: times.map { |time, note| slot(Copy.time(time), time, note) })
    end

    def slot(label, time, note = nil)
      Slot.new(label: label, value: time.in_time_zone.iso8601, note: note, busy: @busy.at?(time, time + @lesson.duration_minutes.minutes))
    end

    # "No lesson on Sun 27 Dec and Sun 3 Jan: Daniel isn't free then." The weeks are named by the
    # day their lesson would move to.
    def left_out_line(taken_weeks, date)
      return if taken_weeks.blank?

      shift = (date - usual_on).to_i
      days = taken_weeks.map { Copy.day(Date.iso8601(_1[:date]) + shift) }
      "No lesson on #{days.to_sentence(two_words_connector: ' and ', last_word_connector: ' and ')}: #{coach_first_name} isn't free then."
    end
  end
end
