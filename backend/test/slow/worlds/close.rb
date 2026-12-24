# The last word (CLOSE=1): nobody acts any more, Airwallex answers everything, the jobs run on for 10 days and two Sundays'
# payouts. Then every cent at Airwallex is compared with HiCoach's, payment by payment, and nothing is excused.
module Close
  def close_books
    DbFault.off = true if defined?(DbFault)
    @bank.down = false; @bank.fault_rate = 0; @bank.account_closed.clear
    clock = now
    (1..10 * 24).each do |h|
      at = clock + 1.hour
      (clock...at).step(20.minutes).each { |x| run_jobs(x, x + 20.minutes) }
      @bank.settle(@r)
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
    theirs = @bank.refunds.reject { |_, r| r[:state] == "FAILED" }
    ours = CardRefund.where.not(airwallex_id: nil).where.not(status: "failed").index_by(&:airwallex_id)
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
    cash = sums["taken"][0] - sums["given back"][0] - sums["paid out"][0] - taken_back
    wrong!("CLOSE Airwallex's balance #{@bank.balance} isn't taken - given back - paid out - disputed = #{cash}") if cash != @bank.balance
    check_all(full: true)
    puts "RAIN #{(@rain || {}).keys.map(&:last).tally}"
    puts "CLOSE seed #{SEED}: " + sums.map { |k, (a, b)| "#{k} #{a}/#{b}" }.join(", ") + ", disputed #{taken_back}, balance #{@bank.balance}"
  end
end
Sim.include(Close)
