# What people do, picked at random. Every act goes through the address the app calls; staff's through their services.
module Acts
  # How often each happens, on an average day with 100 students.
  A_DAY = {
    book: 26, book_weekly: 1.6, lesson_link: 3, book_confirmed: 2, buy_package: 4, cancel: 5, cancel_late: 3, coach_cancel: 3, move: 6, propose: 3,
    student_weather: 2, coach_weather: 2, no_show: 1.5, student_no_show: 1.5, waive: 2, disagree: 2.5, coach_disagree: 0.8, new_card: 2.5, pay_owed: 6, approve: 14,
    make_class: 1.0, join_class: 7, join_line: 3, leave_class: 1.5, class_weather: 0.4, class_rain: 1.0, class_cancel: 0.25, class_no_show: 0.4, class_disagree: 1.0, end_series: 0.4,
    coach_holiday: (ENV["BACK"] ? 0.6 : 0.12), student_holiday: 0.6, change_holiday: (ENV["BACK"] ? 1.5 : 0.25), skip_week: 0.4, make_up: 0.5, withdraw: 2.0, staff_length: 1.2, staff_move: 0.6, edit_place: 0.6, lower_price: 1.5,
    price_change: 0.12, auto_renew: 0.8, card_trouble: 1.0, card_fine: 2.0, card_asks: 0.8, hold_lapses: 1.5, dispute: 0.5, dispute_moves: 1.2, record_refund: 1.5, decide: 3,
    unpaid_buttons: 0.6, left_over: 0.4, refund_again: 0.8, switch_off: 0.06, switch_on: 0.08, close_student: 0.05, take_back: 1.0, report_back: 0.3,
    hold_payout: 0.15, change_fee: 0.01, twice: 5, extend_credit: 0.3, bank_moves: 0.1
  }.freeze

  # How long after a payment its bank can still ask about it.
  DISPUTED_FOR = ENV.fetch("DISPUTED_FOR", 60).to_i.days

  # A storm: the same people, with what goes wrong far more often.
  STORM = ENV["STORM"].to_f
  # Not cancelling: with 4 times as much of it hardly a lesson was taught, and none was charged.
  STORMY = %i[move propose staff_length staff_move edit_place lower_price lapse_soon hold_lapses card_trouble card_fine card_asks approve new_card dispute dispute_moves record_refund decide disagree coach_disagree
              student_weather coach_weather no_show student_no_show waive twice refund_again unpaid_buttons pay_owed take_back confirmed_by_credit package_with_code buy_package class_weather class_rain class_no_show leave_class join_class join_line auto_renew make_class report_back].freeze
  DAY = (STORM > 0 ? A_DAY.merge(new_code: 1, lapse_soon: 2, confirmed_by_credit: 1, package_with_code: 1).to_h { |k, v| [ k, STORMY.include?(k) ? v * STORM : %i[book book_weekly lesson_link book_confirmed].include?(k) ? v * 4 : %i[cancel cancel_late coach_cancel].include?(k) ? v * 0.5 : v ] } : A_DAY.merge(new_code: 0.7, lapse_soon: 0.6, confirmed_by_credit: 0.8, package_with_code: 0.6)).merge(ENV["EARLY"] ? { early: 40, early_pay: 40, card_asks: 12, join_class: 14, approve: 3, pay_owed: 1, left_over: 0.1 } : {}).merge(ENV["SILENT"] ? { owed_twice: 25, card_trouble: 14, pay_owed: 1 } : {}).merge(ENV["RAIN"] ? { three_in_a_day: 14, cloudburst: 60, student_weather: 25, coach_weather: 25, card_trouble: 14, lapse_soon: 14, pay_owed: 1.5, unpaid_buttons: 1.5, class_rain: 50, class_no_show: 40, class_disagree: 40, decide: 9, join_class: 60, lower_price: 12, dispute: 6, dispute_moves: 12, record_refund: 8 } : {}).merge(ENV["JOBS_OFF"] ? { make_class: 24, join_class: 40, leave_class: 12, card_stops: 16 } : {}).merge(ENV["CLASSES"] ? { make_class: 30, join_class: 70, class_no_show: 90, class_disagree: 60, decide: 25, dispute: ENV["REFUND_FAILS"] ? 10 : 3, dispute_moves: 6 } : {}).merge(ENV["LINKS"] ? { two_links: 25 } : {}).merge(ENV["CLOSERS"] ? { close_student: 2 } : {}).merge(ENV["YEAR2"] ? { swap_payer: 3, price_change: 1.5, new_code: 1.5, change_fee: 0 } : {}).merge(ENV["REFUND_LATE"] ? { dispute: 14, dispute_moves: 10, settle_refund: 12, decide: 12, disagree: 10, refund_again: 0.3, left_over: 0.1 } : {}).freeze

  def do_lapse_soon
    p = someone(CardPayment.where(status: "held").where(lesson_id: Lesson.where(status: "confirmed", starts_at: now..(now + 26.hours)).select(:id)).order(:created_at, :id)) or return
    return unless @bank.status(p.intent_id) == "REQUIRES_CAPTURE"
    @bank.lapse(p.intent_id)
    c = customer(@by_id[p.payer_id])
    @bank.declines[c] = "insufficient_funds" if chance(0.6)
    note("the hold of #{p.lesson_id} lapses a day before#{' and the card is declined' if @bank.declines[c]}")
  end

  def do_confirmed_by_credit
    b = someone(CreditBatch.where(expires_on: (now + 10.days)..).order(:created_at, :id)) or return
    s, coach = @by_id[b.payer_id], @coach_by_id[b.coach_profile_id]
    return if s.nil? || @gone[s.id] || @gone[coach.user_id]
    p = new_lesson_params(coach, s) or return
    p = p.merge(duration_minutes: 30) if p.key?(:duration_minutes) && chance(0.5)
    call(:post, coach_user(coach), "coach/lessons", p)
  end

  def do_package_with_code
    s = pick(live_students)
    coach = favourite_coach(s)
    return if @gone[coach.user_id]
    add_card(s) unless card?(s)
    pack = pick(Package.where(coach_profile: coach).order(:created_at, :id).to_a) or return
    code = call(:post, s, "student/coaches/#{coach.slug}/packages/#{pack.id}/pick")["code"] or return
    promo = pick(PromoCode.where(coach_profile: coach, packages: true).order(created_at: :desc, id: :asc).limit(3).to_a)
    call(:post, s, "student/package_links/#{code}/buy", { auto_renew: chance(0.5), promo_code: promo&.code }.compact)
  end

  def acts_this_tick(share)
    DAY.each do |name, n|
      expected = n * share * @scale
      times = expected.floor + (chance(expected % 1) ? 1 : 0)
      times.times { try(name) }
    end
    answer_what_waits(share)
  end

  def try(name)
    before = @counts.values.sum
    Thread.current[:db_hit] = false
    @doing = name
    send("do_#{name}")
    drain
    @tries[name] += 1 if @counts.values.sum > before
  rescue Payments::Unavailable => e
    note "#{name}: unavailable"
    drain
  rescue NoMethodError, ArgumentError, ActiveRecord::ActiveRecordError, RuntimeError, KeyError => e
    return note("#{name}: the database failed") if defined?(DbFault) && DbFault.mine?(e)
    wrong!("doing #{name} broke: #{e.class} #{e.message[0, 200]} #{e.backtrace.first(3)}")
  end

  def now = Time.current
  def live_students = @students.reject { @gone[_1.id] }
  # Can be nobody: each of them removed, closed or switched off on the same day.
  def live_coaches = @coaches.reject { @gone[_1.user_id] }
  def lessons = Lesson.order(:created_at, :id)
  def booked = lessons.where(status: "confirmed").where("starts_at > ?", now)
  def iso(time) = time.in_time_zone.iso8601
  def someone(rel) = (n = rel.count).zero? ? nil : rel.offset(@r.rand(n)).first
  def payer_of(l) = @by_id[l.payer_id]
  def coach_user(c) = @by_id[c.user_id]
  def coach_of(l) = @coach_by_id[l.coach_profile_id]

  # A time the coach isn't booked at, on the hour or half hour.
  def free_time(coach, minutes, from: 2.hours, days: STORM > 0 ? 10 : 20)
    8.times do
      day = (now + from).to_date + @r.rand(days)
      at = day.in_time_zone + (7 * 60 + 30 * @r.rand(28)).minutes
      # At the edges: lessons that end at midnight, run past it, or start on it; often on the last days of a month.
      if ENV["EDGE"] && chance(0.6)
        last = [ day.end_of_month, day.end_of_month + 1, day ].select { |x| x <= day + days }
        day = pick(last)
        at = day.in_time_zone + pick([ 0, 30, 60, 21 * 60, 22 * 60, 22 * 60 + 30, 23 * 60, 23 * 60 + 30 ]).minutes
      end
      next if at < now + from
      ends = at + minutes.minutes
      next if Lesson.where(coach_profile: coach, status: %w[confirmed waiting_for_coach waiting_for_student]).where("starts_at < ? AND ends_at > ?", ends, at).exists?
      next if GroupClass.where(coach_profile: coach, status: "open").where("starts_at < ? AND ends_at > ?", ends, at).exists?
      return at
    end
    nil
  end

  def favourite_coach(s) = @coach_by_id.values[(s.email[/\d+/].to_i + (chance(0.8) ? 0 : @r.rand(10))) % @coaches.size]

  def card?(s) = PaymentCard.active.exists?(user: s)

  def add_card(s)
    a = call(:post, s, "student/card/setup")
    return unless a.ok? && a.body["session"] # none when a card whose answer was lost turns up
    intent = a.body["session"]["intent_id"]
    @bank.quietly { @bank.complete_setup(intent, issuer_country: "SG") }
    if chance(0.7) then fine(s) end
    call(:post, s, "student/card", { intent_id: intent, shown_cents: owed_shown(s) })
  end

  def owed_shown(s) = UnpaidCharge.owing.for_card.where(payer: s).sum(:amount_cents).then { _1.zero? ? nil : _1 }
  def fine(s) = (c = User.where(id: s.id).pick(:airwallex_customer_id)) && [ @bank.declines, @bank.asks ].each { |h| h.delete(c) }

  PLACES_ = %w[ChIJkallang01 ChIJfarrer02 ChIJkallang03].freeze
  def place_params(coach)
    id = pick(PLACES_)
    name = Places::Fake::PLACES[id][0]
    cents = coach.surcharge_tiers.present? ? { "ChIJkallang01" => 3000, "ChIJfarrer02" => 4000, "ChIJkallang03" => 0 }[id] : 0
    { place_ticket: Places::Ticket.for(Places::Suggestion.new(google_place_id: id, name: name, address: nil)), place_charge_cents: cents }
  end

  def coach_place
    p = pick(@places)
    { place_id: p.id, location_name: p.address.split(",").first }
  end

  def some_code(coach)
    return if chance(0.65)
    # A login uses a code once, so there are always new ones.
    pick(PromoCode.where(coach_profile_id: chance(0.5) ? coach.id : nil).order(created_at: :desc, id: :asc).limit(4).to_a)&.code
  end

  def do_new_code
    coach = chance(0.6) ? pick(live_coaches) : nil
    n = PromoCode.count
    PromoCode.create!(coach_profile: coach, created_by: (@staff unless coach), code: "CODE#{n}Z", packages: !coach.nil? && chance(0.6), weekly_weeks: pick([ 1, 2, 4, nil ]),
                      **(chance(0.5) ? { percent_off: pick([ 5, 10, 33, 50, 75, 99, 100 ]) } : { amount_off_cents: 100 * pick([ 5, 20, 49, 59, 79, 80, 99, 200 ]) }))
  end

  def book_params(s, coach, repeat: false)
    minutes = pick([ 60, 60, 60, 90, 120, 30 ])
    at = free_time(coach, minutes, from: chance(0.2) ? 1.hour : 20.hours) or return
    sport = coach.coach_sports.order(:hourly_rate_cents).to_a
    times = [ at ]
    times << (free_time(coach, minutes) || at) if !repeat && chance(0.15)
    { times: times.uniq.map { iso(_1) }, length: minutes, repeat: repeat, sport_id: pick(sport).sport_id, learner_id: (learner(s).id if s.roles.include?("parent")), court_booker: "coach",
      promo_code: some_code(coach), **(chance(0.75) ? place_params(coach) : {}) }.compact
  end

  def do_book(repeat: false)
    s = pick(live_students) or return
    add_card(s) unless card?(s)
    coach = favourite_coach(s)
    p = book_params(s, coach, repeat: repeat) or return
    call(:post, s, "student/coaches/#{coach.slug}/booking", p)
  end
  def do_book_weekly = do_book(repeat: true)

  def new_lesson_params(coach, s, repeats: chance(0.15), from: 26.hours)
    minutes = pick([ 60, 60, 90, 120 ])
    at = free_time(coach, minutes, from: from) or return
    { student: { learner_id: learner(s).id, payer_id: s.id }, starts_at: iso(at), duration_minutes: minutes, repeats: repeats, sport_id: pick(coach.coach_sports.order(:hourly_rate_cents).to_a).sport_id,
      place_chosen_by: "coach", **coach_place, court_booker: "coach", **(chance(0.3) ? { hourly_rate_cents: 100 * (50 + @r.rand(60)) } : {}) }
  end

  def pair
    link = someone(CoachStudent.order(:created_at, :id)) or return
    s, c = @by_id[link.payer_id], @coach_by_id[link.coach_profile_id]
    [ s, c ] if s && c && !@gone[s.id] && !@gone[c.user_id]
  end

  def do_lesson_link
    s, coach = pair
    return unless s && (p = new_lesson_params(coach, s))
    a = call(:post, coach_user(coach), "coach/lesson_links", p)
    return unless a.ok? && chance(0.85)
    drain
    code = LessonLink.order(:created_at, :id).last&.display_code
    add_card(s) unless card?(s)
    b = call(:post, s, "student/lesson_links/#{code}/accept", { learner_name: nil })
  end

  def do_book_confirmed
    s, coach = pair
    return unless s && (p = new_lesson_params(coach, s))
    call(:post, coach_user(coach), "coach/lessons", p)
  end

  def do_buy_package
    s = pick(live_students)
    coach = favourite_coach(s)
    return if @gone[coach.user_id]
    pack = pick(Package.where(coach_profile: coach).order(:created_at, :id).to_a)
    a = call(:post, s, "student/coaches/#{coach.slug}/packages/#{pack.id}/pick")
    return unless a.ok?
    add_card(s) unless card?(s)
    buy(s, a["code"], auto_renew: chance(0.6), promo_code: (some_code(coach) if chance(0.4)))
  end

  # Two open links for one package: pressed on one while Airwallex's answers get lost, then on the other. One payment, unless
  # the first press was answered with the package (#1390).
  def do_two_links
    s = pick(live_students)
    coach = favourite_coach(s)
    return if @gone[coach.user_id] || !card?(s)
    pack = pick(Package.where(coach_profile: coach).order(:created_at, :id).to_a) or return
    links = Array.new(2) { PackageLink.create!(coach_profile: coach, package: pack, payer: s) }.shuffle(random: @r)
    had = PackagePurchase.where(payer: s).ids
    usual, @bank.fault_rate = @bank.fault_rate, 0.35
    first = begin buy_link(s, links[0], coach) ensure @bank.fault_rate = usual end
    deliver_messages if chance(0.4)
    pack.reload.update!(price_cents: pack.price_cents + 1000) if chance(0.15)
    second = buy_link(s, links[1], coach)
    taken = PackagePurchase.where(payer: s, package: pack, renewed_from_id: nil).where.not(id: had).to_a.select { |q| q.intent_id && @bank.book[q.intent_id].taken.positive? }
    @counts[[ "two links #{first ? 'answered' : 'refused'} then #{second ? 'answered' : 'refused'}", "#{taken.size} taken" ]] += 1
    wrong!("two links for one package: #{s.name} was refused and paid #{taken.size} times (#{taken.map { "#{_1.id} #{_1.status} #{_1.charged_cents}" }.join(', ')})") if !first && taken.size > 1
  end

  def buy_link(s, link, coach)
    call(:post, s, "student/package_links/#{link.display_code}/buy", { auto_renew: chance(0.3), promo_code: (some_code(coach) if chance(0.2)) }.compact, note: "LINKS").ok?
  end

  def buy(s, code, **o)
    a = call(:post, s, "student/package_links/#{code}/buy", o.compact)
    return unless a.code == "card_needs_approval" || (a.code == "package_card_declined" && chance(0.5))
    b = call(:post, s, "student/package_links/#{code}/setup", o.compact)
    return unless b.ok? && b["session"] && chance(0.85)
    @bank.approve(b["session"]["intent_id"], at_once: chance(ENV["SILENT"] ? 0.6 : 0.15))
    if ENV["SILENT"] && chance(0.5) # planted: nobody hears of it, and they press again
      b = call(:post, s, "student/package_links/#{code}/setup", o.compact, note: "AGAIN")
      return unless b.ok? && b["session"]
      @bank.approve(b["session"]["intent_id"], at_once: chance(0.6))
    end
    deliver_messages if chance(0.3)
    call(:post, s, "student/package_links/#{code}/pay", o.compact.merge(intent_id: b["session"]["intent_id"])) unless chance(0.1)
  end

  # --- lessons that change ----------------------------------------------------------------------------

  def free_until(l) = [ l.free_cancel_until, l.starts_at - l.cancellation_window_hours.hours ].compact.max

  def student_cancels(l, scope: "this_lesson")
    s = payer_of(l) or return
    sheet = call(:get, s, "student/lessons/#{l.id}/cancel", { scope: scope })
    affected = scope == "this_lesson" ? [ l ] : Lesson.where(recurring_series: l.recurring_series, status: "confirmed").where("starts_at > ? AND starts_at >= ?", now, l.starts_at).to_a
    late = affected.to_h { [ _1.id, now > free_until(_1) ] }
    a = call(:post, s, "student/lessons/#{l.id}/cancel", { scope: scope, shown_cost: sheet["shown_cost"] }.compact)
    late.each { |id, v| @facts[:late][id] = v } if a.ok?
  end

  def do_cancel = (l = someone(booked)) && student_cancels(l)
  def do_cancel_late = (l = someone(booked.where("starts_at < ?", now + 24.hours))) && student_cancels(l)
  def do_end_series = (l = someone(booked.where.not(recurring_series_id: nil))) && (chance(0.5) ? student_cancels(l, scope: "all_later") : coach_cancels(l, "student_asked", scope: "all_later"))

  def coach_cancels(l, reason, scope: "this_lesson")
    affected = scope == "this_lesson" ? [ l ] : Lesson.where(recurring_series: l.recurring_series, status: "confirmed").where("starts_at > ? AND starts_at >= ?", now, l.starts_at).to_a
    late = affected.to_h { [ _1.id, reason == "weather" || (reason == "student_asked" && now > free_until(_1)) ] }
    a = call(:post, coach_user(coach_of(l)), "coach/lessons/#{l.id}/cancellation", { reason: reason, scope: scope })
    late.each { |id, v| @facts[:late][id] = v } if a.ok?
  end

  def do_coach_cancel
    if chance(0.4)
      l = someone(booked.where("starts_at < ?", now + 2.hours)) and coach_cancels(l, "weather")
    else
      l = someone(booked) and coach_cancels(l, pick(%w[student_asked other]))
    end
  end

  def do_move
    l = someone(booked) or return
    at = free_time(coach_of(l), l.duration_minutes, days: 35) or return
    later = l.recurring_series_id && chance(0.3)
    at = l.starts_at + pick([ 1, 2, -1, 24, 25 ]).hours if later
    call(:post, payer_of(l), "student/lessons/#{l.id}/move", { times: [ iso(at) ], scope: later ? "all_later" : "this_lesson" })
  end

  def do_propose
    l = someone(booked) or return
    at = free_time(coach_of(l), l.duration_minutes, days: 35) or return
    later = l.recurring_series_id && chance(0.3)
    at = l.starts_at + pick([ 1, 2, -1, 24 ]).hours if later
    call(:post, coach_user(coach_of(l)), "coach/lessons/#{l.id}/reschedule_requests", { starts_at: iso(at), scope: later ? "all_later" : "this_lesson" })
  end

  def do_take_back
    l = someone(lessons.where(status: "waiting_for_coach")) and call(:post, payer_of(l), "student/lessons/#{l.id}/take_back")
  end

  def running = lessons.where(status: "confirmed").where("starts_at <= ? AND ends_at > ?", now, now)
  def recent(hours = 40) = lessons.where(status: "completed").where("ends_at > ?", now - hours.hours)

  def stop_time(l)
    n = ((now - l.starts_at) / 300).floor
    l.starts_at + (5 * @r.rand(n + 1)).minutes
  end

  def do_student_weather
    if chance(0.6) && (l = someone(running))
      call(:post, payer_of(l), "student/lessons/#{l.id}/weather", { stopped_at: iso(stop_time(l)) })
    elsif (l = someone(booked.where("starts_at < ?", now + 80.minutes)))
      call(:post, payer_of(l), "student/lessons/#{l.id}/weather", {})
    end
  end

  def do_coach_weather
    l = someone(running) || someone(recent(1)) or return
    n = (([ now, l.ends_at ].min - l.starts_at) / 300).floor
    at = l.starts_at + (5 * @r.rand([ n, 1 ].max)).minutes
    call(:post, coach_user(coach_of(l)), "coach/lessons/#{l.id}/weather_report", { stopped_at: iso(at) })
  end

  # Three lessons of one student with one coach, an hour or less apart, some hours from now or tomorrow.
  def do_three_in_a_day
    s, coach = pair
    return unless s
    add_card(s) unless card?(s)
    first = free_time(coach, 60, from: 3.hours, days: 2) or return
    [ 0, 60 + pick([ 0, 30, 60 ]), 180 + pick([ 0, 30 ]) ].each do |after|
      call(:post, s, "student/coaches/#{coach.slug}/booking", { times: [ iso(first + after.minutes) ], length: 60, repeat: false, sport_id: coach.coach_sports.order(:hourly_rate_cents).first.sport_id,
                                                               learner_id: (learner(s).id if s.roles.include?("parent")), court_booker: "coach" }.compact)
      drain
      asked = Lesson.find_by(payer_id: s.id, coach_profile_id: coach.id, starts_at: first + after.minutes, status: "waiting_for_coach") or next
      call(:post, coach_user(coach), "coach/bookings/#{asked.id}/accept")
      drain
    end
  end

  # Rain while a lesson is on: it and the same student's next ones, in any order, are stopped, called off or reported.
  def do_cloudburst
    on = someone(running) or return
    coach = coach_user(coach_of(on))
    Lesson.where(payer_id: on.payer_id, coach_profile_id: on.coach_profile_id, status: "confirmed").where("ends_at > ? AND starts_at < ?", now, now + 2.hours).order(:starts_at, :id).to_a.shuffle(random: @r).each do |l|
      next if chance(0.2)
      theirs = chance(0.5)
      if l.starts_at > now then theirs ? call(:post, payer_of(l), "student/lessons/#{l.id}/weather", {}) : coach_cancels(l, "weather")
      elsif theirs then call(:post, payer_of(l), "student/lessons/#{l.id}/weather", { stopped_at: iso(stop_time(l)) })
      else call(:post, coach, "coach/lessons/#{l.id}/weather_report", { stopped_at: iso(stop_time(l)) })
      end
      drain
      call(:post, coach, "coach/lessons/#{l.id}/weather_report/agree") if theirs && chance(0.7)
      drain
    end
  end

  def do_no_show = (l = someone(running)) && call(:post, payer_of(l), "student/lessons/#{l.id}/no_show")
  def do_report_back = (r = someone(NoShowReport.where(status: "waiting").where.not(lesson_id: nil).order(:created_at, :id))) && call(:post, payer_of(r.lesson), "student/lessons/#{r.lesson_id}/no_show/take_back")
  def do_student_no_show = (l = someone(running)) && call(:post, coach_user(coach_of(l)), "coach/lessons/#{l.id}/student_no_show")

  def do_waive
    l = chance(0.5) ? someone(lessons.where(status: "cancelled").joins(:cancellation).where(cancellations: { inside_window: true }).where("lessons.ends_at > ?", now - 14.days)) : someone(recent(24 * 13))
    l or return
    call(:post, coach_user(coach_of(l)), "coach/lessons/#{l.id}/waiver", { minutes: 5 * (1 + @r.rand(l.duration_minutes / 5)) })
  end

  def do_disagree
    l = chance(0.75) ? someone(recent(46)) : someone(lessons.where(status: "cancelled").where.not(payer_id: nil).where("ends_at > ?", now - 40.hours).joins(:cancellation).where(cancellations: { reason: %w[weather coach] })) or return
    call(:post, payer_of(l), "student/lessons/#{l.id}/disagreement", { text: "It wasn't a full lesson." })
  end

  def do_coach_disagree
    l = someone(lessons.where(status: "cancelled").where("ends_at > ?", now - 40.hours).joins(:cancellation).where(cancellations: { reason: "coach_no_show" })) || someone(recent(46)) or return
    call(:post, coach_user(coach_of(l)), "coach/lessons/#{l.id}/disagreement", { text: "I was there." })
  end

  # About one place in a class, once the report that the coach didn't come is answered (#937). HiCoach refuses it when the
  # report was agreed to and the student sends it.
  def do_class_disagree
    p = someone(GroupClassPlace.confirmed.joins(:group_class, :no_show_report).where.missing(:disagreement).where(no_show_reports: { status: %w[accepted declined] })
                               .where("group_classes.ends_at > ?", now - 47.hours).order("group_class_places.created_at", :id)) or return
    if chance(0.5) then call(:post, coach_user(coach_of(p.group_class)), "coach/group_classes/#{p.group_class_id}/disagreements/#{p.id}", { text: "I was there." })
    else call(:post, @by_id[p.payer_id], "student/group_classes/#{p.group_class_id}/disagreements/#{p.id}", { text: "It wasn't a full class." })
    end
  end

  def do_decide
    d = someone(Disagreement.undecided.order(:created_at, :id)) or return
    about = d.subject
    p = about.card_payments.find_by(status: "charged")
    return refund_by_hand(d, p) if p && chance(0.25) && !@facts[:by_hand].key?(about.id)
    return if p && @bank.unrecorded.any? { |_, r| r[:intent_id] == p.intent_id } # staff record an enquiry's refund first
    # The clock stands still here. What a class didn't cost goes back before staff can decide, never in the same moment (CardRefund#over_class_cost?).
    return if d.group_class_place_id && p&.card_refunds&.any? { _1.created_at >= now }
    back = by_hand_cents(about.id)
    choices = @bank.quietly { Disagreements::Decide.choices(d, now: now, back: Disagreements::GiveBack.for(about, now: now, by_hand_cents: back)) }.map(&:last)
    c = pick(choices)
    c = "charged" if choices.include?("charged") && chance(0.7)
    @facts[:nobody_books][d.id] = true if @gone[about.coach_profile.user_id]
    pays = pick(%w[coach hicoach]) if back.positive?
    said = Disagreements::ChargeAfterAll.for(about, now: now).send(:as_charged).credit_minutes if c == "charged" && about.is_a?(Lesson) && about.payer_id
    done = staff("decide #{c[/\A[a-z]+/]}") do
      Disagreements::Decide.new(d, choice: c, decision: "Looked into it.", by: @staff, now: now, by_hand_cents: back, by_hand_paid_by: pays).call
      @facts[:by_hand][about.id].merge!(pays: pays, at: now) if pays
      true
    end
    # What staff read before they press is what happens. While the hold is still there, decided within minutes of the report, the
    # next run takes the credit.
    if said && done
      (@facts[:charged_after_all] ||= []) << said
      has = CreditUse.where(lesson_id: about.id, status: %w[reserved used]).sum(:minutes)
      wrong!("#{name_of(about)}: \"Charge it after all\" reckoned with #{said} min of credit, and the lesson has #{has}") if has != said && about.card_payments.reload.none?(&:held?)
    end
    note("disagreement on #{about.id}#{' (class place)' if d.group_class_place_id}: #{c}")
  end

  # Somebody gives money back in Airwallex's web app because of the report, before staff decide it in HiCoach (M177).
  def refund_by_hand(d, p)
    left = @bank.book[p.intent_id].taken - @bank.refunded(p.intent_id)
    return if left < 2 || p.card_refunds.any?
    cents = chance(0.4) ? left : (left * 0.5).round
    known = @bank.refunds.keys
    @bank.web_refund(p.intent_id, cents)
    id = (@bank.refunds.keys - known).sole
    @bank.by_hand << id
    @facts[:by_hand][d.subject.id] = { id: id, intent: p.intent_id }
    note("#{cents} of #{p.intent_id} is refunded by hand at Airwallex, for the report about #{d.subject.id}")
  end
  def by_hand_cents(id) = @bank.web_refunds[@facts[:by_hand].dig(id, :id)]&.fetch(:amount_cents).to_i

  # --- cards ------------------------------------------------------------------------------------------

  def do_new_card = add_card(pick(live_students))
  def do_pay_owed = (u = someone(UnpaidCharge.owing.for_card.order(:created_at, :id))) && (s = @by_id[u.payer_id]) && (fine(s) if chance(0.5); chance(0.5) ? add_card(s) : call(:post, s, "student/card/pay", { shown_cents: owed_shown(s) }))
  def customer(s) = User.where(id: s.id).pick(:airwallex_customer_id)
  def do_card_trouble = (s = pick(live_students)) && (c = customer(s)) && (@bank.declines[c] = "insufficient_funds"; note("#{s.name}'s card is declined from now on"))
  # Airwallex says that a saved card can't be charged any more. With no card, the lessons it was to pay for are cancelled.
  def do_card_stops
    s = pick(live_students) or return
    card = PaymentCard.active.find_by(user_id: s.id) or return
    @bank.stop_card(card.consent_id)
    note("#{s.name}'s card can't be charged any more")
  end

  def do_card_asks = (s = pick(live_students)) && (c = customer(s)) && (@bank.asks[c] = true; note("#{s.name}'s bank asks"))
  # Planted (EARLY): the bank takes a class place's money before the class, HiCoach hears of it, and can't deal with that place
  # until the class is over. Then something is owed although the money is taken. In half of them staff settle the money first.
  # Half of the places have no such trouble: their money waits for the class to end, and pays for it (M141).
  PLANTED = {}
  module LeftAlone
    def call(...)
      return super unless (ends = PLANTED[(@place || @lesson)&.id]) && Time.current < ends
      raise Payments::Unavailable, "planted (sim)" if is_a?(Payments::ClassHold)
    end
  end

  def do_early
    unless @left_alone
      [ Payments::ClassHold, GroupClasses::PlaceLost ].each { _1.prepend(LeftAlone) }
      @left_alone = true
    end
    p = someone(CardPayment.where(status: "needs_action").for_classes.joins(group_class_place: :group_class)
                           .where(group_class_places: { status: "confirmed" }, group_classes: { status: "open", starts_at: now + 1.hour.. }).order(:created_at, :id)) or return
    s = @by_id[p.payer_id] or return
    a = call(:post, s, "student/payments/class_places/#{p.group_class_place_id}/setup", note: "EARLY")
    return unless a.ok? && a["session"]
    PLANTED[p.group_class_place_id] = p.group_class_place.group_class.ends_at if chance(0.5)
    @bank.approve(a["session"]["intent_id"], at_once: true)
    call(:post, s, "student/payments/class_places/#{p.group_class_place_id}", { intent_id: a["session"]["intent_id"] }, note: "EARLY TAKEN")
  end

  def do_early_pay
    u = someone(UnpaidCharge.owing.where(group_class_place_id: PLANTED.keys).order(:created_at, :id)) or return
    s = @by_id[u.payer_id] or return
    left = LeftOverPayment.open.joins(:card_payment).where(card_payments: { group_class_place_id: u.group_class_place_id }).first
    left.update!(settled_at: now, settled_by: @staff) if left && (settled = chance(0.5))
    fine(s); add_card(s) unless card?(s)
    if chance(0.6) then call(:post, s, "student/card/pay", { shown_cents: owed_shown(s) }, note: "EARLY PAY settled=#{settled}")
    else r = staff("early, paid to HiCoach") { Payments::Unpaid.mark_paid(u, to: "hicoach", by: @staff, now: now); true }
    end
    left &&= LeftOverPayment.find_by(id: left.id) # gone when all of it paid for the class
    note("EARLY owed #{u.amount_cents} settled=#{settled.inspect} staff=#{r.inspect} paid=#{u.reload.paid?} left=#{left&.amount_cents} open=#{left && !left.settled?}")
  end

  # Planted (SILENT): what is owed is approved, the bank takes it, nobody hears, and they press again.
  def do_owed_twice
    u = someone(UnpaidCharge.owing.for_card.order(:created_at, :id)) or return
    s = @by_id[u.payer_id] or return
    path = u.lesson_id ? "lessons/#{u.lesson_id}" : "class_places/#{u.group_class_place_id}"
    return unless u.lesson_id || u.group_class_place_id
    fine(s); add_card(s) unless card?(s)
    a = call(:post, s, "student/payments/#{path}/setup", note: "OWED")
    return unless a.ok? && a["session"]
    @bank.approve(a["session"]["intent_id"], at_once: true)
    @bank.messages.clear
    b = call(:post, s, "student/payments/#{path}/setup", note: "OWED AGAIN")
    return unless b.ok? && b["session"]
    @bank.approve(b["session"]["intent_id"], at_once: true)
    call(:post, s, "student/payments/#{path}", { intent_id: b["session"]["intent_id"] })
  end

  def do_card_fine = (s = pick(live_students)) && (fine(s); note("#{s.name}'s card is fine"))

  def do_approve
    p = someone(CardPayment.where(status: "needs_action").order(:created_at, :id))
    p ||= someone(UnpaidCharge.owing.for_card.where(reason: "needs_approval").order(:created_at, :id)) or return
    s = @by_id[p.payer_id] or return
    path = p.lesson_id ? "lessons/#{p.lesson_id}" : "class_places/#{p.group_class_place_id}"
    a = call(:post, s, "student/payments/#{path}/setup")
    return unless a.ok? && chance(0.9)
    intent = a["session"]["intent_id"]
    @approving << [ now + (chance(0.7) ? 0 : @r.rand(600)).minutes, s, path, intent ]
  end

  def finish_approvals
    due, rest = @approving.partition { _1[0] <= now }
    @approving = rest
    due.each do |_, s, path, intent|
      next if @bank.status(intent) == "CANCELLED"
      @bank.approve(intent, at_once: chance(ENV["SILENT"] ? 0.5 : path.start_with?("lessons") ? 0.12 : 0.02))
      deliver_messages if chance(0.3)
      call(:post, s, "student/payments/#{path}", { intent_id: intent }) unless (silent = chance(ENV["SILENT"] ? 0.5 : 0.1))
      if silent && ENV["SILENT"] && chance(0.7) # planted: nobody hears of it, and they press again
        a = call(:post, s, "student/payments/#{path}/setup", note: "AGAIN")
        if a.ok? && a["session"]
          @bank.approve(a["session"]["intent_id"], at_once: chance(0.5))
          call(:post, s, "student/payments/#{path}", { intent_id: a["session"]["intent_id"] })
        end
      end
      drain
    end
  end

  def do_hold_lapses = (p = someone(CardPayment.where(status: "held").order(:created_at, :id))) && @bank.status(p.intent_id) == "REQUIRES_CAPTURE" && (@bank.lapse(p.intent_id); note("a hold of #{p.lesson_id || p.group_class_place_id} lapses"))

  # --- classes ----------------------------------------------------------------------------------------

  def do_make_class
    coach = pick(live_coaches) or return
    minutes = pick([ 60, 90 ])
    at = free_time(coach, minutes, from: 3.days, days: 10) or return
    min = 1 + @r.rand(3)
    cap = min + 1 + @r.rand(3)
    call(:post, coach_user(coach), "coach/group_classes", { sport_id: @tennis.id, starts_at: iso(at), duration_minutes: minutes, repeats: chance(0.4), **coach_place, capacity: cap, min_students: min, listed: true,
      rates: (min..cap).map { |n| { students: n, hourly_rate_cents: 100 * (90 - n * 9) + n * 7 } } })
  end

  def open_classes = GroupClass.where(status: "open").where("starts_at > ?", now).order(:starts_at, :id)
  def group_params(s) = s.roles.include?("parent") ? { child_names: [ learner(s).name ], child_birth_years: [ learner(s).birth_year ] } : { myself: true }

  def do_join_class
    c = someone(open_classes) or return
    s = pick(live_students)
    add_card(s) unless card?(s)
    series = c.group_class_series_id && chance(0.3)
    call(:post, s, "student/group_classes/#{c.shared_code}/join", group_params(s).merge(series ? { one_week: [ learner(s).id ] } : {}), note: "class #{c.id}")
  end

  def do_join_line
    c = open_classes.limit(40).to_a.select { |g| g.places.confirmed.count >= g.capacity }.then { pick(_1) } or return
    s = pick(live_students)
    add_card(s) unless card?(s)
    call(:post, s, "student/group_classes/#{c.shared_code}/wait", group_params(s).merge(way: pick(%w[automatic tell_me])))
  end

  def do_leave_class
    p = someone(GroupClassPlace.confirmed.joins(:group_class).where(group_classes: { status: "open" }).where("group_classes.starts_at > ?", now).order("group_class_places.created_at", :id)) or return
    s = @by_id[p.payer_id]
    call(:post, s, "student/group_classes/#{p.group_class_id}/leave", { learner_id: p.learner_id, scope: chance(0.8) ? "this_class" : "every_week" })
  end

  def do_class_weather
    c = GroupClass.where(status: "open").where("starts_at <= ? AND ends_at > ?", now, now).order(:id).to_a.select { _1.places.confirmed.any? }.then { pick(_1) } or return
    at = stop_time(c)
    @facts[:class_rain][c.id] = at if call(:post, coach_user(coach_of(c)), "coach/group_classes/#{c.id}/weather_report", { stopped_at: iso(at) }).ok?
  end

  # One student in a class reports the rain (M130), a while before it or during it. The coach's yes is for everybody.
  def do_class_rain
    p = someone(GroupClassPlace.confirmed.joins(:group_class).where(group_classes: { status: "open", starts_at: ..now + 90.minutes, ends_at: now + 1.minute.. }).order("group_class_places.created_at", :id)) or return
    c = p.group_class
    call(:post, @by_id[p.payer_id], "student/group_classes/#{c.id}/weather", { learner_id: p.learner_id, stopped_at: (iso(stop_time(c)) if c.starts_at <= now) }.compact)
  end

  # Whether a class was held whose check never ran, because the jobs were off (M164).
  def say_held
    GroupClasses::WasHeld.to_ask(now).each do |c|
      next unless chance(0.2)
      staff("asks whether a class was held") { GroupClasses::WasHeld.answer(c, held: chance(0.5), by: @staff, now: now) }
    end
  end

  def answer_class_rain
    StudentWeatherReport.answerable.where.not(group_class_place_id: nil).order(:created_at, :id).to_a.each do |r|
      place = r.group_class_place
      c = place.group_class
      if now > r.answer_by
        next unless r.stopped_at.nil? && chance(0.4)
        staff("asks the coach about the rain") { Weather::AskTheCoach.answer(place, rained: chance(0.5), by: @staff, now: now) }
      elsif chance(0.3) && !@gone[coach_of(c).user_id]
        call(:post, coach_user(coach_of(c)), "coach/group_classes/#{c.id}/student_weather/#{place.id}/#{chance(0.6) ? 'agree' : 'decline'}")
      end
      drain
    end
  end
  def do_class_cancel = (c = someone(open_classes)) && call(:post, coach_user(coach_of(c)), "coach/group_classes/#{c.id}/cancel", { scope: chance(0.8) ? "this_class" : "every_week", reason: chance(0.5) && c.starts_at < now + 2.hours ? "weather" : "other" })
  def do_class_no_show
    p = someone(GroupClassPlace.confirmed.joins(:group_class).where(group_classes: { status: "open" }).where("group_classes.starts_at <= ? AND group_classes.ends_at > ?", now, now).order("group_class_places.created_at", :id)) or return
    call(:post, @by_id[p.payer_id], "student/group_classes/#{p.group_class_id}/no_show", { learner_id: p.learner_id })
  end

  # --- holidays, weeks, prices --------------------------------------------------------------------------

  # A weekly lesson of the days to come that credit past its last day pays for.
  def on_expired_credit
    Lesson.where(status: "confirmed", starts_at: (now + 26.hours)..).where.not(recurring_series_id: nil).joins(credit_uses: :credit_batch)
          .where(credit_uses: { status: "reserved" }).where("credit_batches.expires_on < ?", now.to_date).order(:starts_at, :id).distinct.to_a
  end

  def do_coach_holiday
    if ENV["BACK"] && (l = pick(on_expired_credit))
      d = l.starts_at.in_time_zone.to_date
      a = call(:post, coach_user(coach_of(l)), "coach/holidays", { starts_on: d.iso8601, ends_on: d.iso8601 })
      (@planted ||= []) << [ coach_of(l).id, d ] if a.ok?
      note("BACK holiday over a lesson on expired credit #{a.ok?}") rescue nil
      return
    end

    c = pick(live_coaches) or return
    d = now.to_date + 1 + @r.rand(20)
    call(:post, coach_user(c), "coach/holidays", { starts_on: d.iso8601, ends_on: (d + @r.rand(6)).iso8601 })
  end

  def do_student_holiday
    s = pick(live_students)
    d = now.to_date + @r.rand(12)
    e = d + @r.rand(8)
    affected = Lesson.where(payer: s, status: "confirmed").where("starts_at > ? AND starts_at >= ? AND starts_at < ?", now, d.in_time_zone, (e + 1).in_time_zone).to_a
    late = affected.to_h { [ _1.id, now > free_until(_1) ] }
    a = call(:post, s, "student/holidays", { learner_ids: [ learner(s).id ], starts_on: d.iso8601, ends_on: e.iso8601 })
    late.each { |id, v| @facts[:late][id] = v } if a.ok?
  end

  def do_change_holiday
    return do_change_coach_holiday if ENV["BACK"] && chance(0.5)

    h = someone(StudentHoliday.where("ends_on >= ?", now.to_date).order(:created_at, :id)) or return
    s = @by_id[h.set_by_id] or return
    chance(0.5) ? call(:delete, s, "student/holidays/#{h.id}") : call(:put, s, "student/holidays/#{h.id}", { starts_on: h.starts_on.iso8601, ends_on: (h.ends_on + @r.rand(4)).iso8601 })
  end

  def do_change_coach_holiday
    planted = @planted.to_a.filter_map { CoachHoliday.find_by(coach_profile_id: _1, starts_on: _2, ends_on: _2) }.reject { _1.ends_on < now.to_date }
    h = someone(CoachHoliday.where("ends_on >= ?", now.to_date).order(:created_at, :id)) or return
    h = pick(planted) if planted.any?
    c = h.coach_profile
    note("BACK planted holiday taken off or moved") if planted.any?
    chance(0.7) ? call(:delete, coach_user(c), "coach/holidays/#{h.id}") : call(:put, coach_user(c), "coach/holidays/#{h.id}", { starts_on: h.starts_on.iso8601, ends_on: (h.ends_on + @r.rand(4)).iso8601 })
  end

  def do_skip_week
    l = someone(booked.where.not(recurring_series_id: nil)) or return
    a = call(:post, coach_user(coach_of(l)), "coach/series/#{l.recurring_series_id}/skipped_weeks", { date: (l.series_usual_starts_at || l.starts_at).in_time_zone.to_date.iso8601 })
  end

  def do_make_up
    l = someone(lessons.where(status: "cancelled").where.not(recurring_series_id: nil).where("starts_at > ?", now).joins(:cancellation).where(cancellations: { reason: %w[week_skipped coach_holiday student_holiday] })) or return
    s = payer_of(l) or return
    w = pick(SeriesWeek.where(status: "skipped", recurring_series_id: l.recurring_series_id).order(:created_at, :id).to_a) or return
    at = free_time(coach_of(l), l.duration_minutes) or return
    call(:post, s, "student/skipped_weeks/#{w.id}", { times: [ iso(at) ] })
  end

  def do_price_change
    c = pick(live_coaches) or return
    cs = pick(c.coach_sports.reload.order(:hourly_rate_cents).to_a)
    call(:put, coach_user(c), "coach/sports/#{cs.id}", { hourly_rate_cents: 100 * (60 + @r.rand(90)), applies_to: pick(PriceChange::APPLIES_TO - %w[some_series]) })
  end

  # One booked lesson costs less, often one whose money is held already; now and then the coach tries to raise it.
  def do_lower_price
    l = someone(chance(0.5) ? booked.where("starts_at < ?", now + 6.days) : booked) or return
    others = -> { Lesson.where(recurring_series_id: l.recurring_series_id).where.not(recurring_series_id: nil).where.not(id: l.id).order(:id).pluck(:id, :rate_cents) }
    was, before = l.rate_cents, others.call
    up = chance(0.15)
    cents = up ? was + 500 : [ was - 100 * (1 + @r.rand(40)), 500 ].max
    a = call(:put, coach_user(coach_of(l)), "coach/lessons/#{l.id}", { hourly_rate_cents: cents })
    return if a.status == 500 # the database failed: what is there is checked as it is
    rate = l.reload.rate_cents
    wrong!("#{name_of(l)}: #{was} an hour was to be #{cents}, the answer is #{a.status}, and it is #{rate}") if rate != (a.ok? ? cents : was) || (a.ok? && cents > was)
    wrong!("#{name_of(l)}: its price was lowered, and other weeks changed") if others.call != before
    @facts[:lowered][l.id] = cents if a.ok? && cents < was
  end

  def do_auto_renew
    p = someone(PackagePurchase.paid.where.not(package_id: nil).order(:created_at, :id)) or return
    s = @by_id[p.payer_id]
    call(:post, s, "student/packages/#{p.id}/#{pick(%w[auto_renew_on auto_renew_off])}", { shown_cents: p.package&.price_cents })
  end

  def do_edit_place
    l = someone(booked) or return
    call(:put, coach_user(coach_of(l)), "coach/lessons/#{l.id}", coach_place.merge(location_detail: "Court #{@r.rand(9)}"))
  end

  # --- money out, and staff ------------------------------------------------------------------------------

  def do_withdraw
    c = pick(live_coaches) or return
    call(:post, coach_user(c), "coach/withdrawals") if Coach::Wallet.available_cents(c, now).positive? || chance(0.05)
  end

  def sunday
    staff("approve payouts") { Payouts::Approve.new(staff: @staff, now: now).call } if Payouts::List.new(now: now).ready.any?
    Withdrawal.where(status: "failed").order(:created_at, :id).each { |w| staff("send a payout again") { Payouts::Approve.new(staff: @staff, now: now, only: w).call } if chance(0.7) }
  end

  def do_hold_payout
    if (w = someone(Withdrawal.where.not(held_at: nil).order(:created_at, :id))) then staff("release a payout") { Payouts::Hold.new(w, by: @staff, now: now).release! }
    elsif (w = someone(Withdrawal.where(status: "requested").order(:created_at, :id))) then staff("hold a payout") { Payouts::Hold.new(w, by: @staff, now: now).hold!("Checking") }
    end
  end

  def do_staff_length
    l = someone(booked) or return
    m = pick([ 30, 60, 90, 120, 150 ])
    staff("length #{m <=> l.duration_minutes}") { Admin::ChangeLesson.call(l, by: @staff, now: now, reason: "Asked", minutes: m, scope: l.recurring_series_id && chance(0.3) ? "all_later" : "this_lesson") } if m != l.duration_minutes
    note("length of #{l.id} #{l.duration_minutes} -> #{m}")
  end

  def do_staff_move
    l = someone(booked) or return
    at = free_time(coach_of(l), l.duration_minutes, days: 40) or return
    staff("move") { Admin::ChangeLesson.call(l, by: @staff, now: now, reason: "Asked", starts_at: at) }
  end

  def do_dispute
    p = someone(CardPayment.where(status: "charged").where("settled_at > ?", now - DISPUTED_FOR).order(:created_at, :id)) unless chance(0.3)
    p ||= someone(PackagePurchase.paid.where.not(intent_id: nil).where.not(package_id: nil).where("paid_at > ?", now - DISPUTED_FOR).order(:created_at, :id)) or return
    # Money that HiCoach still holds of a payment, because its refund failed, pays the bank first (M148).
    held = CardPayment.where(status: "charged").order(:created_at, :id).select { |x| still_held(x, now).positive? || (ENV["REFUND_LATE"] && x.card_refunds.any? { _1.under_way? || _1.failed? }) } if ENV["REFUND_FAILS"]
    p = pick(held) if held&.any? && chance(0.7)
    return second_dispute(p) if ENV["REFUND_LATE"] && @disputes.one? { _1[:intent] == p.intent_id }
    return if @disputes.any? { _1[:intent] == p.intent_id } || @bank.book[p.intent_id].taken.zero?
    amount = chance(ENV["REFUND_FAILS"] ? 0.5 : 0.8) ? p.charged_cents : (p.charged_cents * 0.4).round
    d = { id: "dst_#{@disputes.size}", intent: p.intent_id, amount: amount, stage: pick(%w[RFI PRE_CHARGEBACK CHARGEBACK]), status: "REQUIRES_RESPONSE" }
    @disputes << d
    move_dispute(d)
  end

  # Another dispute of the same payment, of a part that the first one isn't about. Not beside an enquiry that HiCoach refunded.
  def second_dispute(p)
    first = @disputes.find { _1[:intent] == p.intent_id }
    rest = @bank.book[p.intent_id].taken - first[:amount]
    return if rest < 200 || @bank.refunded(p.intent_id) + first[:amount] >= p.charged_cents || @bank.web_refunds.values.any? { _1[:intent_id] == p.intent_id }

    @two_disputes = @two_disputes.to_i + 1
    @disputes << (d = { id: "dst_#{@disputes.size}", intent: p.intent_id, amount: pick([ 100, (rest * 0.5).round, rest ]), stage: "CHARGEBACK", status: "REQUIRES_RESPONSE" })
    move_dispute(d)
  end

  # Staff settle by hand a refund that failed, with what the page says is still the student's.
  def do_settle_refund
    r = someone(CardRefund.waiting_for_staff.where.not(card_payment_id: nil).order(:created_at, :id)) or return
    return unless Payments::Chargeback.disputes_of(r.paid).any?(&:money_taken?) && Payments::Chargeback.can_settle?(r)
    why = Payments::Chargeback.why_no_refund(r) or return

    pays = why.include?("isn't sent any more") ? 0 : Payments::Chargeback.still_theirs_cents(r)
    staff("settle a refund by hand with #{pays.zero? ? 'nothing' : 'money'}") { Payments::SendRefund.by_hand!(r, note: "Sorted", hicoach_paid_cents: pays, by: @staff, now: now) }
  end

  def move_dispute(d)
    d[:moved] = Time.current.to_i
    had, d[:has] = d[:has], (d[:stage] == "CHARGEBACK" && %w[WON REVERSED].exclude?(d[:status])) || (d[:stage] == "PRE_CHARGEBACK" && d[:status] == "ACCEPTED")
    @facts[:won][d[:intent]] = now if had && !d[:has]
    @facts[:has_at][d[:id]] = now if d[:has] && !had
    @bank.dispute_moves(d[:id], intent_id: d[:intent], stage: d[:stage], status: d[:status], amount_cents: d[:amount])
    note("dispute #{d}")
    m = @bank.messages.pop
    @counts[[ "dispute #{d[:stage]} #{d[:status]}", "ok" ]] += 1
    hook(m)
    @held_messages << m if chance(0.4)
  end

  def do_dispute_moves
    d = pick(@disputes.reject { _1[:over] }) or return
    case d[:stage]
    when "RFI"
      return accept_enquiry(d) if chance(0.5) && d[:status] == "REQUIRES_RESPONSE"
      chance(0.5) ? d.merge!(stage: "CHARGEBACK") : d.merge!(status: "WON", over: true)
    when "PRE_CHARGEBACK" then chance(0.4) ? d.merge!(status: "ACCEPTED", over: true) : d.merge!(stage: "CHARGEBACK")
    else
      chance(0.3) && d[:status] == "REQUIRES_RESPONSE" ? d.merge!(status: "CHALLENGED") : d.merge!(status: pick(%w[WON LOST REVERSED]), over: true)
    end
    move_dispute(d)
  end

  # Staff accept the bank's enquiry about a lesson or a class and refund it in Airwallex's web app. Now and then the bank
  # takes the money all the same.
  def accept_enquiry(d)
    p = CardPayment.find_by(intent_id: d[:intent], status: "charged") or return
    left = @bank.book[d[:intent]].taken - @bank.refunded(d[:intent])
    return if left.zero? || p.card_refunds.any? || @disputes.many? { _1[:intent] == d[:intent] }
    move_dispute(d.merge!(status: "ACCEPTED", over: chance(0.8)))
    cents = [ d[:amount], left ].min
    cents = (cents * 0.5).ceil if chance(0.2)
    note("staff refund #{cents} of #{d[:intent]} at Airwallex: #{@bank.web_refund(d[:intent], cents)}")
    d.merge!(stage: "CHARGEBACK", status: "REQUIRES_RESPONSE") if !d[:over] && chance(0.5)
  end

  def do_record_refund
    d = CardDispute.where(id: CardDispute.joins(:card_payment).where(card_payments: { intent_id: @bank.unrecorded.values.map { _1[:intent_id] } }).select(:id)).order(:created_at, :id).to_a.then { pick(_1) } or return
    record_refund(d)
  end

  def record_refund(d)
    ids = @bank.unrecorded.select { |_, r| r[:intent_id] == d.card_payment.intent_id }.keys
    staff("records a refund for an enquiry") { Payments::Chargeback.new(d.airwallex_id, now: now).record_refund(ids, by: @staff) }
  end

  def do_unpaid_buttons
    u = someone(UnpaidCharge.owing.order(:created_at, :id)) or return
    case @r.rand(3)
    when 0 then staff("HiCoach pays the coach") { Payments::Unpaid.cover(u, by: @staff, now: now) } && (@facts[:covered][u.id] = true)
    else
      to = pick(%w[hicoach coach])
      r = staff("paid to #{to}") { Payments::Unpaid.mark_paid(u, to: to, by: @staff, now: now); true }
    end
  end

  def do_left_over = (l = someone(LeftOverPayment.open.order(:created_at, :id))) && l.update!(settled_at: now, settled_by: @staff)
  def do_refund_again = (r = someone(CardRefund.failed.order(:created_at, :id))) && staff("send a refund again") { Payments::SendRefund.again!(r, by: @staff) }
  def do_switch_off
    u = chance(0.85) ? pick(live_students) : pick(live_coaches)&.then { coach_user(_1) }
    return if u.nil?
    staff("switch off #{u.roles.first}") { Admin::AccountSwitches.off(User.find(u.id), reason: "Asked", by: @staff, now: now); @gone[u.id] = :off; @facts[:off][u.id] = now }
  end
  def do_switch_on
    id = @gone.select { _2 == :off }.keys.first or return
    staff("switch on") { Admin::AccountSwitches.on(User.find(id), by: @staff, now: now); @gone.delete(id) }
  end
  def do_close_student
    # Most have something outstanding, so a few are asked. Unused credit doesn't stop it: it ends (M60).
    closers = live_students
    closers = closers.select { |s| CreditBatch.where(payer_id: s.id).bookable(now.to_date).any? { _1.left_minutes.positive? } } if ENV["CLOSERS"]
    5.times do
      s = pick(closers) or return
      screen = call(:get, s, "student/account_closure", { ends_credit: 1 })
      next unless screen.ok? && screen.body["confirm"]

      a = call(:post, s, "student/account_closure", { confirm: Identity::CloseAccount::WORD, credit: screen.body.dig("confirm", "credit") }.compact)
      break @gone[s.id] = :closed if a.ok?
    end
  end
  def do_change_fee
    return if @fee_changed
    @fee_changed = true
    Fee.create!(percent_hundredths: 400, flat_cents: 120, package_flat_cents: 60, package_hour_cents: 45, starts_at: now + 1.day, entered_by: @staff)
    note("the fee changes tomorrow")
  end
  # Mostly credit about to end, up to its last evening: from the day after, the coach has been paid for it.
  def do_extend_credit
    ending = CreditBatch.where(payer_id: live_students.map(&:id), expires_on: now.to_date..now.to_date + (chance(0.5) ? 1 : 14)).order(:id).select { _1.left_minutes.positive? }
    b = pick(ending) or return
    staff("extend credit") { Admin::ExtendCredit.call(b, to: b.expires_on + 1 + @r.rand(90), reason: "Injured", by: @staff, now: now) }
  end
  def do_bank_moves
    c = pick(live_coaches) or return
    b = CoachBankAccount.where(coach_profile: c).order(:created_at).last
    b && (@bank.account_closed[b.recipient_id] = !@bank.account_closed[b.recipient_id])
  end

  def remove_a_coach
    c = live_coaches.last or return
    staff("remove a coach") { Admin::CoachRemovals.remove(c, reason: "Asked", by: @staff, now: now); @gone[c.user_id] = :removed }
  end

  # --- the same thing twice at the same moment, or two things ----------------------------------------------

  def at_once(*acts)
    Rails.application.executor
    return (acts.each(&:call); drain) if ENV["SERIAL"] # one after the other: does the same seed tell the same story?
    threads = acts.map do |act|
      Thread.new { Rails.application.executor.wrap { act.call } }
    end
    threads.each { _1.join(60) || (wrong!("two at once never finished"); _1.kill) }
    ActiveRecord::Base.connection.clear_query_cache
    drain
  rescue StandardError => e
    wrong!("two at once: #{e.class} #{e.message[0, 300]} #{e.backtrace.grep(/backend\/app/).first(2)}")
  end

  def do_twice
    case @r.rand(12)
    when 0
      l = someone(booked) or return
      late = now > free_until(l)
      s = payer_of(l)
      at_once(*[ -> { call(:post, s, "student/lessons/#{l.id}/cancel", { scope: "this_lesson" }, note: "TWICE") } ] * 2)
      @facts[:late][l.id] = late
    when 1
      s = pick(live_students)
      coach = favourite_coach(s)
      return if @gone[coach.user_id] || !card?(s)
      pack = pick(Package.where(coach_profile: coach).order(:created_at, :id).to_a)
      code = call(:post, s, "student/coaches/#{coach.slug}/packages/#{pack.id}/pick")["code"] or return
      at_once(*[ -> { call(:post, s, "student/package_links/#{code}/buy", { auto_renew: true }, note: "TWICE") } ] * 2)
    when 2
      u = someone(UnpaidCharge.owing.for_card.order(:created_at, :id)) or return
      s = @by_id[u.payer_id]
      fine(s)
      at_once(*[ -> { call(:post, s, "student/card/pay", {}, note: "TWICE") } ] * 2)
    when 3
      at_once(-> { run_quiet(CardChargesJob) }, -> { run_quiet(CardChargesJob) })
    when 4
      at_once(-> { run_quiet(CardHoldsJob) }, -> { run_quiet(CardHoldsJob) })
    when 5
      l = someone(lessons.where(status: "waiting_for_coach")) or return
      u = coach_user(coach_of(l))
      s = payer_of(l)
      at_once(-> { call(:post, u, "coach/bookings/#{l.id}/accept", {}, note: "TWICE") }, -> { call(:post, s, "student/lessons/#{l.id}/take_back", {}, note: "WITH") })
    when 6
      c = pick(live_coaches) or return
      at_once(*[ -> { call(:post, coach_user(c), "coach/withdrawals", {}, note: "TWICE") } ] * 2)
    when 7
      s = pick(live_students)
      return unless card?(s)
      p = book_params(s, favourite_coach(s)) or return
      slug = favourite_coach(s).slug
      at_once(*[ -> { call(:post, s, "student/coaches/#{slug}/booking", p, note: "TWICE") } ] * 2)
    when 8
      l = someone(booked.where("starts_at < ?", now + 6.days)) or return
      late = now > free_until(l)
      s = payer_of(l)
      a = nil
      at_once(-> { a = call(:post, s, "student/lessons/#{l.id}/cancel", { scope: "this_lesson" }, note: "WITH JOBS") }, -> { run_quiet(CardHoldsJob) }, -> { run_quiet(CardChargesJob) })
      @facts[:late][l.id] = late if a&.ok?
    when 9
      c = someone(open_classes) or return
      a, b = pick(live_students), pick(live_students)
      [ a, b ].each { add_card(_1) unless card?(_1) }
      at_once(*[ a, b ].map { |s| -> { call(:post, s, "student/group_classes/#{c.shared_code}/join", group_params(s), note: "AT ONCE") } })
    when 10
      l = someone(lessons.where(status: "cancelled").joins(:cancellation).where(cancellations: { inside_window: true }).where("lessons.ends_at > ?", now - 14.days)) or return
      at_once(*[ -> { call(:post, coach_user(coach_of(l)), "coach/lessons/#{l.id}/waiver", { minutes: 30 }, note: "TWICE") } ] * 2)
    when 11
      at_once(-> { run_quiet(PackageCreditsJob) }, -> { run_quiet(CardRefundsJob) }, -> { run_quiet(PayoutsJob) }, -> { run_quiet(ClassPaymentsJob) })
    end
  end

  def run_quiet(job)
    return if @jobs_off
    defined?(DbFault) ? DbFault.in_job { job.perform_now } : job.perform_now
  rescue Payments::Unavailable
    nil
  rescue ActiveRecord::ActiveRecordError => e
    raise unless defined?(DbFault) && DbFault.mine?(e)
  end

  # --- the other side answers ------------------------------------------------------------------------------

  # Whether somebody has it open and answers it later (old_screens.rb).
  def on_a_screen?(_id) = false

  def answer_what_waits(share)
    p = [ share * 5, 0.6 ].min
    lessons.where(status: "waiting_for_coach", recurring_series_id: nil).to_a.each do |l|
      next if on_a_screen?(l.id)
      next unless chance(p) && !@gone[coach_of(l).user_id]
      u = coach_user(coach_of(l))
      chance(0.88) ? call(:post, u, "coach/bookings/#{l.id}/accept") : call(:post, u, "coach/bookings/#{l.id}/decline")
      drain
    end
    RecurringSeries.where(status: "waiting_for_coach").order(:created_at, :id).to_a.each do |s|
      next unless chance(p) && !@gone[coach_of(s).user_id]
      call(:post, coach_user(coach_of(s)), "coach/series/#{s.id}/#{chance(0.9) ? 'accept' : 'decline'}")
      drain
    end
    RescheduleRequest.where(status: "waiting").order(:created_at, :id).to_a.each do |q|
      next if on_a_screen?(q.lesson_id)
      next unless chance(p)
      l = q.lesson
      yes = chance(0.8) ? "accept" : "decline"
      if q.requested_by_id == coach_of(l).user_id then (s = payer_of(l)) && call(:post, s, "student/lessons/#{l.id}/requests/#{q.id}/#{yes}", { starts_at: iso(q.new_starts_at) }) unless @gone[l.payer_id]
      else call(:post, coach_user(coach_of(l)), "coach/reschedule_requests/#{q.id}/#{yes}", { starts_at: iso(q.new_starts_at) }) unless @gone[coach_of(l).user_id]
      end
      drain
    end
    StudentReportsWaiting.call(self).each do |kind, l|
      next unless chance(0.4)
      u = coach_user(coach_of(l))
      call(:post, u, "coach/lessons/#{l.id}/#{kind}/#{chance(0.6) ? 'agree' : 'decline'}")
      drain
    end
    NoShowReport.where(status: "waiting").where.not(group_class_place_id: nil).to_a.each do |r|
      next unless chance(0.3)
      place = GroupClassPlace.find(r.group_class_place_id)
      call(:post, coach_user(coach_of(place.group_class)), "coach/group_classes/#{place.group_class_id}/no_show_reports/#{place.id}/#{chance(ENV["CLASSES"] ? 0.2 : 0.6) ? 'agree' : 'decline'}")
    end
    answer_class_rain
    say_held
    LostHold.where(status: "waiting").order(:created_at, :id).map(&:lesson).each do |l|
      next unless chance(0.4)
      call(:post, coach_user(coach_of(l)), "coach/lessons/#{l.id}/lost_hold/#{chance(0.7) ? 'agree' : 'decline'}")
      drain
    end
    GroupClassPlace.where(still_counts: nil).where.not(late_charge_cents: nil).to_a.each do |pl|
      next if on_a_screen?(pl.group_class_id)
      next unless chance(0.2)
      call(:post, coach_user(coach_of(pl.group_class)), "coach/group_classes/#{pl.group_class_id}/late_cancels/#{pl.id}", { counts: chance(0.7) })
    end
  end

  module StudentReportsWaiting
    def self.call(sim)
      r = []
      NoShowReport.where(status: "waiting").where.not(lesson_id: nil).order(:created_at, :id).each { r << [ "no_show_report", _1.lesson ] }
      if defined?(StudentWeatherReport)
        StudentWeatherReport.where(status: "waiting").where.not(lesson_id: nil).order(:created_at, :id).each { r << [ "weather_report", _1.lesson ] }
      end
      r
    end
  end
end
