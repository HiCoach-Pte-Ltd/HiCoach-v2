# What the data retention policy deletes once its time has passed (docs/data-retention.md, approved by
# Joshua, 11 Dec 2026), run every day by ClearOldRecordsJob. Other parts of the policy run elsewhere:
# sign-ins and email codes (AllowlistedJwt.sweep, EmailCodes.sweep), reminders (Reminders::Run) and
# the files sent with a disagreement (Disagreements::Files).
#
# - Notices (the in-app list, push and email records) after 90 days, and every push record, a chat
#   message's too.
# - The security log (SecurityEvent) after 1 year.
# - Chat text after 2 years from each message, and a chat's reports once its last message is 2 years old.
#
# shortcut: a block stays on a chat after its messages go, although the policy deletes it with them:
# taking a block away would let the blocked person write again. Joshua to say (docs/roadmap.md).
module Retention
  NOTICES_FOR = 90.days
  CHAT_FOR = 2.years
  SECURITY_LOG_FOR = 1.year
  BATCH = 1000

  Cleared = Data.define(:notices, :pushes, :messages, :chat_reports, :sign_ins)

  def self.clear_old!(now: Time.current)
    pushes = in_batches(PushMessage.where(created_at: ...now - NOTICES_FOR))
    notices = in_batches(Notification.where(created_at: ...now - NOTICES_FOR))
    messages = in_batches(Message.where(created_at: ...now - CHAT_FOR))
    reports = in_batches(ChatReport.where(conversation_id: Conversation.where(last_message_at: ...now - CHAT_FOR).select(:id)))
    sign_ins = in_batches(SecurityEvent.where(created_at: ...now - SECURITY_LOG_FOR))
    Cleared.new(notices:, pushes:, messages:, chat_reports: reports, sign_ins:).tap do |cleared|
      # The policy asks for a line for each run: what kind, how many (DPTM's proof that disposal happens).
      Rails.logger.info("Retention: deleted #{cleared.to_h.map { |kind, count| "#{count} #{kind}" }.join(', ')}")
    end
  end

  # Deleting in batches keeps each statement short, so the tables are never held for long.
  def self.in_batches(scope)
    scope.in_batches(of: BATCH).sum(&:delete_all)
  end
  private_class_method :in_batches
end
