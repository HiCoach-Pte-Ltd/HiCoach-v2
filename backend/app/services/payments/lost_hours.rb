module Payments
  # After the database went back to an earlier time (docs/deploy/bad-days.md): what was made at Airwallex since then that
  # HiCoach doesn't know any more, and what to do with each by hand before the jobs are on. Without that, HiCoach holds,
  # charges or pays it again, or a student keeps the credit that was paid back. It only reads: no money is moved and
  # nothing is written. Its lines carry ids and amounts, no names. Run again, it leaves out what was put right.
  class LostHours
    # HiCoach's own payments, by the order they were made for (PlaceHold, ClassHold, Packages::Buy, GroupClasses::PayMonth).
    OURS = /\A(lesson|class|package|class-month)-\h{8}-/
    # A payment is made at Airwallex a moment before HiCoach saves its id. So one made just before the time it went back
    # to can be forgotten too, and one made just now is about to be known.
    JUST_MADE = 10.minutes
    # Never less than this is read: a database can go back 7 days, and whoever typed too late a time must be told.
    READS = 8.days
    # Nothing is held or taken of these. After an hour nobody still has the card page open to finish one.
    NOTHING_HELD = %w[REQUIRES_PAYMENT_METHOD REQUIRES_CUSTOMER_ACTION].freeze
    FINISHED_AFTER = 1.hour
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
      early = too_early
      return early << "NOT YET: #{early.size} from before the time you typed. Is that time right? It must be the one the database went back to. " \
                      "If it is, tell Claude. Give nothing back yet. The jobs stay off. #{early.size} named." if early.any?

      left, undo = payments.filter_map { |payment| to_undo(payment) }.partition { _1.start_with?("LOOK AT IT") }
      hold = payouts.map { |payout| to_hold(payout) }
      back = refunds.map { |refund, paid| to_make_known(refund, paid) }
      others = unknown_payments.size - payments.size
      lines = undo + left + hold + back
      lines << "#{others} more that HiCoach didn't make. Leave them, and tell Claude." if others.positive?
      lines << if undo.any? then "NOT YET: #{undo.size} to put right in Airwallex's web app. Then run this again. The jobs stay off."
      elsif @new.any? then "NOT YET: something was made in the last 10 minutes. Run this again in 10 minutes. The jobs stay off."
      elsif (hold + back).any?
        [ "The payments are right.",
          ("Hold back every payout named here before the jobs are on. They stay in this list." if hold.any?),
          ("Make #{back.one? ? "the refund" : "the #{back.size} refunds"} known in HiCoach before the jobs are on." if back.any?) ].compact.join(" ")
      else "Nothing is left to put right at Airwallex."
      end
      lines[-1] += " #{undo.size + left.size + hold.size + back.size} named."
      lines
    end

    private

    def read_from = [ @since - JUST_MADE, @now - READS ].min
    def before?(made) = made.at < @since - JUST_MADE

    # Money that HiCoach should know: it is from before the time it went back to. So that time is wrong, or something else is.
    def too_early
      paid = all_unknown_payments.select { before?(_1) && _1.order_id.match?(OURS) && !NOTHING_HELD.include?(_1.status) && to_undo(_1) }
      # Airwallex or the bank can change the reference, so one sent to a coach's bank account counts whatever it says.
      sent = all_unknown_payouts.select do |payout|
        before?(payout) && ([ nil, ::Payouts::REFERENCE ].include?(payout.reference) || CoachBankAccount.exists?(recipient_id: payout.recipient_id))
      end
      paid.map { "TOO EARLY: #{sgd(_1.amount_cents)} on a card. Payment #{_1.id}, #{at(_1)}." } +
        sent.map { "TOO EARLY: #{sgd(_1.amount_cents)} sent to a coach. Transfer #{_1.id}, #{at(_1)}." }
    end

    def unknown_payments = all_unknown_payments.reject { before?(_1) }

    def all_unknown_payments
      @all_unknown_payments ||= begin
        made = @gateway.payments_made(from: read_from).select { _1.amount_cents.positive? && _1.status != "CANCELLED" }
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
      when *NOTHING_HELD
        if payment.at <= @now - FINISHED_AFTER
          "LOOK AT IT: nothing is held or taken of #{sgd(payment.amount_cents)}. Cancel it if Airwallex lets you, or leave it"
        else unfinished(payment)
        end
      else unfinished(payment)
      end
      "#{what}. Payment #{payment.id}, #{at(payment)}, for a #{payment.order_id[OURS, 1].tr('-', ' ')}. #{student(payment)}"
    end

    def unfinished(payment)
      "WAIT: #{sgd(payment.amount_cents)}, not finished yet. Cancel it if Airwallex lets you, or run this again in an hour. Still here then? Tell Claude"
    end

    def student(payment)
      id = User.where(airwallex_customer_id: payment.customer_id).pick(:id) if payment.customer_id
      id ? "Student: admin.hicoach.app/students/#{id}" : "The student isn't in HiCoach any more."
    end

    def payouts = all_unknown_payouts.reject { before?(_1) }

    def all_unknown_payouts
      @all_unknown_payouts ||= unknown_to_us(@gateway.payouts_made(from: read_from).reject { NOT_SENT.include?(_1.status) })
    end

    def unknown_to_us(made)
      known = Payout.where(airwallex_id: made.map(&:id)).or(Payout.where(request_id: made.map(&:request_id))).pluck(:airwallex_id, :request_id).flatten
      made.reject { known.include?(_1.id) || known.include?(_1.request_id) }.sort_by(&:at)
    end

    def to_hold(payout)
      coach = CoachBankAccount.where(recipient_id: payout.recipient_id).pick(:coach_profile_id)
      # Whatever the amount: with other lessons in it, the next payout is bigger and still has this money in it.
      waits = coach && Withdrawal.to_send.exists?(coach_profile_id: coach)
      "HOLD BACK every payout to this coach until Claude has entered this one: #{sgd(payout.amount_cents)} was sent already. " \
        "#{waits ? 'One waits now at' : 'None waits yet: look again before each approval at'} admin.hicoach.app/payouts. Transfer #{payout.id}, #{at(payout)}. " \
        "#{coach ? "Coach: admin.hicoach.app/coaches/#{coach}" : "The coach's bank account isn't in HiCoach any more: Airwallex shows the name."}"
    end

    # Money that went back to a student for a payment HiCoach still has, so what it paid for still stands here: the student
    # has the money and the credit. Those of the payments above are in GIVE BACK.
    def refunds
      all = @gateway.refunds_made(from: @since - JUST_MADE)
      made = all.reject { _1.refund.status == "failed" || known_refund?(_1) }
      made = made.sort_by { [ _1.made_at, _1.refund.id ] }.filter_map { |refund| (paid = refund.intent_id && paid_with(refund.intent_id)) && [ refund, paid ] }
      # Staff did it again since: HiCoach's own refund of it isn't sent (SendRefund sees this one), and waits for them to settle it.
      since = CardRefund.where(status: %w[starting failed], created_at: @since..).or(CardRefund.where(status: "failed", settled_at: @since..))
                        .where.not(request_id: all.filter_map(&:request_id))
      again = made.map(&:last).uniq.to_h { |paid| [ paid, paid.card_refunds.merge(since).pluck(:amount_cents) ] }
      made.reject { |refund, paid| (i = again[paid].index(refund.amount_cents)) && again[paid].delete_at(i) }
    end

    def known_refund?(made)
      id = made.refund.id
      ids = [ id, made.request_id ].compact
      CardRefund.where(airwallex_id: id).or(CardRefund.where(request_id: ids)).or(CardRefund.where("earlier_ids && ARRAY[?]::varchar[]", ids)).exists? ||
        CardDispute.exists?([ "? = ANY(recorded_refund_ids)", id ]) || Disagreement.exists?([ "? = ANY(by_hand_refund_ids)", id ])
    end

    def paid_with(intent_id) = [ CardPayment, PackagePurchase, ClassMonth ].lazy.filter_map { _1.find_by(intent_id: intent_id) }.first

    # Decided while the payment is only held here, nobody is asked who pays what went back (Disagreements::Decide), for good.
    def to_make_known(refund, paid)
      what, page = if paid.is_a?(CardPayment) && paid.lesson_id then [ "a lesson", "Lesson: admin.hicoach.app/lessons/#{paid.lesson_id}" ]
      elsif paid.is_a?(CardPayment) then [ "a class", "Class: admin.hicoach.app/group_classes/#{paid.group_class_place.group_class_id}" ]
      else [ paid.is_a?(PackagePurchase) ? "a package" : "a class month", "Coach: admin.hicoach.app/coaches/#{paid.coach_profile.id}" ]
      end
      "MAKE KNOWN: #{sgd(refund.amount_cents)} went back to the student, and HiCoach doesn't know it. Refund #{refund.refund.id}, " \
        "#{refund.made_at.in_time_zone.strftime("%-d %b %H:%M")}, #{refund.request_id ? "sent by HiCoach" : "made in Airwallex's web app"}. " \
        "Payment #{refund.intent_id}, for #{what}. #{page}. Student: admin.hicoach.app/students/#{paid.payer_id}" \
        "#{". HiCoach hasn't charged it here yet: decide nothing about it before the jobs have" if paid.is_a?(CardPayment) && paid.status != "charged"}"
    end

    def at(made) = made.at.in_time_zone.strftime("%-d %b %H:%M")
    def sgd(cents) = format("S$%.2f", cents / 100.0)
  end
end
