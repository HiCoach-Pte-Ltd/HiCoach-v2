module Weather
  # A student's weather report the coach hasn't answered an hour after the lesson's end is accepted
  # (spec, "Reports and contests", Joshua, 10 Dec 2026). Run every minute (LapseRequestsJob). One that fails is
  # reported and doesn't stop the others.
  class AcceptUnanswered
    def initialize(now:)
      @now = now
    end

    # The reports accepted.
    def call
      due = StudentWeatherReport.waiting.joins(:lesson)
                                .where(lessons: { ends_at: ..(@now - StudentWeatherReport::ANSWER_HOURS.hours) })
                                .includes(:lesson)
      due.filter_map do |report|
        AnswerStudentReport.new(report.lesson, agree: true, now: @now).call
      rescue Requests::Refused
        # Answered in the meantime.
        nil
      rescue StandardError => e
        Rails.error.report(e, handled: true, context: { weather_report_not_accepted: "Lesson #{report.lesson_id}" })
        nil
      end
    end
  end
end
