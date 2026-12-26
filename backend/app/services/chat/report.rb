module Chat
  # "Report this chat" (spec, "Chat, 8 Dec 2026"): sends the chat to HiCoach with what happened, for the
  # coach and the student alike. The other person isn't told, and reporting doesn't block.
  module Report
    NOTICE = "Sent to HiCoach. We'll look at this chat.".freeze

    # side: "coach" or "student". Returns the notice; invalid_report without a reason or with one over
    # 500 characters.
    def self.call(conversation, reporter:, side:, reason:)
      reason = reason.to_s.gsub("\r\n", "\n").strip
      unless reason.present? && reason.length <= ChatReport::REASON_MAX
        raise Requests::Refused.new("invalid_report", Copy.refusal("report_reason"))
      end

      # The same words again while HiCoach still has them to read are the same report: sent a second time because the
      # answer to the first was lost. The lock makes two at the same moment one.
      conversation.with_lock do
        conversation.reports.not_dealt_with.find_or_create_by!(reporter: reporter, reported_by: side, reason: reason)
      end
      NOTICE
    end
  end
end
