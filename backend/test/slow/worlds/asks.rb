# What people are asked and told about their money, in every world: a card for a lesson (M133), credit moved from the old app
# that ends soon (Q88), whether to buy a package again (M256 to M258), and a parent who takes over a child's sign-in (Q87).
# The report at the end counts how often each was met.
module Asks
  CARD = Payments::CardGrace::KIND

  def build_world(...)
    super
    @met = Hash.new(0)
    @yeses = []
    @told_until = now
    @passwords = {}
    @without_card = {}
  end

  def acts_this_tick(share)
    super
    return if @bank.down || Paused.cards_stopped?

    try(:card_gone) if chance(0.06)
    try(:trip_paid_early) if chance(0.06)
    try(:trip_after_all) if chance(0.5)
    try(:buy_again) if chance(0.08)
    try(:old_yes) if chance(0.12)
    try(:parent_takes_over) if ENV["MOVE"] && chance(0.05)
  end

  def check_all(full:)
    super
    check_card_asks
    check_owed_was_asked
    check_credit_ends
    @told_until = now
  end

  def report
    super
    @met.sort.each { |what, times| puts "ASKED #{times} x #{what}" }
  end

  # --- M133: asked for a card ---------------------------------------------------------------------------------

  def asked_about(notice)
    asks = notice.data["lessons"] || [ notice.data.merge("id" => notice.lesson_id || notice.data["place_id"]) ]
    asks.to_h { [ _1["id"] || _1["place_id"], _1["declined"] ] }
  end

  # By when each needs its card, as the notice said.
  def asked_by(notice)
    asks = notice.data["lessons"] || [ notice.data.merge("id" => notice.lesson_id || notice.data["place_id"]) ]
    asks.to_h { [ _1["id"] || _1["place_id"], _1["by"] || _1["add_by"] ] }
  end

  # A card stops working while a lesson days away waits for it, and its payer takes days to add another.
  def do_card_gone
    ahead = lessons.where(status: "confirmed", starts_at: now + 4.days..).where.not(payer_id: @without_card.keys + @gone.keys)
    l = someone(ahead.where(payer_id: PaymentCard.active.select(:user_id))) or return
    s = payer_of(l) or return
    @without_card[s.id] = now + (2 + @r.rand(4)).days
    @bank.stop_card(PaymentCard.active.find_by(user_id: s.id).consent_id)
    note("#{s.name}'s card can't be charged any more, and they add no other until #{@without_card[s.id].in_time_zone}")
  end

  def add_card(s) = (super unless @without_card[s.id]&.> now)

  # Nobody is asked twice about the same lesson on one day, and nobody whose card works. A second notice comes
  # only when the bank refused another card, or the card for another lesson (it lists them all), or when the lesson moved and
  # the card is needed sooner than the last notice said.
  def check_card_asks
    asks = Notification.where(kind: CARD).order(:created_at).group_by(&:user_id)
    asks.each do |id, notices|
      notices.select { _1.created_at > @told_until }.each do |notice|
        about = asked_about(notice)
        @met["asked for a card, for #{about.values.any? ? 'one that was declined' : 'none'}"] += 1
        if about.values.none? && PaymentCard.active.where(user_id: id, created_at: ...notice.created_at).any? { !_1.expired?(notice.created_at.in_time_zone.to_date) }
          wrong!("#{@by_id[id]&.name} was asked for a card at #{notice.created_at.in_time_zone}, and has had one since before")
        end
        earlier = notices.select { _1.created_at < notice.created_at && _1.created_at.in_time_zone.to_date == notice.created_at.in_time_zone.to_date }
        @met["asked for a card twice on one day, for another lesson or another card"] += 1 if earlier.any?
        again = about.keys.select { |lesson| (last = earlier.reverse.find { asked_about(_1).key?(lesson) }) && !sooner?(last, notice, lesson) && !CardPayment.exists?(lesson_id: lesson, status: "failed", created_at: last.created_at..notice.created_at) }
        wrong!("#{@by_id[id]&.name} was asked for a card twice on #{notice.created_at.in_time_zone.to_date}, for #{again}") if again.any? && again.size == about.size
      end
    end
    emails(/\AAdd (your|another) card/).tally.each do |address, times|
      sent = Notification.joins(:user).where(users: { email: [ address, address.sub("student", "parent") ] }, emailed_at: @told_until..).count
      wrong!("#{address} got #{times} emails that ask for a card, for #{sent} notices") if times > sent
    end
    asked = asks.transform_values { |notices| notices.flat_map { asked_about(_1).keys }.to_set }
    never_asked(asked).each { wrong!("#{name_of(_1)} needs a card, and its payer was never asked for one") }
  end

  def sooner?(last, notice, lesson)
    was, by = [ last, notice ].map { asked_by(_1)[lesson] }
    !was.nil? && !by.nil? && Time.zone.parse(by) < Time.zone.parse(was)
  end

  # Lessons whose card was due more than a day ago, or that were cancelled today for want of one, and whose payer had none in
  # all that time. A card that stopped working has a notice of its own first.
  def never_asked(asked)
    return [] if @bank.down || @outage_ends > now - 3.hours || (@cards_off && @cards_off.end > now - 1.day) || Paused.on?

    day_ago = now - 26.hours
    with_card = PaymentCard.where("status = 'active' OR updated_at > ?", day_ago).pluck(:user_id) + Notification.where(kind: Payments::CardStopped::KIND, created_at: now - 38.hours..).pluck(:user_id)
    waiting = Lesson.where(status: "confirmed", starts_at: now + 1.day..now + 4.days, updated_at: ..day_ago)
    cancelled = Lesson.where(status: "cancelled", created_at: ..day_ago, id: Cancellation.where(reason: "failed_hold", cancelled_at: @told_until..).select(:lesson_id))
    # Staff can move a lesson to a time by when it is too late to ask.
    moved = LessonChange.where(created_at: day_ago..).pluck(:lesson_id)
    # So can the two of them: the request's card says "too soon to add a card afterwards" (Student::CardFirst).
    moved += RescheduleRequest.where(status: "accepted", updated_at: day_ago..).select { Payments::PlaceHold.deadline(_1.lesson) <= _1.updated_at }.map(&:lesson_id)
    (waiting.to_a + cancelled.to_a).select do |l|
      next if moved.include?(l.id) || l.payer_id.nil? || @gone[l.payer_id] || with_card.include?(l.payer_id) || l.promo_code_id || l.paid_in_old_app || asked[l.payer_id]&.include?(l.id)

      # A hold that the bank let go is told in a notice of its own.
      l.status == "cancelled" ? l.card_payments.none? { _1.status == "released" } : (l.reserved_credit_minutes < l.duration_minutes && l.rate_cents.positive? && !Payments::PlaceHold.left_alone?(l) && !Series::WeekAsLink.for?(l) &&
        l.card_payments.none? { %w[held starting needs_action].include?(_1.status) || _1.settled_at&.after?(day_ago) })
    end
  end

  # What somebody with a card owes for a lesson was asked of that card first, and the bank said no.
  def check_owed_was_asked
    return if @bank.down || Paused.cards_stopped?

    # A day later, by when a run that Airwallex's answers held up has asked too.
    UnpaidCharge.where.not(lesson_id: nil).where(created_at: @told_until - 1.day..@told_until).where.not(payer_id: @gone.keys).includes(lesson: :card_payments).find_each do |u|
      next unless PaymentCard.where(user_id: u.payer_id, created_at: ...u.created_at - 1.hour).exists?([ "status = 'active' OR updated_at > ?", u.created_at + 1.hour ])

      asked = u.lesson.card_payments
      over = [ u.lesson.ends_at - 2.hours, u.lesson.cancellation&.cancelled_at ].compact.min
      # Before the lesson was over the card was only held, or paid a part of it.
      next if asked.any? { %w[failed needs_action starting].include?(_1.status) || (_1.status == "released" && _1.settled_at >= over) }

      wrong!("#{name_of(u.lesson)}: #{u.amount_cents} is owed (#{u.reason}), and the card was never asked for it. Its payments: #{asked.map(&:status)}")
    end
  end

  # --- a trip paid early, for a lesson the coach missed and staff charge after all ----------------------------------

  # Three students who book nothing else, as the hour the money becomes goes at once to the next lesson that is booked.
  def only_trips = @only_trips ||= @students.last(3)
  def live_students = super - only_trips

  # A lesson link whose bank asked first, so the price and the distance charge are taken before the lesson.
  def do_trip_paid_early
    coach = pick(live_coaches.select { _1.surcharge_tiers.present? }) or return
    s = pick(chance(0.6) ? only_trips : live_students) or return
    return if @gone[s.id] || UnpaidCharge.owing.where(payer: s).exists?

    at = free_time(coach, 60, from: 26.hours, days: 3) or return
    CoachStudent.join!(coach, payer: s, learner: learner(s), on: now.to_date)
    add_card(s) unless card?(s)
    @bank.asks[customer(s)] = true
    a = call(:post, coach_user(coach), "coach/lesson_links", { student: { learner_id: learner(s).id, payer_id: s.id }, starts_at: iso(at), duration_minutes: 60, repeats: false, court_booker: "coach",
                                                               sport_id: coach.coach_sports.order(:hourly_rate_cents).last.sport_id, place_chosen_by: "coach", **place(pick(%w[ChIJkallang01 ChIJfarrer02])) }, note: "TRIP")
    return unless a.ok?

    drain
    id = a.body["lesson_id"]
    code = LessonLink.find_by!(lesson_id: id).display_code
    return if accept(s, code).ok?

    travel_to(now + 1.second) # of two payments, the later one counts
    setup = call(:post, s, "student/payments/lessons/#{id}/setup", note: "TRIP")
    return unless setup.ok? && setup["session"]

    intent = setup["session"]["intent_id"]
    @bank.approve(intent, at_once: true)
    call(:post, s, "student/payments/lessons/#{id}", { intent_id: intent }, note: "TRIP")
    fine(s)
    accept(s, code)
  end

  def place(id) = Place.find_by!(google_place_id: id).then { { place_id: _1.id, location_name: _1.address.split(",").first } }
  def accept(s, code) = call(:post, s, "student/lesson_links/#{code}/accept", { learner_name: s.name }).tap { drain }

  # The coach misses most of them. The student says so while the lesson runs, the coach agrees, and then says they were there.
  def run_jobs(from, to)
    early = CardPayment.where(status: "held").where.not(taken_early_at: nil).select(:lesson_id)
    l = lessons.where(status: "confirmed", id: early).where("starts_at < ? AND ends_at > ? AND surcharge_cents > 0", to - 17.minutes, from + 10.minutes).first unless @closing || @bank.down || @jobs_off
    return super unless l && !@gone[l.payer_id] && !@gone[l.coach_profile.user_id] && chance(0.6)

    super(from, [ from + 1.minute, l.starts_at + 10.minutes ].max)
    if call(:post, payer_of(l), "student/lessons/#{l.id}/no_show").ok?
      coach = coach_user(coach_of(l))
      call(:post, coach, "coach/lessons/#{l.id}/no_show_report/agree")
      call(:post, coach, "coach/lessons/#{l.id}/disagreement", { text: "I was there." })
      @met["a trip paid early that the coach missed"] += 1
      # Before the hour that the money became is booked for something else.
      super(now, [ now + 6.minutes, to ].min)
      try(:trip_after_all) if chance(0.8)
    end
    super(now, to)
  end

  # The money became credit. The student gets more credit with the same coach before staff decide, so the lesson finds both.
  def do_trip_after_all
    missed = Lesson.where(status: "cancelled").where("surcharge_cents > 0").where(id: CardPayment.where(status: "credited").select(:lesson_id))
    d = someone(Disagreement.undecided.where(lesson_id: missed).order(:created_at, :id)) or return
    l = d.lesson
    s = payer_of(l)
    return if s.nil? || @gone[s.id] || @gone[l.coach_profile.user_id]
    return unless @bank.quietly { Disagreements::Decide.choices(d, now: now, back: Disagreements::GiveBack.for(l, now: now, by_hand_cents: 0)) }.map(&:last).include?("charged")

    add_card(s) unless card?(s)
    before = Credits.balance(payer_id: s.id, coach_profile_id: l.coach_profile_id, sport_id: l.sport_id, now: now).minutes
    package = someone(Package.kept.where(coach_profile_id: l.coach_profile_id, sport_id: l.sport_id).order(:id)) or return
    code = call(:post, s, "student/coaches/#{l.coach_profile.slug}/packages/#{package.id}/pick")["code"] or return
    buy(s, code)
    more = Credits.balance(payer_id: s.id, coach_profile_id: l.coach_profile_id, sport_id: l.sport_id, now: now).minutes - before
    done = staff("decide charged") { Disagreements::Decide.new(d, choice: "charged", decision: "Looked into it.", by: @staff, now: now).call }
    @met["a missed trip charged after all#{', beside new credit' if more.positive?}: #{done ? 'yes' : 'refused'}"] += 1
  end

  # Who got an email today, perhaps before a parent put in another address, whose subject is like that. The day's emails
  # are thrown away after this check.
  def emails(subject) = ActionMailer::Base.deliveries.select { _1.subject.match?(subject) }.flat_map(&:to)

  # --- Q88: credit that ends soon ---------------------------------------------------------------------------------

  # One notice for each coach and last day, and an email only for credit moved from the old app.
  def check_credit_ends
    told = Notification.where(kind: Credits::EndsSoon::KIND).to_a
    told.group_by { [ _1.user_id, _1.data["coach_slug"], _1.data["expires_on"], _1.data["sport"] ] }.each { |what, all| wrong!("told #{all.size} times that credit ends: #{what}") if all.size > 1 }
    today = told.select { _1.created_at > @told_until }
    today.each { @met["told that credit ends soon#{', moved from the old app' if _1.data['moved']}"] += 1 }
    emails(/\AYour credit with/).tally.each do |address, times|
      moved = told.select { _1.data["moved"] && _1.emailed_at.to_i >= @told_until.to_i && [ address, address.sub("student", "parent") ].include?(_1.user.email) }
      @met["emailed that credit ends soon"] += times
      wrong!("#{address} got #{times} emails that credit ends, for #{moved.size} notices about moved credit") if times > moved.size
    end
    # Credit staff gave more time is told again before its new last day.
    CreditExtension.where(expires_on: now.to_date - 1, created_at: ..now - 3.days).includes(credit_batch: :credit_uses).each do |x|
      b = x.credit_batch
      next if b.expires_on != x.expires_on || b.left_minutes.zero? || @gone[b.payer_id] || b.credit_uses.any? { _1.updated_at > now - 3.days }

      @met["extended credit ended unused"] += 1
      wrong!("#{@by_id[b.payer_id]&.name}: extended credit ended on #{b.expires_on}, and nobody said so before") if told.none? { _1.user_id == b.payer_id && _1.data["expires_on"] == b.expires_on.iso8601 }
    end
  end

  # --- Q87: a parent takes over a child's sign-in ------------------------------------------------------------------

  # Some of the people who came over are under 18. (The import reads the birth date against the day this really runs.)
  def the_night
    Moved::V::ROWS["students"].each_with_index { |row, i| row[:dob] = Date.new(2015, 3, 1) if i % 7 == 2 }
    super
  end

  def money_of(user)
    { lessons: Lesson.where(payer: user).order(:id).pluck(:id, :status, :reserved_credit_minutes), credit: CreditBatch.where(payer: user).order(:id).map { [ _1.id, _1.left_minutes ] },
      cards: PaymentCard.where(user: user).order(:id).pluck(:id, :status), payments: CardPayment.where(payer: user).order(:id).pluck(:id, :status, :charged_cents),
      owed: UnpaidCharge.where(payer: user).order(:id).pluck(:amount_cents, :paid_at), customer: User.where(id: user.id).pick(:airwallex_customer_id) }
  end

  def do_parent_takes_over
    child = pick(live_students.select { User.where(id: _1.id).pick(:parent_needed) }) or return
    old, email = child.email, child.email.sub("student", "parent")
    refused = call(:post, child, "student/card/setup")
    wrong!("#{child.name} is to be taken over by a parent, and can still save a card: #{refused.status} #{refused.code}") unless refused.code == "parent_needed"
    before = money_of(child)
    return unless call(:post, child, "me/parent/code", { email: email }).ok?

    drain
    code = ActionMailer::Base.deliveries.reverse.find { _1.to == [ email ] }&.then { |mail| mail.text_part.decoded[/\b\d{8}\b/] } or return wrong!("no code came to #{email}")
    answer = { email: email, code: code, name: "Parent of #{child.name}", adult: true, password: "sim-password-2" }
    twice = chance(0.4)
    if twice then at_once(*[ -> { call(:post, child, "me/parent", answer, note: "TWICE") } ] * 2)
    else call(:post, child, "me/parent", answer)
    end
    child.reload
    return wrong!("the parent's takeover of #{old} changed nothing") unless child.email == email && !child.parent_needed

    drain
    wrong!("a parent took over #{old}, and the money changed: #{before} is now #{money_of(child)}") if money_of(child) != before
    @passwords[child.id] = "sim-password-2"
    @tokens.delete(child.id)
    wrong!("#{old} still opens the account a parent took over") if signs_in?(old, "sim-password-1") || signs_in?(old, "sim-password-2") || signs_in?(email, "sim-password-1")
    wrong!("#{email} doesn't open the account they took over") unless signs_in?(email, "sim-password-2")
    told = ActionMailer::Base.deliveries.count { _1.to == [ old ] && _1.subject.start_with?("A parent took over") }
    wrong!("#{old} was told #{told} times that a parent took over") if told != 1
    @met["a parent took over#{', pressed twice at once' if twice}, with #{before[:payments].count { |_, status, _| status == 'held' }} payments held"] += 1
  end

  def signs_in?(email, password)
    ActionDispatch::Integration::Session.new(Rails.application).tap { _1.host!("www.example.com") }
                                        .then { |s| s.post("/api/v1/sessions", params: { email: email, password: password }, as: :json); s.response.status.between?(200, 299) }
  end

  def password_of(user) = @passwords&.fetch(user.id, nil) || super

  # --- M256 to M258: "Buy another?" -----------------------------------------------------------------------------------

  # As the app does it: the screen is read, and what it says goes back with the press.
  def buy(s, code, **o)
    screen = call(:get, s, "student/package_links/#{code}")["buy"].to_h
    o = o.merge(latest_purchase: screen["latest_purchase"]) unless chance(0.2) # an older build says nothing
    a = nil
    pressed(s, code, "first press", may_buy: !asks_first?(s, PackageLink.find_by_code(code).package)) { a = call(:post, s, "student/package_links/#{code}/buy", o.compact) }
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

  # They have some of it left, or paid for it minutes ago.
  def asks_first?(s, package)
    just = PackagePurchase.paid.where(payer: s, package: package, renewed_from_id: nil, renewed_at: nil, paid_at: now - 9.minutes..now)
    Credits.package_balance(package, s, now: now).minutes.positive? || just.where.missing(:card_refunds).where.missing(:card_disputes).exists?
  end

  # The same package again, by someone who has it already.
  def do_buy_again
    p = pick(PackagePurchase.paid.where.not(package_id: nil).where(card_payment_id: nil).where.not(payer_id: @gone.keys).order(:created_at, :id).to_a) or return
    s = @by_id[p.payer_id]
    return if @gone[p.coach_profile.user_id]
    add_card(s) unless card?(s)
    pick_code = -> { call(:post, s, "student/coaches/#{p.coach_profile.slug}/packages/#{p.package_id}/pick")["code"] }
    code = pick_code.call or return
    buy(s, code, auto_renew: chance(0.5))
    return unless chance(0.4) && PackagePurchase.paid.exists?(payer: s, package_id: p.package_id, paid_at: now - 1.minute..)

    # The answer was lost, so they press again on a page of its own.
    @met["buy another: pressed again within minutes of paying"] += 1
    (code = pick_code.call) && buy(s, code)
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
    newest = PackagePurchase.where(package: package, payer: s, status: "paid").order(paid_at: :desc, created_at: :desc, id: :desc).first&.id || "none"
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
      return @yeses << y.merge(bought: true) if again&.ok? && !y[:bought]
    end
    say_yes(s, y[:code], y[:yes], y[:bought] ? "an old yes after buying" : "an old yes")
  end
end
Sim.prepend(Asks)
