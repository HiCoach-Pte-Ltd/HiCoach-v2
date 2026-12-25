module Disagreements
  # Staff sent back more than they meant to, S$80 for S$40, and the coach's wallet paid all of it (GiveBack). HiCoach
  # makes up the S$40 to the coach from its own money (M140), for a place in a group class too (M265). What the student has stays with them.
  #
  # Once for a disagreement, never more than came off the wallet for it, and with a reason that staff read on the
  # Disagreements page. Nothing goes to or from the card. The coach is told; the student isn't.
  class MakeUp
    SOURCE = "refund_made_up".freeze

    # What came off the coaches' wallets for these disagreements: { lesson id or place id => cents }.
    # shortcut: not a place a paid month covered, whose dispute is about the month; add it if months return.
    def self.came_off(disagreements)
      off = CoachEarning.where(source: "refund")
      places = GroupClassPlace.where(id: disagreements.filter_map(&:group_class_place_id), monthly: false)
      off.where(lesson_id: disagreements.filter_map(&:lesson_id)).group(:lesson_id).sum(:amount_cents)
         .merge(off.where(group_class_place_id: places).group(:group_class_place_id).sum(:amount_cents)).transform_values(&:-@)
    end

    def initialize(disagreement, by:, now:)
      @disagreement = disagreement
      @by = by
      @now = now
    end

    # amount: dollars as staff typed them, "40" or "40.50". The Disagreement; raises Admin::Refused.
    def call(amount:, reason:)
      raise Admin::Refused, "Only staff named to approve payouts can pay a coach from HiCoach's money." unless StaffMember.approves_payouts?(@by)

      cents, reason = cents_of(amount), reason.to_s.strip
      unless reason.length.between?(1, Disagreement::MAX_LENGTH)
        raise Admin::Refused.new("Type what went wrong, in up to 1,000 characters. Only staff read it.", field: :reason)
      end

      subject = @disagreement.subject
      CoachLock.with(subject.coach_profile) do
        @disagreement.with_lock do
          check(subject, cents)
          @disagreement.update!(made_up_cents: cents, made_up_reason: reason, made_up_by: @by, made_up_at: @now)
          CoachEarning.create!(coach_profile: subject.coach_profile, lesson: @disagreement.lesson, group_class_place: @disagreement.group_class_place,
                               source: SOURCE, amount_cents: cents, earned_at: @now)
        end
      end
      tell(subject, cents)
      @disagreement
    end

    private

    # A fault here doesn't undo the payment.
    def tell(subject, cents)
      coach = subject.coach_profile.user
      return if Identity::Access.refused_now?(coach)

      group_class = @disagreement.group_class_place&.group_class
      Notify.record(user: coach, kind: "lesson_paid_later", lesson: @disagreement.lesson,
                    data: { made_up: true, starts_at: subject.starts_at.in_time_zone.iso8601, amount_cents: cents,
                            learner_name: subject.learner.name, payer_name: subject.payer.name, title: group_class&.shown_title }.compact)
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { coach_not_told_made_up: "Disagreement #{@disagreement.id}" })
    end

    def cents_of(amount)
      match = /\A(\d{1,5})(?:\.(\d{2}))?\z/.match(amount.to_s.strip)
      cents = match && match[1].to_i * 100 + match[2].to_i
      cents&.positive? ? cents : raise(Admin::Refused.new("The amount is in dollars, like 40 or 40.50.", field: :amount))
    end

    def check(subject, cents)
      coach = Copy.first_name(subject.coach_profile.user.name)
      noun = @disagreement.noun
      raise Admin::Refused, "#{Copy.money(@disagreement.made_up_cents)} was paid to #{coach} for this already." if @disagreement.made_up_at

      off = self.class.came_off([ @disagreement ])[subject.id].to_i
      raise Admin::Refused, "Nothing came off #{coach}'s wallet for this #{noun}, so there is nothing to make up." unless off.positive?
      raise Admin::Refused, "#{coach}'s account is closed, so nothing can be paid into its wallet. Pay it by hand." if Identity::Access.closed?(subject.coach_profile.user)
      if cents > off
        raise Admin::Refused.new("#{Copy.money(off)} came off #{coach}'s wallet for this #{noun}. Type that much or less.", field: :amount)
      end

      # The lesson's or place's own card payment, and the packages its credit was bought in, for a coach who has left (GiveBack).
      refunds = @disagreement.card_refunds.includes(package_purchase: :card_disputes).to_a
      payments = subject.card_payments.includes(:card_refunds, :card_disputes, :left_over_payment).to_a
      refunds += payments.flat_map(&:earned_refunds).reject(&:over_class_cost?)
      disputes = (payments + refunds.filter_map(&:package_purchase)).flat_map(&:card_disputes)
      # Sent again, it would send all of it; settled by hand, staff know what went.
      if refunds.any? { _1.failed? && !_1.settled_by_hand? }
        raise Admin::Refused, "That money didn't go back to the card. Settle the refund first, at the top of this page."
      end
      if disputes.any? { _1.money_taken? || !_1.over? }
        raise Admin::Refused, "The student's bank is looking at this payment, or has taken it back. See Disputes, and settle this by hand."
      end
    end
  end
end
