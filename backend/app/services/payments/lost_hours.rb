module Payments
  # After the database went back to an earlier time (docs/deploy/bad-days.md): what was made at Airwallex since then that
  # HiCoach doesn't know any more, and what to do with each by hand before the jobs are on. Without that, HiCoach holds,
  # charges or pays it again. It only reads: no money is moved and nothing is written. Its lines carry ids and amounts,
  # no names. Run again, it leaves out what was put right.
  class LostHours
    # HiCoach's own payments, by the order they were made for (PlaceHold, ClassHold, Packages::Buy, GroupClasses::PayMonth).
    OURS = /\A(lesson|class|package|class-month)-\h{8}-/
    # A payment is made at Airwallex a moment before HiCoach saves its id. So one made just before the time it went back
    # to can be forgotten too, and one made just now is about to be known.
    JUST_MADE = 10.minutes
    # Transfers that sent nothing.
    NOT_SENT = %w[FAILED CANCELLED].freeze

    def initialize(since:, now:, gateway: Payments.gateway)
      @since = since
      @now = now
      @gateway = gateway
    end

    # The sentences. The last one says whether anything is left to do, and how many are named (live.sh counts them).
    # Raises Unavailable when Airwallex can't be read whole.
    def call
      undo = payments.filter_map { |payment| to_undo(payment) }
      hold = payouts.map { |payout| to_hold(payout) }
      others = unknown_payments.size - payments.size
      lines = undo + hold
      lines << "#{others} more that HiCoach didn't make. Leave them, and tell Claude." if others.positive?
      lines << if undo.any? then "NOT YET: #{undo.size} to put right in Airwallex's web app. Then run this again. The jobs stay off."
      elsif @new.any? then "NOT YET: something was made in the last 10 minutes. Run this again in 10 minutes. The jobs stay off."
      elsif hold.any? then "The payments are right. Hold back every payout named here before the jobs are on. They stay in this list."
      else "Nothing is left to put right at Airwallex."
      end
      lines[-1] += " #{undo.size + hold.size} named."
      lines
    end

    private

    def unknown_payments
      @unknown_payments ||= begin
        made = @gateway.payments_made(from: @since - JUST_MADE).select { _1.amount_cents.positive? && _1.status != "CANCELLED" }
        known = [ CardPayment, PackagePurchase, ClassMonth ].flat_map { |kind| kind.where(intent_id: made.map(&:id)).pluck(:intent_id) }
        @new, made = made.reject { known.include?(_1.id) }.partition { _1.at > @now - JUST_MADE }
        made.sort_by(&:at)
      end
    end

    def payments = unknown_payments.select { _1.order_id.match?(OURS) }

    # Nil when all of it went back already.
    def to_undo(payment)
      what = case payment.status
      when "REQUIRES_CAPTURE" then "CANCEL IT: #{sgd(payment.amount_cents)} is held on the card"
      when "SUCCEEDED"
        left = payment.taken_cents - @gateway.refunds_of(payment.id).reject { _1.refund.status == "failed" }.sum(&:amount_cents)
        return unless left.positive?

        "GIVE BACK #{sgd(left)}: it was taken"
      else "CANCEL IT: #{sgd(payment.amount_cents)}, nothing is held yet"
      end
      "#{what}. Payment #{payment.id}, #{at(payment)}, for a #{payment.order_id[OURS, 1].tr('-', ' ')}. #{student(payment)}"
    end

    def student(payment)
      id = User.where(airwallex_customer_id: payment.customer_id).pick(:id) if payment.customer_id
      id ? "Student: admin.hicoach.app/students/#{id}" : "The student isn't in HiCoach any more."
    end

    def payouts
      made = @gateway.payouts_made(from: @since - JUST_MADE).reject { NOT_SENT.include?(_1.status) }
      known = Payout.where(airwallex_id: made.map(&:id)).or(Payout.where(request_id: made.map(&:request_id))).pluck(:airwallex_id, :request_id).flatten
      made.reject { known.include?(_1.id) || known.include?(_1.request_id) }.sort_by(&:at)
    end

    def to_hold(payout)
      coach = CoachBankAccount.where(recipient_id: payout.recipient_id).pick(:coach_profile_id)
      asked = coach && Withdrawal.to_send.exists?(coach_profile_id: coach, amount_cents: payout.amount_cents)
      where = if asked then "Hold it back now at admin.hicoach.app/payouts"
      else "It isn't on the Payouts page yet: hold it back when the coach asks for it again"
      end
      "HOLD BACK #{sgd(payout.amount_cents)}: it was sent to the coach already. #{where}. Transfer #{payout.id}, #{at(payout)}. " \
        "#{coach ? "Coach: admin.hicoach.app/coaches/#{coach}" : "The coach's bank account isn't in HiCoach any more."}"
    end

    def at(made) = made.at.in_time_zone.strftime("%-d %b %H:%M")
    def sgd(cents) = format("S$%.2f", cents / 100.0)
  end
end
