module Admin
  # HiCoach's own figures for one month, for its bookkeeper (Joshua's question Q20): what HiCoach earned, what moved at
  # Airwallex, and what HiCoach held for others when the month ended. All of it comes from HiCoach's own records, by the
  # day the money moved in Singapore, and it asks Airwallex nothing. Integer cents.
  #
  # The three are worked out apart from each other, and then have to agree: what came in less what went out is what
  # HiCoach earned plus what it holds more for others (unexplained_cents is 0). A mistake in one of them shows there.
  #
  # Each figure is a Row of its own in one of the lists below. To take one off the page and out of the file, set shown to
  # false: the check still counts it.
  class MonthFigures
    Row = Data.define(:key, :label, :cents, :note, :shown) do
      def initialize(note: nil, shown: true, **rest) = super(note: note, shown: shown, **rest)
    end

    # The first month HiCoach takes money in.
    def self.first_month = [ CardPayment.minimum(:created_at), PackagePurchase.minimum(:created_at) ].compact.min&.in_time_zone&.to_date&.beginning_of_month

    # "2026-12", or nil for anything else.
    def self.month_from(typed) = (Date.strptime(typed, "%Y-%m") if typed.to_s.match?(/\A20\d\d-(0[1-9]|1[0-2])\z/))

    attr_reader :month

    def initialize(month, now: Time.current)
      @month = month.beginning_of_month
      @from = @month.in_time_zone
      @to = [ @month.next_month.in_time_zone, now ].min
      @range = @from...@to
    end

    def title = @month.strftime("%B %Y")
    def over? = @to == @month.next_month.in_time_zone

    # What HiCoach earned, and what came off it.
    def own
      @own ||= [
        Row.new(key: "fees", label: "Fees HiCoach earned", cents: fees_cents, note: "On lessons, classes and packages paid this month"),
        Row.new(key: "airwallex_cost", label: "Airwallex's cost", cents: -airwallex_cost_cents,
                note: "Worked out from its price: 3.3% + S$0.50 by card, 1% + S$0.50 by PayNow. Its own statement has the exact sum"),
        Row.new(key: "promo_codes", label: "HiCoach's promo codes", cents: -earned(PromoCodes::HicoachPays::SOURCES), note: "Paid to coaches for students who used one"),
        Row.new(key: "borne", label: "Refunds and disputes HiCoach bore", cents: -borne_cents, note: "What didn't come off a coach. Above zero when more came back than went"),
        Row.new(key: "covered", label: "Paid to coaches for students who hadn't paid", cents: -covered_cents, note: "Less what those students paid since")
      ]
    end

    def own_cents = own.sum(&:cents)

    # What moved at Airwallex.
    def moved
      @moved ||= [
        Row.new(key: "paid_in", label: "Students paid", cents: paid_in_cents, note: "By card and by PayNow, in the app and on hicoach.app"),
        Row.new(key: "refunded", label: "Sent back to students", cents: -left(refunds_left)),
        Row.new(key: "by_hand", label: "Settled by hand by staff", cents: -by_hand_cents, note: "Counted as sent back in Airwallex. Look up how it was settled"),
        Row.new(key: "disputed", label: "Taken back by students' banks", cents: -left(disputes_taken), note: "Less what they gave back"),
        Row.new(key: "paid_out", label: "Paid to coaches", cents: -left(payouts_left), note: "Payouts sent this month, less those that came back"),
        Row.new(key: "moved_cost", label: "Airwallex's cost", cents: -airwallex_cost_cents)
      ]
    end

    def moved_cents = moved.sum(&:cents)

    # What HiCoach holds for others at the month's end, or now.
    def held
      @held ||= [
        Row.new(key: "coaches", label: "Coaches' money", cents: coaches_cents(@to), note: "In their wallets, with withdrawals not sent yet"),
        Row.new(key: "credit", label: "Unused credit", cents: credit_cents(@to), note: "The coaches' part of packages paid per lesson, for lessons not taught yet"),
        Row.new(key: "waiting", label: "Students' money that waits", cents: waiting_cents(@to), note: "For a lesson or class still ahead, or to go back to them")
      ]
    end

    def held_cents = held.sum(&:cents)

    # Paid to HiCoach another way than through Airwallex, as staff marked it.
    def outside_cents = @outside_cents ||= paid_outside.sum(&:amount_cents)

    # What the three lists disagree by. 0 when all is right.
    def unexplained_cents
      before = coaches_cents(@from) + credit_cents(@from) + waiting_cents(@from)
      moved_cents + outside_cents - own_cents - (held_cents - before)
    end

    # shortcut: every cell is in quotes by hand; use a library if a cell ever holds a line break.
    # A file for Excel, Numbers or Google Sheets, one figure a row. It starts with a mark that tells Excel the text is UTF-8.
    def to_csv
      rows = [ [ "Month", "Part", "Figure", "S$", "Note" ] ]
      parts.each { |part, list| list.select(&:shown).each { rows << [ @month.strftime("%Y-%m"), part, _1.label, format("%.2f", _1.cents / 100.0), _1.note ] } }
      "\uFEFF#{rows.map { |row| row.map { "\"#{_1.to_s.gsub('"', '""')}\"" }.join(",") }.join("\r\n")}\r\n"
    end

    # The lists as the page and the file show them.
    def parts = { "What HiCoach earned" => own, "What moved at Airwallex" => moved, (over? ? "Held for others at the month's end" : "Held for others now") => held }

    private

    # --- What HiCoach earned ---

    def fees_cents
      charged.sum { _1.occasion.fee.fee_cents(_1.earned_from_cents) } +
        paid_outside.reject { _1.for_package? }.sum { _1.fee.fee_cents(_1.amount_cents) } +
        purchases.sum { _1.charged_cents - _1.coach_cents } +
        ClassMonthShare.of_paid_months.where(status: "earned", updated_at: @range).sum("class_month_shares.cents - class_month_shares.coach_cents")
    end

    def airwallex_cost_cents
      @airwallex_cost_cents ||= payments_in.sum do |cents, paynow|
        share, fixed = paynow ? Payments::CompareBooks::PAYNOW_FEE : Payments::CompareBooks::CARD_FEE
        cents.positive? ? (cents * share).round + fixed : 0
      end
    end

    # What refunds and disputes cost HiCoach, less what came off the coaches.
    def borne_cents
      disputed = left(disputes_taken) + dispute_earnings(@range) - (disputed_credit(@to) - disputed_credit(@from))
      back_by_hand = Disagreement.where(decided_at: @range).sum(:by_hand_cents)
      from_bank = settled_refunds.sum { covered_by_bank(_1) }
      owed_for_credit = paid_outside.select(&:for_package?).sum(&:amount_cents)
      disputed + back_by_hand - from_bank - owed_for_credit
    end

    # HiCoach pays the coach for a student who hasn't paid (Payments::Unpaid.cover), and has it back when the student pays,
    # or when the lesson is decided for the student and comes off the coach (Disagreements::GiveBack).
    def covered_cents
      paid = UnpaidCharge.where(covered_at: @range).includes(*WHAT_FOR).sum { _1.fee.coach_receives_cents(_1.amount_cents) }
      by_card = charged.select { covered?(_1) }.sum { _1.occasion.fee.coach_receives_cents(_1.earned_from_cents) }
      outside = paid_outside.select { _1.covered? && !_1.for_package? }.sum { _1.fee.coach_receives_cents(_1.amount_cents) }
      let_go = -earned(%w[refund]) - CardRefund.where(created_at: @range, card_payment_id: CardPayment.where.not(lesson_id: nil).select(:id)).sum(:amount_cents)
      paid - by_card - outside - let_go
    end

    WHAT_FOR = [ { lesson: [], group_class_place: :group_class } ].freeze
    private_constant :WHAT_FOR

    # The lessons' and classes' payments that were earned this month.
    def charged
      @charged ||= CardPayment.where(status: "charged", settled_at: @range)
                              .includes(:left_over_payment, lesson: :unpaid_charge, group_class_place: %i[unpaid_charge group_class]).to_a
    end

    def covered?(payment) = payment.subject.unpaid_charge&.covered?

    # Packages, and credit made of money taken early.
    def purchases = @purchases ||= PackagePurchase.paid.where(paid_at: @range).packages.or(PackagePurchase.paid.where(created_at: @range).where.not(card_payment_id: nil)).includes(:credit_batch).to_a

    def paid_outside
      @paid_outside ||= UnpaidCharge.where(paid_at: @range, paid_to: "hicoach").includes(:package_purchase, *WHAT_FOR).to_a
    end

    def earned(sources) = CoachEarning.where(source: sources, earned_at: @range).sum(:amount_cents)
    def dispute_earnings(range) = CoachEarning.where(source: %w[chargeback chargeback_returned], earned_at: range).sum(:amount_cents)

    # --- What moved at Airwallex ---

    def paid_in_cents = payments_in.sum(&:first)

    # [cents, by PayNow] of each payment Airwallex took. One that failed after its money came is known by its refund.
    def payments_in
      @payments_in ||= begin
        early = CardPayment.where(taken_early_at: @range).pluck(:charged_cents)
        card = CardPayment.where(status: "charged", settled_at: @range, taken_early_at: nil).pluck(:charged_cents)
        stray = LeftOverPayment.where(created_at: @range).joins(:card_payment).where(card_payments: { taken_early_at: nil })
                               .where.not(card_payments: { status: %w[charged credited] }).pluck(:amount_cents)
        months = ClassMonth.paid.where(paid_at: @range).where.not(intent_id: nil).pluck(:amount_cents)
        packages = PackagePurchase.packages.paid.where(paid_at: @range).where.not(intent_id: nil).pluck(:charged_cents, :paynow)
        failed = CardRefund.where(created_at: @range).where(package_purchase_id: PackagePurchase.where(status: "failed").select(:id))
                           .or(CardRefund.where(created_at: @range).where(class_month_id: ClassMonth.where(status: "failed").select(:id)))
                           .includes(:package_purchase).map { [ _1.amount_cents, _1.package_purchase&.paynow? ] }
        (early + card + stray + months).map { [ _1, false ] } + packages + failed
      end
    end

    # What left in the month less what came back in it. moves: [cents, when it left, when it came back].
    def left(moves) = moves.sum { |cents, out, back| (@range.cover?(out) ? cents : 0) - (back && @range.cover?(back) ? cents : 0) }

    SENT_AT = Arel.sql("COALESCE(card_refunds.sent_at, CASE WHEN card_refunds.status IN ('sent', 'done') THEN card_refunds.created_at END)")
    REFUND_BACK_AT = Arel.sql("CASE WHEN card_refunds.status = 'failed' THEN card_refunds.failed_at END")
    TAKEN_AT = Arel.sql("COALESCE(card_disputes.taken_at, card_disputes.opened_at)")
    private_constant :SENT_AT, :REFUND_BACK_AT, :TAKEN_AT

    def refunds_left = @refunds_left ||= CardRefund.pluck(:amount_cents, SENT_AT, REFUND_BACK_AT).select(&:second)

    def disputes_taken
      @disputes_taken ||= CardDispute.all.select { _1.taken_at || _1.money_taken? }.map { [ _1.amount_cents, _1.taken_at || _1.opened_at, _1.returned_at ] }
    end

    # Airwallex has had it when it has an id of its own.
    def payouts_left
      @payouts_left ||= Payout.where.not(airwallex_id: nil).pluck(:amount_cents, :created_at, Arel.sql("CASE WHEN status = 'failed' THEN failed_at END"))
    end

    # What staff said they settled themselves: a refund that didn't go, less what the student's bank had given back of it,
    # what paid for nothing, and what was given back in Airwallex before a disagreement was decided.
    def by_hand_cents
      settled_refunds.sum { _1.amount_cents - covered_by_bank(_1) } + LeftOverPayment.where(settled_at: @range).sum(:amount_cents) +
        Disagreement.where(decided_at: @range).sum(:by_hand_cents)
    end

    def settled_refunds = @settled_refunds ||= CardRefund.where(settled_at: @range).includes(card_payment: { card_disputes: :coach_earnings }, package_purchase: { card_disputes: :coach_earnings }, class_month: { card_disputes: :coach_earnings }).to_a

    def covered_by_bank(refund)
      given = refund.paid.card_disputes.select(&:money_taken?).sum { _1.amount_cents - _1.taken_cents - (refund.package_purchase&.upfront? ? 0 : _1.credit_cents) }
      given.clamp(0, refund.amount_cents)
    end

    # --- What HiCoach holds for others at a moment ---

    def coaches_cents(at)
      CoachEarning.where(earned_at: ...at).sum(:amount_cents) - gone(payouts_left, at)
    end

    # What of these moves was gone at that moment.
    def gone(moves, at) = moves.sum { |cents, out, back| out < at && !(back && back < at) ? cents : 0 }

    # What the coaches will have for credit not used yet. "Paid upfront" credit is theirs already.
    def credit_cents(at)
      bought = PackagePurchase.paid.where(payout: "per_lesson").includes(:credit_batch)
      bought = bought.packages.where(paid_at: ...at).or(bought.where.not(card_payment_id: nil).where(created_at: ...at))
      ids = bought.map(&:id)
      bought.sum(&:coach_cents) - CoachEarning.where(package_purchase_id: ids, source: %w[package_credit_used package_credit_expired], earned_at: ...at).sum(:amount_cents) -
        CardRefund.where(package_purchase_id: ids, created_at: ...at).sum(:amount_cents) - disputed_credit(at)
    end

    # Unused credit "Paid per lesson" that a dispute has taken: the coach is never paid it.
    def disputed_credit(at)
      CardDispute.joins(:package_purchase).where(package_purchases: { payout: "per_lesson" }).where(TAKEN_AT.lt(at)).where("returned_at IS NULL OR returned_at >= ?", at)
                 .sum(:credit_cents)
    end

    def waiting_cents(at)
      early = CardPayment.where(taken_early_at: ...at).where("settled_at IS NULL OR settled_at >= ?", at).sum(:charged_cents)
      left_over = LeftOverPayment.where(created_at: ...at).where("left_over_payments.settled_at IS NULL OR left_over_payments.settled_at >= ?", at).sum(:amount_cents)
      paid = ClassMonth.paid.where(paid_at: ...at)
      months = paid.sum(:amount_cents) - ClassMonthShare.of_paid_months.where(status: "earned", updated_at: ...at).sum(:cents) -
               CardRefund.where(class_month_id: paid.select(:id), created_at: ...at).sum(:amount_cents)
      decided = CardRefund.where(created_at: ...at)
      to_go = decided.sum(:amount_cents) - decided.where(settled_at: ...at).sum(:amount_cents) - gone(refunds_left, at)
      early + left_over + months + to_go
    end
  end
end
