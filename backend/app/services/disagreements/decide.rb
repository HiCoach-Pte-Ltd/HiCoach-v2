module Disagreements
  # HiCoach's decision on a disagreement (spec, "Weather reports, coach no-show and contests",
  # Joshua, 11 Dec 2026). It ends the disagreement, so the coach's pay for the lesson stops waiting.
  # Both sides are told (lesson_disagreement_decided) and read what was typed for them.
  #
  # choice:
  # - "unchanged": the lesson and its charge stay as they are.
  # - "refunded-60": for the student: that many minutes of the lesson go back (GiveBack).
  # - "charged": for the coach: the lesson went ahead after all, and is charged (ChargeAfterAll).
  #
  # by: staff named to approve payouts, since it settles what a coach is paid.
  #
  # Refused (Admin::Refused): other staff, nothing picked, nothing typed or too much, decided
  # already, or a choice the lesson doesn't have (any more).
  class Decide
    UNCHANGED = "Leave it as it is".freeze

    # What staff can pick for this disagreement: [ label, choice ]. back: its GiveBack, when the page has it already.
    def self.choices(disagreement, now:, back: GiveBack.for(disagreement.subject, now: now))
      charge = ChargeAfterAll.for(disagreement.subject, now: now)
      [ [ UNCHANGED, "unchanged" ],
        ([ charge.label, "charged" ] if charge.open?),
        *back.choices.map { |minutes, label| [ "Give back #{label}", "refunded-#{minutes}" ] } ].compact
    end

    def initialize(disagreement, choice:, decision:, by:, now:)
      @disagreement = disagreement
      @outcome, @minutes = choice.to_s.match(/\A(unchanged|charged|refunded)(?:-(\d{1,4}))?\z/)&.captures
      @decision = decision.to_s.strip
      @by = by
      @now = now
    end

    # The Disagreement. Raises Payments::Unavailable when Airwallex is needed and can't be reached;
    # nothing is decided then.
    def call
      raise Admin::Refused, "Only staff named to approve payouts can decide: it settles what a coach is paid." unless StaffMember.approves_payouts?(@by)
      raise Admin::Refused.new("Pick a decision.", field: :choice) unless @outcome
      unless @decision.length.between?(1, Disagreement::MAX_LENGTH)
        raise Admin::Refused.new("Type why, in up to 1,000 characters. The student and the coach both read it.", field: :decision)
      end

      CoachLock.with(@disagreement.subject.coach_profile) do
        @disagreement.with_lock do
          raise Admin::Refused, "That disagreement is decided already." if @disagreement.decided?

          @disagreement.update!(outcome: @outcome, decision: @decision, decided_by: @by, decided_at: @now)
          carry_out(@disagreement.subject)
          tell(@disagreement.subject)
        end
      end
      CardRefundsJob.perform_later if @disagreement.refunded_cents.positive?
      @disagreement
    end

    private

    def carry_out(lesson)
      case @outcome
      when "refunded" then GiveBack.for(lesson, now: @now).call(@disagreement, @minutes.to_i, by: @by)
      when "charged" then ChargeAfterAll.for(lesson, now: @now).call(@disagreement)
      end
    end

    def tell(lesson)
      [ lesson.coach_profile.user, *StudentHolidays.told_about(lesson) ].uniq.each do |user|
        Notify.about(lesson, user: user, kind: "lesson_disagreement_decided",
                             data: { outcome: @outcome, refunded_cents: @disagreement.refunded_cents,
                                     refunded_credit_minutes: @disagreement.refunded_credit_minutes })
      end
    end
  end
end
