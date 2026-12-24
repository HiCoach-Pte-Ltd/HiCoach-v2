module GroupClasses
  # What is said about a student's weather report in a class (StudentWeatherReport), to the coach and to the students.
  # The coach's yes counts for everybody in it, as when the coach reports the weather (WeatherStop, Cancel).
  class StudentWeatherWords
    def initialize(report, now:)
      @report = report
      @class = report.occasion
      @now = now
    end

    # "Lisa reported that weather stopped play at 8:30 am. If you agree, it counts for the whole class. 30 min counts
    # as played. Each student pays S$25 instead of S$50. ..."
    def coach_line
      return "#{reporter} asks you to cancel the class for the weather. If you agree before it starts, it is cancelled and nobody is charged for it.#{monthly_note}" if before?

      what = if @report.before_start? then "#{reporter} asked before the class to cancel it for the weather."
      else "#{reporter} reported that weather stopped play at #{Copy.time(@report.stopped_at)}."
      end
      stop = WeatherStop.new(@class, now: @now)
      [ what, "If you agree, it counts for the whole class.", *stop.lines(stop.played_minutes(@report)) ].join(" ")
    end

    # "Answer by 10:00 am. If you don't, it is accepted." Or that HiCoach asks, for a report made before the class.
    def answer_by_line
      return Coach::LessonDetailLines.student_weather_answer_by(@report) unless @report.asks_staff?
      return "HiCoach is asking you about it. Nobody is charged until you answer." if @now >= @report.answer_by

      "Answer by #{Copy.time(@report.answer_by)}. If you don't, HiCoach asks you, and nobody is charged until you answer."
    end

    # The notice to the coach: "Lisa reported that weather stopped play at 8:30 am in Beginners' clinic on Wed 16 Dec."
    def notice_line
      return "#{reporter} asks you to cancel #{@class.shown_title} on #{Copy.day_time(@class.starts_at)} for the weather." if @report.before_start?

      "#{reporter} reported that weather stopped play at #{Copy.time(@report.stopped_at)} in #{@class.shown_title} on #{Copy.day(@class.starts_at)}."
    end

    # While it waits, for anyone in the class. Another family's name is never said.
    def waiting_line(user)
      who = if @report.reported_by_id == user.id then "You"
      elsif Family.places(user).exists?(id: @report.group_class_place_id) then reporter
      else "Another student"
      end
      what = @report.before_start? ? "asked #{coach} to cancel the class for the weather" : "reported that weather stopped play at #{Copy.time(@report.stopped_at)}"
      return "#{who} #{what}. #{coach} hasn't answered, so HiCoach is asking. Nobody is charged until then." if @report.asks_staff? && @now >= @report.answer_by

      "#{who} #{what}. #{coach} can agree or say no until #{Student::WeatherPage.at(@report.answer_by, now: @now)}. " \
        "If #{coach} doesn't answer by then, #{@report.asks_staff? ? "HiCoach asks, and nobody is charged until #{coach} answers" : 'the report is accepted'}."
    end

    # The coach said no, for the family that reported it.
    def declined_line = "#{coach} said no to the weather report, so #{declined_outcome}."
    def declined_outcome = @now < @class.starts_at ? "the class goes ahead as booked" : "the class is charged in full"

    private

    def before? = @report.before_start? && @now < @class.starts_at
    def reporter = Copy.first_name(@report.reported_by.name)
    def coach = Copy.first_name(@class.coach_profile.user.name)
    def monthly_note = (" Students who pay monthly get nothing back." if @class.shown_places.any? { _1.monthly && _1.status == "confirmed" })
  end
end
