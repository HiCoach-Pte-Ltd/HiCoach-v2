module Coach
  # The reschedule picker's sentences (Reschedule-pick board, the approved wording change and "Undrawn
  # copy" in the slice 2 plan). Formats come from Copy; the app shows the lines as given.
  module RescheduleLines
    ALL_LATER = "This and all future lessons.".freeze

    # What moving one lesson of a series leaves alone: "The weekly lesson stays on Saturdays at 11:00 am."
    # During a period, the period's day and time ("…on Sundays at 9:00 am."). nil for a one-off lesson.
    def self.scope_line(lesson)
      pattern = pattern_start(lesson)
      return unless pattern

      "The weekly lesson stays on #{Copy.weekday_plural(pattern.to_date.cwday)} at #{Copy.time(pattern)}."
    end

    # Where the lesson's week sits in its series' weekly pattern (its usual time, shifted by any period
    # covering it), or nil for a one-off lesson.
    def self.pattern_start(lesson)
      series = lesson.recurring_series
      series && Series::Occurrences.new(series).pattern_start(lesson.series_usual_starts_at)
    end

    # The start, in the pattern, of the lesson's weekly lesson in the week of a usual date: Fri 5 Feb, 4:30 pm for
    # Sat 6 Feb once the weekly lesson has moved to Fridays for good. The usual dates never change, so this
    # is how a week is named.
    def self.week_start(lesson, usual_on)
      series = lesson.recurring_series
      Series::Occurrences.new(series).pattern_start(usual_on.in_time_zone + series.start_minute.minutes)
    end

    # The lesson a week of a change (RescheduleRequestWeek) names. While the change waits, it is on the day the pattern
    # has now; once it is accepted the pattern has the new day, so it keeps its usual date.
    def self.changed_week(request, week)
      request.status == "waiting" ? week_start(request.lesson, week.usual_starts_at.in_time_zone.to_date) : week.usual_starts_at
    end

    # A change for a period, from the lesson's week: "From Sat 12 Dec until Sat 2 Jan. After that, back to
    # Saturdays at 11:00 am." until_on is a usual date; the days said are the ones the lessons are on now.
    def self.period(lesson, until_on)
      "From #{Copy.day(pattern_start(lesson))} until #{Copy.day(week_start(lesson, until_on))}. #{back(week_start(lesson, until_on + 7))}"
    end

    def self.back(back_at) = "After that, back to #{Copy.weekday_plural(back_at.to_date.cwday)} at #{Copy.time(back_at)}."

    # Under a date a period can end on: "After it, Chloe's lessons go back to Saturdays at 11:00 am."
    # back_at: the first week after that date, in the pattern.
    def self.until_caption(learner_first_name, back_at)
      "After it, #{learner_first_name}'s lessons go back to #{Copy.weekday_plural(back_at.to_date.cwday)} at #{Copy.time(back_at)}."
    end

    # A change for good, once a time is chosen: "From Sun 13 Dec, every Sun at 9:00 am." The date is the first
    # new lesson's own, which can be before the lesson that moves.
    def self.all_later(new_starts_at)
      "From #{Copy.day(new_starts_at)}, #{every(new_starts_at)}."
    end

    # "every Sun at 9:00 am"
    def self.every(starts_at)
      "every #{Copy.weekday_short(starts_at.in_time_zone.to_date.cwday)} at #{Copy.time(starts_at)}"
    end

    # A week taken at the new time, named by the date it would fall on: "Sun 20 Dec is taken".
    def self.taken_week(new_starts_at)
      "#{Copy.day(new_starts_at)} is taken"
    end

    # Picking another time for a taken week: "Another time for Sun 20 Dec".
    def self.week_title(new_starts_at)
      "Another time for #{Copy.day(new_starts_at)}"
    end

    # A suggested time: "Sun 20 Dec, 8:00 am".
    def self.suggestion(starts_at)
      Copy.day_time(starts_at)
    end

    # Under the picker: "Lisa gets the new time to accept. Until Lisa accepts, Chloe's lesson stays on
    # Sat 12 Dec, 11:00 am." A learner who pays for themselves: "... Until Priya accepts, the lesson
    # stays on Sun 13 Dec, 8:00 am."
    def self.pending(lesson)
      payer = Copy.first_name(lesson.payer.name)
      whose = lesson.learner.user_id == lesson.payer_id ? "the lesson" : "#{Copy.first_name(lesson.learner.name)}'s lesson"
      Copy.sentences("#{payer} gets the new time to accept. Until #{payer} accepts, #{whose} stays on #{Copy.day_time(lesson.starts_at)}.")
    end

    # After each day in the picker's heading ("Sun 13 Dec · 1-hour lessons"): "1-hour lessons",
    # "90-minute lessons", "2-hour lessons".
    def self.length_line(lesson)
      "#{Copy.lesson_length(lesson.duration_minutes)} lessons"
    end

    # The primary button for a free slot: "Send Sun 13 Dec, 9:00 am to Lisa".
    def self.send_button(starts_at, lesson)
      "Send #{Copy.day_time(starts_at)} to #{Copy.first_name(lesson.payer.name)}"
    end

    # What takes a slot, under its time: the learner of a lesson ("Priya Lim", as drawn) or of a
    # series holding it ("Ravi Nair's weekly lesson"); nil otherwise.
    def self.slot(state, learner_name)
      case state
      when "lesson" then learner_name
      when "series" then "#{learner_name}'s weekly lesson"
      end
    end

    # "Your Sunday hours: 7:00 am – 11:00 am"; two blocks: "... 7:00 am – 10:00 am and 5:00 pm – 9:00 pm".
    # nil on a day off. hours: [[starts_at, ends_at]].
    def self.hours(date, hours)
      return if hours.empty?

      spans = hours.map { |from, to| "#{Copy.time(from)} – #{Copy.time(to)}" }
      "Your #{Copy::WEEKDAY_NAMES.fetch(date.cwday - 1)} hours: #{spans.to_sentence(two_words_connector: ' and ', last_word_connector: ' and ')}"
    end

    # "No free times on Sun 13 Dec."
    def self.no_free(date)
      "No free times on #{Copy.day(date)}."
    end

    # "Next free day: Mon 14 Dec"
    def self.next_free_button(date)
      "Next free day: #{Copy.day(date)}"
    end
  end
end
