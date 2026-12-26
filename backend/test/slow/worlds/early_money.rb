# Money the bank took although HiCoach only asked it to hold it, for a lesson the coach sent or one a student asked for (the world
# "early_money"; docs/requirements.md, "Money taken early"). Then it doesn't go ahead: the student declines it or takes it back, the
# coach turns it down or takes it back, or one of them takes days off. What the screen said about the money is compared with what
# became of it.
#
# early: taken while the screen was open. The press is refused where the screen can say it, and pressed once more on a new one (again).
# paid: taken before the screen was opened. unheard: taken while it was open, and HiCoach hears of it after the press.
# late: pressed first, approved at the bank only then (M277, open: what happens is counted and isn't a finding). same: nothing was taken.
module EarlyMoney
  CHANGES = %i[early paid unheard late same].freeze
  KINDS = %i[decline take_back turn_down link_off days_off coach_days_off coach_days_off_link].freeze
  Money = Struct.new(:kind, :change, :lesson_id, :payer, :intent, :said, :link, :due, :came_back)

  MAILS = [] # who each email went to, when, its subject and its words
  def self.delivered_email(mail) = MAILS << [ mail.to, Time.current, mail.subject, (mail.text_part || mail).decoded ]

  def meets = KINDS.index_with { CHANGES }

  def build_world(...)
    super
    @bank_forms, @links, @moneys, @late, @became = {}, {}, [], [], Hash.new(0)
    ActionMailer::Base.register_observer(EarlyMoney)
  end

  def acts_this_tick(share)
    super
    ready, @moneys = @moneys.partition { _1.due <= now } unless @bank.down
    ready.to_a.each { what_became(_1) }
  end

  def do_press_old
    s = @screen
    open_again(s.about) if %i[early unheard late].include?(s.change)
    @verdict = nil
    super
    return if @gone[s.who.id]

    if s.change == :early && open?(s.about) && Payments::TakenEarly.unspent(s.about)
      answer = s.read.call
      said = answer.ok? && s.says.call(answer.body) or return
      s = @screen = OldScreens::Screen.new(**s.to_h, change: :again, answer: answer, said: said)
      super
    end
    return unless %w[cancelled declined].include?(s.about.reload.status) # or it was accepted meanwhile
    return if s.change == :early && @verdict&.start_with?("nothing done") # refused, and called off by another press

    payer, intent = @bank_forms.fetch(s.about.id)
    taken_at_the_bank(s.about) if s.change == :late
    came_back = %i[late unheard].include?(s.change) && chance(0.5) && tell(s.about).body.to_s # else Airwallex's message does, or the jobs ask
    @moneys << Money.new(s.kind, s.change, s.about.id, payer, intent, about_it(s).join(" "), @links[s.about.id], now + 90.minutes, came_back)
  end

  def verdict(...) = @verdict = super

  # Days off have a line for each lesson, and a request that the coach's days off decline has only its student's name.
  def about_it(s)
    return s.said unless s.kind.to_s.include?("days_off")

    s.said.select { |line| [ on_its_day(s.about), s.about.starts_at.in_time_zone.iso8601 ].any? { line.start_with?(_1) } }
  end

  def open?(l) = %w[waiting_for_coach waiting_for_student].include?(l.reload.status)

  # Taking a request back costs nothing, whatever would have paid for it.
  # "No penalty: every lesson is more than 24 hours away" goes once a lesson nobody accepted is nearer. It gives no penalty either.
  def less?(s, was, is)
    return true if s.kind == :take_back || ((is - was).empty? && (was - is).all?(/\ANo penalty/))

    super
  end

  # Nothing here is nearly over, and nobody else opens the bank's form meanwhile.
  def do_open_timed = nil
  def do_approve = nil

  # The student is at their bank's form, which stays open. Nothing is taken yet. The clock ticks first: of two payments, the
  # later one counts.
  def at_the_bank(l, s)
    fine(s)
    travel_to(now + 1.second)
    a = call(:post, s, "student/payments/lessons/#{l.id}/setup", note: "EARLY")
    @bank_forms[l.id] = [ s, a["session"]["intent_id"] ] if a.ok? && a["session"]
  end

  # HiCoach lets a payment go that nobody finished, a sent lesson's after a while. They open the bank's form once more.
  def open_again(l)
    s, intent = @bank_forms.fetch(l.id)
    at_the_bank(l, s) if open?(l) && @bank.status(intent) == "CANCELLED"
  end

  def taken_at_the_bank(l)
    _, intent = @bank_forms.fetch(l.id)
    return false if @bank.status(intent) == "CANCELLED"

    @bank.approve(intent, at_once: true)
    note("EARLY #{l.id} taken")
    true
  end

  def tell(l) = @bank_forms.fetch(l.id).then { |s, intent| call(:post, s, "student/payments/lessons/#{l.id}", { intent_id: intent }, note: "EARLY") }

  def behind_early(l) = taken_at_the_bank(l) && tell(l).ok?
  def behind_unheard(l) = taken_at_the_bank(l)
  def behind_paid(_) = true
  def behind_again(_) = true
  def behind_late(_) = true

  # --- the screens --------------------------------------------------------------------------------------------------------

  # Somebody whose card pays for it, with nothing owed. Within 6 days the price is held when they ask or accept.
  def payer_and_coach
    s, coach = pair
    return unless s && live_students.include?(s) && UnpaidCharge.owing.where(payer: s).none?

    add_card(s) unless card?(s)
    [ s, coach ]
  end

  def asked_for(change)
    s, coach = payer_and_coach
    at = s && free_time(coach, 60, from: 30.hours, days: 3) or return
    @bank.asks[customer(s)] = true
    call(:post, s, "student/coaches/#{coach.slug}/booking", { times: [ iso(at) ], length: 60, repeat: false, sport_id: dearest_sport(coach).sport_id, learner_id: (learner(s).id if s.roles.include?("parent")),
                                                              court_booker: "coach", **(chance(0.5) ? place_params(coach) : {}) }.compact, note: "EARLY")
    l = Lesson.where(payer: s, coach_profile: coach, starts_at: at, status: "waiting_for_coach").last
    at_its_bank(l, s, change, l && CardPayment.exists?(lesson_id: l.id, status: "needs_action"))
  end

  def sent(change)
    s, coach = payer_and_coach
    p = s && new_lesson_params(coach, s) or return
    at = free_time(coach, p[:duration_minutes], from: 30.hours, days: 3) or return
    @bank.asks[customer(s)] = true
    had = LessonLink.ids
    return fine(s) && nil unless call(:post, coach_user(coach), "coach/lesson_links", p.merge(starts_at: iso(at)), note: "EARLY").ok?

    drain
    link = LessonLink.where.not(id: had).first
    @links[link.first_lesson.id] = link
    asks = call(:post, s, "student/lesson_links/#{link.display_code}/accept", { learner_name: s.name }, note: "EARLY").code == "card_needs_approval"
    at_its_bank(link.first_lesson, s, change, asks)
  end

  def at_its_bank(l, s, change, asks)
    return fine(s) && nil unless asks && at_the_bank(l, s)
    return if change == :paid && !behind_early(l)

    drain
    l
  end

  def screen_decline(change)
    l = sent(change) or return
    s, path = payer_of(l), "student/lesson_links/#{@links[l.id].display_code}"
    { who: s, about: l, read: -> { call(:get, s, path) }, says: ->(b) { b["decline"]&.values_at("question", "line") },
      press: ->(b) { call(:post, s, "#{path}/decline", shown(b["decline"]), note: "OLD") } }
  end

  def screen_take_back(change)
    l = asked_for(change) or return
    path = "student/lessons/#{l.id}"
    { who: payer_of(l), about: l, read: -> { call(:get, payer_of(l), path) },
      says: ->(b) { [ *b["alerts"], *b["lines"], *b["rows"].map { "#{_1['label']}: #{_1['value']}" } ] if b["take_back_shown"] },
      press: ->(b) { call(:post, payer_of(l), "#{path}/take_back", { shown: b["take_back_shown"] }, note: "OLD") } }
  end

  def screen_turn_down(change)
    l = asked_for(change) or return
    u = coach_user(coach_of(l))
    { who: u, about: l, read: -> { call(:get, u, "coach/requests") }, says: ->(b) { b["requests"].find { _1.to_json.include?(l.id) }&.then { [ on_its_day(l) ] } },
      press: ->(_) { call(:post, u, "coach/bookings/#{l.id}/decline", note: "OLD") } }
  end

  def screen_link_off(change)
    l = sent(change) or return
    u = coach_user(coach_of(l))
    { who: u, about: l, read: -> { call(:get, u, "coach/lessons/#{l.id}/cancellation_preview") }, says: ->(b) { b["outcome"] },
      press: ->(b) { call(:post, u, "coach/lessons/#{l.id}/cancellation", shown(b), note: "OLD") } }
  end

  def screen_days_off(change) = asked_for(change)&.then { |l| screen_holiday(change, l) }
  def screen_coach_days_off(change) = asked_for(change)&.then { coach_days_off(change, _1) }
  def screen_coach_days_off_link(change) = sent(change)&.then { coach_days_off(change, _1) }

  # "2 requests in these dates are declined: Ola and Ola" can be about another request by now, so they are named.
  def coach_days_off(change, l)
    from = l.starts_at.in_time_zone.beginning_of_day
    asked = Lesson.where(status: "waiting_for_coach", coach_profile_id: l.coach_profile_id, starts_at: from...(from + 2.days))
    screen = screen_coach_holiday(change, l)
    screen.merge(says: ->(b) { [ *screen[:says].call(b), "Requests #{asked.order(:id).ids.join(' ')}" ] })
  end

  # --- what became of the money ----------------------------------------------------------------------------------------------

  def what_became(m)
    p = CardPayment.find_by(intent_id: m.intent)
    took, minutes = @bank.book[m.intent].taken, PackagePurchase.find_by(card_payment_id: p&.id)&.credit_batch&.minutes
    all_back = took.positive? && LeftOverPayment.exists?(card_payment_id: p&.id, amount_cents: took) # credit paid for the lesson, and the card for the distance
    became = if took.zero? then p.nil? || p.status == "released" ? "nothing was taken" : "nothing was taken, and the payment is #{p.status}"
    elsif minutes then "it is credit#{', and the distance charge went back' if @bank.refunded(m.intent).positive?}"
    elsif all_back then "it goes back to the card"
    else "the payment is #{p&.status}"
    end
    said = if all_back && m.said.include?("goes back to the card") then "that it goes back to the card"
    elsif m.said.match?(/already taken|comes back as/) then minutes && m.said.include?(Copy.money(took)) && m.said.include?(Copy.credits(minutes)) ? "that credit" : "another sum"
    elsif m.said.match?(/(Nothing is|isn't) charged|not taken|let go|released/) then "nothing is charged"
    else "nothing about money"
    end
    told = said_later(m).match?(/came back as|is .* credit|comes back as/)
    @became["#{m.kind}, #{m.change}: said #{said}; #{became}#{"; the student #{told ? 'is told' : "isn't told"} of the credit" if minutes}"] += 1
    @late << m if m.change == :late && took.positive?
    right = took.zero? ? said != "that credit" && became == "nothing was taken" : (minutes || all_back) && (said.start_with?("that ") || %i[turn_down coach_days_off].include?(m.kind) || %i[unheard late].include?(m.change))
    wrong!("EARLY MONEY #{m.kind}, #{m.change}, #{m.lesson_id}: the screen said #{m.said.inspect}; #{took} cents taken, #{became}, #{minutes.inspect} min") unless right
    wrong!("EARLY MONEY #{m.kind}, #{m.change}, #{m.lesson_id}: nobody told #{m.payer.name} that #{took} cents are credit now") if minutes && !told && m.change != :late && !@gone[m.payer.id] # a switched-off account gets no notice
    denied(m)&.then { |words| wrong!("EARLY MONEY #{m.kind}, #{m.change}, #{m.lesson_id}: #{took} cents were taken, and the notice says #{words.inspect}") } if took.positive?
  end

  # Whoever approved at the bank after the lesson was called off: how they hear, by the end of the month, that the money was taken.
  def told_of_late(m)
    off = m.due - 90.minutes
    notices = Notification.where(user: m.payer, lesson_id: m.lesson_id).where("created_at >= ?", off).order(:created_at).map(&:body).compact
    sum = Copy.money(@bank.book[m.intent].taken)
    names = ->(words) { words.include?(sum) && words.match?(/taken|credit/) }
    day = Copy.day(Lesson.find(m.lesson_id).starts_at)
    mail = MAILS.any? { |to, at, subject, words| to.include?(m.payer.email) && at >= off && subject.include?(day) && names[words] }
    [ if notices.any?(&names) then "a notice says it" elsif notices.any? { _1.include?("still checking") } then "a notice says HiCoach is still checking" elsif notices.any? then "a notice, not about the money" else "no notice" end,
      mail ? "an email says it" : "no email", m.came_back && names[m.came_back] ? "the page after the bank says it" : "else only the lesson's page" ].join(", ")
  end

  # A notice sent after HiCoach knew of the money, as the phone shows it.
  def denied(m)
    return if %i[same unheard late].include?(m.change)

    Notification.where(user: m.payer, lesson_id: m.lesson_id).where("created_at >= ?", m.due - 90.minutes).map { Push::Words.for(_1)&.body }.compact.find { _1.include?("Nothing is charged") }
  end

  # The notices of this lesson, and its page or its link's.
  def said_later(m)
    page = call(:get, m.payer, m.link ? "student/lesson_links/#{m.link.display_code}" : "student/lessons/#{m.lesson_id}")
    notices = Notification.where(user: m.payer, lesson_id: m.lesson_id).order(:created_at).map { Push::Words.for(_1)&.body }
    [ *notices, page.body.to_json ].compact.join(" ")
  end

  def report
    super
    @became.sort.each { |what, n| puts "MONEY #{n} x #{what}" }
    @late.map { told_of_late(_1) }.tally.sort.each { |how, n| puts "M277 #{n} x #{how}" }
  end
end
Sim.prepend(EarlyMoney)
