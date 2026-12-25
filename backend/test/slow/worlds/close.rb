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
    check_all(full: true)
    given_up = CreditBatch.where.not(given_up_from: nil).includes(:package_purchase).to_a
    given_up.each { |b| wrong!("CLOSE #{b.payer.name} gave up credit and didn't close") if b.payer.closed_at.nil? }
    puts "GIVEN UP #{given_up.size} batches by closing an account, #{given_up.sum(&:left_minutes)} min, #{given_up.map { _1.package_purchase&.payout || _1.source }.tally}"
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
end
Sim.include(Close)
