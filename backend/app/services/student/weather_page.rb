module Student
  # The page that reports weather on a lesson, hicoach.app/home/lessons/<id>/weather (spec,
  # "Weather reports, coach no-show and contests", Joshua, 10 Dec 2026). Before the lesson starts it
  # asks the coach to cancel for the weather; during the lesson it asks when weather stopped play.
  # Every sentence is written here; the view shows it as given.
  class WeatherPage
    # One time play could have stopped: value (ISO 8601), time ("10:20 am") and what comes back ("40 min
    # back", or nil), which hicoach.app shows one under the other and the app as one label.
    Choice = Data.define(:value, :time, :back) do
      def label = [ time, back ].compact.join(" · ")
    end

    def initialize(lesson, now:)
      @lesson = lesson
      @now = now
    end

    def lesson_path = "/home/lessons/#{@lesson.id}"
    def path = "#{lesson_path}/weather"
    def before_start? = @now < @lesson.starts_at

    def title
      before_start? ? "Ask #{coach_first_name} to cancel for the weather?" : "When did weather stop play?"
    end

    def intro_lines
      [ what_happens, answer_line ]
    end

    # The times to pick from, during the lesson; none before it starts.
    def choices
      Weather::StudentReport.stop_times(@lesson, now: @now).map do |stop|
        Choice.new(value: stop[:stopped_at].in_time_zone.iso8601, time: Copy.time(stop[:stopped_at]), back: note_for(stop))
      end
    end

    def button = before_start? ? "Ask to cancel" : "Report weather"
    def keep_label = "Back to the lesson"

    # Refuses (not_reportable, as Weather::StudentReport does) unless weather can be reported on the lesson now.
    # hicoach.app's page goes back to the lesson instead; the app's API says why.
    def self.check_open!(lesson, now:)
      return if Weather::StudentReport.open?(lesson, now: now)

      raise Requests::Refused.new("not_reportable", Copy.refusal("student_not_reportable"))
    end

    # The time picked, as sent (ISO 8601); nil when none was sent, it isn't text or it can't be read. NUL
    # characters are taken out first.
    def self.stopped_at_sent(value)
      Time.zone.iso8601(value.delete("\u0000")) if value.is_a?(String)
    rescue ArgumentError
      nil
    end

    # After the report is made.
    def self.done_notice(lesson, phone: true)
      coach = Copy.first_name(lesson.coach_profile.user.name)
      "#{coach} has your weather report. #{AnswerLine.words(coach, phone: phone)}"
    end

    # "12:00 pm" today, or "Sun 13 Dec, 12:30 am" on another day.
    def self.at(time, now:)
      time.in_time_zone.to_date == now.in_time_zone.to_date ? Copy.time(time) : Copy.day_time(time)
    end

    private

    def coach_first_name = Copy.first_name(@lesson.coach_profile.user.name)
    def free? = Cancellations::Rules.free?(@lesson)
    def payment = @payment ||= Lessons::Payment.new(@lesson, now: @now)

    # "The lesson is still charged", or what is true when credit pays all of it, or nobody pays.
    # Before the start the lesson is cancelled, so a distance charge for a trip that then doesn't happen isn't taken.
    def still_paid(lesson)
      card = before_start? ? payment.no_trip_card_cents : payment.card_cents
      return "Nothing is charged" if payment.credit_minutes.zero? && card.zero?

      card.zero? ? "The lesson's credit is still used" : "#{lesson} is still charged"
    end

    def whole_lesson? = Weather.step_minutes_for(@lesson) == WeatherReport::WHOLE_LESSON

    def note_for(stop)
      back = free? ? 0 : stop[:unplayed_minutes]
      "#{Copy.duration(back)} back" if back.positive?
    end

    def once_paid = Credits::AfterPayment.once_paid(@lesson, now: @now)

    def what_happens
      if before_start?
        back = free? ? "Nothing is charged." : "#{still_paid('It')}, and the whole #{Copy.duration(@lesson.duration_minutes)} " \
                                               "comes back as credit for booked or new lessons with #{coach_first_name}#{once_paid}."
        "If #{coach_first_name} agrees, the lesson is cancelled for the weather. #{back}"
      elsif free? then "This lesson is free, so no credit comes back."
      elsif whole_lesson?
        "#{coach_first_name} counts the whole lesson as played when weather stops it, so no credit comes back."
      else
        "#{still_paid('The lesson')}, and the time not played comes back as credit for booked or new lessons with #{coach_first_name}#{once_paid}."
      end
    end

    def answer_line
      answer_by = @lesson.ends_at + StudentWeatherReport::ANSWER_HOURS.hours
      "#{coach_first_name} can agree or say no until #{self.class.at(answer_by, now: @now)}. " \
        "If #{coach_first_name} doesn't answer by then, #{silence}."
    end

    def silence = "your report is accepted"
  end
end
