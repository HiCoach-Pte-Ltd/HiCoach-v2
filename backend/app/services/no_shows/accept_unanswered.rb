module NoShows
  # A no-show report the coach hasn't answered by the end of the lesson's or class's day is settled for the
  # student (Joshua, 10 Dec 2026). Run every minute (LapseRequestsJob). One that fails is reported and doesn't stop
  # the others.
  class AcceptUnanswered
    def initialize(now:)
      @now = now
    end

    # The reports accepted.
    def call
      due = NoShowReport.waiting.includes(:lesson, group_class_place: :group_class).select { _1.answer_by <= @now }
      due.filter_map do |report|
        Answer.new(report.subject, agree: true, now: @now).call
      rescue Requests::Refused
        # Answered or taken back in the meantime.
        nil
      rescue StandardError => e
        Rails.error.report(e, handled: true, context: { no_show_report_not_accepted: "#{report.subject.class} #{report.subject.id}" })
        nil
      end
    end
  end
end
