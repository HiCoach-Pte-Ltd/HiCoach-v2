module Credits
  # Credit that arrives after booking pays for the lessons already booked (spec, "Charging and
  # credits", 6; Joshua, 12 Dec 2026). When a payer gets credit with a coach for a sport, or credit
  # of theirs comes free again, their booked lessons with that coach in that sport that credit doesn't
  # cover yet reserve it at once, the soonest lesson first, as far as it goes. A lesson it covers only
  # in part keeps the card for the rest.
  #
  # - "Booked" is what Credits::Settle reserves for: confirmed, or waiting for the coach. Each lesson
  #   is settled again, so every minute is taken by Settle, under the coach's lock, and running this
  #   twice reserves nothing twice.
  # - A lesson whose end has passed is left to its charge (CardChargesJob), which uses the credit then
  #   and settles under the same lock: the two never work on the same lesson. The time is read here,
  #   inside the lock, because a caller's own may be seconds old.
  # - Nothing while the payer's account, or the coach's, is switched off: those bookings are being
  #   cancelled (SwitchedOff), and credit one of them gives back isn't handed to the next.
  # - The card follows by itself: a hold with nothing left to charge is let go by CardHoldsJob, and a
  #   lesson not held yet is held for the card's part only.
  module TopUp
    # whose: anything that says whose credit it is with payer, coach_profile and sport_id (a batch of
    # credit, a package purchase, a lesson).
    def self.call(whose)
      return if [ whose.payer, whose.coach_profile.user ].any? { Identity::Access.refused_now?(_1) }

      CoachLock.with(whose.coach_profile) do
        now = Time.current
        booked = Lesson.where(payer_id: whose.payer_id, coach_profile_id: whose.coach_profile_id, sport_id: whose.sport_id,
                              status: Settle::BOOKED).where("ends_at > ?", now).order(:starts_at, :id)
        booked.select { _1.reserved_credit_minutes < Settle.wanted_minutes(_1) }.each { Settle.new(_1, now: now).call }
      end
    end

    # The same from inside a save that must not fail with it, such as a purchase whose card is already
    # charged: the pass runs on a savepoint, so one that fails is undone alone and reported, and
    # TopUpCreditJob tries it again. Not when the connection is lost: the whole save went with it, and what the caller
    # wrote next would be saved alone, on a new one.
    def self.attempt(whose)
      inside_a_save = ApplicationRecord.current_transaction.open?
      ApplicationRecord.transaction(requires_new: true) { call(whose) }
    rescue StandardError => e
      raise if inside_a_save && e.is_a?(ActiveRecord::ConnectionFailed)

      Rails.error.report(e, handled: true, context: { credit_not_topped_up: "#{whose.class.name} #{whose.id}" })
      ActiveRecord.after_all_transactions_commit { TopUpCreditJob.perform_later(whose) }
    end

    # The same once whatever freed the credit is saved, so it sees the lessons as that leaves them,
    # and the change that freed the credit never fails with it.
    def self.soon(whose) = ActiveRecord.after_all_transactions_commit { attempt(whose) }
  end
end
