module Disagreements
  # Staff give a lesson's money back once the 48 hours to report a problem are over (Joshua, M124). The coach was told
  # then that the money was theirs, so HiCoach pays: nothing comes off the coach's wallet.
  #
  # Only what the card paid, once for a lesson, and only where nobody disagreed in time: such a lesson is decided
  # (or was) on the Disagreements page. It is recorded as a disagreement HiCoach opened and decided at once, so everything
  # that reads what went back, and that the lesson is settled, reads this too. Both sides are told
  # (lesson_disagreement_decided) and read what was typed.
  #
  # Refused (Admin::Refused): staff who don't approve payouts, nothing typed or too much, and what GiveBack refuses.
  class LateGiveBack
    REASON = "HiCoach gave money back after the #{HOURS} hours to report a problem".freeze

    # What the lesson's page in the admin panel offers and why it doesn't (GiveBack).
    def self.for(lesson, now:) = GiveBack.new(lesson, now: now, hicoach_pays: true)

    # Whether staff look for it here: the lesson was paid for, and the time to report it is over.
    def self.shown?(lesson, now:)
      lesson.disagreement.nil? && now >= Disagreements.until(lesson) && lesson.card_payments.any? { _1.status == "charged" }
    end

    def initialize(lesson, minutes:, words:, by:, now:)
      @lesson = lesson
      @minutes = minutes
      @words = words.to_s.strip
      @by = by
      @now = now
    end

    # The Disagreement.
    def call
      raise Admin::Refused, "Only staff named to approve payouts can give money back." unless StaffMember.approves_payouts?(@by)
      raise Admin::Refused, "Type why, in up to 1,000 characters. The student and the coach both read it." unless @words.length.between?(1, Disagreement::MAX_LENGTH)

      disagreement = CoachLock.with(@lesson.coach_profile) do
        back = self.class.for(@lesson.reload, now: @now)
        raise Admin::Refused, back.problem if back.problem

        recorded = Disagreement.create!(lesson: @lesson, side: Disagreement::HICOACH, opened_by: @by, opened_at: @now, reason: REASON,
                                        outcome: "refunded", decision: @words, decided_by: @by, decided_at: @now)
        back.call(recorded, @minutes, by: @by)
        Disagreements.tell_decided(recorded)
        recorded
      end
      CardRefundsJob.perform_later
      disagreement
    end
  end
end
