module Payments
  # What Airwallex's own list says moved (its financial transactions), against what HiCoach recorded, for the days since
  # the last comparison (BooksJob). It finds what no message and no question would: another amount, a refund or transfer
  # made by hand in Airwallex, a payout sent back weeks later, a fee that isn't the one agreed. It moves no money and
  # changes nothing. Returns sentences for staff, with Airwallex's ids and amounts and nothing about a person; none when
  # all is equal, to the cent.
  #
  # Airwallex doesn't say which id stands on a line: for a card payment it can be the payment's or its attempt's, for a
  # refund or a payout Airwallex's own or the number HiCoach asked with (request_id).
  # When HiCoach has records of a kind and not one is found by its id, that kind "couldn't be compared": nothing is
  # called missing.
  class CompareBooks
    # Airwallex's price: 3.3% + S$0.50 for a Singapore card, 1% + S$0.50 for PayNow (docs/requirements.md, "Money").
    CARD_FEE = [ BigDecimal("0.033"), 50 ].freeze
    PAYNOW_FEE = [ BigDecimal("0.01"), 50 ].freeze
    # A line and HiCoach's record of the same thing can stand this far apart and still be found.
    APART = 1.day
    KINDS = { payment: "card or PayNow payment", refund: "refund", payout: "payout" }.freeze
    # What HiCoach has no record of by its nature: its own lines for the fee are looked at with the fees.
    FEE_LINE = "FEE".freeze

    # One of HiCoach's records. at: when it says the money moved. since: when Airwallex can first have had a line for it.
    Record = Data.define(:kind, :ids, :cents, :at, :since, :fee)

    # from, to: the days compared. fees_from: since when the fees are looked at, or nil for not this time.
    def initialize(from:, to:, fees_from: nil, gateway: Payments.gateway)
      @from = from
      @to = to
      @fees_from = fees_from
      @gateway = gateway
    end

    # { differences: [...], not_compared: [...], fees: [...] }
    def call
      start = [ @from, @fees_from ].compact.min - APART
      records = payments(start) + refunds + payouts
      @lines = @gateway.transactions(from: [ start, *records.map(&:since), *failed_these_days.map { _1.created_at - APART } ].min).reject { _1.amount_cents.zero? && _1.type != FEE_LINE }
      @by_id = @lines.group_by { [ kind_of(_1), _1.source_id ] }
      @records = records.map { with_attempt(_1) }
      { differences: KINDS.keys.flat_map { readable?(_1) ? missing(_1) : [] } + unexpected, not_compared: not_compared, fees: fees }
    end

    private

    # The payments HiCoach says were taken, also those that paid for nothing (LeftOverPayment). A class month and a package have a payment of their own; one that was refused
    # after the money came isn't here, and its line is known by its refund (recorded?). Nor is credit made of money taken
    # early (not in packages): its card payment is, with the distance charge in it. Airwallex's line can be as old as
    # the payment: money taken early for a place in a class is the place's only once the class is over, and a message can be lost.
    def payments(start)
      times = (start..)
      card = CardPayment.where(status: %w[charged credited]).or(CardPayment.where.not(taken_early_at: nil))
                        .where("COALESCE(taken_early_at, settled_at) >= ?", start)
      stray = LeftOverPayment.joins(:card_payment).where(created_at: times, card_payments: { taken_early_at: nil }).where.not(card_payments: { status: %w[charged credited] })
      stray.map { record(:payment, _1.card_payment.intent_id, _1.amount_cents, _1.created_at, CARD_FEE, since: _1.card_payment.created_at) } +
        card.map { record(:payment, _1.intent_id, _1.charged_cents, _1.taken_early_at || _1.settled_at, CARD_FEE, since: _1.created_at) } +
        ClassMonth.where(status: "paid", paid_at: times).where.not(intent_id: nil).map { record(:payment, _1.intent_id, _1.amount_cents, _1.paid_at, CARD_FEE) } +
        PackagePurchase.packages.where(status: "paid", paid_at: times).where.not(intent_id: nil)
                       .map { record(:payment, _1.intent_id, _1.charged_cents, _1.paid_at, _1.paynow? ? PAYNOW_FEE : CARD_FEE) }
    end

    # updated_at: when it was seen to be done.
    def refunds
      CardRefund.where(status: "done", updated_at: @from...@to).map { record(:refund, [ _1.airwallex_id, _1.request_id ], _1.amount_cents, _1.updated_at, nil, since: _1.created_at) }
    end

    def payouts
      Payout.where(status: "paid", paid_at: @from...@to).map { record(:payout, [ _1.airwallex_id, _1.request_id ], _1.amount_cents, _1.paid_at, nil, since: _1.created_at) }
    end

    def record(kind, id, cents, at, fee, since: at)
      Record.new(kind: kind, ids: Array(id).compact, cents: cents.to_i, at: at, since: since - APART, fee: fee)
    end

    # The attempt's id is asked for only when the payment's own isn't on any line.
    def with_attempt(record)
      return record if record.kind != :payment || lines_for(record).any?

      attempt = @gateway.attempt_id(record.ids.first)
      attempt ? record.with(ids: record.ids + [ attempt ]) : record
    end

    # More than one when Airwallex moved the same thing twice.
    def lines_for(record) = record.ids.flat_map { @by_id.fetch([ record.kind, _1 ], []) }

    # A payment, a refund or a payout by what the line says happened; nil for anything else. One that failed or came
    # back is something else: it has the id of the first.
    def kind_of(line)
      case line.type
      when "PAYMENT" then :payment
      when "REFUND" then :refund
      when "PAYOUT", "TRANSFER" then :payout
      end
    end

    def on_these_days?(time) = time.nil? || (time >= @from && time < @to)

    def readable?(kind)
      ours = @records.select { _1.kind == kind }
      ours.empty? || ours.any? { lines_for(_1).any? }
    end

    def not_compared
      KINDS.reject { |kind, _| readable?(kind) }.map do |kind, word|
        ours = @records.count { _1.kind == kind }
        "#{word.pluralize.upcase_first} couldn't be compared: HiCoach has #{ours}, Airwallex's list has #{@lines.count { kind_of(_1) == kind }}, and no id is the same"
      end
    end

    # HiCoach's records of these days: is there a line, and for the same amount?
    def missing(kind)
      @records.select { _1.kind == kind && on_these_days?(_1.at) }.filter_map do |record|
        lines = lines_for(record)
        next "A #{KINDS[kind]} of #{sgd(record.cents)} in HiCoach isn't in Airwallex's list (#{record.ids.first})" if lines.empty?
        next if lines.sum { _1.amount_cents.abs } == record.cents && lines.all? { _1.currency == CURRENCY }

        "A #{KINDS[kind]} is #{sgd(record.cents)} in HiCoach and #{lines.map { amount(_1) }.join(' and ')} at Airwallex (#{record.ids.first})"
      end
    end

    # Airwallex's lines of these days that HiCoach has no record of, and the earlier ones of a refund that failed on these days.
    def unexpected
      failed = failed_these_days.flat_map(&:failed_tries).flatten.compact
      lines = @lines.select { (on_these_days?(_1.at) || (_1.at < @to && failed.include?(_1.source_id))) && _1.type != FEE_LINE }
      lines.reject { known?(_1) }.map { says(_1) }
    end

    def known?(line)
      kind = kind_of(line)
      return !readable?(kind) || found_ids.include?([ kind, line.source_id ]) || recorded?(kind, line) if kind

      case line.type
      when "REFUND_FAILURE", "REFUND_REVERSAL" then failed_try(line).exists?
      when "PAYOUT_FAILURE", "PAYOUT_REVERSAL" then named(Payout.where(status: "failed"), line).exists?
      when /\ADISPUTE/ then CardDispute.exists?(airwallex_id: line.source_id)
      else false
      end
    end

    def found_ids = @found_ids ||= @records.flat_map { |record| record.ids.map { [ record.kind, _1 ] } }.to_set

    # One that isn't among the days' records: still on its way, or failed since.
    def recorded?(kind, line)
      cents = line.amount_cents.abs
      case kind
      # One made in Airwallex's web app is known by Airwallex's id once staff recorded it (Chargeback#record_refund) or
      # said who pays it (Disagreements::Decide).
      when :refund
        named(CardRefund.where.not(status: %w[failed dropped]), line).exists?(amount_cents: cents) || came_back?(line) ||
          CardDispute.exists?([ "? = ANY(recorded_refund_ids)", line.source_id ]) ||
          Disagreement.exists?([ "? = ANY(by_hand_refund_ids)", line.source_id ])
      when :payout then named(Payout, line).exists?(amount_cents: cents)
      else [ PackagePurchase, ClassMonth ].any? { _1.joins(:card_refunds).exists?(intent_id: line.source_id) }
      end
    end

    def named(rows, line) = rows.where(airwallex_id: line.source_id).or(rows.where(request_id: line.source_id))

    # A refund one of whose tries, by the number on the line, failed there. Staff may have sent it again or settled it by hand since.
    def failed_try(line) = named(CardRefund.where(status: %w[failed dropped]), line).or(CardRefund.where("? = ANY (earlier_ids)", line.source_id))
    def failed_these_days = @failed_these_days ||= CardRefund.where(failed_at: @from...@to).to_a

    # Money that left for a try that failed is known only when the list also has it coming back: without that the student
    # has it. The line that says so can be a day late, so a try that failed after these days is looked at when its own day is
    # compared, and it can have the other of the try's two ids.
    # shortcut: the refund has one failed_at, so an earlier try told before is told again when a later one fails too; keep a time for each try if staff ever read one twice.
    def came_back?(line)
      refund = failed_try(line).find_by(amount_cents: line.amount_cents.abs) or return false
      ids = refund.failed_tries.find { _1.include?(line.source_id) }
      refund.failed_at >= @to || @lines.any? { %w[REFUND_FAILURE REFUND_REVERSAL].include?(_1.type) && ids.include?(_1.source_id) && _1.at.to_i >= line.at.to_i }
    end

    def says(line)
      if line.type == "REFUND" && (refund = failed_try(line).first)
        since = if !refund.failed? then ", and it was sent again" elsif refund.settled_by_hand? then ", and it was settled by hand" end
        return "A refund of #{sgd(refund.amount_cents)} failed in HiCoach#{since}. Airwallex's list has #{amount(line)} that left for it and didn't come back (#{line.source_id})"
      end

      "Airwallex has a #{line.type.downcase.tr('_', ' ')} of #{amount(line)} that HiCoach doesn't have like that (#{line.source_id})"
    end

    # What Airwallex kept of each payment against its price. One sentence for all, as a wrong price is wrong on every one.
    def fees
      return [] unless @fees_from

      pairs = @records.select { _1.kind == :payment && _1.at >= @fees_from && _1.at < @to }.filter_map { |record| (line = lines_for(record).first) && [ record, line ] }
      return [] if pairs.empty?

      own = @lines.select { _1.type == FEE_LINE && _1.at && _1.at >= @fees_from && _1.at < @to }
      if pairs.all? { |_, line| line.fee_cents.to_i.zero? }
        return [ "Airwallex's fees couldn't be compared: no payment's line has one, and #{own.size} #{own.one? ? 'line is' : 'lines are'} for fees alone, #{sgd(own.sum { _1.amount_cents.abs })} in all" ]
      end

      wrong = pairs.reject { |record, line| line.fee_cents.to_i.abs == expected_fee(record) }
      return [] if wrong.empty?

      kept = wrong.sum { |_, line| line.fee_cents.to_i.abs }
      [ "Airwallex's fee isn't its price on #{wrong.size} of #{pairs.size} payments: it kept #{sgd(kept)}, and its price makes " \
        "#{sgd(wrong.sum { |record, _| expected_fee(record) })} (the first: #{wrong.first.first.ids.first})" ]
    end

    def expected_fee(record)
      share, fixed = record.fee
      (record.cents * share).round + fixed
    end

    def amount(line) = line.currency == CURRENCY ? sgd(line.amount_cents.abs) : "#{line.currency} #{format('%.2f', line.amount_cents.abs / 100.0)}"
    def sgd(cents) = format("S$%.2f", cents / 100.0)
  end
end
