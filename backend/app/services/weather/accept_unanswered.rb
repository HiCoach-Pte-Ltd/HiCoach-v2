module Weather
  # A student's weather report the coach hasn't answered an hour after the lesson's or class's end is accepted
  # (spec, "Reports and contests", Joshua, 10 Dec 2026). Run every minute (LapseRequestsJob). One that fails is
  # reported and doesn't stop the others. One made before a class waits for HiCoach's staff instead (AskTheCoach).
  class AcceptUnanswered
    def initialize(now:)
      @now = now
    end

    # The reports accepted.
    def call
      due = StudentWeatherReport.waiting.includes(:lesson, group_class_place: :group_class).select { _1.answer_by <= @now }
      due.reject { _1.asks_staff? && _1.going? }.filter_map do |report|
        AnswerStudentReport.new(report.subject, agree: true, now: @now).call
      rescue Requests::Refused
        # Answered in the meantime.
        nil
      rescue StandardError => e
        Rails.error.report(e, handled: true, context: { weather_report_not_accepted: "#{report.subject.class} #{report.subject.id}" })
        nil
      end
    end
  end
end
