module Coach
  # The reschedule picker's sentences (Reschedule-pick board, the approved wording change and "Undrawn
  # copy" in the slice 2 plan). Formats come from Copy; the app shows the lines as given.
  module RescheduleLines
    # What moving one lesson of a series leaves alone: "The series stays on Saturdays at 11:00 am."
    # nil for a one-off lesson.
    def self.scope_line(lesson)
      series = lesson.recurring_series
      return unless series

      usual_time = lesson.starts_at.in_time_zone.beginning_of_day + series.start_minute.minutes
      "The series stays on #{Copy.weekday_plural(series.weekday)} at #{Copy.time(usual_time)}."
    end

    # Under the picker: "Lisa gets the new time to accept. Until Lisa accepts, Chloe's lesson stays at
    # Sat 12 Dec, 11:00 am." A learner who pays for themselves: "... Until Priya accepts, the lesson
    # stays at Sun 13 Dec, 8:00 am."
    def self.pending(lesson)
      payer = Copy.first_name(lesson.payer.name)
      whose = lesson.learner.user_id == lesson.payer_id ? "the lesson" : "#{Copy.first_name(lesson.learner.name)}'s lesson"
      "#{payer} gets the new time to accept. Until #{payer} accepts, #{whose} stays at #{Copy.day_time(lesson.starts_at)}."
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
    # series holding it ("Ravi Nair's series"); nil otherwise.
    def self.slot(state, learner_name)
      case state
      when "lesson" then learner_name
      when "series" then "#{learner_name}'s series"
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
