module Admin
  # A disputed lesson's evidence in one page, for staff to print or save as a PDF and send in Airwallex (spec,
  # "Chargebacks", 7 Dec 2026: "Evidence is kept for every lesson: booking, acceptance, calendar events, chat and
  # reports"). Read only: the page shows what HiCoach recorded; it decides nothing.
  #
  # shortcut: a group class's dispute gets no evidence page yet (classes have no LessonMoney); add one when a
  # class payment is first disputed.
  class DisputeEvidence
    Report = Data.define(:at, :what, :text)
    # The chat from this long before the booking was made, so the messages that led to it are in.
    CHAT_FROM = 30.days
    # shortcut: the latest 300 messages of that stretch; page them if a dispute's chat is ever longer.
    CHAT_SHOWN = 300

    attr_reader :dispute, :lesson

    def initialize(dispute)
      @dispute = dispute
      @lesson = dispute.card_payment.lesson
    end

    def money = LessonMoney.new(@lesson).lines
    def history = LessonTimeline.new(@lesson).rows

    # When HiCoach wrote the lesson into someone's "HiCoach" calendar, and where.
    def calendar_events
      CalendarEvent.where(record_type: "Lesson", record_id: @lesson.id).includes(calendar_connection: :user).order(:created_at)
    end

    # The weather, no-show and disagreement reports and staff changes, oldest first.
    def reports
      rows = []
      if (report = @lesson.weather_report)
        rows << Report.new(at: report.reported_at, what: "Coach's weather report",
                           text: "Stopped at #{time(report.stopped_at)}: #{report.played_minutes} min played, " \
                                 "#{report.unplayed_minutes} min not played#{waived(report)}")
      end
      if (report = @lesson.student_weather_report)
        rows << Report.new(at: report.reported_at, what: "Student's weather report",
                           text: [ ("stopped at #{time(report.stopped_at)}" if report.stopped_at), answer(report) ].compact.join(", ").upcase_first)
      end
      if (report = @lesson.no_show_report)
        rows << Report.new(at: report.reported_at, what: "Coach didn't show up, reported by the student", text: answer(report).upcase_first)
      end
      if (disagreement = @lesson.disagreement)
        rows << Report.new(at: disagreement.opened_at, what: "Disagreement opened by the #{disagreement.side}", text: disagreement.reason)
        rows << Report.new(at: disagreement.replied_at, what: "Reply", text: disagreement.reply) if disagreement.replied_at
        rows << Report.new(at: disagreement.decided_at, what: "HiCoach's decision", text: disagreement.decision) if disagreement.decided_at
      end
      @lesson.disagreement_files.where.not(attached_at: nil).find_each do |file|
        rows << Report.new(at: file.attached_at, what: "File from the #{file.side}", text: file.name)
      end
      @lesson.lesson_changes.includes(:staff).find_each do |change|
        rows << Report.new(at: change.created_at, what: "Changed by HiCoach (#{change.staff.name})", text: change.reason)
      end
      rows.sort_by(&:at)
    end

    # The chat between the payer and the coach, or nil when they never wrote.
    def chat
      return @chat if defined?(@chat)

      @chat = Conversation.find_by(coach_profile_id: @lesson.coach_profile_id, person_id: @lesson.payer_id)
    end

    # Its messages from CHAT_FROM before the booking was made, oldest first. The caller logs the opening.
    def messages
      return [] unless chat

      from = (@lesson.events.first&.at || @lesson.created_at) - CHAT_FROM
      chat.messages.where(created_at: from..).includes(:sender).order(created_at: :desc, id: :desc).limit(CHAT_SHOWN).to_a.reverse
    end

    private

    def time(at) = at.in_time_zone("Asia/Singapore").strftime("%-l:%M %P")

    def waived(report)
      report.waived_at ? "; #{report.waived_minutes} min waived by the coach" : ""
    end

    ANSWERS = { "waiting" => "the coach hasn't answered yet", "declined" => "the coach said no",
                "withdrawn" => "the student took it back", "closed" => "the lesson was cancelled another way first" }.freeze

    def answer(report)
      return ANSWERS.fetch(report.status) unless report.status == "accepted"
      return "nobody answered in time, so it stood" unless report.answered_at

      "the coach agreed on #{report.answered_at.in_time_zone('Asia/Singapore').strftime('%a %-d %b, %-l:%M %P')}"
    end
  end
end
