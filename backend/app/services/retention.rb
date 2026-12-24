# What the data retention policy deletes once its time has passed (docs/data-retention.md, approved by
# Joshua, 11 Dec 2026), run every day by ClearOldRecordsJob. Other parts of the policy run elsewhere:
# sign-ins and email codes (AllowlistedJwt.sweep, EmailCodes.sweep), reminders (Reminders::Run) and
# the files sent with a disagreement (Disagreements::Files).
#
# - Notices (the in-app list, push and email records) after 90 days, and every push record, a chat
#   message's too.
# - The security log after 1 year: sign-ins (SecurityEvent) and what staff did in the panel (StaffAction,
#   and an AccountJoin that moved nothing).
# - Chat text after 2 years from each message.
# - A chat's reports and blocks 2 years after the first of its two accounts closes (Joshua, 22 Dec 2026),
#   never at the closing itself: a person who was reported could close their account to erase the report.
# - A report of a review or of a coach's profile by the same rule: 2 years after the first of the two accounts
#   closes, the reporter's and the review's author's or the coach's.
# - Visits to a coach's booking page after 2 years (Q49).
# - What staff changed of a sign-in email, once Joshua says after how long (EmailChange::KEPT_FOR).
module Retention
  NOTICES_FOR = 90.days
  CHAT_FOR = 2.years
  PAGE_VISITS_FOR = 2.years
  REPORTS_AFTER_CLOSING = 2.years
  SECURITY_LOG_FOR = 1.year
  BATCH = 1000

  Cleared = Data.define(:notices, :pushes, :messages, :chat_reports, :chat_blocks, :other_reports, :sign_ins, :staff_actions, :page_visits, :email_changes)

  def self.clear_old!(now: Time.current)
    pushes = in_batches(PushMessage.where(created_at: ...now - NOTICES_FOR))
    notices = in_batches(Notification.where(created_at: ...now - NOTICES_FOR))
    messages = in_batches(Message.where(created_at: ...now - CHAT_FOR))
    closed = long_closed_chats(now)
    reports = in_batches(ChatReport.where(conversation_id: closed.select(:id)))
    blocks = closed.where.not(blocked_by_coach_at: nil).or(closed.where.not(blocked_by_person_at: nil))
                   .update_all(blocked_by_coach_at: nil, blocked_by_person_at: nil)
    others = in_batches(long_closed_review_reports(now)) + in_batches(long_closed_profile_reports(now))
    sign_ins = in_batches(SecurityEvent.where(created_at: ...now - SECURITY_LOG_FOR))
    staff_actions = [ StaffAction, AccountJoin.where(moved_at: nil) ].sum { |kept| in_batches(kept.where(created_at: ...now - SECURITY_LOG_FOR)) }
    page_visits = in_batches(BookingPageView.where(viewed_at: ...now - PAGE_VISITS_FOR))
    email_changes = EmailChange::KEPT_FOR ? in_batches(EmailChange.where(created_at: ...now - EmailChange::KEPT_FOR)) : 0
    Cleared.new(notices:, pushes:, messages:, chat_reports: reports, chat_blocks: blocks, other_reports: others, sign_ins:, staff_actions:,
                page_visits:, email_changes:).tap do |cleared|
      # The policy asks for a line for each run: what kind, how many (DPTM's proof that disposal happens).
      Rails.logger.info("Retention: deleted #{cleared.to_h.map { |kind, count| "#{count} #{kind}" }.join(', ')}")
    end
  end

  # The chats where the coach's or the person's account closed longer ago than reports are kept.
  def self.long_closed_chats(now)
    gone = long_closed(now)
    Conversation.where(person_id: gone).or(Conversation.where(coach_profile_id: CoachProfile.where(user_id: gone).select(:id)))
  end

  def self.long_closed_review_reports(now)
    gone = long_closed(now)
    ReviewReport.where(reporter_id: gone).or(ReviewReport.where(review_id: Review.where(author_id: gone).select(:id)))
  end

  def self.long_closed_profile_reports(now)
    gone = long_closed(now)
    ProfileReport.where(reporter_id: gone).or(ProfileReport.where(coach_profile_id: CoachProfile.where(user_id: gone).select(:id)))
  end

  def self.long_closed(now) = User.where(closed_at: ...now - REPORTS_AFTER_CLOSING).select(:id)
  private_class_method :long_closed_chats, :long_closed_review_reports, :long_closed_profile_reports, :long_closed

  # Deleting in batches keeps each statement short, so the tables are never held for long.
  def self.in_batches(scope)
    scope.in_batches(of: BATCH).sum(&:delete_all)
  end
  private_class_method :in_batches
end
