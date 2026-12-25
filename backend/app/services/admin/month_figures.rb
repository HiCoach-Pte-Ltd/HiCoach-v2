module Admin
  # HiCoach's own figures for one month, for its bookkeeper (Joshua's question Q20): what HiCoach earned, what moved at
  # Airwallex, and what HiCoach held for others when the month ended. All of it comes from HiCoach's own records, by the
  # day the money moved in Singapore, and it asks Airwallex nothing. Integer cents.
  #
  # A month that is over stays as it was: each amount counts on the day its own event happened, and what happens to that
  # money later counts in the later month (MoneyMove for what can come back).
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
        Row.new(key: "refunded", label: "Sent back to students", cents: -went("refunded"), note: day_unknown("refunded")),
        Row.new(key: "by_hand", label: "Settled by hand by staff", cents: -by_hand_cents, note: "Counted as sent back in Airwallex, by staff themselves. Look up how it was settled"),
        Row.new(key: "disputed", label: "Taken back by students' banks", cents: -went("disputed"), note: [ "Less what they gave back", day_unknown("disputed") ].compact.join(". ")),
        Row.new(key: "paid_out", label: "Paid to coaches", cents: -went("paid_out"), note: "Payouts sent this month, less those that came back"),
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

    # Money that moved and isn't in any figure (MoneyMove.missing), which unexplained_cents can't see: the same lines count in
    # what moved and in what HiCoach holds.
    def missing = @missing ||= MoneyMove.missing
    def right? = unexplained_cents.zero? && missing.empty?

    # Why these figures can't be used yet; empty when they can.
    def warnings
      [ ("#{missing.sum(&:cents).then { Copy.money(_1) }} that moved isn't counted yet, in this month or another. HiCoach adds it by itself in the morning. Don't use these figures before that, and tell Joshua if this still shows tomorrow." if missing.any?),
        ("The three parts differ by #{Copy.money(unexplained_cents.abs)}. Don't use these figures yet: tell Joshua." unless unexplained_cents.zero?) ].compact
    end

    # shortcut: every cell is in quotes by hand; use a library if a cell ever holds a line break.
    # A file for Excel, Numbers or Google Sheets, one figure a row. It starts with a mark that tells Excel the text is UTF-8.
    def to_csv
      rows = [ [ "Month", "Part", "Figure", "S$", "Note" ] ]
      outside = Row.new(key: "outside", label: "Students paid HiCoach outside Airwallex", cents: outside_cents, note: "As staff marked it")
      { **parts, "Paid outside Airwallex" => [ outside ] }.each { |part, list| list.select(&:shown).each { rows << [ @month.strftime("%Y-%m"), part, _1.label, format("%.2f", _1.cents / 100.0), _1.note ] } }
      warnings.each { rows << [ @month.strftime("%Y-%m"), "Don't use yet", "", "", _1 ] }
      "\uFEFF#{rows.map { |row| row.map { "\"#{_1.to_s.gsub('"', '""')}\"" }.join(",") }.join("\r\n")}\r\n"
    end

    # The lists as the page and the file show them.
    def parts = { "What HiCoach earned" => own, "What moved at Airwallex" => moved, (over? ? "Held for others at the month's end" : "Held for others now") => held }

    private

    # --- What HiCoach earned ---

    def fees_cents
      charged.sum { _1.occasion.fee.fee_cents(earned_cents(_1)) } +
        paid_outside.reject { _1.for_package? }.sum { _1.fee.fee_cents(_1.amount_cents) } +
        purchases.sum { _1.charged_cents - _1.coach_cents } - went("was_fee") +
        ClassMonthShare.of_paid_months.where(status: "earned", updated_at: @range).sum("class_month_shares.cents - class_month_shares.coach_cents")
    end

    # What of a payment was earned: not what paid for nothing, nor what a class didn't cost of money taken early.
    def earned_cents(payment) = payment.earned_from_cents - payment.card_refunds.select(&:over_class_cost?).sum(&:amount_cents)

    def airwallex_cost_cents
      @airwallex_cost_cents ||= payments_in.sum do |cents, paynow|
        share, fixed = paynow ? Payments::CompareBooks::PAYNOW_FEE : Payments::CompareBooks::CARD_FEE
        cents.positive? ? (cents * share).round + fixed : 0
      end
    end

    # What refunds and disputes cost HiCoach, less what came off the coaches.
    def borne_cents
      disputed = went("disputed") + went("recorded") + dispute_earnings(@range) - went("disputed_credit") - went("covered")
      owed_for_credit = paid_outside.select(&:for_package?).sum(&:amount_cents)
      disputed - owed_for_credit + decided_back_cents + earned(%w[refund refund_made_up]) + let_go_cents
    end

    # What staff gave back when they decided about a lesson or a class, with what had gone back at Airwallex before.
    def decided_back_cents
      of_cards = CardRefund.where(created_at: @range).where.not(card_payment_id: nil).where.not(status: "dropped")
                           .includes(:left_over_payment, card_payment: { group_class_place: :disagreement }).reject { _1.left_over_payment || _1.over_class_cost? }
      of_cards.sum(&:amount_cents) + CardRefund.where(created_at: @range).where.not(disagreement_id: nil).sum(:amount_cents) + back_by_hand_cents
    end

    def back_by_hand_cents = @back_by_hand_cents ||= Disagreement.where(decided_at: @range).sum(:by_hand_cents)

    # HiCoach pays the coach for a student who hasn't paid (Payments::Unpaid.cover), and has it back when the student pays,
    # or when the lesson is decided for the student and comes off the coach (Disagreements::GiveBack).
    def covered_cents
      paid = UnpaidCharge.where(covered_at: @range).includes(*WHAT_FOR).sum { coach_got_cents(_1) + part_let_go_cents(_1) }
      by_card = charged.select { covered?(_1) }.sum { _1.occasion.fee.coach_receives_cents(earned_cents(_1)) }
      outside = paid_outside.select { _1.covered? && !_1.for_package? }.sum { coach_got_cents(_1) }
      paid - by_card - outside - let_go_cents
    end

    # What came off the coaches again for lessons and classes HiCoach had covered.
    def let_go_cents
      @let_go_cents ||= UnpaidCharge.where(paid_at: @range, paid_to: UnpaidCharge::NOBODY).where.not(covered_at: nil).includes(*WHAT_FOR).sum { coach_got_cents(_1) } +
                        UnpaidCharge.where.not(covered_at: nil).where(lesson: Lesson.where("let_go_cents > 0").joins(:disagreement).where(disagreements: { decided_at: @range }))
                                    .includes(*WHAT_FOR).sum { part_let_go_cents(_1) }
    end

    # What came off the coach when staff let only a part of it go (M232): the charge itself is smaller since. Covered only
    # after that, the coach never got it.
    def part_let_go_cents(charge)
      let_go = charge.lesson&.let_go_cents.to_i
      return 0 if let_go.zero? || charge.covered_at >= charge.lesson.disagreement.decided_at

      charge.fee.coach_receives_cents(charge.amount_cents + let_go) - coach_got_cents(charge)
    end

    def coach_got_cents(charge) = charge.fee.coach_receives_cents(charge.amount_cents)

    WHAT_FOR = [ { lesson: :disagreement, group_class_place: :group_class } ].freeze
    private_constant :WHAT_FOR

    # The lessons' and classes' payments that were earned this month.
    def charged
      @charged ||= CardPayment.where(status: "charged", settled_at: @range)
                              .includes(:left_over_payment, { card_refunds: :left_over_payment }, lesson: :unpaid_charge, group_class_place: %i[unpaid_charge group_class disagreement]).to_a
    end

    # Whether it paid what HiCoach had covered: not a payment from before that, when only the rest was owed.
    def covered?(payment) = payment.subject.unpaid_charge&.covered_at&.<=(payment.settled_at)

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
        cards = MoneyMove.where(kind: "taken", moved_at: @range).pluck(:cents)
        months = ClassMonth.paid.where(paid_at: @range).where.not(intent_id: nil).pluck(:amount_cents)
        packages = PackagePurchase.packages.paid.where(paid_at: @range).where.not(intent_id: nil).pluck(:charged_cents, :paynow)
        failed = CardRefund.where(created_at: @range).where(package_purchase_id: PackagePurchase.where(status: "failed").select(:id))
                           .or(CardRefund.where(created_at: @range).where(class_month_id: ClassMonth.where(status: "failed").select(:id)))
                           .includes(:package_purchase, :class_month).group_by(&:paid).map { |paid, refunds| [ refunds.sum(&:amount_cents), paid.try(:paynow?) ] }
        (cards + months).map { [ _1, false ] } + packages + failed
      end
    end

    # What left in the month less what came back in it, each on its own day (MoneyMove).
    def went(*kinds) = MoneyMove.where(kind: kinds, moved_at: @range).sum(:cents)

    # For what moved before the day was kept.
    def day_unknown(kind)
      cents = MoneyMove.where(kind: kind, moved_at: @range, day_known: false).sum(:cents)
      "#{Copy.money(cents)} of it counts on the day it was #{kind == "refunded" ? "decided" : "opened"}: HiCoach didn't keep the day it moved yet" if cents.positive?
    end

    # What was gone at that moment.
    def gone(*kinds, at) = MoneyMove.where(kind: kinds, moved_at: ...at).sum(:cents)

    # What staff said they gave back themselves: a refund that didn't go, what paid for nothing, a refund for a bank's
    # enquiry, and what had gone back at Airwallex before a disagreement was decided. Not what the student's bank gave of it.
    def by_hand_cents = went("by_hand", "recorded") + back_by_hand_cents

    # --- What HiCoach holds for others at a moment ---

    def coaches_cents(at)
      CoachEarning.where(earned_at: ...at).sum(:amount_cents) - gone("paid_out", at)
    end

    # What the coaches will have for credit not used yet. "Paid upfront" credit is theirs already. What was paid as expired and
    # comes off a removed coach again (Packages::PayBack) is credit once more, and goes back with the rest.
    def credit_cents(at)
      bought = PackagePurchase.paid.where(payout: "per_lesson").includes(:credit_batch)
      bought = bought.packages.where(paid_at: ...at).or(bought.where.not(card_payment_id: nil).where(created_at: ...at))
      ids = bought.map(&:id)
      bought.sum(&:coach_cents) - CoachEarning.where(package_purchase_id: ids, source: %w[package_credit_used package_credit_expired package_paid_back], earned_at: ...at).sum(:amount_cents) -
        CardRefund.where(package_purchase_id: ids, disagreement_id: nil, created_at: ...at).sum(:amount_cents) - gone("disputed_credit", at) - gone("was_credit", at)
    end

    # What cards paid that isn't used yet, months of weekly classes, and refunds that haven't gone.
    def waiting_cents(at)
      used = CardPayment.where(status: %w[charged credited], settled_at: ...at)
      left_over = LeftOverPayment.where(card_payment_id: used.select(:id)).sum(:amount_cents)
      left_over_back = CardRefund.where(id: LeftOverPayment.select(:card_refund_id), created_at: ...at).sum(:amount_cents)
      cards = gone("taken", at) - used.sum(:charged_cents) + left_over - left_over_back
      paid = ClassMonth.paid.where(paid_at: ...at)
      months = paid.sum(:amount_cents) - ClassMonthShare.of_paid_months.where(status: "earned", updated_at: ...at).sum(:cents) -
               CardRefund.where(class_month_id: paid.select(:id), created_at: ...at).sum(:amount_cents)
      to_go = CardRefund.where(created_at: ...at).where.not(status: "dropped").sum(:amount_cents) - gone("refunded", "by_hand", "covered", at)
      cards + months + to_go + gone("was_credit", "was_fee", at)
    end
  end
end
