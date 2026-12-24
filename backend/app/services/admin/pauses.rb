module Admin
  # Closing HiCoach for a short while, and opening it again (Paused). Only the staff who approve payouts can.
  module Pauses
    EMAILS_MAX = 10

    # Closes it, or changes how it is closed: the standing one ends and a new one takes its place, so each is on record.
    def self.close!(staff:, reason:, sign_in_shut:, cards_stopped:, let_in:, now:)
      check!(staff)
      reason = reason.to_s.strip
      raise Refused, "Write why HiCoach is closed." if reason.empty?
      raise Refused, "Keep the reason under #{Pause::REASON_MAX} characters." if reason.length > Pause::REASON_MAX

      emails = let_in.to_s.downcase.split(/[\s,;]+/).compact_blank.uniq
      wrong = emails.find { !_1.match?(URI::MailTo::EMAIL_REGEXP) }
      raise Refused, "\"#{wrong.first(100)}\" isn't an email address." if wrong
      raise Refused, "Let in #{EMAILS_MAX} people at most." if emails.size > EMAILS_MAX

      Pause.transaction do
        Pause.standing.lock.each { _1.update!(ended_at: now, ended_by: staff) }
        Pause.create!(reason: reason, sign_in_shut: sign_in_shut, cards_stopped: cards_stopped, let_in_emails: emails,
                      started_by: staff, started_at: now)
      end
    rescue ActiveRecord::RecordNotUnique
      raise Refused, "Someone else closed HiCoach at the same moment. This page shows how."
    end

    def self.open!(staff:, now:)
      check!(staff)
      ended = Pause.transaction { Pause.standing.lock.each { _1.update!(ended_at: now, ended_by: staff) } }
      raise Refused, "HiCoach is open already." if ended.empty?
    end

    def self.check!(staff)
      raise Refused, "Only staff who approve payouts can close or open HiCoach." unless StaffMember.approves_payouts?(staff)
    end
    private_class_method :check!
  end
end
