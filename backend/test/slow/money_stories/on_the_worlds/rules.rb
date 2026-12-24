# Money rules Joshua settled in December, worked out from docs/requirements.md: M116, M126, M158, M164 and M178. What the
# worlds need for them to come up is here too. "RULES" at the end of a run counts how often each did: 0 is not a pass.
module Rules
  COACHS = %w[coach coach_holiday coach_no_show].freeze # who cancelled is the coach's side
  BANK_HAS = %w[CHARGEBACK PRE_ARBITRATION ARBITRATION].freeze

  def rules_met = @rules_met ||= Hash.new(0)
  # A thing is counted once, however many evenings it is read again.
  def met(rule, id) = (@rules_seen ||= Set.new).add?([ rule, id ]) && rules_met[rule] += 1

  def acts_this_tick(share)
    super
    { enquiry: 14, enquiry_moves: 25, enquiry_record: 30, was_held: 10 }.each { |name, n| e = n * share * @scale * 2.5; (e.floor + (chance(e % 1) ? 1 : 0)).times { try(name) } }
  end

  def check_credit
    super
    check_expired_hour
    check_kept_hour_paid_once
    check_distance_back
    check_moved_grace if ENV["MOVE"]
    check_never_checked
  end

  def make_coach(i)
    c = super
    c.update!(surcharge_tiers: [ { "km" => 5, "cents" => 3000 }, { "km" => 10, "cents" => 4000 } ], trips_start_from: "1 Home Rd", trips_start_place: @home, surcharge_when_no_trip: i % 3 == 1) if ENV["EARLY"]
    c
  end

  # --- M126: a distance charge in money taken early that isn't owed goes back to the card, and HiCoach bears it --------------

  def check_distance_back
    CardPayment.where.not(taken_early_at: nil).where(updated_at: (now - 8.days)..).where.not(lesson_id: nil)
               .includes(:card_disputes, :card_refunds, :left_over_payment, lesson: %i[cancellation disagreement]).find_each do |p|
      l = p.lesson
      had = p.surcharge_cents.to_i
      over = l.status == "completed" ? l.ends_at : l.cancellation&.cancelled_at || l.updated_at
      next if had.zero? || p.status == "held" || Lesson::OPEN_STATUSES.include?(l.status) || [ over, p.updated_at ].max > now - 75.minutes || @outage_ends > now - 2.hours

      charged = p.status == "charged"
      owed = !charged ? 0 : l.status == "completed" || l.surcharge_when_no_trip ? l.surcharge_cents : 0
      back = [ had - owed, 0 ].max
      list = p.left_over_payment
      # More is left over than the distance: the lesson got shorter too, and that is staff's list, not this rule.
      next met("M126 with something else left over", p.id) if list && list.amount_cents != back && list.amount_cents > had
      next if charged && list.nil? && back.positive? && @bank.book[p.intent_id].taken <= p.amount_cents - had + owed

      sent = list&.card_refund_id && CardRefund.find(list.card_refund_id)
      theirs = sent&.airwallex_id ? @bank.refunds[sent.airwallex_id] : nil
      who = "#{name_of(l)}: #{@bank.book[p.intent_id].taken} was taken early with #{had} of it for distance, #{owed} is owed for the trip"
      if back.zero? then wrong!("#{who}, and #{sent.amount_cents} went back") if sent
      elsif p.card_disputes.any? || @disputes.any? { _1[:intent] == p.intent_id }
        met("M126 with the bank asking", p.id)
        wrong!("#{who}, the bank was asked, and it is on no list") if list.nil?
      elsif sent.nil? then wrong!("#{who}: #{back} should go back to the card, and nothing was sent (#{list&.why.inspect} #{list&.amount_cents.inspect})")
      elsif sent.amount_cents != back || (theirs && theirs[:amount_cents] != back) then wrong!("#{who}: #{back} should go back, not #{sent.amount_cents} (#{theirs&.fetch(:amount_cents).inspect} at the bank)")
      else met("M126 distance charge #{theirs && theirs[:state] != 'FAILED' ? 'back on the card' : 'back, and the refund failed'}", p.id)
      end
      wrong!("#{who}: the coach has #{sent.amount_cents} less for it") if sent && CoachEarning.where(lesson_id: l.id, source: "refund").sum(:amount_cents) != -CardRefund.where(card_payment_id: l.card_payments.map(&:id)).where.not(id: sent.id).sum(:amount_cents)
    end
  end

  # --- M158: an hour past its last day comes back for 4 weeks when the coach's side cancels, and not when the student does -----

  def check_expired_hour
    Cancellation.where(cancelled_at: (now - 3.days)..(now - 10.minutes)).includes(lesson: { credit_uses: :credit_batch }).find_each do |c|
      l = c.lesson
      next unless l&.status == "cancelled"
      next if @gone[l.payer_id] || @facts[:off].key?(l.payer_id) || @gone[coach_of(l).user_id] || @facts[:off].key?(coach_of(l).user_id)

      day = c.cancelled_at.in_time_zone.to_date
      gone = l.credit_uses.select { _1.status == "returned" && _1.updated_at.between?(c.cancelled_at - 1.minute, c.cancelled_at + 5.minutes) && _1.credit_batch.expires_on < day }
      next if gone.empty?

      minutes = gone.sum(&:minutes)
      new = CreditBatch.where(lesson_id: l.id, added_at: (c.cancelled_at - 1.minute)..(c.cancelled_at + 5.minutes)).where.not(source: %w[weather taken_early]).to_a
      ours = COACHS.include?(c.reason)
      rule = ours ? "M158 expired hour back (#{c.reason})" : "M158 expired hour stays gone (#{c.reason})"
      next met("#{rule}, while the bank has the package", l.id) if gone.any? { |u| (q = PackagePurchase.find_by(id: u.credit_batch.package_purchase_id)) && (q.card_disputes.any? || @disputes.any? { |d| d[:intent] == q.intent_id }) }

      got = new.sum(&:minutes)
      wrong!("#{name_of(l)}: #{minutes} min of its credit had run out, #{c.reason} cancelled on #{day}, and #{got} came back, not #{ours ? minutes : 0}") if got != (ours ? minutes : 0)
      new.each do |b| # staff can make it longer after
        until_day = CreditExtension.where(credit_batch_id: b.id).order(:created_at).pick(:previous_expires_on) || b.expires_on
        wrong!("#{name_of(l)}: the hour that came back on #{day} can be booked with until #{until_day}, not #{day + 28}") if until_day != day + 28
      end if ours
      met(rule, l.id)
    end
  end

  # As if it had been bought long ago: its last day is today.
  def do_credit_runs_out
    u = someone(CreditUse.where(status: "reserved").joins(:lesson, :credit_batch).where(lessons: { status: "confirmed", starts_at: (now + 26.hours).. })
                         .where("credit_batches.expires_on > ?", now.to_date).where.not(credit_batches: { package_purchase_id: nil }).order(:created_at, :id)) or return
    u.credit_batch.update_columns(expires_on: now.to_date, updated_at: now)
    note("the credit #{u.credit_batch_id} of lesson #{u.lesson_id} runs out tonight")
  end

  def do_cancel_run_out
    l = pick(Lesson.where(status: "confirmed", starts_at: (now + 1.hour)..).joins(credit_uses: :credit_batch).where(credit_uses: { status: "reserved" })
                   .where("credit_batches.expires_on < ?", now.to_date).order(:starts_at, :id).distinct.to_a) or return
    case pick(%i[other other asked holiday student])
    when :other then coach_cancels(l, "other")
    when :asked then coach_cancels(l, "student_asked")
    when :student then student_cancels(l)
    else
      d = l.starts_at.in_time_zone.to_date
      call(:post, coach_user(coach_of(l)), "coach/holidays", { starts_on: d.iso8601, ends_on: d.iso8601 })
    end
  end

  # The hour was paid to the coach when it ran out: a lesson it pays for later brings nothing more.
  def check_kept_hour_paid_once
    CreditUse.where(status: "used", updated_at: (now - 4.days)..).joins(:credit_batch).where(credit_batches: { source: "coach_cancelled" }).includes(:lesson).find_each do |u|
      l = u.lesson
      next if l.credit_uses.reject { _1.status == "returned" }.any? { _1.credit_batch.source != "coach_cancelled" } || l.card_payments.any? || l.unpaid_charge
      got = CoachEarning.where(lesson_id: l.id).sum(:amount_cents)
      wrong!("#{name_of(l)}: paid with an hour the coach was paid for when it ran out, and the coach got #{got} more") unless got.zero?
      met("M158 the hour pays for a later lesson, the coach isn't paid twice", l.id)
    end
  end

  # --- M178: what HiCoach refunded for an enquiry, and the bank then takes too, comes off the coach once ------------------------

  # asked: what the bank asked about; back: what staff refunded at Airwallex; took: what the bank has now.
  def do_enquiry
    p = someone(CardPayment.where(status: "charged").where.not(lesson_id: nil).where(settled_at: (now - 14.days)..(now - 3.hours)).where.missing(:card_refunds, :card_disputes, :left_over_payment)
                           .where.not(lesson_id: Disagreement.select(:lesson_id)).order(:created_at, :id)) or return
    return if @disputes.any? { _1[:intent] == p.intent_id } || @gone[p.payer_id] || (taken = @bank.book[p.intent_id].taken) < 400
    half = taken / 2
    asked, back = pick([ [ taken, taken ], [ taken, half ], [ half, half ] ])
    # over: the other acts leave it alone.
    d = { id: "dst_enq_#{@disputes.size}", intent: p.intent_id, amount: asked, stage: "RFI", status: "REQUIRES_RESPONSE", over: true, step: :asked, asked: asked, back: back, back_recorded: 0, took: 0, lesson: p.lesson_id }
    @disputes << d
    (@enquiries ||= {})[p.intent_id] = d
    move_dispute(d)
  end

  def do_enquiry_moves
    d = pick((@enquiries || {}).values.reject { %i[refunded end].include?(_1[:step]) }) or return
    case d[:step]
    when :asked
      move_dispute(d.merge!(status: "ACCEPTED"))
      @bank.quietly { d[:web] = @bank.refund_in_web_app(d[:intent], d[:back], state: "SETTLED") }
      d[:step] = :refunded
      note("staff refund #{d[:back]} of #{d[:intent]} in Airwallex's web app")
    when :recorded
      return d[:step] = :end if chance(0.3)
      amount = pick([ d[:back], d[:asked], d[:back] ])
      # Sometimes Airwallex gives the bank's taking a number of its own.
      d[:id] = "#{d[:id]}_b" if chance(0.4)
      move_dispute(d.merge!(stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount: amount, took: amount, step: :taken))
      met("M178 the bank took #{amount == d[:back] ? 'as much as was refunded' : 'more than was refunded'}, of #{d[:asked] == d[:back] ? 'all' : 'part of'} what it asked", d[:intent])
    when :taken
      status = pick(%w[WON LOST REVERSED])
      move_dispute(d.merge!(status: status, took: status == "LOST" ? d[:took] : 0, step: :end))
      met("M178 then #{status}", d[:intent])
    end
  end

  def do_enquiry_record
    d = pick((@enquiries || {}).values.select { _1[:step] == :refunded }) or return
    x = CardDispute.find_by(airwallex_id: d[:id]) or return
    staff("record the refund for an enquiry") { Payments::Chargeback.new(x.airwallex_id, now: now).record_refund([ d[:web] ], by: @staff); true } or return
    d.merge!(back_recorded: d[:back], step: :recorded)
  end

  # S$40 refunded of S$40 asked, and S$40 taken: once. S$40 refunded of S$80 asked, and S$40 taken: the other half, so S$80.
  def off_for_enquiry(intent)
    d = @enquiries&.dig(intent) or return
    [ [ d[:asked], d[:took] ].max, d[:back_recorded] + d[:took] ].min
  end

  def web_unrecorded?(intents) = intents.any? { |i| (d = @enquiries&.dig(i)) && d[:web] && d[:back_recorded].zero? }

  # --- M164: a class short of students whose check never ran -------------------------------------------------------------------

  # Some nights the server's jobs are off from the evening until the morning or the afternoon after.
  def jobs_off?(at)
    @jobs_off ||= []
    if ENV["JOBSOFF"] && at.hour == 19 && (@jobs_off.last&.last || @start) < at - 2.days && chance(0.6)
      @jobs_off << [ at, at + (12 + @r.rand(10)).hours ]
      @outage_ends = [ @outage_ends, @jobs_off.last.last ].max
      note("the jobs are off until #{@jobs_off.last.last.in_time_zone}")
    end
    @jobs_off.any? { |from, to| at.between?(from, to) }
  end

  def last_check(g)
    night = (g.starts_at.in_time_zone.to_date - 1).in_time_zone + 20.hours
    [ night, g.cancellation_window_closes_at ].max
  end

  def never_checked?(g)
    return false unless g.status == "open" && g.said_held.nil? && g.weather_stopped_at.nil? && g.ends_at <= now && g.created_at < last_check(g)
    count = counted_of(g)
    count < g.min_students && (@jobs_off || []).any? { |from, to| from <= last_check(g) && to >= g.starts_at }
  end

  def do_was_held
    g = pick(GroupClass.where(status: "open", settled_at: nil, said_held: nil, ends_at: ..now).order(:starts_at, :id).select { never_checked?(_1) }) or return
    held = chance(0.5)
    staff("class #{held ? 'was' : 'was not'} held") { GroupClasses::WasHeld.answer(g, held: held, by: @staff, now: now); true } && met("M164 staff said it #{held ? 'was' : "wasn't"} held", g.id)
  end

  def check_never_checked
    GroupClass.where(ends_at: (now - 5.days)..now).includes(:places).find_each do |g|
      next unless never_checked?(g)
      met("M164 class waits for staff", g.id) if g.places.any? { _1.status == "confirmed" }
      wrong!("class #{g.id} was never checked and is short of students, and staff aren't asked") if g.places.any? { _1.status == "confirmed" } && GroupClasses::WasHeld.to_ask(now).none? { _1.id == g.id }
    end
  end

  # --- M116: a moved lesson in the first 48 hours isn't cancelled for its card ------------------------------------------------

  def check_moved_grace
    Lesson.where(id: @old.values, starts_at: @start..(@start + 48.hours)).includes(:cancellation).find_each do |l|
      met("M116 moved lesson in the first 48 hours", l.id)
      met("M116 taught without a card", l.id) if l.status == "completed" && l.unpaid_charge
      wrong!("#{name_of(l)} moved, starts within 48 hours, and was cancelled for its card") if l.cancellation&.reason == "failed_hold"
    end
  end
end
Sim.prepend(Rules)
# The world's clock stands still within a moment, so two payments of one lesson had the same created_at, which real ones never have.
CardPayment.before_create do
  $tie = $tie&.first == Time.current ? [ $tie[0], $tie[1] + 1 ] : [ Time.current, 1 ]
  self.created_at = Time.current - 0.5 + ($tie[1] * 0.001)
end
