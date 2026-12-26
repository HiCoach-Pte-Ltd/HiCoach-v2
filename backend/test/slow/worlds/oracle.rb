# The sums, worked out from docs/requirements.md and not from the services. Money in cents.
module Oracle
  # Fees and payments: 3.6% rounded up + S$1; at least S$1.04; a package 3.6% + S$0.50 + S$0.50 an hour.
  Rate = Struct.new(:pct, :flat, :pflat, :phour) do
    def pct_of(c) = Rational(c * pct, 10_000).ceil
    def least = @least ||= (1..).find { |c| c >= pct_of(c) + flat }
    def charge(due) = due <= 0 ? 0 : [ due, least ].max
    def coach(due) = (c = charge(due)).zero? ? 0 : c - pct_of(c) - flat
    def pack(price, hours) = price.zero? ? 0 : price - pct_of(price) - pflat - phour * hours
  end

  def fee_of(id) = (@fees ||= {})[id] ||= Fee.find(id).then { Rate.new(_1.percent_hundredths, _1.flat_cents, _1.package_flat_cents, _1.package_hour_cents) }
  def price(rate, minutes) = Rational(rate * minutes, 60).round(half: :up)

  def promo_off(code, cents)
    return 0 unless code
    off = code.percent_off ? cents * code.percent_off / 100 : code.amount_off_cents
    off = [ off, 8000 ].min if code.coach_profile_id.nil?
    [ off, cents ].min
  end

  FREE = %w[coach coach_no_show no_answer_from_coach no_answer_from_student failed_hold series_cancelled coach_holiday another_booking_accepted week_skipped request_withdrawn link_declined account_switched_off].freeze

  def name_of(l) = "lesson #{l.id} (#{@by_id[l.payer_id]&.name} with #{coach_of(l).slug}, #{l.starts_at.in_time_zone.strftime('%-d %b %H:%M')}, #{l.duration_minutes} min at #{l.rate_cents}, #{l.status}#{" #{l.cancellation&.reason}" if l.cancellation})"

  def check_lessons(since)
    earned = CoachEarning.where.not(lesson_id: nil).to_a.group_by(&:lesson_id)
    codes = PromoCode.all.index_by(&:id)
    Lesson.where(updated_at: since.., status: %w[completed cancelled declined]).or(Lesson.where(ends_at: since..now, status: Lesson::OPEN_STATUSES))
          .includes(:cancellation, :unpaid_charge, :credit_uses, { card_payments: [ :card_refunds, :card_disputes, :left_over_payment ] }, :disagreement, :weather_report).find_each do |l|
      one_lesson(l, earned[l.id] || [], codes)
    end
  end

  def one_lesson(l, earned, codes)
    who = name_of(l)
    fee = fee_of(l.fee_id)
    credit = l.credit_uses.select { _1.status == "used" }.sum(&:minutes)
    reserved = l.credit_uses.select { _1.status == "reserved" }.sum(&:minutes)
    intents = l.card_payments.map(&:intent_id).compact
    taken = intents.sum { @bank.book[_1]&.taken.to_i }
    times = intents.count { @bank.book[_1]&.taken.to_i.positive? }
    credited = l.card_payments.select { _1.status == "credited" }.sum { @bank.book[_1.intent_id].taken }
    # What became credit, with what staff are to settle of it, is all that was taken.
    l.card_payments.select { _1.status == "credited" }.each do |p|
      got = PackagePurchase.where(card_payment_id: p.id).sum(:charged_cents) + p.left_over_payment&.amount_cents.to_i
      wrong!("#{who}: #{@bank.book[p.intent_id].taken} was taken early, and #{got} of it is credit or on staff's list") if got != @bank.book[p.intent_id].taken
    end
    left = l.card_payments.reject { _1.status == "credited" }.sum { _1.left_over_payment&.amount_cents.to_i }
    off = @gone[l.payer_id] || @facts[:off].key?(l.payer_id) || @gone[coach_of(l).user_id] || @facts[:off].key?(coach_of(l).user_id)
    can = l.cancellation
    # Weather is always charged, also for a lesson that a holiday had cancelled in time and that was on again (seed 3301).
    late = can && @facts[:late].key?(l.id) && (can.reason == "weather" || @facts[:late][l.id])
    free_price = price(l.rate_cents, l.duration_minutes).zero?
    # The coach lowered the price of this lesson (M169): it never goes up again.
    wrong!("#{who} was lowered to #{@facts[:lowered][l.id]} an hour and costs #{l.rate_cents}") if @facts[:lowered].key?(l.id) && l.rate_cents > @facts[:lowered][l.id]
    if can && @facts[:late].key?(l.id) && %w[student weather student_holiday].include?(can.reason) && !free_price && can.charged? != late
      wrong!("#{who} was cancelled #{late ? 'late' : 'in time'} and HiCoach says charged=#{can.charged?} (cancelled #{can.cancelled_at.in_time_zone}, window #{l.cancellation_window_hours} h, free until #{l.free_cancel_until&.in_time_zone.inspect})")
    end
    went = l.status == "completed"
    paid_for = went || (l.status == "cancelled" && !FREE.include?(can&.reason) && (can.reason == "weather" || can.inside_window))
    if Lesson::OPEN_STATUSES.include?(l.status)
      # Charged after all: it is a booked lesson again from the moment staff decided so, hours after it ended.
      wrong!("#{who} ended and nothing came of it") if [ l.ends_at, l.disagreement&.decided_at, NoShowReport.where(lesson_id: l.id).maximum(:updated_at) ].compact.max < now - 75.minutes && !off && !NoShowReport.where(lesson_id: l.id, status: "waiting").exists? && @outage_ends < now - 1.hour
      return
    end
    unless paid_for
      wrong!("#{who} costs nothing, and #{taken - credited - left} was taken (#{l.card_payments.map { [ _1.status, _1.intent_id ] }})") if taken - credited - left != 0 && settled?(l)
      wrong!("#{who} costs nothing and used #{credit} min of credit") if credit.positive?
      wrong!("#{who} is over and #{reserved} min of credit stay reserved") if reserved.positive?
      money = earned.sum(&:amount_cents)
      wrong!("#{who} costs nothing, and the coach has #{money}: #{earned.map { [ _1.source, _1.amount_cents ] }}") if money != 0 && settled?(l)
      return
    end
    return if (can ? can.cancelled_at : l.ends_at) > now - 75.minutes || @outage_ends > now - 1.hour
    # Paid just now, and the answer was lost: HiCoach's next run finds the money. The check of every lesson looks again.
    return if @bank.just_lost?(now) && l.card_payments.any? { _1.held? && _1.updated_at > now - 30.minutes }
    return if NoShowReport.where(lesson_id: l.id, status: "waiting").exists?

    code = codes[l.promo_code_id]
    full = price(l.rate_cents, l.duration_minutes)
    part = price(l.rate_cents, l.duration_minutes - credit)
    trip = went || l.surcharge_when_no_trip ? l.surcharge_cents : 0
    offc = promo_off(code, part)
    due = fee.charge(part - offc + trip)
    u = l.unpaid_charge
    owed = u && u.paid_at.nil? ? u.amount_cents : 0
    outside = u&.paid_to ? u.amount_cents : 0
    credited_outside = u&.paid_to == "credit"
    unless credited_outside
      got = taken - credited - left
      # M163: a week the coach confirmed, whose link to accept never went out because the jobs were off, isn't owed.
      never_asked = ENV["JOBS_OFF"] && went && got.zero? && u.nil? && l.card_payments.empty? && l.recurring_series&.coach_confirmed_at
      @taught_without_card << l.id if went && u && l.card_payments.empty?
      # Money taken early that pays its part as credit: a code comes off what the card pays for all of it, not off the rest.
      own = PackagePurchase.joins(:credit_batch).where(card_payment_id: l.card_payments.map(&:id), credit_batch: { id: l.credit_uses.select { _1.status == "used" }.map(&:credit_batch_id) }).to_a if code
      if own.present?
        by_card = l.credit_uses.select { |u| u.status == "used" && own.any? { _1.credit_batch.id == u.credit_batch_id } }.sum(&:minutes)
        rest = price(l.rate_cents, l.duration_minutes - credit + by_card)
        due = fee.charge(rest - promo_off(code, rest) + trip) - own.sum(&:charged_cents)
      end
      # Staff let go of what was still owed, but not of credit the payer keeps for the lesson (M232).
      let_go = u && l.disagreement&.outcome == "refunded" ? l.let_go_cents.to_i : 0
      if got + owed + outside + let_go != due && !never_asked && !(off && got.zero? && owed.zero?)
        wrong!("#{who}, #{credit} min by credit, code #{code&.code}, distance #{trip}: should cost the card #{due}; taken #{got} (#{taken} in all), owed #{owed}, settled outside #{outside} [#{l.card_payments.map { "#{_1.status} #{_1.amount_cents}/#{_1.charged_cents}#{' early' if _1.taken_early_at}" }}]")
      end
      wrong!("#{who} was paid by card #{times} times: #{intents.map { @bank.book[_1]&.taken }}") if times - l.card_payments.count { %w[credited returned].include?(_1.status) || _1.left_over_payment&.settled? } > 1
    end
    # The coach's: the card part less the fee, HiCoach's part of its own code, less what went back or the bank took.
    paid = taken - credited - left
    base = if credited_outside then nil
    elsif paid.positive? then fee.coach(paid)
    elsif u&.covered_at || u&.paid_to == "hicoach" then fee.coach(u.amount_cents)
    else 0
    end
    return if base.nil?
    lp = l.card_payments.find { _1.status == "charged" }
    # Not what goes back by itself because nobody earned it, such as the distance charge when no trip was made (seed 3701).
    refunds = l.card_payments.flat_map { |x| x.card_refunds.reject { _1.id == x.left_over_payment&.card_refund_id } }
    back = refunds.reject { _1.status == "failed" }.sum(&:amount_cents)
    by_hand = by_hand_cents(l.id)
    asked_back = refunds.sum(&:amount_cents) + (coach_pays_by_hand?(l) ? by_hand : 0)
    hic = code && code.coach_profile_id.nil? ? fee.coach(part + trip) - fee.coach(part - offc + trip) : 0
    by = earned.group_by(&:source).transform_values { |e| e.sum(&:amount_cents) }
    main = by.values_at("lesson_charge", "cancellation_charge").compact.sum
    n = earned.count { %w[lesson_charge cancellation_charge].include?(_1.source) }
    wrong!("#{who}: the card paid #{paid}, so the coach earns #{base}, not #{main} (#{by})") if main != base && !(u&.paid_to == "nobody")
    wrong!("#{who}: #{n} earnings for one lesson") if n > 1
    promo = by["promo_code"].to_i + by["promo_code_returned"].to_i
    wrong!("#{who}: HiCoach's code #{code.code} should bring the coach #{hic}, not #{promo} (#{by}, #{credit} min by credit)") if hic != promo && code && code.coach_profile_id.nil? && !off && u&.paid_to != "coach" && u&.paid_to != "nobody"
    wrong!("#{who}: a refund of #{asked_back} took #{by['refund'].to_i} off the coach") if -by["refund"].to_i != (u&.covered_at && u.paid_to == "nobody" ? fee.coach(u.amount_cents) : asked_back) + credit_as_money(l, who)
    bank_back = intents.sum { @bank.refunded(_1) }
    wrong!("#{who}: more went back (#{bank_back}) than was taken (#{taken})") if bank_back > taken
    taken_by_bank = by["chargeback"].to_i + by["chargeback_returned"].to_i
    should = l.card_payments.select { _1.status == "charged" }.sum { off_for_dispute(_1) }
    # A refund and a chargeback of the same payment: the coach bears no more than was charged in all.
    low = [ should, paid - asked_back + made_up(l, who) ].min
    wrong!("#{who}: the bank took #{should} of #{paid}, #{asked_back} was refunded, and the coach lost #{-taken_by_bank}, not #{low}") if -taken_by_bank != low && !(l.card_payments.any? { |p| p.card_disputes.any? { _1.stood_in_cents.positive? } })
    d = l.disagreement
    if d&.outcome == "refunded" && d.refunded_minutes.to_i == l.duration_minutes && paid.positive? && refunds.sum(&:amount_cents) + (@facts[:by_hand].dig(l.id, :pays) ? by_hand : 0) != paid
      wrong!("#{who}: the whole lesson was given back, #{paid} was paid and #{asked_back} went back (used credit #{d.credit_taken_back_minutes})") unless CreditBatch.where(lesson_id: l.id).exists?
    end
  end

  # What HiCoach made up to the coach of a refund that was too much (M140, M265): once, never more than came off for it. If the
  # bank then takes the payment, the coach ends as if the right amount had gone back.
  def made_up(about, who)
    typed = about.disagreement&.made_up_cents.to_i
    rows = CoachEarning.where(about.is_a?(Lesson) ? { lesson_id: about.id } : { group_class_place_id: about.id })
    got = rows.where(source: "refund_made_up").pluck(:amount_cents)
    off = -rows.where(source: "refund").sum(:amount_cents)
    wrong!("#{who}: staff made up #{typed} of #{off} that came off, and the coach got #{got}") if got != [ typed ].reject(&:zero?) || typed > off
    typed
  end

  # What a dispute of this payment takes off the coach: not what HiCoach still held when the bank took the money (M148), or
  # when staff recorded a refund for its enquiry (M250).
  def off_for_dispute(p)
    has = p.card_disputes.select { |x| %w[CHARGEBACK PRE_ARBITRATION ARBITRATION].include?(x.stage) && !%w[WON REVERSED].include?(x.status) || (x.stage == "PRE_CHARGEBACK" && %w[ACCEPTED LOST].include?(x.status)) }
    d = has.sum(&:amount_cents)
    # What staff recorded of a refund made at Airwallex for an enquiry counts once, also when the bank takes the money too.
    theirs = @bank.web_refunds.slice(*p.card_disputes.flat_map(&:recorded_refund_ids)).values.sum { _1[:amount_cents] }
    went = has.map { [ @facts[:has_at][_1.airwallex_id] || now, _1.amount_cents ] }
    went << [ p.card_disputes.filter_map(&:refund_recorded_at).max, theirs ] if theirs.positive?
    # The money that went first has it first.
    held = went.sort_by(&:first).inject(0) { |used, (at, cents)| used + (still_held(p, at) - used).clamp(0, cents) }
    in_all = [ d, theirs ].max
    held = [ held, in_all ].min
    @from_held[p.id] = held if held.positive?
    in_all - held
  end

  # What the lesson or class didn't cost of a payment, and hadn't gone back to the student by then. A refund the bank has is on
  # its way, one it turned down isn't, and none is sent while the bank has the payment.
  def still_held(p, time)
    left = p.left_over_payment
    left = nil if left && (left.settled_at && left.settled_at < time)
    refunds = p.card_refunds.select { _1.over_class_cost? || _1.id == left&.card_refund_id }
    mine = refunds.select { %w[starting failed].include?(_1.status) && (_1.settled_at.nil? || _1.settled_at >= time) }.sum(&:amount_cents)
    mine + (left && left.card_refund_id.nil? ? left.amount_cents : 0)
  end

  # Once no refund of a payment waits for staff, the student has at least what HiCoach owes them of it: on the card, from
  # their bank, or by hand (#1846).
  def check_nothing_forgotten
    return if @bank.just_lost?(now) || @outage_ends > now - 75.minutes

    CardPayment.where(status: "charged", id: CardDispute.where.not(card_payment_id: nil).select(:card_payment_id)).includes(:card_refunds, :left_over_payment).find_each do |p|
      next if p.card_refunds.empty? || (p.left_over_payment && p.left_over_payment.card_refund_id.nil?) || @bank.web_refunds.values.any? { _1[:intent_id] == p.intent_id }
      next if @disputes.any? { _1[:intent] == p.intent_id && _1[:moved].to_i > (now - 75.minutes).to_i }
      settled, others = p.card_refunds.partition(&:settled_by_hand?)
      next if others.any? { %w[starting failed].include?(_1.status) }

      owed = p.card_refunds.sum(&:amount_cents)
      got = others.sum(&:amount_cents) + settled.sum { _1.hicoach_paid_cents.to_i } + @bank.book[p.intent_id].disputed
      (@nothing_forgotten ||= {})[p.id] = true if settled.any?
      wrong!("payment #{p.intent_id}: HiCoach owes #{owed} of it to #{@by_id[p.payer_id]&.name}, who got #{got}, and no refund waits for staff") if got < owed
    end
  end

  # Credit given back with a coach whose account is switched off goes back as money (M175): what the coach got for those
  # minutes, to the card or bank account that paid for the package. Returns what comes off the coach for this lesson.
  def credit_as_money(l, who)
    d = l.disagreement
    back = d ? CardRefund.where(disagreement_id: d.id).includes(package_purchase: %i[credit_batch card_disputes]).to_a : []
    return 0 unless d&.outcome == "refunded"

    uses = CreditUse.where(lesson_id: l.id, status: "used").includes(credit_batch: { package_purchase: :card_disputes, kept_from: :card_disputes }).order(:created_at, :id)
    # Credit given back for it before was taken back, but for what was used by then: that comes off.
    left = [ d.refunded_minutes - CreditBatch.where(lesson_id: l.id).where.not(source: "decision").sum(:minutes) - (l.duration_minutes - uses.sum(&:minutes)), 0 ].max
    got = back.sum(&:amount_cents)
    # A package that the bank asks about, or has the money of, is passed over: its minutes come back as credit (seed 3303).
    # Not one whose dispute came after the decision (seed 7501).
    asked = uses.select { |use| pack_of(use)&.card_disputes&.any? { _1.created_at <= d.decided_at } }
    due = [ uses, uses - asked ].map { worth_to_coach(_1, left, d) }
    # Rounded down three times: the price of an hour, what the coach got for this lesson, and the part that goes back (seed 4102).
    cents = uses.sum { 2 + Rational(_1.minutes, 60) }
    # A package's last credit has the cents that rounding each hour of it down left over (seed 9005).
    cents += uses.filter_map { _1.credit_batch.package_purchase }.select { |pack| pack.settled_at && uses.any? { _1.updated_at >= pack.settled_at - 1.minute } }.sum { Rational(_1.minutes, 60) }
    wrong!("#{who}: credit worth #{due.uniq.map(&:to_f)} was given back with a coach who is switched off, and #{got} went back as money") if due.none? { (got - _1).abs <= cents }
    @credit_as_money << d.id if got.positive?
    rows = CoachEarning.where(source: "refund", package_purchase_id: back.map(&:package_purchase_id), earned_at: d.decided_at)
    wrong!("#{who}: #{got} went back for its credit, and #{-rows.sum(:amount_cents)} came off the coach") if -rows.sum(:amount_cents) != got
    # For an hour that had come back for 4 weeks (M246) the coach had been paid before, as for a package paid upfront: it isn't this lesson's.
    old = uses.select { _1.credit_batch.kept_from_id }
    @kept_decided << d.id if old.any? && got.positive?
    early = back.select { _1.package_purchase.payout == "upfront" }.sum(&:amount_cents)
    early = -rows.where(lesson_id: nil).sum(:amount_cents) if old.any?
    got - early
  end

  # The package that paid for this credit, also for an hour of it that came back for 4 weeks.
  def pack_of(use) = use.credit_batch.package_purchase || use.credit_batch.kept_from

  # What the coach got for the first `left` minutes of these uses of bought credit.
  def worth_to_coach(uses, left, d)
    uses.sum do |use|
      pack = pack_of(use)
      next 0 unless @facts[:nobody_books][d.id] && pack&.status == "paid" && pack.intent_id

      minutes = [ left, use.minutes ].min
      left -= minutes
      Rational(pack.coach_cents * minutes, pack.credit_batch.minutes)
    end
  end

  # Staff said that the coach pays what was given back by hand (M177). That stands when HiCoach wins a dispute after it (M234).
  def coach_pays_by_hand?(about)
    @facts[:by_hand][about.id]&.dig(:pays) == "coach"
  end

  def settled?(l) = !@bank.just_lost?(now) && l.updated_at < now - 40.minutes && @outage_ends < now - 1.hour && (l.cancellation.nil? || l.cancellation.cancelled_at < now - 40.minutes)

  def check_classes(since)
    GroupClass.where(ends_at: since..(now - 75.minutes)).or(GroupClass.where(status: "cancelled", updated_at: since..(now - 75.minutes))).includes(places: [ :unpaid_charge, :no_show_report, :disagreement, { card_payments: %i[card_refunds card_disputes left_over_payment] } ]).find_each { one_class(_1) }
  end

  def one_class(g)
    return if @bank.just_lost?(now)
    who = "class #{g.id} (#{coach_of(g).slug}, #{g.starts_at.in_time_zone.strftime('%-d %b %H:%M')}, #{g.status})"
    fee = fee_of(g.fee_id)
    return if g.places.any? { |p| (r = p.no_show_report) && (r.status == "waiting" || r.updated_at > now - 75.minutes) } # answered at 23:58: the 00:00 run takes it (seed 918)
    return if class_rain(g, who)
    return if g.places.any? { |p| p.disagreement&.decided_at&.>(now - 75.minutes) }
    # Decided for the coach afterwards, the class is still missed for everybody but that place (#937; M244 asks about the rest).
    missed = g.places.any? { %w[accepted overruled].include?(_1.no_show_report&.status) } # M129: one agreed report is enough, and nobody pays, also not who cancelled late
    @classes[g.id] = [ (:missed if missed), (:rained if g.weather_stopped_at), (:cancelled if g.status == "cancelled"), g.places.count { _1.status == "confirmed" } ].compact
    counted = g.places.count { |p| p.status == "confirmed" || (p.status == "cancelled" && !p.late_charge_cents.nil? && p.still_counts != false) }
    return if ask_whether_held(g, who, counted, missed)
    minutes = ((g.ends_at - g.starts_at) / 60).round
    played = g.weather_stopped_at ? class_played(g, minutes) : minutes
    wrong!("#{who}: weather stopped it at #{g.weather_stopped_at.in_time_zone.strftime('%H:%M')}, #{played} min count, not #{g.weather_played_minutes}") if g.weather_stopped_at && played != g.weather_played_minutes
    g.places.each do |p|
      name = "#{who} place of #{@by_id[p.payer_id]&.name}"
      books = p.card_payments.filter_map { @bank.book[_1.intent_id] }
      left = p.card_payments.sum { _1.left_over_payment&.amount_cents.to_i }
      # Of money taken before the class, what the class doesn't cost goes back to the card (M141), unless the bank has it all.
      early = p.card_payments.select { _1.status == "charged" && _1.taken_early_at }
      rest = p.card_payments.select { _1.status == "charged" }.flat_map(&:card_refunds).select(&:over_class_cost?).sum(&:amount_cents)
      @paid_early[p.id] = rest if early.any?
      taken = books.sum(&:taken) - left - rest
      after_all = p.no_show_report&.status == "overruled"
      pays = (!missed || after_all) && ((p.status == "confirmed" && g.status == "open") || (p.status != "confirmed" && !p.late_charge_cents.nil? && (g.status == "open" || g.cancelled_reason == "starter")))
      due = 0
      if pays
        size = [ [ counted, 1 ].max, g.min_students ].max
        rate = g.rates[size.to_s] || g.rates.min_by { |k, _| (k.to_i - size).abs }[1]
        whole = price(rate, minutes) + (g.surcharge_cents.positive? ? Rational(g.surcharge_cents, [ counted, 1 ].max).ceil : 0)
        due = p.status == "confirmed" ? whole : p.late_charge_cents
        due = Rational(due * played, minutes).round(half: :up) if played < minutes
        due = fee.charge(due)
      end
      u = p.unpaid_charge
      class_decided(g, p, name, due, played, counted, u)
      owed = u ? (u.paid_at.nil? || u.paid_to ? u.amount_cents : 0) : 0
      off = @facts[:off].key?(p.payer_id) || @gone[p.payer_id] || @facts[:off].key?(coach_of(g).user_id) || @gone[coach_of(g).user_id]
      wrong!("#{name} (#{p.status}, late #{p.late_charge_cents.inspect}, #{counted} count, #{played}/#{minutes} min) should cost #{due}: taken #{taken}, owed #{owed} #{p.card_payments.map { [ _1.status, _1.amount_cents, _1.charged_cents ] }}") if taken + owed != due && @outage_ends < now - 1.hour && !(off && taken.zero?)
      wrong!("#{name} paid #{books.count { _1.taken.positive? }} times") if books.count { _1.taken.positive? } - (left.positive? ? 1 : 0) > 1
      earned = CoachEarning.where(group_class_place_id: p.id, source: "class_charge").sum(:amount_cents)
      @class_decided[p.disagreement&.id || p.id] = "charged" if after_all && due.positive? && p.status == "confirmed"
      base = taken.positive? ? fee.coach(taken) : (u&.covered_at || u&.paid_to == "hicoach" ? fee.coach(u.amount_cents) : 0)
      wrong!("#{name}: paid #{taken}, the coach earned #{earned}, not #{base}") if earned != base && @outage_ends < now - 1.hour
      lost = -CoachEarning.where(card_dispute_id: p.card_payments.flat_map { |x| x.card_disputes.map(&:id) }).sum(:amount_cents)
      should = p.card_payments.select { _1.status == "charged" }.sum { off_for_dispute(_1) }
      gave = -CoachEarning.where(group_class_place_id: p.id, source: "refund").sum(:amount_cents)
      low = [ should, [ taken - gave + made_up(p, name), 0 ].max ].min
      wrong!("#{name}: the bank took #{should} of #{taken} that is the coach's, #{gave} was given back, and the coach lost #{lost}, not #{low}") if lost != low && p.card_payments.none? { |x| x.card_disputes.any? { _1.stood_in_cents.positive? } }
    end
    # The class waits for one whose payer is switched off; the others are charged meanwhile, which is compared above (seed 405).
    held_up = g.places.any? { (_1.status == "confirmed" || _1.late_charge_cents) && @gone[_1.payer_id] }
    wrong!("#{who} was never settled") if g.status == "open" && g.settled_at.nil? && g.places.any? { _1.status == "confirmed" } && !held_up && @outage_ends < now - 1.hour
  end

  # What staff decided about one place moves that place's money alone (#937): all of it back, or by the minute with half a cent
  # rounded up and without the distance charge. The coach gives back the same.
  def class_decided(g, p, name, due, played, counted, u)
    d = p.disagreement
    by_hand = @facts[:by_hand].dig(p.id, :pays) ? by_hand_cents(p.id) : 0
    back = p.card_payments.select { _1.status == "charged" }.flat_map(&:card_refunds).reject(&:over_class_cost?).sum(&:amount_cents)
    off = -CoachEarning.where(group_class_place_id: p.id, source: "refund").sum(:amount_cents)
    want = from_coach = 0
    if d&.outcome == "refunded"
      @class_decided[d.id] = "refunded"
      size = [ [ counted, 1 ].max, g.min_students ].max
      minutes = ((g.ends_at - g.starts_at) / 60).round
      plain = Rational(price(g.rates[size.to_s] || g.rates.min_by { |k, _| (k.to_i - size).abs }[1], minutes))
      plain = [ due, fee_of(g.fee_id).charge((plain * played / minutes).round(half: :up)) ].min
      want = d.refunded_minutes == played ? due : (Rational(plain) * d.refunded_minutes / played).round(half: :up)
      want = from_coach = [ want - by_hand, 0 ].max
      want, from_coach = 0, (u.covered_at ? fee_of(g.fee_id).coach(u.amount_cents) : 0) if u&.paid_to == "nobody"
    end
    from_coach += by_hand if coach_pays_by_hand?(p)
    said = "#{name}, staff decided #{d&.outcome.inspect} #{d&.refunded_minutes} of #{played} min of #{due}, #{by_hand} by hand"
    wrong!("#{said}: #{back} went back, not #{want}") if back != want
    wrong!("#{said}: #{off} came off the coach, not #{from_coach}") if off != from_coach
  end

  # A class with too few students that nobody cancelled in time (the jobs were off, M164): nobody pays until staff have said
  # that it was held, and it is on their list.
  def ask_whether_held(g, who, counted, missed)
    return false if g.status != "open" || g.said_held || missed || g.weather_stopped_at || counted.zero? || counted >= g.min_students || !check_missed?(g)
    taken = g.places.flat_map(&:card_payments).reject(&:left_over_payment).sum { @bank.book[_1.intent_id]&.taken.to_i }
    wrong!("#{who}: #{counted} of the #{g.min_students} it needs, nobody said it was held, and #{taken} was taken") if taken.positive? && !ENV["EARLY"]
    wrong!("#{who}: #{counted} of the #{g.min_students} it needs, and staff aren't asked whether it was held") unless GroupClasses::WasHeld.to_ask(now).include?(g)
    true
  end

  # At 8 pm the night before, and once more when leaving stops being free if that is later. A class made after a check isn't given it.
  def check_missed?(g)
    night = (g.starts_at.in_time_zone.to_date - 1).in_time_zone + 20.hours
    free = g.starts_at - g.cancellation_window_hours.hours
    (g.created_at < night && g.night_checked_at.nil?) || (free > night && g.created_at < free && g.window_checked_at.nil?)
  end

  # A student's report of rain (M130): true while it waits, and then nobody has paid. Answered yes, or not at all during the
  # class, it stops the class for everybody; one made before the class that nobody answered never does.
  def class_rain(g, who)
    reports = StudentWeatherReport.where(group_class_place_id: g.places.map(&:id)).to_a
    if (r = reports.find(&:answerable?))
      paid = g.places.flat_map(&:card_payments).reject(&:left_over_payment).select { @bank.book[_1.intent_id]&.taken.to_i.positive? }
      wrong!("#{who}: a report of rain waits, and #{paid.sum { @bank.book[_1.intent_id].taken }} was taken") if paid.any? && !ENV["EARLY"]
      wrong!("#{who}: a report of rain made during it still waits") if r.stopped_at && r.answer_by < now - 75.minutes && @outage_ends < now - 1.hour
      return true
    end
    return true if reports.any? { _1.updated_at > now - 75.minutes }
    yes = reports.find { _1.status == "accepted" }
    wrong!("#{who}: a report made before the class was accepted with nobody's answer") if yes && yes.stopped_at.nil? && yes.answered_by_id.nil?
    return false if g.status != "open"
    stop = yes ? yes.stopped_at || g.starts_at : @facts[:class_rain][g.id]
    # The coach agreed that they missed the class while it waited, and staff then decided that they were there: it counts now (M244).
    stop ||= reports.find { _1.status == "closed" && _1.stopped_at }&.stopped_at if g.places.any? { _1.no_show_report&.status == "overruled" }
    wrong!("#{who}: rain should have stopped it at #{stop.inspect}, not #{g.weather_stopped_at.inspect} (#{reports.map(&:status)})") if stop != g.weather_stopped_at && !(defined?(DbFault) && stop.nil?)
    false
  end

  def class_played(g, minutes)
    return 0 if StudentWeatherReport.exists?(group_class_place_id: g.places.map(&:id), status: "accepted", stopped_at: nil)
    step = g.weather_step_minutes
    p = ((g.weather_stopped_at - g.starts_at) / 60).floor
    return minutes if step.zero? && p >= 0
    [ (p / step.to_f).ceil * step, minutes ].min
  end

  def check_packages
    earned = CoachEarning.where.not(package_purchase_id: nil).to_a.group_by(&:package_purchase_id)
    PackagePurchase.where.not(status: "starting").includes(:credit_batch, :card_refunds, :card_disputes, :unpaid_charges, :promo_code).find_each do |p|
      who = "package #{p.id} (#{@by_id[p.payer_id]&.name} with #{@coach_by_id[p.coach_profile_id].slug}, #{p.hours} h, #{p.payout}, #{p.price_cents}#{" code #{p.promo_code.code}" if p.promo_code})"
      taken = p.card_payment_id ? nil : @bank.book[p.intent_id]&.taken.to_i
      if p.status == "failed"
        wrong!("#{who} failed and #{taken} was taken") if taken.to_i.positive?
        next
      end
      fee = fee_of(p.fee_id)
      money = earned[p.id] || []
      by = money.group_by(&:source).transform_values { |e| e.sum(&:amount_cents) }
      if p.card_payment_id
        l = Lesson.find_by(id: CardPayment.find(p.card_payment_id).lesson_id)
        total = nil
      else
        due = p.price_cents - promo_off(p.promo_code, p.price_cents)
        least = (1..).find { |c| c >= fee.pct_of(c) + fee.pflat + fee.phour * p.hours }
        due = [ due, least ].max if due.positive?
        wrong!("#{who} should cost #{due}, taken #{taken}, recorded #{p.charged_cents}") unless taken == due && p.charged_cents == due
        total = fee.pack(due, p.hours)
        wrong!("#{who}: the coach's share is #{total}, not #{p.coach_cents}") if total != p.coach_cents
      end
      total ||= p.coach_cents
      b = p.credit_batch or next wrong!("#{who} is paid and gave no credit")
      wrong!("#{who} gave #{b.minutes} min of credit") if p.hours && b.minutes != p.hours * 60
      used = b.credit_uses.select { _1.status == "used" }.sum(&:minutes)
      paid = by.slice("package_upfront", "package_credit_used", "package_credit_expired").values.sum
      kept = kept_as_money(p, who, total)
      if p.payout == "upfront"
        wrong!("#{who}: paid upfront #{paid}, not #{total}") if paid != total
        gave = p.paid_back_cents - p.card_disputes.sum(&:credit_cents) + kept
        wrong!("#{who}: #{gave} went back as money, and #{-by["package_paid_back"].to_i} came off the coach") if gave != -by["package_paid_back"].to_i
      else
        # Expired credit the coach had been paid for goes back too when HiCoach removes the coach (M158). What came off for an
        # hour that had come back for 4 weeks (M246) is added again: the package's own sums don't count it.
        paid += by["package_paid_back"].to_i + kept
        gone = b.expires_on < now.to_date - 1
        expected = Rational(total * used, b.minutes)
        wrong!("#{who}: #{used} of #{b.minutes} min used, worth #{expected.to_f.round}, and the coach got #{paid}") if !gone && b.paid_back_minutes.zero? && p.expired_minutes.zero? && @outage_ends < now - 2.hours && (paid - expected).abs > b.credit_uses.size + p.hours.to_i + 1
        wrong!("#{who}: more than the coach's share was paid: #{paid} of #{total}") if paid + p.paid_back_cents > total
        if gone && b.credit_uses.none? { _1.status == "reserved" } && b.credit_uses.none? { _1.status == "returned" && _1.updated_at > now - 75.minutes } && p.card_disputes.empty? && @outage_ends < now - 1.day && paid + p.paid_back_cents != total
          wrong!("#{who}: its credit is over since #{b.expires_on}, and #{total - paid - p.paid_back_cents} of #{total} never reached the coach")
        end
      end
    end
  end

  # An hour that came back for 4 weeks, and then HiCoach removes the coach (M246): what isn't used of it goes back as money, at
  # what the coach got for it. Returns what went back.
  def kept_as_money(p, who, total)
    got = p.card_refunds.reject(&:disagreement_id).sum(&:amount_cents) - p.paid_back_cents + p.card_disputes.sum(&:credit_cents)
    @kept_money[p.id] = got if got.positive?
    off_at = p.coach_profile.removed_at
    return got if off_at.nil? || off_at > now - 75.minutes || p.card_disputes.any? || @outage_ends > now - 1.hour || total.zero?

    hours = CreditBatch.where(kept_from_id: p.id).includes(credit_uses: { lesson: :cancellation }).to_a
    return got if hours.flat_map(&:credit_uses).any? { _1.status == "reserved" || _1.updated_at > now - 75.minutes }

    left = hours.map do |b|
      free = b.minutes - b.credit_uses.select { _1.status == "used" }.sum(&:minutes)
      # Past its last day, only what a lesson held until the coach's account went off.
      held = b.credit_uses.select { _1.status == "returned" && _1.lesson.cancellation&.reason == "account_switched_off" }.sum(&:minutes)
      b.expires_on >= off_at.in_time_zone.to_date ? free : [ held, free ].min
    end
    due = Rational(total * left.sum, p.credit_batch.minutes)
    wrong!("#{who}: #{left.sum} min that had come back were left when the coach was removed, worth #{due.to_f}, and #{got} went back for them") if (got - due).abs > 2 * hours.size + left.sum / 60
    got
  end

  # Credit for weather waits until its lesson is paid (Joshua, M145): then all of it is there, once. While it is owed, or
  # nobody has to pay it any more, there is only what other lessons had already taken.
  def check_weather_credit
    since = now - 12.days
    rained = Lesson.where(id: WeatherReport.where(created_at: since..).select(:lesson_id)).where(status: "completed")
    called_off = Lesson.where(status: "cancelled", id: Cancellation.where(reason: "weather", cancelled_at: since..).select(:lesson_id))
    rained.or(called_off).includes(:cancellation, :weather_report, :unpaid_charge, :card_payments, :disagreement, :credit_uses).find_each do |l|
      u = l.unpaid_charge
      touched = [ l.updated_at, u&.updated_at, *l.card_payments.map(&:updated_at), l.ends_at ].compact.max
      next if touched > now - 75.minutes || @outage_ends > now - 1.hour || price(l.rate_cents, l.duration_minutes).zero? || l.disagreement&.outcome == "refunded"
      next if @gone[l.payer_id] || @facts[:off].key?(l.payer_id) || @gone[coach_of(l).user_id] || @facts[:off].key?(coach_of(l).user_id)

      due = l.status == "completed" ? l.weather_report.unplayed_minutes : (l.cancellation.charged? ? l.duration_minutes : 0)
      batches = CreditBatch.where(lesson_id: l.id, source: "weather").includes(:credit_uses).to_a
      got = batches.sum(&:minutes)
      used = batches.sum { |b| b.credit_uses.reject { _1.status == "returned" }.sum(&:minutes) }
      # It can also wait for the lesson whose weather credit pays for this one.
      lenders = CreditBatch.where(source: "weather", id: l.credit_uses.reject { _1.status == "returned" }.map(&:credit_batch_id)).pluck(:lesson_id)
      lent = UnpaidCharge.where(lesson_id: lenders).where("paid_at IS NULL OR paid_to = 'nobody'").exists?
      unpaid = u && (u.paid_at.nil? || u.paid_to == "nobody")
      kind = unpaid ? (u.paid_at ? "let go" : "owed") : (u ? "paid after it was owed" : "paid")
      (@rain ||= {})[[ l.id, kind ]] = due
      if unpaid || lent then wrong!("#{name_of(l)}: weather, #{kind}, and #{got} min of credit is there, #{used} taken by lessons") if got > used
      elsif got != due then wrong!("#{name_of(l)}: weather, #{kind}, should give #{due} min of credit, not #{got}")
      end
    end
  end

  # A lesson booked in time, cancelled free and on again has the credit it was booked with, also past its last day.
  # Not when the payer's other lessons took it while it was free, or took the credit the coach's cancelling gave in its
  # place (M158): it pays for those.
  def check_on_again
    @gone_back ||= {}
    CreditUse.where(status: "returned").joins(:lesson, :credit_batch).where(lessons: { status: "cancelled", starts_at: now.. })
             .where("credit_batches.expires_on < ?", now.to_date).pluck(:lesson_id, :credit_batch_id, :minutes).each { |l, b, m| @gone_back[l] = [ b, m ] }
    Lesson.where(id: @gone_back.keys, status: %w[confirmed completed]).each do |l|
      b, m = @gone_back.delete(l.id)
      @on_again = @on_again.to_i + 1
      batch = CreditBatch.find(b)
      next if CreditUse.where(credit_batch_id: CreditBatch.where(lesson_id: l.id, source: "coach_cancelled").select(:id)).where.not(status: "returned").exists?
      has = CreditUse.where(lesson_id: l.id).where.not(status: "returned").sum(:minutes)
      # Not the minutes that came back as credit of their own, for this or another lesson the coach cancelled (Settle.past_minutes).
      came_back = CreditBatch.of(payer_id: batch.payer_id, coach_profile_id: batch.coach_profile_id, sport_id: batch.sport_id)
                             .where(source: "coach_cancelled", kept_from_id: Packages::Kept.purchase_id(batch)).sum(:minutes)
      wrong!("#{name_of(l)} is on again without the #{m} min of credit it was booked with (it has #{has}; #{batch.left_minutes} left past the last day)") if has < [ m, l.duration_minutes ].min && batch.left_minutes - came_back >= m && batch.paid_back_minutes.zero?
    end
  end

  # Credit given back for a lesson, when the student's bank then takes all of its payment (M128): what isn't used is taken,
  # but for as much as the lesson's own credit was, and it is all back once HiCoach has won. HiCoach refunding all of it
  # for an enquiry is the same.
  def check_credit_with_the_bank
    CardPayment.where(id: CardDispute.where.not(card_payment_id: nil).select(:card_payment_id), status: "charged").where.not(lesson_id: nil).includes(:card_disputes).find_each do |p|
      moves = @disputes.select { _1[:intent] == p.intent_id }
      refunded = p.card_disputes.select { _1.refunded_cents >= p.charged_cents }.filter_map(&:refund_recorded_at)
      since = moves.select { _1[:has] && _1[:amount] >= p.charged_cents }.map { @facts[:has_at][_1[:id]] }.concat(refunded).min
      next if @bank.just_lost?(now) || [ since, @facts[:won][p.intent_id] ].compact.any? { _1 > now - 75.minutes }
      given = CreditBatch.where(lesson_id: p.lesson_id, source: %w[weather waiver refund decision]).includes(:credit_uses).to_a
      before = given.select { since && _1.added_at <= since }
      own = CreditUse.where(lesson_id: p.lesson_id, status: %w[reserved used]).sum(:minutes)
      free = before.sum { |b| b.minutes - b.credit_uses.reject { _1.status == "returned" }.sum(&:minutes) }
      due = [ free, [ before.sum(&:minutes) - own, 0 ].max ].min
      taken = given.sum(&:paid_back_minutes)
      wrong!("lesson #{p.lesson_id}: #{given.sum(&:minutes)} min were given back, #{free} unused, #{own} were its own, the bank #{since ? 'has' : "hasn't"} its payment, and #{taken} min are taken, not #{due}") if taken != due
      @bank_took_credit << p.id if taken.positive?
    end
  end

  # An hour of a package can go from lesson to lesson, and come back for 4 weeks when the coach cancels after its last day
  # (M158). However it went, no more is taught, booked or left to book with than was paid for.
  def check_paid_minutes
    back = CreditBatch.where.not(kept_from_id: nil).includes(:credit_uses).group_by(&:kept_from_id)
    CreditBatch.where(source: "package").where.not(package_purchase_id: nil).includes(:credit_uses).find_each do |b|
      parts = [ b, *back[b.package_purchase_id] ].map do |x|
        free = x.expires_on >= now.to_date ? x.left_minutes : 0
        [ x.source, x.credit_uses.reject(&:returned?).map { [ _1.status, _1.minutes, _1.lesson_id ] }, x.paid_back_minutes, free ]
      end
      there = parts.sum { |_, uses, paid_back, free| uses.sum { _1[1] } + paid_back + free }
      wrong!("package #{b.package_purchase_id} (#{@by_id[b.payer_id]&.name}): #{b.minutes} min were paid for, and #{there} are taught, booked, paid back or left: #{parts}") if there > b.minutes && (@paid_minutes_told ||= Set.new).add?(b.id)
    end
  end

  def check_credit
    check_paid_minutes
    check_on_again
    check_weather_credit
    check_credit_with_the_bank
    check_nothing_forgotten
    CreditBatch.includes(:credit_uses, :card_dispute_x) rescue nil
    CreditBatch.includes(:credit_uses, :lesson).find_each do |b|
      out = b.credit_uses.reject { _1.status == "returned" }.sum(&:minutes)
      wrong!("credit #{b.id} (#{@by_id[b.payer_id]&.name}, #{b.source}, #{b.minutes} min): #{out} used or reserved and #{b.paid_back_minutes} paid back") if out + b.paid_back_minutes > b.minutes
      next unless b.lesson_id
      # What the coach's cancelling gave is as long as the lesson was then: one that is on again can be made shorter.
      next if b.source == "coach_cancelled" && b.lesson.status != "cancelled"
      wrong!("credit #{b.id} (#{b.source}) is #{b.minutes} min, and its lesson was #{b.lesson.duration_minutes}") if b.minutes > b.lesson.duration_minutes
    end
    # Nor is money taken early a gift, when the lesson is on again and other credit pays for it: that hour is still paid for.
    on_again = CreditBatch.where(source: %w[coach_cancelled taken_early], lesson_id: Lesson.where.not(status: "cancelled").select(:id))
    CreditBatch.where.not(lesson_id: nil).where.not(id: on_again.select(:id)).group(:lesson_id).having("SUM(minutes - paid_back_minutes) > 0").sum("minutes - paid_back_minutes").each do |id, m|
      l = Lesson.find(id)
      wrong!("#{name_of(l)} gave back #{m} min in all, more than it lasted: #{CreditBatch.where(lesson_id: id).pluck(:source, :minutes, :paid_back_minutes)}") if m > l.duration_minutes
    end
    # Weather: the time not played, by the coach's step.
    WeatherReport.where(created_at: (now - 3.days)..).includes(:lesson).find_each do |w|
      l = w.lesson
      p = ((w.stopped_at - l.starts_at) / 60).floor
      step = w.step_minutes
      played = p.zero? && w.played_minutes.zero? && StudentWeatherReport.where(lesson_id: l.id, status: "accepted").exists? ? 0 : step.zero? ? l.duration_minutes : [ (p / step.to_f).ceil * step, l.duration_minutes ].min
      wrong!("#{name_of(l)}: weather stopped it after #{p} min, step #{step}: #{played} count, HiCoach says #{w.played_minutes}/#{w.unplayed_minutes}") if [ played, l.duration_minutes - played ] != [ w.played_minutes, w.unplayed_minutes ]
    end
  end

  # The money waits while the coach can still answer a report that they didn't come, and for the next run after that. In a
  # class one student's report holds everybody's.
  def awaits_coach?(booked)
    reports = booked.is_a?(GroupClass) ? NoShowReport.where(group_class_place_id: booked.places.select(:id)) : NoShowReport.where(lesson_id: booked.id)
    reports.waiting.or(reports.where("no_show_reports.updated_at > ?", now - 75.minutes)).exists?
  end

  # Every payment Airwallex took is one HiCoach knows, for the same amount; every hold too.
  def check_bank
    pays = CardPayment.where.not(intent_id: nil).includes(:left_over_payment).index_by(&:intent_id)
    packs = PackagePurchase.where.not(intent_id: nil).index_by(&:intent_id)
    quiet = @outage_ends < now - 75.minutes
    if quiet && now > @start + 1.day
      CardDispute.where(updated_at: ..now - 2.hours).find_each do |d|
        b = Payments.gateway.dispute(d.airwallex_id) rescue next
        wrong!("dispute #{d.airwallex_id} is #{b.stage} #{b.status} at the bank and #{d.stage} #{d.status} here") if [ b.stage, b.status ] != [ d.stage, d.status ] && @disputes.none? { _1[:id] == d.airwallex_id && _1[:moved].to_i > (now - 3.hours).to_i }
      end
    end
    left = LeftOverPayment.pluck(:card_payment_id).to_set
    @bank.book.each_value do |b|
      p = pays[b.id]
      q = packs[b.id]
      next if b.taken.zero?
      if p then wrong!("Airwallex took #{b.taken} (#{b.id}, #{b.order}); HiCoach has #{p.status} #{p.charged_cents.inspect}, of #{p.lesson_id ? 'a lesson' : 'a place'}") if quiet && b.taken_at < now - 2.hours && !(%w[charged credited].include?(p.status) && p.charged_cents == b.taken) && !(p.status == "held" && p.taken_early_at && p.charged_cents == b.taken && !(o = p.occasion).nil? && (o.ends_at > now - 75.minutes || awaits_coach?(o))) && !left.include?(p.id)
      elsif q then wrong!("Airwallex took #{b.taken} for a package (#{b.id}); HiCoach has #{q.status} #{q.charged_cents.inspect}") if quiet && b.taken_at < now - 2.hours && (q.status != "paid" || q.charged_cents != b.taken)
      elsif quiet && b.taken_at < now - 2.hours then wrong!("Airwallex took #{b.taken} (#{b.id}, #{b.order}) and HiCoach has no payment for it")
      end
    end
    pays.each_value { |p| wrong!("HiCoach says #{p.charged_cents} was charged (#{p.intent_id}), Airwallex took #{@bank.book[p.intent_id].taken}") if p.status == "charged" && @bank.book[p.intent_id].taken != p.charged_cents }
    if quiet
      @bank.held_now.each do |id|
        b = @bank.book[id]
        next if b.nil? || b.held_at.nil? || b.held_at > now - 3.hours
        p = pays[id]
        q = packs[id]
        ok = (p && %w[held].include?(p.status))
        wrong!("Airwallex holds #{b.amount} (#{id}, #{b.order}) since #{b.held_at.in_time_zone.strftime('%-d %b %H:%M')}, and HiCoach has #{(p || q)&.status.inspect}") unless ok || (q && q.created_at > now - 2.days) || (p && p.status == "needs_action" && b.held_at > now - 1.day)
      end
    end
    ours = CardRefund.where.not(status: %w[failed dropped]).where.not(airwallex_id: nil).sum(:amount_cents)
    theirs = @bank.refunds.except(*@bank.web_refunds.keys).values.reject { _1[:state] == "FAILED" }.sum { _1[:amount_cents] }
    recorded = CardDispute.sum(:refunded_cents)
    web = @bank.web_refunds.except(*@bank.unrecorded.keys, *@bank.by_hand).values.sum { _1[:amount_cents] }
    wrong!("Staff recorded #{recorded} of refunds for enquiries, and those are #{web} at Airwallex") if recorded != web
    failing = CardRefund.where(status: "sent").any?
    wrong!("Airwallex gave #{theirs} back, HiCoach says #{ours}") if quiet && theirs != ours && !failing && CardRefund.where(status: "starting").none?
    @bank.payouts.values.group_by { _1[:request_id] }.each { |id, l| wrong!("transfer #{id} was sent #{l.size} times") if l.size > 1 }
  end

  def check_wallets
    @coaches.each do |c|
      w = Coach::Wallet.new(c, now: now).call
      earned = CoachEarning.where(coach_profile: c).sum(:amount_cents)
      asked = Withdrawal.where(coach_profile: c).to_a
      sent = @bank.payouts.values.select { |p| p[:state] != "FAILED" && (@recipients[p[:recipient_id]] ||= CoachBankAccount.find_by(recipient_id: p[:recipient_id])&.coach_profile_id) == c.id }.sum { _1[:amount_cents] } rescue 0
      wrong!("#{c.slug}'s wallet: #{w[:available_cents]} available + #{w[:pending_cents]} pending + #{asked.sum(&:amount_cents)} withdrawn isn't #{earned} earned") if w[:available_cents] + w[:pending_cents] + asked.sum(&:amount_cents) != earned
      paid = asked.select { _1.status == "paid" }.sum(&:amount_cents)
      bank = Payout.where(withdrawal: asked, status: "paid").sum(:amount_cents)
      wrong!("#{c.slug}: #{paid} said to be paid, #{bank} by the bank") if paid != bank
      asked.each { |x| wrong!("#{c.slug}: withdrawal #{x.id} was paid #{x.payouts.count { |p| p.status == 'paid' }} times") if x.payouts.count { |p| %w[paid sent].include?(p.status) } > 1 }
      # Pending: 48 hours from the lesson's end.
      free = CoachEarning.where(coach_profile: c).where("earned_at > ?", now).sum(:amount_cents)
    end
    at_bank = @bank.payouts.values.reject { _1[:state] == "FAILED" }.sum { _1[:amount_cents] }
    ours = Payout.where(status: %w[sent paid]).sum(:amount_cents)
    open = Payout.where(status: %w[starting sent]).exists?
    wrong!("Airwallex sent coaches #{at_bank}, HiCoach says #{ours}") if at_bank != ours && !open
    wrong!("HiCoach's Airwallex account is below zero: #{@bank.balance}") if @bank.balance.negative? && @disputes.empty?
  end

  # The wallet, Home, Earnings, the graph, the statement, the money from each student and the staff's page.
  def check_pages(c)
    return if @gone[c.user_id]
    u = coach_user(c)
    total = CoachEarning.where(coach_profile: c).sum(:amount_cents)
    w = call(:get, u, "coach/wallet")
    home = call(:get, u, "coach/home")
    return unless w.ok? && home.ok?
    m = home["money"]
    wrong!("#{c.slug}: Home says #{m.values_at('wallet_cents', 'pending_cents')}, the wallet #{[ w['available_cents'], w['pending_cents'] ]}") if m.values_at("wallet_cents", "pending_cents") != [ w["available_cents"], w["pending_cents"] ]
    points = Coach::EarningsTrend.new(c, period: "all", now: now).call[:points]
    months = points.to_h { [ _1[:starts_on].first(7), _1[:cents] ] }
    wrong!("#{c.slug}: the graph adds up to #{months.values.sum}, earned #{total}") if months.values.sum != total
    years = months.keys.map { _1.first(4) }.uniq.sum do |y|
      s = Coach::IncomeStatement.new(c, year: y, now: now)
      s.months.each_with_index do |mo, i|
        a = months.fetch(format("%s-%02d", y, i + 1), 0)
        wrong!("#{c.slug}: #{mo.label} #{y} is #{mo.received} on the statement and #{a} on the graph") if a != mo.received
        wrong!("#{c.slug}: #{mo.label} #{y}: #{mo.paid} paid less #{mo.fee} isn't #{mo.received}") if mo.paid - mo.fee != mo.received
      end
      s.received
    end
    wrong!("#{c.slug}: the statements add up to #{years}, earned #{total}") if years != total
    st = Coach::StudentEarnings.new(c).by_learner.values.sum
    # Package money of a buyer who never booked is in nobody's total.
    nobody = CoachEarning.where(coach_profile: c, lesson_id: nil).where.not(package_purchase_id: nil).joins(:package_purchase)
                         .where.not(package_purchases: { payer_id: CoachStudent.where(coach_profile: c).select(:payer_id) }).sum(:amount_cents)
    wrong!("#{c.slug}: the money from each student is #{st}, earned #{total}, #{nobody} of buyers who never booked") if st + nobody != total
    %w[coach/earnings coach/stats coach/income_statement coach/earnings_trend coach/students/overview].each { |p| a = call(:get, u, p); wrong!("#{p} answered #{a.status} #{a.code}") unless a.ok? }
    @admin ||= admin_session
    html = admin_get("/admin/coaches/#{c.id}") or return
    figures = Nokogiri::HTML(html).css("#earnings dd").first(2).map { |n| t = n.text; (t.gsub(/[^\d.]/, "").to_r * 100).to_i * (t.match?(/\A\s*[-−]/) ? -1 : 1) }
    wrong!("#{c.slug}: staff's page says #{figures}, the wallet #{[ w['available_cents'], w['pending_cents'] ]}") if figures != [ w["available_cents"], w["pending_cents"] ]
  end

  def admin_get(path)
    s = @admin ||= admin_session
    s.get path
    if s.response.status != 200
      @admin = s = admin_session
      s.get path
    end
    wrong!("#{path} answered #{s.response.status} #{s.response.body.to_s[0, 200] if s.response.status >= 500}") if s.response.status != 200
    s.response.body if s.response.status == 200
  end

  def check_students
    html = %w[/admin/payouts /admin/unpaid_lessons /admin/disputes /admin/disagreements /admin/promo_codes].each { admin_get(_1) }
    @students.sample(6, random: @r).each do |s|
      next if @gone[s.id]
      %w[student/home student/card student/packages student/lessons/history student/lessons].each { |p| a = call(:get, s, p); wrong!("#{p} answered #{a.status} #{a.code} to #{s.name}") unless a.ok? || a.code == "parent_needed" }
      year = Admin::Students::Page.new(User.find(s.id), now: now).spent_cents rescue (wrong!("the staff page of #{s.name}: #{$!.class} #{$!.message[0, 100]}"); next)
      mine = @bank.book.values.select { |b| b.customer == customer(s) && b.taken_at }
      next if @outage_ends > now - 2.hours || mine.any? { [ _1.taken_at, _1.dispute_moved_at ].compact.max > now - 2.hours }
      next if LeftOverPayment.joins(:card_payment).exists?(card_payments: { payer_id: s.id }) # known: staff settle it by hand
      # The bank turned one down, and HiCoach asks again within minutes (seed 3604).
      next if CardRefund.where(status: "sent").any? { @bank.refunds.dig(_1.airwallex_id, :state) == "FAILED" }
      # One made by hand counts once staff have decided the report about the lesson.
      unknown = @bank.unrecorded.keys + @facts[:by_hand].values.reject { _1[:pays] }.map { _1[:id] }
      # Only their own refunds on their way or turned down make it wait: with many refunds, some student's always is.
      own = mine.map(&:id)
      calm = CardRefund.where(status: %w[starting failed]).none? { |x| own.include?(x.card_payment&.intent_id || x.package_purchase&.intent_id) }
      # Money given back or disputed counts in the year that happens, also for a payment of last year. HiCoach writes it down
      # some days after the bank: a student with one close to New Year isn't compared.
      day = @bank.transactions(from: Time.at(0)).select { %w[REFUND DISPUTE].include?(_1.type) }.to_h { [ _1.source_id, _1.at.in_time_zone.to_date ] }
      back = @bank.refunds.except(*unknown).select { |_, r| own.include?(r[:intent_id]) && r[:state] != "FAILED" }.transform_values { _1[:amount_cents] }
      back.merge!(@disputes.select { |d| own.include?(d[:intent]) && @bank.book[d[:intent]].disputed.positive? }.to_h { [ _1[:id], _1[:amount] ] })
      next if back.keys.any? { |id| day[id] && ((day[id] + 20).year != day[id].year || (day[id] - 20).year != day[id].year) }

      # The page opens on the last year with something in it, which can be last year.
      history = Student::PaymentHistory.new(User.find(s.id))
      shown = (history.year == now.year ? history.months : []).flat_map(&:rows).reject { _1.way == :direct }.sum(&:cents) # paid to the coach: only on that page
      wrong!("#{s.name}: their Payments page adds up to S$#{shown / 100.0}, staff read S$#{year / 100.0}") if shown != year && calm
      spent = mine.sum { |b| b.taken_at.in_time_zone.year == now.year ? b.taken : 0 } - back.sum { |id, cents| day[id]&.year == now.year ? cents : 0 }
      wrong!("#{s.name}: staff read S$#{year / 100.0} spent this year, the bank #{spent / 100.0}") if year != spent && calm
    end
  end

  # What the bank took of a payment, less what went back or is on its way: a class nobody was to pay for is paid again once
  # staff decide that the coach was there (seed 4103). What the bank turned down is staff's, to "Send it again".
  # Nor what became credit: it is with the student's hours. S$120 taken early, S$30 of it for distance, and the coach agrees
  # that they didn't come: S$90 is an hour of credit and S$30 goes back. Charged after all, the hour pays the S$90, so the
  # card is asked for the S$30 again (seed 7301).
  def still_taken(payment)
    @bank.book[payment.intent_id]&.taken.to_i - payment.card_refunds.sum(:amount_cents) - PackagePurchase.where(card_payment_id: payment.id).sum(:charged_cents)
  end

  # It was going back to the card then, though that failed since and it pays for the lesson after all (M240).
  def on_its_way_back?(payment, at) = CardRefund.exists?(card_payment_id: payment.id, status: "dropped", created_at: ..at)

  def stuck
    return if @outage_ends > now - 3.hours
    Lesson.where(status: "waiting_for_coach", starts_at: ..now - 40.minutes).or(Lesson.where(status: "waiting_for_student", ends_at: ..now - 40.minutes)).each { wrong!("#{name_of(_1)} still waits for an answer") }
    CardPayment.open.where(created_at: ..now - 1.day).where.missing(:left_over_payment).includes(:lesson, group_class_place: :group_class).each do |p|
      o = p.occasion
      next if @gone[p.payer_id] || @gone[coach_of(o).user_id]
      next if p.group_class_place && UnpaidCharge.owing.exists?(group_class_place: p.group_class_place)
      next if p.lesson && UnpaidCharge.owing.exists?(lesson: p.lesson)
      wrong!("a payment of #{p.amount_cents} is #{p.status} since #{p.created_at.in_time_zone.strftime('%-d %b')} and its #{o.class.name} is #{o.status}, over") if o.ends_at < now - 1.day || (%w[cancelled declined].include?(o.status) && o.updated_at < now - 75.minutes) # here a job runs once in about 20 minutes, and Airwallex can fail twice (seed 4101)
    end
    PackagePurchase.where(status: "starting", created_at: ..now - 3.days).each { wrong!("package #{_1.id} of #{@by_id[_1.payer_id].name} is still starting since #{_1.created_at}") }
    CardPayment.where(created_at: now - 1.day..).where.not(intent_id: nil).each do |p|
      next unless (o = p.group_class_place || p.lesson) && o.unpaid_charge
      had = o.card_payments.find { |q| q.id != p.id && q.intent_id && (b = @bank.book[q.intent_id]) && still_taken(q) >= o.unpaid_charge.amount_cents && b.taken_at < p.created_at && !q.left_over_payment&.settled? && !on_its_way_back?(q, p.created_at) }
      wrong!("#{@by_id[p.payer_id]&.name} was asked for #{p.amount_cents} for #{o.class.name} #{o.id} after the bank had taken #{@bank.book[had.intent_id].taken} for it; the second is #{p.status}, taken #{@bank.book[p.intent_id]&.taken}") if had
    end
    UnpaidCharge.owing.for_card.where(created_at: ..now - 4.days).each do |u|
      o = u.group_class_place || u.lesson or next
      had = o.card_payments.where.not(status: "charged").select { |p| p.intent_id && !p.left_over_payment&.settled? && still_taken(p) >= u.amount_cents }
      wrong!("#{@by_id[u.payer_id]&.name} still owes #{u.amount_cents} for #{o.class.name} #{o.id}, and the bank took #{had.map { |p| @bank.book[p.intent_id].taken }} for it") if had.any?
    end
    CardRefund.where(status: "starting", updated_at: ..now - 1.day).each { wrong!("a refund of #{_1.amount_cents} is still starting since #{_1.updated_at}") }
    CardRefund.where(status: "sent", updated_at: ..now - 45.days).each { wrong!("a refund of #{_1.amount_cents} is still sent since #{_1.updated_at}") } # sent again counts from then
    Payout.where(status: %w[starting sent], created_at: ..now - 10.days).each { wrong!("a payout of #{_1.amount_cents} is #{_1.status} since #{_1.created_at}") }
    CreditUse.where(status: "reserved").joins(:lesson).where.not(lessons: { status: Lesson::OPEN_STATUSES }).includes(:lesson).each { |x| wrong!("#{name_of(x.lesson)} still reserves #{x.minutes} min of credit") if x.lesson.updated_at < now - 1.day && !@gone[x.lesson.payer_id] }
    # One that staff put back on after a disagreement is due from the moment they decided (seed 9142).
    Lesson.where(status: "confirmed", ends_at: ..now - 2.days).includes(:disagreement).each do |l|
      next if @gone[l.payer_id] || (l.disagreement&.charged? && l.disagreement.decided_at > now - 2.days)
      wrong!("#{name_of(l)} ended two days ago and is still confirmed")
    end
    booked = Lesson.where(status: "confirmed", starts_at: now..).pluck(:coach_profile_id, :starts_at, :ends_at, :id)
    booked.group_by(&:first).each_value { |x| x.sort_by { _1[1] }.each_cons(2) { |a, b| wrong!("two lessons of one coach at #{b[1].in_time_zone}: #{a[3]} and #{b[3]}") if a[2] > b[1] } }
  end

  def check_all(full:)
    ActiveRecord::Base.connection.clear_query_cache
    since = full ? Time.at(0) : now - 4.days
    check_lessons(since)
    check_classes(since)
    check_packages
    check_credit
    check_bank
    check_wallets
    stuck
    @coaches.each_with_index { |c, i| check_pages(c) if full || i == now.to_date.yday % @coaches.size }
    check_students
    # While the database fails, what is late is told to staff as it should be. Nothing may still be late at the end.
    @errors.all.reject! { |e| defined?(DbFault) && !DbFault.off && e.inspect.match?(/StuckMoneyJob::Stuck|MoneyWatchJob::LessonNotHeld/) }
    # The jobs run here once in a gap of up to an hour, or not at all while they are off, so staff can be told of a lesson
    # that the next run puts right.
    @errors.all.reject! { |e| (id = e.inspect[/LessonNotHeld: Lesson (\S+) is on/, 1]) && (Lesson.find(id).status != "confirmed" || CardPayment.exists?(lesson_id: id, status: "held") || Lesson.find(id).then { _1.reserved_credit_minutes >= _1.duration_minutes } || @jobs_off) }
    @errors.all.reject! { |e| @jobs_off && e.inspect.include?("StuckMoneyJob::Stuck") }
    @errors.all.reject! { |e| ENV["JOBS_OFF"] && e.inspect.include?("a package renewal wasn't finished in a day") }
    # Credit a coach gave back to somebody who had closed their account by then: staff are told, and settle it by hand.
    @errors.all.reject! { |e| (id = e.inspect[/CloseAccount::CreditLeft.*User (\h{8}-[\h-]{27})/m, 1]) && CreditBatch.where(payer_id: id, given_up_at: nil).exists?([ "added_at > ?", User.find(id).closed_at ]) }
    # With REFUND_LATE the bank takes weeks over some refunds, and staff are told of those as they should be.
    @errors.all.reject! { |e| ENV["REFUND_LATE"] && e.inspect.match?(/Money that has stopped moving: \d+ refunds?\\?"/) }
    # Told at 9:13 am of lessons only, and all of them are settled by the evening: a late payment was on its way.
    @errors.all.reject! do |e|
      ids = e.inspect[/Money that has stopped moving: \d+ lessons?".*lessons: \[(.*?)\]/m, 1]&.scan(/\h{8}-[\h-]{27}/)
      ids&.any? && Lesson.where(id: ids, status: "confirmed").none? && CardPayment.where(lesson_id: ids, status: "held").none?
    end
    # A refund made at Airwallex that nobody has recorded yet is told to staff every morning.
    @errors.all.reject! { |e| e.inspect.include?("BooksJob::Differ") && @bank.refunds.any? { |id, r| r[:request_id].nil? && e.inspect.include?(id) } }
    @errors.all.each { |e| wrong!("an error was reported: #{e.inspect[0, 900].sub(/\A\["[^"]+", /, '[')}") }
    @errors.all.clear
  end
end
