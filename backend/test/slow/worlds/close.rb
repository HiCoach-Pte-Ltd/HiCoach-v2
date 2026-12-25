# The last word (CLOSE=1): nobody acts any more, Airwallex answers everything, the jobs run on for 10 days and two Sundays'
# payouts. Then every cent at Airwallex is compared with HiCoach's, payment by payment, and nothing is excused.
module Close
  def close_books
    DbFault.off = true if defined?(DbFault)
    @jobs_off = false
    @bank.down = false; @bank.fault_rate = 0; @bank.account_closed.clear
    clock = now
    (1..10 * 24).each do |h|
      at = clock + 1.hour
      (clock...at).step(20.minutes).each { |x| run_jobs(x, x + 20.minutes) }
      @bank.settle(@r)
      say_held
      answer_class_rain # nobody in such a class is charged until staff have the coach's answer
      (@held_messages.shift(3) + @bank.messages.slice!(0..) + (@held_back || []).slice!(0..)).each { hook(_1) }
      sunday if at.in_time_zone.sunday? && at.in_time_zone.hour == 10
      clock = at
    end
    pays, packs = CardPayment.where.not(intent_id: nil).index_by(&:intent_id), PackagePurchase.where.not(intent_id: nil).index_by(&:intent_id)
    sums = Hash.new { |h, k| h[k] = [ 0, 0 ] }
    @bank.book.each_value do |b|
      p, q = pays[b.id], packs[b.id]
      held = @bank.status(b.id) == "REQUIRES_CAPTURE" ? b.amount : 0
      our_held = p && p.status == "held" && !p.taken_early_at ? p.amount_cents : 0
      our_taken = if p then %w[charged credited].include?(p.status) || (p.status == "held" && p.taken_early_at) ? p.charged_cents.to_i : 0
      elsif q then q.status == "paid" ? q.charged_cents.to_i : 0 else 0
      end
      our_taken = b.taken if p && our_taken.zero? && LeftOverPayment.exists?(card_payment_id: p.id, amount_cents: b.taken)
      sums["held"][0] += held; sums["held"][1] += our_held
      sums["taken"][0] += b.taken; sums["taken"][1] += our_taken
      wrong!("CLOSE #{b.id} (#{b.order}): held #{held} at Airwallex, #{our_held} here (#{(p || q)&.status})") if held != our_held
      wrong!("CLOSE #{b.id} (#{b.order}): taken #{b.taken} at Airwallex, #{our_taken} here (#{(p || q)&.status})") if b.taken != our_taken
    end
    CardDispute.joins(:card_payment).where(card_payments: { intent_id: @bank.unrecorded.values.map { _1[:intent_id] } }).to_a.each { record_refund(_1) }
    left = @bank.unrecorded
    wrong!("CLOSE refunds for enquiries that staff can't record: #{left}") if left.any?
    web = @bank.web_refunds.except(*left.keys, *@bank.by_hand)
    sums["refunded for enquiries"] = [ web.values.sum { _1[:amount_cents] }, CardDispute.sum(:refunded_cents) ]
    wrong!("CLOSE refunds for enquiries: #{sums['refunded for enquiries']}") if sums["refunded for enquiries"].uniq.size > 1
    theirs = @bank.refunds.reject { |id, r| r[:state] == "FAILED" || @bank.web_refunds.key?(id) }
    ours = CardRefund.where.not(airwallex_id: nil).where.not(status: %w[failed dropped]).index_by(&:airwallex_id)
    (theirs.keys | ours.keys).each do |id|
      a, b = theirs[id]&.fetch(:amount_cents).to_i, ours[id]&.amount_cents.to_i
      sums["given back"][0] += a; sums["given back"][1] += b
      wrong!("CLOSE refund #{id}: #{a} at Airwallex, #{b} here") if a != b
    end
    CardRefund.where(status: "starting").each { wrong!("CLOSE refund #{_1.id} of #{_1.amount_cents} never left") }
    sent = @bank.payouts.values.reject { _1[:state] == "FAILED" }.group_by { _1[:request_id] }.transform_values { |l| l.sum { _1[:amount_cents] } }
    mine = Payout.where(status: %w[sent paid])
    sums["paid out"] = [ sent.values.sum, mine.sum(:amount_cents) ]
    wrong!("CLOSE payouts: #{sums['paid out']}") if sums["paid out"].uniq.size > 1
    wrong!("CLOSE a payout is stuck: #{Payout.where(status: 'starting').pluck(:id)}") if Payout.where(status: "starting").exists?
    taken_back = @bank.book.values.sum(&:disputed)
    cash = sums["taken"][0] - sums["given back"][0] - @bank.web_refunds.values.sum { _1[:amount_cents] } - sums["paid out"][0] - taken_back
    wrong!("CLOSE Airwallex's balance #{@bank.balance} isn't taken - given back - paid out - disputed = #{cash}") if cash != @bank.balance
    check_months
    check_all(full: true)
    puts "RAIN #{(@rain || {}).keys.map(&:last).tally}"
    # How often each rule was at work: a check that met nothing proves nothing.
    many = @classes.values.select { _1.last > 1 }
    puts "RULES #{many.count { _1.include?(:missed) }} classes of 2 or more missed by the coach, #{many.count { _1.include?(:rained) }} stopped by rain, " \
         "#{StudentWeatherReport.where.not(group_class_place_id: nil).group(:status).count} reports of rain in a class, #{@facts[:lowered].size} prices lowered, " \
         "#{CardDispute.where("refunded_cents > 0").count} refunds for enquiries recorded, #{GroupClass.where.not(said_held: nil).group(:said_held).count} classes staff asked about, #{@taught_without_card.size} taught with no card and owed, #{@credit_as_money.size} times credit given back as money, #{@kept_money.size} packages with an hour that had come back paid back at a removal and #{@kept_decided.size} by a decision, #{@bank_took_credit.size} times credit given back taken for a dispute, " \
         "#{@paid_early.size} class places paid with money taken before the class (#{@paid_early.values.count(&:positive?)} got some back), staff's decisions about class places #{@class_decided.values.tally}, #{@from_held.size} disputes paid first from what HiCoach still held, " \
         "#{@two_disputes.to_i} payments with two disputes, #{@nothing_forgotten.to_h.size} settled by staff beside a dispute, " \
         "#{@facts[:by_hand].values.map { _1[:pays] || "undecided" }.tally} pay a refund made by hand, " \
         "#{@facts[:charged_after_all].to_a.size} lessons charged after all (#{@facts[:charged_after_all].to_a.count(&:positive?)} with credit)"
    puts "CLOSE seed #{SEED}: " + sums.map { |k, (a, b)| "#{k} #{a}/#{b}" }.join(", ") + ", disputed #{taken_back}, balance #{@bank.balance}"
  end

  # What the Month page and its file say as a month ends. Nothing that happens later may change a cent of it (check_months).
  def keep_month(month) = (@months ||= {})[month] = Admin::MonthFigures.new(month, now: now).to_csv

  # The panel's Month page (Admin::MonthFigures) for each month: its three parts agree, and what moved is what Airwallex's
  # own list has for that month, to the cent. A payment or refund whose answer was lost counts on the day HiCoach heard of it (heard_at).
  def check_months
    lines = @bank.quietly { @bank.transactions(from: Time.at(0)) }
    by_web = @bank.refunds.select { |_, r| r[:request_id].nil? }
    first, last = Admin::MonthFigures.first_month, now.to_date.beginning_of_month
    MoneyMove.missing.each { wrong!("MONTH the lines of #{_1.model} #{_1.id} are #{_1.cents} off") }
    (first..last).select { _1.day == 1 }.each do |month|
      figures = Admin::MonthFigures.new(month, now: now)
      kept = @months&.fetch(month, nil)
      # Said then that it couldn't be used yet, as a line was missing (MoneyMove.missing): it is there now.
      if kept&.include?("Don't use yet") then puts "MONTH #{month} couldn't be used yet as it ended: #{kept.lines.last.strip}"
      elsif kept && kept != figures.to_csv
        kept.lines.zip(figures.to_csv.lines).each { |was, is| wrong!("MONTH #{month} changed after it ended: #{was.strip} is now #{is.strip}") if was != is }
      end
      heard = lines.select { heard_at(_1).in_time_zone.to_date.beginning_of_month == month }
      # A refund staff made in Airwallex's web app is in "Settled by hand", once they said what it was for. HiCoach never hears of one that failed.
      sent_back = heard.select { %w[REFUND REFUND_FAILURE].include?(_1.type) && !by_web.include?(_1.source_id) }.sum(&:amount_cents)
      disputed = heard.select { %w[DISPUTE DISPUTE_REVERSAL].include?(_1.type) }.sum(&:amount_cents)
      paid_out = heard.select { %w[PAYOUT PAYOUT_FAILURE].include?(_1.type) }.sum(&:amount_cents)
      ours = figures.moved.to_h { [ _1.key, _1.cents ] }
      pairs = { "paid_in" => heard.select { _1.type == "PAYMENT" }.sum(&:amount_cents), "refunded" => sent_back, "disputed" => disputed,
                "paid_out" => paid_out, "moved_cost" => -heard.sum(&:fee_cents) }
      pairs.each { |key, cents| wrong!("MONTH #{month} #{key}: #{ours[key]} on the page, #{cents} at Airwallex") if ours[key] != cents }
      wrong!("MONTH #{month} the page's parts differ by #{figures.unexplained_cents}") unless figures.unexplained_cents.zero?
      puts "MONTH #{month} #{(figures.own + figures.moved + figures.held).map { "#{_1.key} #{_1.cents}" }.join(', ')}"
    end
  end

  # When HiCoach counted a line on Airwallex's list about a payment, a refund, a dispute or a payout: within a day, or the line's own time.
  def heard_at(line)
    @refund_of ||= CardRefund.all.flat_map { |refund| [ refund.airwallex_id, *refund.earlier_ids.each_slice(2).map(&:first) ].compact.map { [ _1, refund.id ] } }.to_h
    @other_of ||= (Payout.where.not(airwallex_id: nil).pluck(:airwallex_id, :id) + CardDispute.pluck(:airwallex_id, :id)).to_h
    @paid_at ||= [ PackagePurchase, ClassMonth ].flat_map { |paid| paid.where.not(intent_id: nil).where.not(paid_at: nil).pluck(:intent_id, :paid_at) }.to_h
    @card_of ||= CardPayment.where.not(intent_id: nil).pluck(:intent_id, :id).to_h
    if line.type == "PAYMENT"
      at = @paid_at[line.source_id] || MoneyMove.where(record_id: @card_of[line.source_id], kind: "taken").minimum(:moved_at)
      return at&.between?(line.at, line.at + 1.day) ? at : line.at
    end
    MoneyMove.where(record_id: @refund_of[line.source_id] || @other_of[line.source_id], kind: %w[refunded disputed paid_out], cents: -line.amount_cents, moved_at: line.at..line.at + 1.day).minimum(:moved_at) || line.at
  end
end
Sim.include(Close)
