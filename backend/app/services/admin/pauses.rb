module Admin
  # Closing HiCoach for a short while, and opening it again (Paused). Only the staff who approve payouts can.
  module Pauses
    EMAILS_MAX = 10

    # HiCoach was closed, opened or closed another way after the page was opened. The page is then shown as it is now,
    # without what was typed: that was meant for how it was before.
    class Unseen < Refused; end

    # Closes it, or changes how it is closed: the standing one ends and a new one takes its place, so each is on record.
    # seen: what the page showed (seen), so that a colleague's change since is never replaced or opened unseen.
    def self.close!(staff:, reason:, sign_in_shut:, cards_stopped:, let_in:, now:, seen: nil)
      check!(staff)
      reason = reason.to_s.strip
      raise Refused, "Write why HiCoach is closed." if reason.empty?
      raise Refused, "Keep the reason under #{Pause::REASON_MAX} characters." if reason.length > Pause::REASON_MAX

      emails = let_in.to_s.downcase.split(/[\s,;]+/).compact_blank.uniq
      wrong = emails.find { !_1.match?(URI::MailTo::EMAIL_REGEXP) }
      raise Refused, "\"#{wrong.first(100)}\" isn't an email address." if wrong
      raise Refused, "Let in #{EMAILS_MAX} people at most." if emails.size > EMAILS_MAX

      Pause.transaction do
        standing = Pause.standing.lock.to_a
        refuse_unseen(standing.first, seen)
        standing.each { _1.update!(ended_at: now, ended_by: staff) }
        Pause.create!(reason: reason, sign_in_shut: sign_in_shut, cards_stopped: cards_stopped, let_in_emails: emails,
                      started_by: staff, started_at: now)
      end
    rescue ActiveRecord::RecordNotUnique
      raise Unseen, "Someone else closed HiCoach at the same moment. This page shows how."
    end

    def self.open!(staff:, now:, seen: nil)
      check!(staff)
      Pause.transaction do
        standing = Pause.standing.lock.to_a
        refuse_unseen(standing.first, seen)
        raise Refused, "HiCoach is open already." if standing.empty?

        standing.each { _1.update!(ended_at: now, ended_by: staff) }
      end
    end

    # What a page shows: how HiCoach is closed (each change is a new Pause), or that it is open.
    def self.seen(pause) = pause ? pause.id : "open"

    # "Anything new, card holds and charges"
    def self.what(pause) = [ "Anything new", ("signing in" if pause.sign_in_shut), ("card holds and charges" if pause.cards_stopped) ].compact.join(", ")

    def self.check!(staff)
      raise Refused, "Only staff who approve payouts can close or open HiCoach." unless StaffMember.approves_payouts?(staff)
    end

    def self.refuse_unseen(now, seen)
      return if seen.nil? || seen == seen(now)

      # Read again: whoever waited for a colleague's lock was not given the row that took the old one's place.
      now = Pause.standing.first
      by, at = now ? [ now.started_by, now.started_at ] : Pause.order(:ended_at).last&.then { [ _1.ended_by, _1.ended_at ] }
      raise Unseen, "#{Copy.changed_since(by&.name || 'somebody', at && at.in_time_zone.strftime("on %a %-d %b %Y, %-l:%M %P"))} " \
                     "#{now ? "HiCoach is closed now. What is shut: #{what(now)}." : 'HiCoach is open now.'}"
    end
    private_class_method :check!, :refuse_unseen
  end
end
