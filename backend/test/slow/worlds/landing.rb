# LANDING=1: people and faults that the other worlds hardly ever bring together.
#
# - A lesson nobody has a card for, taught or called off late while staff have stopped the cards (M239, M251).
# - A charge whose answer is lost as the lesson ends, a report that the coach didn't come, a refund that fails, and staff who
#   then decide for the coach: the money that is still at HiCoach pays (M240).
# - A lesson link anybody can accept, paid by one, moved by the coach with either answer about the distance charge, and
#   accepted by the one who paid or by somebody else (M242).
# - Another card saved in the very moment the old one is asked, for a renewal or a lesson (M243).
# - A bank's enquiry about a payment that HiCoach still holds a part of, refunded by staff and recorded (M250).
# - "Buy another?" answered yes, no, twice, or with a yes from before the last purchase (M257, M258).
module Landing
  CENTS_FOR = { "ChIJkallang01" => 3000, "ChIJfarrer02" => 4000, "ChIJkallang03" => 0 }.freeze

  # A charge that goes through while its answer is lost, and what happens in the moment a card is asked. In front of Faulty,
  # so that the bank isn't locked meanwhile.
  module Moments
    attr_accessor :as_card_is_asked

    def lose_answers_of = @lose_answers_of ||= Set.new

    def capture(id, amount)
      return super unless lose_answers_of.delete?(id)

      quietly { super(id, amount) }
      @last_lost = Time.current
      raise Payments::Unavailable, "the answer was lost (sim)"
    end

    def confirm_hold(id, customer_id:, consent_id:)
      as_card_is_asked&.call(id, customer_id) || super
    end
  end
  SimBank.prepend(Moments)

  # How often money that was still here came to pay.
  STILL_HERE = Hash.new(0)
  Payments::StillHere.singleton_class.prepend(Module.new do
    def use(subject, now:) = super.tap { STILL_HERE[subject.class.name] += 1 if _1 }
  end)

  def build_world(...)
    super
    @met = Hash.new(0)
    @swaps, @yeses, @no_card = [], [], []
    @bank.as_card_is_asked = ->(intent, customer) { card_replaced(intent, customer) }
  end

  def acts_this_tick(share)
    super
    return if @bank.down
    return in_the_stop if Paused.cards_stopped?

    before_the_stop
    try(:open_link) if chance(0.06)
    try(:early_trip) if chance(0.05)
    try(:late_after_early) if chance(0.5)
    try(:enquiry_on_held) if chance(0.4)
    try(:buy_again) if chance(0.12)
    try(:old_yes) if chance(0.15)
    try(:contest_lost_answer) if chance(0.5)
    try(:hour_that_came_back) if chance(0.3)
    try(:class_paid_early) if ENV["EARLY"]
    check_swaps
  end

  def close_books = (@closing = true; super)

  # --- M239: no card, and the cards are stopped ---------------------------------------------------------------

  def stop_from = @start + (@days / 2).days + 10.hours

  # Lessons whose deadline comes in the stop, for students whose card has ended: some booked more than a week before, so that
  # nothing was ever held, others in the last hours, whose hold lapses.
  def before_the_stop
    return unless ENV["CARDS_STOPPED"] && now < stop_from

    try(:book_without_card) if @no_card.size < 6 && now < stop_from - 6.days && chance(0.15)
    try(:book_without_card) if @no_card.size < 26 && now > stop_from - 4.hours
  end

  def do_book_without_card
    s, coach = pair
    s ||= pick(live_students) and coach ||= pick(live_coaches)
    return unless s && coach && UnpaidCharge.owing.where(payer: s).none?
    at = 20.times.lazy.map { stop_from + 24.5.hours + (30 * @r.rand(20)).minutes }.find { |x| time_free?(coach, x, 60) } or return
    add_card(s) unless card?(s)
    fine(s)
    a = call(:post, coach_user(coach), "coach/lesson_links", { student: { learner_id: learner(s).id, payer_id: s.id }, starts_at: iso(at), duration_minutes: 60, repeats: false, court_booker: "coach",
                                                               sport_id: coach.coach_sports.order(:hourly_rate_cents).first.sport_id, place_chosen_by: "coach", **coach_place }, note: "NO CARD")
    return unless a.ok?
    drain
    return unless accept(s, LessonLink.find_by!(lesson_id: a.body["lesson_id"]).display_code).ok?

    CardPayment.where(lesson_id: a.body["lesson_id"], status: "held", taken_early_at: nil).each { @bank.lapse(_1.intent_id) if @bank.status(_1.intent_id) == "REQUIRES_CAPTURE" }
    end_card(s) if card?(s)
    @no_card << a.body["lesson_id"]
    (@no_card_until ||= {})[s.id] = stop_from + ENV.fetch("STOP_HOURS", 12).to_i.hours + 2.hours
  end

  def end_card(s)
    @bank.stop_card(PaymentCard.active.find_by!(user_id: s.id).consent_id)
    @bank.messages.slice!(0..).each { hook(_1) }
  end

  # They add no other card before the cards go on again.
  def add_card(s) = @no_card_until&.dig(s.id)&.>(now) ? nil : super

  def time_free?(coach, at, minutes)
    ends = at + minutes.minutes
    Lesson.where(coach_profile: coach, status: %w[confirmed waiting_for_coach waiting_for_student]).where("starts_at < ? AND ends_at > ?", ends, at).none? &&
      GroupClass.where(coach_profile: coach, status: "open").where("starts_at < ? AND ends_at > ?", ends, at).none?
  end

  # Some of them are cancelled late, by the student or for weather. The others are taught.
  def in_the_stop
    l = pick(Lesson.where(id: @no_card, status: "confirmed", starts_at: now..now + 6.hours).order(:id).to_a) or return
    return if chance(0.85)

    chance(0.5) ? student_cancels(l) : coach_cancels(l, "weather")
  end

  # --- M246: an hour that had come back for 4 weeks pays for a lesson, and staff give it back once the coach is switched off ---

  # Twice in a world at most: the coach's booked lessons are cancelled with it.
  def do_hour_that_came_back
    return if @met.sum { |what, times| what.start_with?("an hour that came back") ? times : 0 } > 1
    l = someone(recent(46).where(id: CreditUse.joins(:credit_batch).where(status: "used").where.not(credit_batches: { kept_from_id: nil }).select(:lesson_id)).where.missing(:disagreement)) or return
    return unless call(:post, payer_of(l), "student/lessons/#{l.id}/disagreement", { text: "It wasn't a full lesson." }).ok?

    coach = coach_user(coach_of(l))
    staff("switch off coach") { Admin::AccountSwitches.off(User.find(coach.id), reason: "Asked", by: @staff, now: now); @gone[coach.id] = :off; @facts[:off][coach.id] = now } or return
    d = Disagreement.find_by!(lesson_id: l.id)
    @facts[:nobody_books][d.id] = true
    minutes = CreditUse.where(lesson_id: l.id, status: "used").sum(:minutes)
    done = staff("decide refunded") { Disagreements::Decide.new(d, choice: "refunded-#{minutes}", decision: "Looked into it.", by: @staff, now: now).call }
    @met["an hour that came back, given back by a decision: #{done ? 'yes' : 'refused'}"] += 1
    drain
    staff("switch on") { Admin::AccountSwitches.on(User.find(coach.id), by: @staff, now: now); @gone.delete(coach.id) }
  end

  # --- M240: money taken by a charge whose answer was lost ----------------------------------------------------

  # The charge as a lesson ends and the report that the coach isn't there cross each other: the report was sent a second before
  # the end.
  def run_jobs(from, to)
    race = (racing(from, to) if !@closing && !@bank.down && !@jobs_off && chance(0.5)) or return super

    payment, l = race
    @bank.lose_answers_of << payment.intent_id
    super(from, l.ends_at)
    run_job("CardChargesJob") { CardChargesJob.perform_now } if @bank.lose_answers_of.include?(payment.intent_id)
    unless @bank.lose_answers_of.delete?(payment.intent_id)
      travel_to l.ends_at - 1.second
      a = call(:post, payer_of(l), "student/lessons/#{l.id}/no_show", {}, note: "ANSWER LOST")
      travel_to l.ends_at
      @met["no-show after a lost answer: #{a.ok? ? 'reported' : a.code}"] += 1
      call(:post, coach_user(coach_of(l)), "coach/lessons/#{l.id}/no_show_report/agree") if a.ok? && chance(0.7)
      drain
    end
    super(l.ends_at, to)
  end

  def racing(from, to)
    CardPayment.where(status: "held", taken_early_at: nil, charged_cents: nil).joins(:lesson)
               .where(lessons: { status: "confirmed", ends_at: from + 1.second..to }).order(:id).includes(:lesson)
               .reject { |p| @gone[p.payer_id] || p.payer_id != p.lesson.payer_id || @gone[coach_of(p.lesson).user_id] || @bank.status(p.intent_id) != "REQUIRES_CAPTURE" }
               .then { pick(_1) }&.then { [ _1, _1.lesson ] }
  end

  def do_contest_lost_answer
    left = pick(LeftOverPayment.where(why: LeftOverPayment::ASKED_FOR).includes(card_payment: { lesson: :disagreement }).order(:id).select do |x|
      l = x.card_payment.lesson
      l.status == "cancelled" && l.ends_at > now - 40.hours && l.disagreement.nil? && !@gone[coach_of(l).user_id]
    end) or return decide_lost_answer
    # Half of them once the refund has failed, the others whenever.
    return if chance(0.6) && !left.card_refund&.failed?

    l = left.card_payment.lesson
    call(:post, coach_user(coach_of(l)), "coach/lessons/#{l.id}/disagreement", { text: "I was there." }, note: "LOST ANSWER")
  end

  def decide_lost_answer
    d = pick(Disagreement.undecided.order(:created_at, :id).select { |x| money_to_go_back(x.subject) }) or return
    choices = @bank.quietly { Disagreements::Decide.choices(d, now: now) }.map(&:last)
    return unless choices.include?("charged")

    refund = money_to_go_back(d.subject).card_refund
    done = staff("decide charged, with money still to go back") { Disagreements::Decide.new(d, choice: "charged", decision: "The coach was there.", by: @staff, now: now).call; true }
    @facts[:nobody_books][d.id] = true if @gone[d.subject.coach_profile.user_id]
    @met["charged after all with the refund #{refund&.status || 'not made'}"] += 1 if done
  end

  def money_to_go_back(subject)
    subject.card_payments.filter_map(&:left_over_payment).find { Payments::StillHere::WHY.include?(_1.why) }
  end

  # A place in a class whose money the bank took at once: some report that the coach didn't come, and the coach disagrees.
  def do_class_paid_early
    p = pick(GroupClassPlace.confirmed.joins(:group_class, :card_payments).where(group_classes: { status: "open", starts_at: ..now, ends_at: now.. })
                            .where.not(card_payments: { taken_early_at: nil }).where.missing(:no_show_report).order(:id).distinct.to_a)
    if p && chance(0.3)
      a = call(:post, @by_id[p.payer_id], "student/group_classes/#{p.group_class_id}/no_show", { learner_id: p.learner_id }, note: "PAID EARLY")
      call(:post, coach_user(coach_of(p.group_class)), "coach/group_classes/#{p.group_class_id}/no_show_reports/#{p.id}/agree") if a.ok? && chance(0.8)
    end
    q = pick(GroupClassPlace.confirmed.joins(:group_class, :no_show_report).where.missing(:disagreement).where(no_show_reports: { status: "accepted" })
                            .where("group_classes.ends_at > ?", now - 40.hours).order(:id).select { money_to_go_back(_1) })
    call(:post, coach_user(coach_of(q.group_class)), "coach/group_classes/#{q.group_class_id}/disagreements/#{q.id}", { text: "I was there." }, note: "PAID EARLY") if q && chance(0.3)
    decide_lost_answer if chance(0.2)
  end

  # --- M242: the coach moves a link that somebody's card has paid -----------------------------------------------

  def grown_ups = live_students.reject { _1.roles.include?("parent") }

  def do_open_link
    coach = pick(live_coaches.select { _1.surcharge_tiers.present? }) or return
    paid, other = grown_ups.shuffle(random: @r).first(2)
    return unless other && UnpaidCharge.owing.where(payer_id: [ paid.id, other.id ]).none?
    at = free_time(coach, 60, from: 2.days, days: 3) or return
    [ paid, other ].each { |s| add_card(s) unless card?(s); fine(s) }
    from = pick(CENTS_FOR.keys)
    a = call(:post, coach_user(coach), "coach/lesson_links", { student: { new: true }, starts_at: iso(at), duration_minutes: 60, repeats: false, court_booker: "coach",
                                                               sport_id: coach.coach_sports.order(:hourly_rate_cents).first.sport_id, place_chosen_by: "coach", **place(from) }, note: "OPEN LINK")
    return unless a.ok?
    drain
    l = Lesson.find(a.body["lesson_id"])
    code = LessonLink.find_by!(lesson_id: l.id).display_code
    agreed = charge = CENTS_FOR[from]
    wrong!("open link #{l.id}: #{from} costs #{charge}, not #{l.surcharge_cents}") if l.surcharge_cents != charge
    @bank.asks[customer(paid)] = true
    return if accept(paid, code).ok? || !pay_at_once(paid, "lessons/#{l.id}") || !waits?(l)

    (1 + @r.rand(2)).times { charge = coach_moves(l, charge) or return }
    [ paid, other ].each { fine(_1) }
    who = pick([ paid, other, other, nil ]) or return @met["open link paid, moved and left"] += 1
    return unless accept(who, code).ok? && l.reload.status == "confirmed" && l.payer_id == who.id

    want = who == paid ? agreed : charge
    @met["open link accepted by #{who == paid ? 'the one who paid' : 'another'} for #{want}, #{agreed} when paid"] += 1
    wrong!("#{name_of(l)}: a link paid at #{agreed} and moved, accepted by #{who == paid ? 'the one who paid' : 'another'}: the distance charge should be #{want}, not #{l.surcharge_cents}") if l.surcharge_cents != want
  end

  def waits?(l) = CardPayment.where(lesson: l, status: "held").where.not(taken_early_at: nil).exists?
  def place(id) = Place.find_by!(google_place_id: id).then { { place_id: _1.id, location_name: _1.address.split(",").first } }

  # Returns what anybody else pays for the distance after it; nil when the move didn't go through.
  def coach_moves(l, charge)
    to = pick(CENTS_FOR.keys - [ Place.find(l.reload.place_id).google_place_id ])
    said = call(:post, coach_user(coach_of(l)), "coach/lessons/#{l.id}/place_charge", place(to).merge(scope: "this_lesson"))
    return unless said.ok?
    up = CENTS_FOR[to] > charge
    wrong!("open link #{l.id}: #{charge} to #{CENTS_FOR[to]}, and the coach is #{said['choice'] ? '' : 'not '}asked who pays it") if up != !said["choice"].nil? && waits?(l)
    answer = said["choice"] ? pick([ true, false, false, nil ]) : nil
    a = call(:put, coach_user(coach_of(l)), "coach/lessons/#{l.id}", place(to).merge(scope: "this_lesson", shown: { place_charge: said["seen"] }, charge_distance: answer).compact, note: "MOVED")
    return unless a.ok?
    @met["the coach moves a paid link: #{answer.inspect}"] += 1
    answer == false ? charge : CENTS_FOR[to]
  end

  def accept(s, code) = call(:post, s, "student/lesson_links/#{code}/accept", { learner_name: s.name }).tap { drain }

  # The bank's screen, and Airwallex takes the money in place of holding it.
  def pay_at_once(s, path)
    a = call(:post, s, "student/payments/#{path}/setup", note: "AT ONCE")
    return false unless a.ok? && a["session"]
    intent = a["session"]["intent_id"]
    @bank.approve(intent, at_once: true)
    call(:post, s, "student/payments/#{path}", { intent_id: intent })
    drain
    @bank.book[intent].taken.positive?
  end

  # --- M250: an enquiry about a payment HiCoach still holds a part of ---------------------------------------------

  # A lesson far away that is paid at once and then cancelled late: nobody made the trip, so its charge goes back.
  def do_early_trip
    coach = pick(live_coaches.select { _1.surcharge_tiers.present? && !_1.surcharge_when_no_trip }) or return
    s = pick(live_students) or return
    return if UnpaidCharge.owing.where(payer: s).exists?
    at = free_time(coach, 60, from: 26.hours, days: 3) or return
    add_card(s) unless card?(s)
    @bank.asks[customer(s)] = true
    a = call(:post, coach_user(coach), "coach/lesson_links", { student: { learner_id: learner(s).id, payer_id: s.id }, starts_at: iso(at), duration_minutes: 60, repeats: false, court_booker: "coach",
                                                               sport_id: coach.coach_sports.order(:hourly_rate_cents).last.sport_id, place_chosen_by: "coach", **place(pick(%w[ChIJkallang01 ChIJfarrer02])) }, note: "EARLY TRIP")
    return unless a.ok?
    drain
    code = LessonLink.find_by!(lesson_id: a.body["lesson_id"]).display_code
    return if accept(s, code).ok?
    pay_at_once(s, "lessons/#{a.body['lesson_id']}") && fine(s)
    accept(s, code)
  end

  def do_late_after_early
    l = pick(booked.where(id: CardPayment.where(status: "held").where.not(taken_early_at: nil).select(:lesson_id)).where("surcharge_cents > 0").where(surcharge_when_no_trip: false)
                   .select { now > free_until(_1) }) or return
    chance(0.7) ? student_cancels(l) : (coach_cancels(l, "weather") if l.starts_at < now + 2.hours)
  end

  def do_enquiry_on_held
    p = pick(CardPayment.where(status: "charged").order(:id).select { |x| still_held(x, now).positive? && @disputes.none? { _1[:intent] == x.intent_id } && x.card_disputes.none? }) or return
    left = @bank.book[p.intent_id].taken - @bank.refunded(p.intent_id)
    held = still_held(p, now)
    d = { id: "dst_#{@disputes.size}", intent: p.intent_id, amount: pick([ left, held, [ held + 1000, left ].min, [ held / 2, 100 ].max ]), stage: "RFI", status: "REQUIRES_RESPONSE" }
    @disputes << d
    move_dispute(d)
    move_dispute(d.merge!(status: "ACCEPTED", over: true))
    @bank.web_refund(p.intent_id, d[:amount])
    @met["enquiry about #{d[:amount] <= held ? 'no more than' : 'more than'} what HiCoach still held"] += 1
    note("staff refund #{d[:amount]} of #{p.intent_id} at Airwallex, of which HiCoach still held #{held}")
    CardDispute.where(airwallex_id: d[:id]).each { record_refund(_1) } if chance(0.6)
  end

  # --- M243: the card is replaced as it is asked ------------------------------------------------------------------

  # Another card is saved while the bank thinks, and then says no to the first, or its permission has ended. Nil: nothing happens.
  def card_replaced(intent, customer)
    # Once for a payment: a third card isn't asked.
    return if @swapping || @closing || @bank.down || Paused.cards_stopped? || @swaps.any? { _1[:intent] == intent }
    renewal = PackagePurchase.where(intent_id: intent).where.not(renewed_from_id: nil).first
    return unless chance(renewal ? 0.4 : 0.04) && (s = @students.find { customer(_1) == customer }) && !@gone[s.id]

    old = PaymentCard.active.find_by(user_id: s.id) or return
    @swapping = true
    saving = Thread.new { Rails.application.executor.wrap { add_card(s) } }
    saving.join(10) || (saving.kill; @met["a card replaced as it was asked: had to wait"] += 1)
    new = PaymentCard.uncached { PaymentCard.active.find_by(user_id: s.id) }
    return if new.nil? || new.id == old.id

    works = @bank.declines[customer].nil? && @bank.asks[customer].nil?
    @swaps << { intent: intent, purchase: renewal&.id, works: works, at: now }
    note("#{s.name} saves another card as #{intent} is asked#{' (a renewal)' if renewal}")
    raise Payments::Unavailable.new("consent is disabled (sim)", code: "resource_disabled", status: 400) if renewal && chance(0.5)

    Payments::Hold.new(status: "declined", failure_code: "issuer_declined")
  ensure
    @swapping = false if saving
  end

  def check_swaps
    done, @swaps = @swaps.partition { _1[:at] < now - 3.hours }
    done.each do |swap|
      p = PackagePurchase.find_by(id: swap[:purchase])
      @met["a card replaced as it was asked: #{p ? "renewal #{p.status}" : 'a hold'}, the new one #{swap[:works] ? 'works' : 'is refused or asks'}"] += 1
      wrong!("package #{p.id}: the card was replaced as it renewed, the new one works, and the renewal is #{p.status} (#{p.failure_code})") if p&.status == "failed" && swap[:works] && p.failure_code == "issuer_declined"
    end
  end

  # --- M257, M258: "Buy another?" -----------------------------------------------------------------------------------

  # As the app does it: the screen is read, and what it says goes back with the press.
  def buy(s, code, **o)
    screen = call(:get, s, "student/package_links/#{code}")["buy"].to_h
    o = o.merge(latest_purchase: screen["latest_purchase"]) unless chance(0.2) # an older build says nothing
    a = nil
    pressed(s, code, "first press", may_buy: true) { a = call(:post, s, "student/package_links/#{code}/buy", o.compact) }
    return super(s, code, **o) unless a.ok? || a.code == Packages::Buy::HAVE_SOME # the approval, a declined card
    return if a.ok?

    another = a.body.dig("error", "another") or return wrong!("#{s.name} is asked whether to buy another, and there is no question")
    yes = o.merge(have_minutes: another["have_minutes"], latest_purchase: another["latest_purchase"])
    case @r.rand(10)
    when 0..2 then @met["buy another: not now"] += 1
    when 3..5 then @yeses << { student: s, code: code, yes: yes }
    when 6 then say_yes_twice(s, code, yes)
    else say_yes(s, code, yes, "yes")
    end
  end

  # The same package again, by someone who has it already.
  def do_buy_again
    p = pick(PackagePurchase.paid.where.not(package_id: nil).where(card_payment_id: nil).where.not(payer_id: @gone.keys).order(:created_at, :id).to_a) or return
    s = @by_id[p.payer_id]
    return if @gone[p.coach_profile.user_id]
    add_card(s) unless card?(s)
    a = call(:post, s, "student/coaches/#{p.coach_profile.slug}/packages/#{p.package_id}/pick")
    buy(s, a["code"], auto_renew: chance(0.5)) if a.ok?
  end

  # Presses, and sees that no more than one package was paid for, and none when they may not buy.
  def pressed(s, code, how, may_buy:)
    package = PackageLink.find_by_code(code).package
    had = PackagePurchase.where(payer: s).ids
    yield
    paid = PackagePurchase.where(payer: s, package: package, renewed_from_id: nil).where.not(id: had).select { |p| p.status == "paid" || (p.intent_id && @bank.book[p.intent_id].taken.positive?) }
    wrong!("buy another, #{how}: #{s.name} paid for #{paid.size} packages with one yes") if paid.size > 1
    wrong!("buy another, #{how}: #{s.name} paid for a package they were to be asked about again") if paid.any? && !may_buy
    paid.size
  end

  def say_yes(s, code, yes, how)
    package = PackageLink.find_by_code(code).package
    newest = PackagePurchase.where(package: package, payer: s, status: "paid").order(created_at: :desc, id: :desc).first&.id || "none"
    left = Credits.package_balance(package, s, now: now).minutes
    fits = newest == yes[:latest_purchase] && left <= yes[:have_minutes].to_i
    a = nil
    bought = pressed(s, code, how, may_buy: fits) { a = call(:post, s, "student/package_links/#{code}/buy", yes.compact, note: how) }
    @met["buy another: #{how}, #{fits ? 'still so' : 'not so any more'}: #{bought.positive? ? 'bought' : a.code || 'answered, nothing bought'}"] += 1
  end

  def say_yes_twice(s, code, yes)
    n = pressed(s, code, "yes twice at once", may_buy: true) { at_once(*[ -> { call(:post, s, "student/package_links/#{code}/buy", yes.compact, note: "YES TWICE") } ] * 2) }
    @met["buy another: yes twice at once: #{n} bought"] += 1
  end

  # A yes from a page that was left open, some of them after the same package was bought on another page.
  def do_old_yes
    y = pick(@yeses) or return
    @yeses.delete(y)
    s = y[:student]
    link = PackageLink.find_by_code(y[:code])
    return if @gone[s.id] || @gone[link.coach_profile.user_id]
    add_card(s) unless card?(s)
    if chance(0.6)
      code = call(:post, s, "student/coaches/#{link.coach_profile.slug}/packages/#{link.package_id}/pick")["code"]
      again = code && call(:post, s, "student/package_links/#{code}/buy", y[:yes].compact, note: "MEANWHILE")
      drain
      # Bought on another page a while ago: not within the ten minutes that answer any second press.
      return @yeses << y.merge(bought: true) if again&.ok? && !y[:bought]
    end
    say_yes(s, y[:code], y[:yes], y[:bought] ? "an old yes after buying" : "an old yes")
  end

  def report
    taught = Lesson.where(id: @no_card).group(:status).count
    owed = UnpaidCharge.where(lesson_id: @no_card).group(:reason).count
    puts "LANDING no card in the stop: #{@no_card.size} lessons #{taught}, owed #{owed}; money still here paid #{STILL_HERE.to_h}"
    @met.sort.each { |what, n| puts "LANDING #{n} x #{what}" }
    super
  end
end
Sim.prepend(Landing)
