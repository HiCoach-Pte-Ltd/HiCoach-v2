# Random but repeatable stories about money, through the real services with the stand-in for Airwallex. Scratch only.
require "support/books"
require_relative "words"

module Stories
  include Books
  include WordsRead
  ZONE = "Asia/Singapore"
  START = "2027-01-05 09:00"
  Wrong = Class.new(StandardError)
  Op = Data.define(:name, :wait, :args) do
    def to_s = "+#{wait}m #{name} #{args.map { |k, v| "#{k}=#{v.inspect}" }.join(' ')}"
  end
  # Airwallex's own card screen can take the money where it was only to hold it.
  class Bank < Books::Bank
    def takes(intent) = (@early ||= {})[intent] = intent_becomes(intent, "SUCCEEDED").amount_cents
    def early = @early || {}
  end

  TIERS = [ { "km" => 5, "cents" => 1000 } ].freeze
  LENGTHS = [ 30, 60, 60, 60, 90, 120 ].freeze

  # --- making a story ------------------------------------------------------------------------------------------

  def make(seed)
    r = Random.new(seed)
    pick = ->(list) { list[r.rand(list.size)] }
    world = { start: pick[[ START, START, "2028-02-25 09:00", "2027-12-29 09:00" ]], rate: pick[[ 8000, 8000, 8550, 12_345, 300 ]], window: pick[[ 24, 24, 48 ]], step: pick[[ 15, 30, 60 ]],
              fee_on: (r.rand < 0.35 ? 1 + r.rand(14) : nil), no_trip: r.rand < 0.5,
              package: pick[[ [ 2, 15_001 ], [ 3, 21_000 ], [ 2, 16_000 ], [ 5, 33_333 ] ]], payout: pick[%w[per_lesson per_lesson upfront]], weeks: pick[[ 52, 52, 4 ]] }
    book = -> { { who: r.rand(2), day: r.rand(11), hour: 8 + r.rand(11), len: pick[LENGTHS], repeat: r.rand < 0.25, code: (r.rand < 0.55 ? pick[CODES.keys] : nil), far: r.rand < 0.2, class: nil }.compact }
    ops = {
      book_now: [ 9, -> { book[] } ], book: [ 2, -> { book[] } ], answer: [ 2, -> { { i: r.rand(9), yes: r.rand < 0.8 } } ],
      coach_books: [ 3, -> { book[].except(:code, :far) } ], link: [ 1, -> { book[].except(:code, :far) } ],
      buy: [ 5, -> { { who: r.rand(2), renew: r.rand < 0.6, code: (r.rand < 0.4 ? pick[CODES.select { |_, c| c[:packages] }.keys] : nil) } } ],
      renew: [ 1, -> { { i: r.rand(3), on: r.rand < 0.6 } } ],
      staff_length: [ 4, -> { { i: r.rand(9), len: pick[[ 30, 60, 90, 120, 180 ]], later: r.rand < 0.3 } } ],
      staff_move: [ 1, -> { { i: r.rand(9), hours: pick[[ -48, -24, 3, 24, 72, 170 ]], later: r.rand < 0.2 } } ],
      staff_place: [ 1, -> { { i: r.rand(9), later: r.rand < 0.3 } } ],
      move: [ 3, -> { { i: r.rand(9), hours: pick[[ -24, 2, 24, 50, 100, 170 ]], coach: r.rand < 0.5, later: r.rand < 0.25, yes: r.rand < 0.85 } } ],
      cancel: [ 6, -> { { i: r.rand(9), before: pick[[ nil, 3, 20, 30, 60 ]], later: r.rand < 0.2 } } ],
      coach_cancels: [ 4, -> { { i: r.rand(9), before: pick[[ nil, 1, 20, 30 ]], why: pick[%w[other weather weather student_asked]], later: r.rand < 0.15 } } ],
      rain: [ 3, -> { { i: r.rand(5), after: pick[[ 5, 20, 40, 65 ]], coach: r.rand < 0.5, yes: pick[[ true, false, nil ]] } } ],
      no_show: [ 3, -> { { i: r.rand(5), after: pick[[ 11, 25 ]], yes: pick[[ true, false, nil ]] } } ],
      waive: [ 3, -> { { i: r.rand(9), step: r.rand(12) } } ],
      disagree: [ 6, -> { { i: r.rand(9), choice: r.rand(20), decide: r.rand < 0.95 } } ],
      card_bad: [ 2, -> { { who: r.rand(2) } } ], card_good: [ 2, -> { { who: r.rand(2) } } ], new_card: [ 1, -> { { who: r.rand(2) } } ],
      asks_first: [ 1, -> { { who: r.rand(2), on: r.rand < 0.6 } } ], approve: [ 2, -> { { who: r.rand(2), early: r.rand < 0.4 } } ],
      taken_early: [ 3, -> { { i: r.rand(9) } } ],
      hold_drops: [ 1, -> { { i: r.rand(4), bad: r.rand < 0.8, hours: pick[[ 1, 5 ]] } } ],
      unpaid: [ 3, -> { { i: r.rand(3), then: pick[%w[pay cover cover_pay hicoach coach nobody]] } } ],
      hand_back: [ 3, -> { { i: r.rand(4), again: r.rand < 0.35 } } ],
      leap_cancel: [ 1, -> { { i: r.rand(3), coach: r.rand < 0.4 } } ],
      down: [ 1, -> { { on: r.rand < 0.4 } } ],
      pay_now: [ 3, -> { { who: r.rand(2) } } ], cover: [ 1, -> { { i: r.rand(3) } } ], mark_paid: [ 1, -> { { i: r.rand(3), to: pick[%w[hicoach coach]] } } ],
      paynow: [ 2, -> { { who: r.rand(2), renew: r.rand < 0.5, pays: r.rand < 0.8 } } ],
      no_refunds: [ 1, -> { { on: r.rand < 0.6 } } ], by_hand: [ 2, -> { { i: r.rand(3), again: r.rand < 0.4 } } ],
      withdraw: [ 2, -> { {} } ], holiday: [ 1, -> { { day: r.rand(12), days: r.rand(4) } } ], holiday_off: [ 1, -> { { i: 0 } } ],
      make_up: [ 1, -> { { i: r.rand(3), day: r.rand(9), hour: 8 + r.rand(11), yes: r.rand < 0.8 } } ],
      wait: [ 2, -> { {} } ]
    }
    themes = [ [], %i[unpaid hold_drops pay_now cover mark_paid asks_first approve no_show], %i[disagree hand_back no_refunds by_hand no_show rain waive], %i[buy paynow renew card_bad],
               %i[staff_length staff_move staff_place move], %i[cancel coach_cancels rain withdraw], %i[taken_early approve cancel staff_place] ]
    theme = themes[r.rand(themes.size)]
    bag = ops.flat_map { |name, (weight, _)| [ name ] * (theme.include?(name) ? weight + 8 : weight) }
    first = [ :book_now, pick[[ :buy, :book_now ]], pick[[ :buy, :book_now, :coach_books ]] ]
    names = first + Array.new(5 + r.rand(7)) { pick[bag] }
    names[3] = :leap_cancel if world[:start].start_with?("2028") && r.rand < 0.5
    [ world, names.map { |name| Op.new(name: name, wait: pick[[ 1, 1, 7, 61, 180, 60 * 23, 60 * 50, 60 * 90 ]], args: ops[name][1].call) } ]
  end

  CODES = { "HCHALF" => { percent_off: 50 }, "HCTHIRD" => { percent_off: 33, weekly_weeks: 2 }, "HCALL" => { percent_off: 100 }, "HCFORTY" => { amount_off_cents: 4000, weekly_weeks: 1 },
            "MIAHALF" => { percent_off: 50, packages: true, mine: true }, "MIAFIFTH" => { percent_off: 20, packages: true, weekly_weeks: 3, mine: true },
            "MIAALL" => { percent_off: 100, packages: true, mine: true, weekly_weeks: 1 }, "MIATEN" => { amount_off_cents: 1000, mine: true, weekly_weeks: 1, packages: true },
            "MIANEAR" => { percent_off: 99, mine: true } }.freeze

  # --- the world -----------------------------------------------------------------------------------------------

  def open_world(world)
    @world = world
    @kallang = nil
    travel_to t(world[:start])
    @log, @said, @later, @up_at = [], {}, [], nil
    Lesson.where(status: %w[confirmed waiting_for_coach waiting_for_student]).update_all(status: "declined")
    RecurringSeries.update_all(status: "cancelled")
    CoachEarning.delete_all
    Notification.delete_all
    ActiveJob::Base.queue_adapter = @queue = ClockQueue.new
    Payments.gateway = @bank = Bank.new
    Places.finder = Places::Fake.new
    Trips.meter = Trips::Fake.new.tap { _1.distances[%w[ChIJhome00 ChIJnear01]] = 2_000 }
    @tennis = sports(:tennis)
    @staff = User.create!(email: "ops@hicoach.app", name: "Ops")
    StaffMember.create!(email: @staff.email, user: @staff, approves_payouts: true)
    @mia, @ned = coach("Mia Seah", "mia-seah"), coach("Ned Ong", "ned-ong")
    CoachSport.where(coach_profile: @mia).update_all(hourly_rate_cents: world[:rate])
    home = Place.create!(google_place_id: "ChIJhome00", address: "1 Home Rd, Singapore")
    @mia.update!(surcharge_tiers: TIERS, trips_start_from: "1 Home Rd", trips_start_place: home, surcharge_when_no_trip: world[:no_trip],
                 cancellation_window_hours: world[:window], weather_step_minutes: world[:step])
    @mia = CoachProfile.find(@mia.id)
    CODES.each { |code, how| PromoCode.create!(code: code, coach_profile: (@mia if how[:mine]), **how.except(:mine)) }
    hours, price = world[:package]
    @package = package(hours, price, payout: world[:payout], weeks: world[:weeks])
    @people = %w[Ann Ben].map { student(_1) }
    @kit = Learner.create!(name: "Kit Tan", birth_year: 2016)
    GuardianLink.create!(parent: @people[1], learner: @kit)
    CoachStudent.create!(coach_profile: @mia, payer: @people[1], learner: @kit, joined_on: Date.current)
    @dan = User.create!(email: "dan@example.sg", name: "Dan Lim", roles: %w[student])
    GuardianLink.create!(parent: @dan, learner: @kit)
    open_readers
    if world[:fee_on]
      Fee.create!(percent_hundredths: 500, flat_cents: 150, package_flat_cents: 100, package_hour_cents: 75, starts_at: t(world[:start]).beginning_of_day + world[:fee_on].days)
    end
  end

  def close_world
    Push.current = Payments.gateway = Places.finder = Trips.meter = nil
  end

  def now = Time.current
  def who(args) = User.find(@people[args[:who]].id)
  def mine(scope = Lesson) = scope.where(coach_profile: @mia, payer: @people)
  def upcoming = mine.where(status: "confirmed", starts_at: now..).order(:starts_at, :id).to_a
  def past = mine.where(status: %w[completed cancelled]).order(:starts_at, :id).to_a
  def one(list, i) = (list[i % list.size] if list.any?)
  def ticket(key = "ChIJkallang01") = Places::Ticket.for(Places::Suggestion.new(google_place_id: key, name: "Kallang Tennis Centre", address: nil))

  # --- the clock -----------------------------------------------------------------------------------------------

  def go_to(target)
    return if target <= now

    until now >= target
      travel_to(next_stop(target))
      jobs
      check if now < target
    end
  end

  def next_stop(target)
    soon = now + 5.minutes
    stops = [ target, (now.in_time_zone(ZONE) + (now.in_time_zone(ZONE).hour >= 3 ? 1.day : 0)).change(hour: 3, min: 30), *@later.select { _1 > now } ]
    mine.where(status: %w[confirmed waiting_for_coach waiting_for_student], ends_at: (now - 6.minutes)..).pluck(:starts_at, :ends_at).each do |from, to|
      stops.push(from - 6.days + 2.minutes, from - 48.hours + 2.minutes, from - 24.hours + 2.minutes, from - 58.minutes, to + 2.minutes, to + 7.minutes)
    end
    [ stops.select { _1 >= soon }.min || target, target ].min
  end

  def jobs
    began = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    jobs_now
    (@@jobs_time ||= [ 0 ])[0] += Process.clock_gettime(Process::CLOCK_MONOTONIC) - began
  end
  def jobs_time = @@jobs_time

  def jobs_now
    @bank.settle_transfers
    @queue.run_due
    list = [ LapseRequestsJob, CardChargesJob, CardHoldsJob, PayoutsJob, CardRefundsJob ]
    list += [ PackageCreditsJob, ExtendSeriesJob ] if now.in_time_zone(ZONE).hour == 3
    list.each { _1.perform_now }
  end

  # --- what people do ------------------------------------------------------------------------------------------

  def start_of(args, soonest: now)
    day = now.in_time_zone(ZONE).to_date + args[:day]
    at = day.in_time_zone(ZONE) + args[:hour].hours
    at <= soonest ? at + 1.day : at
  end

  def asked(args)
    more = { **(args[:who] == 1 ? { learner_id: @kit.id } : {}), length: args[:len], repeat: args[:repeat], promo_code: args[:code], now: now }
    more.merge!(place_ticket: ticket, place_charge_cents: "1000") if args[:far]
    ask = -> { Requests::Book.new(who(args), @mia, times: [ start_of(args) ], **more.merge(shown_cents: @shown)) }
    @shown = nil
    @shown = ask[].shown_cents
    renewing = ask[].renewals
    held = ask[].held_cents
    made = ask[].call
    if @shown
      made.lessons.each do |lesson|
        lesson.reload
        card = Lessons::Payment.new(lesson, now: now).card_cents
        wrong "Nobody is held for another amount than the one shown (Charging and credits, 13)", "booked at #{@shown} shown, the card pays #{card}" if @shown != card
        on_card = lesson.card_payments.open.sum(:amount_cents)
        wrong "the page said #{held} is held now, and #{on_card} is", "" if held != on_card && !lesson.card_payments.exists?(status: "failed")
      end
    end
    made
  end

  def op_book(args) = asked(args)

  def op_book_now(args)
    made = asked(args)
    travel 1.minute
    if args[:repeat] then Requests::AcceptSeries.new(@mia, made.series.sole.reload, now: now).call
    else Requests::AcceptBooking.new(@mia, made.lessons.sole.reload, now: now).call
    end
  end

  def op_answer(args)
    lesson = one(mine.where(status: "waiting_for_coach").order(:created_at, :id).to_a, args[:i]) or return :none
    series = lesson.recurring_series
    if series && args[:yes] then Requests::AcceptSeries.new(@mia, series, now: now).call
    elsif series then Requests::DeclineSeries.new(@mia, series, now: now).call
    elsif args[:yes] then Requests::AcceptBooking.new(@mia, lesson, now: now).call
    else Requests::DeclineBooking.new(@mia, lesson, now: now).call
    end
  end

  def by_coach(args, place: "ChIJkallang01")
    user = who(args)
    ActionController::Parameters.new({ student: { learner_id: (args[:who] == 1 ? @kit : own(user)).id, payer_id: user.id }, starts_at: start_of(args).iso8601, duration_minutes: args[:len],
                                       repeats: args[:repeat], place_chosen_by: "coach", location_name: "Kallang Tennis Centre", court_booker: "coach",
                                       place_id: Place.find_or_create_by!(google_place_id: place) { |p| p.address = "8 Stadium Blvd, Singapore" }.id })
  end

  def op_coach_books(args) = Lessons::BookConfirmed.new(@mia, by_coach(args, place: "ChIJnear01"), now: now).call

  def op_link(args)
    link = LessonLinks::Create.new(@mia, by_coach(args), now: now).call
    link = link.link if link.respond_to?(:link)
    travel 1.minute
    LessonLinks::Confirm.new(LessonLink.find(link.id), who(args), now: now).call
  end

  def op_buy(args)
    link = PackageLink.create!(coach_profile: @mia, package: Package.find(@package.id))
    user = who(args)
    Packages::Buy.new(link, user, now: now, auto_renew: args[:renew], promo_code: args[:code]).call
  end

  def op_paynow(args)
    link = PackageLink.create!(coach_profile: @mia, package: Package.find(@package.id))
    user = who(args)
    buy = Packages::PayNow.new(link, user, now: now, auto_renew: args[:renew])
    buy.start
    return unless args[:pays]

    purchase = PackagePurchase.where(package_link: link).sole
    @bank.approve(purchase.intent_id)
    @bank.capture(purchase.intent_id, @bank.intent(purchase.intent_id).amount_cents)
    travel 1.minute
    Packages::PayNow.new(PackageLink.find(link.id), user, now: now, auto_renew: args[:renew]).finish(purchase.intent_id)
  end

  def op_no_refunds(args) = @bank.refuse_refund = args[:on]

  def op_by_hand(args)
    refund = one(CardRefund.where(status: "failed", settled_at: nil).order(:created_at).to_a, args[:i]) or return :none
    return Payments::SendRefund.again!(refund, by: @staff) if args[:again]

    Payments::SendRefund.by_hand!(refund, note: "Paid back by PayNow", by: @staff, now: now)
  end

  def op_renew(args)
    bought = one(PackagePurchase.packages.paid.order(:created_at).to_a, args[:i]) or return :none
    return Packages::AutoRenew.off(bought) unless args[:on]

    Packages::AutoRenew.on(bought, bought.payer, now: now, shown_cents: Packages::Renew.new(bought, now: now).price_now_cents)
  end

  def staff(lesson, **how) = Admin::ChangeLesson.call(Lesson.find(lesson.id), by: @staff, now: now, reason: "Both agreed", **how)
  def scope_of(args, lesson) = args[:later] && lesson.recurring_series&.status == "active" ? "all_later" : "this_lesson"

  def op_staff_length(args)
    lesson = one(upcoming, args[:i]) or return :none
    staff(lesson, minutes: args[:len], scope: scope_of(args, lesson))
  end

  def op_staff_move(args)
    lesson = one(upcoming, args[:i]) or return :none
    staff(lesson, starts_at: lesson.starts_at + args[:hours].hours, scope: scope_of(args, lesson))
  end

  def op_staff_place(args)
    lesson = one(upcoming, args[:i]) or return :none
    staff(lesson, place_ticket: ticket, place_session: nil, scope: scope_of(args, lesson))
  end

  def op_move(args)
    lesson = one(upcoming, args[:i]) or return :none
    to, scope = lesson.starts_at + args[:hours].hours, scope_of(args, lesson)
    request = if args[:coach] then Reschedules::Propose.new(@mia, lesson, starts_at: to, scope: scope, now: now).call
    else Reschedules::Ask.new(lesson.payer, lesson, times: [ to ], scope: scope, now: now).call
    end
    travel 1.minute
    Reschedules::Answer.new(request, by: (args[:coach] ? lesson.payer : @mia.user), accept: args[:yes], now: now, **(args[:coach] ? {} : { starts_at: to })).call
  end

  def before(lesson, hours)
    return true unless hours

    at = lesson.starts_at - hours.hours
    return false if at <= now

    go_to(at)
    true
  end

  def op_cancel(args)
    lesson = one(upcoming, args[:i]) or return :none
    before(lesson, args[:before])
    lesson = Lesson.find(lesson.id)
    scope = scope_of(args, lesson)
    page = Student::CancelPage.new(lesson, scope: scope, now: now, user: lesson.payer)
    said = scope == "all_later" ? page.lines.map(&:cost_line) : page.intro_lines.first(1)
    lessons = Lessons::CancelByStudent.lessons_for(lesson, scope: scope, now: now)
    Lessons::CancelByStudent.new(lesson.payer, lesson, scope: scope, now: now, shown_cost: page.shown_cost).call
    lessons.zip(said).each { |l, words| @said[l.id] = [ words, now, "cancel page" ] }
  end

  def op_coach_cancels(args)
    lesson = one(upcoming, args[:i]) or return :none
    before(lesson, args[:before])
    lesson = Lesson.find(lesson.id)
    scope = scope_of(args, lesson)
    said = Coach::CancellationPreview.new(@mia, lesson, reason: args[:why], scope: scope, now: now).call[:outcome].join(" ")
    lessons = Lessons::CancelByCoach.lessons_for(lesson, scope: scope, now: now).map(&:id)
    Lessons::CancelByCoach.new(@mia, lesson, reason: args[:why], scope: scope, now: now, note: "Sorry").call
    @coach_said = [ said, lessons, now ]
  end

  def during(args)
    lesson = one(upcoming, args[:i]) or return
    go_to(lesson.starts_at + args[:after].minutes)
    lesson = Lesson.find(lesson.id)
    lesson if lesson.status == "confirmed" && lesson.starts_at <= now && lesson.ends_at > now
  end

  def op_rain(args)
    lesson = during(args) or return :none
    stop = Weather.stop_times(lesson, now: now, step_minutes: Weather.step_minutes_for(lesson)).last&.fetch(:stopped_at) or return :none
    return Weather::Report.new(@mia, lesson, stopped_at: stop, now: now).call if args[:coach]

    Weather::StudentReport.new(lesson.payer, lesson, stopped_at: stop, now: now).call
    return if args[:yes].nil?

    travel 1.minute
    Weather::AnswerStudentReport.new(lesson, agree: args[:yes], now: now, by: @mia.user).call
  end

  def op_no_show(args)
    lesson = during(args) or return :none
    NoShows::Report.new(lesson.payer, lesson, now: now).call
    return if args[:yes].nil?

    travel 1.minute
    NoShows::Answer.new(lesson, agree: args[:yes], now: now, by: @mia.user).call
  end

  # A lesson that ended in the last 2 days, or else the next one, once it has ended.
  def just_over(args)
    lesson = one(past.select { _1.ends_at.between?(now - 40.hours, now) || (_1.status == "cancelled" && _1.starts_at > now - 40.hours) }, args[:i])
    return lesson if lesson

    lesson = upcoming.first or return
    go_to(lesson.ends_at + 20.minutes)
    Lesson.find(lesson.id)
  end

  def op_waive(args)
    lesson = just_over(args) or return :none
    steps = Waivers.steps(lesson.duration_minutes)
    Waivers::Set.new(@mia, lesson, minutes: steps[args[:step] % steps.size], now: now).call
  end

  def op_disagree(args)
    lesson = just_over(args) or return :none
    unless lesson.disagreement
      Disagreements::Write.new(lesson, user: lesson.payer, side: "student", text: "It was short.", now: now).call
      travel 6.minutes
      jobs
    end
    return unless args[:decide]

    disagreement = Disagreement.find_by!(lesson_id: lesson.id)
    label, choice = one(Disagreements::Decide.choices(disagreement, now: now), args[:choice])
    (@decided ||= {})[lesson.id] = label
    @staff_said = [ lesson.id, label ]
    Disagreements::Decide.new(disagreement, choice: choice, decision: "It was.", by: @staff, now: now).call
  end

  def op_card_bad(args) = (@bank.declines << who(args).airwallex_customer_id)
  def op_card_good(args) = @bank.declines.delete(who(args).airwallex_customer_id)
  def op_asks_first(args) = args[:on] ? (@bank.asks_first << who(args).airwallex_customer_id) : @bank.asks_first.delete(who(args).airwallex_customer_id)

  def op_new_card(args)
    user = who(args)
    PaymentCard.where(user: user).update_all(status: "replaced")
    @bank.declines.delete(user.airwallex_customer_id)
    give_card(user)
  end

  def op_approve(args)
    user = who(args)
    waiting = CardPayment.where(payer: user, status: "needs_action").where.not(lesson_id: nil).order(:created_at).first&.lesson || UnpaidCharge.owing.where(payer: user).where.not(lesson_id: nil).first&.lesson or return :none
    approval = Payments::Approval.new(waiting, user, now: now)
    intent = approval.start(shown_cents: approval.amount_cents)[:intent_id]
    @bank.approve(intent)
    args[:early] ? @bank.takes(intent) : nil
    approval.finish(intent)
  end

  def op_taken_early(args)
    list = CardPayment.where(status: %w[held needs_action], taken_early_at: nil, payer: @people).where.not(lesson_id: nil).order(:created_at, :id).to_a
    payment = one(list, args[:i]) or return :none
    @bank.takes(payment.intent_id)
    Payments::Sync.new(payment, now: now).call
  end

  # Airwallex lets a hold go by itself, close to the lesson; bad: the card can't be held again.
  def op_hold_drops(args)
    lesson = one(upcoming, args[:i]) or return :none
    before(lesson, args[:hours])
    payment = CardPayment.find_by(lesson_id: lesson.id, status: "held", taken_early_at: nil) or return :none
    @bank.declines << lesson.payer.airwallex_customer_id if args[:bad]
    @bank.intent_becomes(payment.intent_id, "CANCELLED")
    Payments::Sync.new(payment, now: now).call
  end

  # A hold is lost an hour before the lesson and the card is bad, the coach teaches it, and it ends unpaid. Then what is owed goes one of the ways it can.
  def op_unpaid(args)
    payment = nil
    lesson = one(upcoming.select { |l| l.starts_at > now + 2.hours && Lessons::Payment.new(l, now: now).card_cents.positive? }, args[:i]) or return :none
    before(lesson, 1)
    payment = CardPayment.find_by(lesson_id: lesson.id, status: "held", taken_early_at: nil) or return :none
    @bank.declines << lesson.payer.airwallex_customer_id
    @bank.intent_becomes(payment.intent_id, "CANCELLED")
    Payments::Sync.new(payment, now: now).call
    jobs
    check
    Payments::AnswerLostHold.new(Lesson.find(lesson.id), teach: true, by: @mia.user, now: now).call if LostHold.answerable.exists?(lesson_id: lesson.id)
    go_to(lesson.ends_at + 10.minutes)
    check
    charge = UnpaidCharge.owing.find_by(lesson_id: lesson.id) or return :none
    travel 5.minutes
    if args[:then].start_with?("cover")
      Payments::Unpaid.cover(charge, by: @staff, now: now)
      check
    end
    if args[:then].end_with?("pay")
      @bank.declines.delete(lesson.payer.airwallex_customer_id)
      Payments::Unpaid.pay(lesson.payer, now: now)
    end
    Payments::Unpaid.mark_paid(charge, to: args[:then], by: @staff, now: now) if %w[hicoach coach].include?(args[:then])
    @bank.declines.delete(lesson.payer.airwallex_customer_id)
  end

  # Staff decide that the card gets money back, Airwallex refuses the refund, and staff settle it by hand or send it again.
  def op_hand_back(args)
    lesson = one(upcoming.select { |l| Lessons::Payment.new(l, now: now).card_cents.positive? }, args[:i]) or return :none
    go_to(lesson.ends_at + 20.minutes)
    lesson = Lesson.find(lesson.id)
    return :none unless lesson.card_payments.any? { _1.status == "charged" } && lesson.disagreement.nil?

    @bank.refuse_refund = true
    Disagreements::Write.new(lesson, user: lesson.payer, side: "student", text: "It was short.", now: now).call
    travel 6.minutes
    jobs
    disagreement = Disagreement.find_by!(lesson_id: lesson.id)
    label, choice = one(Disagreements::Decide.choices(disagreement, now: now).select { _1[1].start_with?("refunded") }, args[:i]) || (return :none)
    (@decided ||= {})[lesson.id] = label
    @staff_said = [ lesson.id, label ]
    Disagreements::Decide.new(disagreement, choice: choice, decision: "It was.", by: @staff, now: now).call
    jobs
    CardRefundsJob.perform_now
    check
    refund = CardRefund.where(status: "failed", settled_at: nil).order(:created_at).last or return :none
    go_to(refund.updated_at + 1.hour + 1.minute)
    check
    @bank.refuse_refund = false
    refund = CardRefund.where(status: "failed", settled_at: nil).order(:created_at).last or return :none
    return Payments::SendRefund.again!(refund, by: @staff) if args[:again]

    Payments::SendRefund.by_hand!(refund, note: "Paid back by PayNow", by: @staff, now: now)
  end

  # On 29 February a lesson close by is cancelled.
  def op_leap_cancel(args)
    leap = Time.find_zone!(ZONE).local(2028, 2, 29, 8, 30)
    return :none if now > leap + 12.hours || @world[:start] < "2028"

    go_to(leap)
    lesson = one(upcoming, args[:i]) or return :none
    args[:coach] ? op_coach_cancels(i: args[:i], before: nil, why: "student_asked", later: false) : op_cancel(i: args[:i], before: nil, later: false)
  end

  def op_down(args)
    @up_at = now if @bank.down && !args[:on]
    @bank.down = args[:on]
  end

  def op_pay_now(args) = Payments::Unpaid.pay(who(args), now: now)

  def op_cover(args)
    charge = one(UnpaidCharge.owing.order(:created_at).to_a, args[:i]) or return :none
    Payments::Unpaid.cover(charge, by: @staff, now: now)
  end

  def op_mark_paid(args)
    charge = one(UnpaidCharge.owing.order(:created_at).to_a, args[:i]) or return :none
    Payments::Unpaid.mark_paid(charge, to: args[:to], by: @staff, now: now)
  end

  def op_withdraw(_args)
    Coach::Withdraw.new(@mia, now: now).call
    day = now.in_time_zone(ZONE).to_date
    go_to((day + (7 - day.cwday) % 7).in_time_zone(ZONE) + 10.5.hours) if day.cwday >= 5
    Payouts::Approve.new(staff: @staff, now: now).call if Payouts::List.new(now: now).ready.any?
  end

  def op_holiday(args)
    from = now.in_time_zone(ZONE).to_date + args[:day]
    Holidays::Set.new(@mia, starts_on: from, ends_on: from + args[:days], now: now).call
  end

  def op_holiday_off(_args)
    holiday = CoachHoliday.where(coach_profile: @mia).order(:created_at).last or return :none
    Holidays::Change.new(holiday, now: now).call
  end

  def op_make_up(args)
    weeks = @people.flat_map { |user| SkippedWeeks.for_user(User.find(user.id), now: now).map { [ user, _1 ] } }
    user, week = one(weeks, args[:i]) || (return :none)
    ask = Data.define(:go).new(go: ->(shown) { SkippedWeeks::Ask.new(User.find(user.id), week, times: [ start_of(args) ], now: now, shown_cents: shown) })
    shown = ask.go[nil].shown_cents
    made = ask.go[shown].call
    lesson = mine.where.not(make_up_series_id: nil).order(:created_at).last
    card = Lessons::Payment.new(lesson, now: now).card_cents
    wrong "Nobody is held for another amount than the one shown (Charging and credits, 13)", "make-up at #{shown} shown, the card pays #{card}" if shown && shown != card
    travel 1.minute
    args[:yes] ? Requests::AcceptBooking.new(@mia, lesson, now: now).call : Requests::DeclineBooking.new(@mia, lesson, now: now).call
    made
  end

  def op_wait(_args) = nil

  # --- running one ---------------------------------------------------------------------------------------------

  REFUSED = [ Requests::Refused, Admin::Refused, PromoCodes::Refused, Payments::Unavailable ].freeze

  # {signature => [rule, details, the story as it went]}: every untrue thing found, each kind once.
  def run_story(world, ops)
    @found = {}
    ActiveRecord::Base.transaction(requires_new: true, joinable: false) do
      open_world(world)
      begin
        ops.each { |op| play(op) }
        @bank.down = false
        @bank.refuse_refund = false
        @log << "#{stamp} the end: three weeks go by"
        go_to(now + 21.days)
        check(over: true)
        read_around
        count_rare
      rescue StandardError => e
        raise if ENV["RAISE"]
        wrong("#{e.class} #{e.message.lines.first.to_s.gsub(/[0-9a-f-]{36}/, 'ID').strip[0, 200]} at #{e.backtrace.find { _1.include?('/app/') }&.then { |l| l[%r{app/.*}] }}", e.backtrace.grep(%r{/app/|stories|words}).first(12).join("\n"))
      end
      close_world
      raise ActiveRecord::Rollback
    end
    @found
  ensure
    travel_back
  end

  # What really happened, so that nothing is called tested that never came up.
  def count_rare
    t = (@tally ||= Hash.new(0))
    charged = CardPayment.where(payer: @people, status: "charged").where.not(lesson_id: nil).includes(lesson: %i[fee cancellation]).to_a
    t["stories"] += 1
    t["lessons charged to a card"] += charged.size
    changed = @world[:fee_on] && t(@world[:start]).beginning_of_day + @world[:fee_on].days
    if changed
      t["fee change: stories"] += 1
      t["fee change: lessons booked before and charged after it"] += charged.count { _1.lesson.created_at < changed && _1.settled_at.to_i > changed.to_i }
      t["fee change: lessons charged at the new fee"] += charged.count { _1.lesson.fee&.flat_cents == 150 }
      t["fee change: packages bought before it with credit used after"] += PackagePurchase.packages.paid.where(coach_profile: @mia, created_at: ...changed).count { |b| b.coach_earnings.any? { _1.earned_at > changed } }
      t["fee change: packages bought at the new fee"] += PackagePurchase.packages.paid.where(coach_profile: @mia).count { _1.fee.flat_cents == 150 }
    end
    owed = UnpaidCharge.where(payer: @people).to_a
    t["lessons that ended unpaid"] += owed.size
    t["staff had HiCoach pay the coach (cover)"] += owed.count(&:covered?)
    t["staff marked paid to HiCoach"] += owed.count { _1.paid_to == "hicoach" }
    t["staff marked paid to the coach"] += owed.count { _1.paid_to == "coach" }
    t["owed and paid by card later"] += owed.count { _1.paid? && _1.paid_to.nil? }
    refunds = CardRefund.all.to_a
    t["refunds to a card"] += refunds.size
    t["refunds that failed and were settled by hand"] += refunds.count(&:settled_by_hand?)
    bought = PackagePurchase.packages.paid.where(coach_profile: @mia).to_a
    t["packages paid by PayNow"] += bought.count(&:paynow?)
    t["packages paid by card"] += bought.count { !_1.paynow? }
    t["packages renewed by themselves"] += bought.count { _1.renewed_from_id }
    leap = ->(at) { at && at.in_time_zone(ZONE).then { _1.month == 2 && _1.day == 29 } }
    t["29 Feb: lessons that day, charged or paid with credit"] += mine.where(status: "completed").count { leap[_1.starts_at] }
    t["29 Feb: lessons cancelled that day"] += Cancellation.all.count { leap[_1.cancelled_at] }
    t["29 Feb: packages bought or credit ending that day"] += bought.count { leap[_1.created_at] } + CreditBatch.where(payer: @people).count { |b| b.expires_on&.month == 2 && b.expires_on&.day == 29 }
    t["money taken early"] += CardPayment.where.not(taken_early_at: nil).count
    t["weather"] += WeatherReport.count + Cancellation.where(reason: "weather").count
    t["coach's no-show"] += Cancellation.where(reason: "coach_no_show").count
    t["promo code on a lesson that was charged"] += charged.count { _1.lesson.promo_code_id }
    t["lessons with a distance charge, charged"] += charged.count { _1.lesson.surcharge_cents.positive? }
    t["lessons paid partly by credit, partly by card"] += charged.count { _1.lesson.reserved_credit_minutes.positive? }
    t["withdrawals paid"] += Withdrawal.where(status: "paid").count
    t["pushes read"] += @push.sent.size
    t["disagreements decided"] += Disagreement.where.not(decided_at: nil).count
  end

  def stamp = now.in_time_zone(ZONE).strftime("%a %-d %b %H:%M")

  def play(op)
    go_to(now + op.wait.minutes)
    @log << "#{stamp} #{op}"
    begin
      done = send("op_#{op.name}", op.args)
      @log[-1] += " (nothing to do)" if done == :none
      @log[-1] += " -> done #{stamp}" unless done == :none
      (@did ||= Hash.new(0))[op.name] += 1 unless done == :none
    rescue *REFUSED => e
      @log[-1] += " -> refused: #{e.message}"
      (@refused_ops ||= Hash.new(0))[op.name] += 1
      (@why ||= Hash.new(0))["#{op.name}: #{e.message[0, 90].gsub(/\d+/, '#')}"] += 1
    end
    @log.concat(tell_all) if ENV["TELL"]
    check(settled: false)
    read_around unless @bank.down
  end

  def tell_all
    mine.order(:starts_at).map do |l|
      "      #{l.payer.name[0, 3]} #{l.starts_at.in_time_zone(ZONE).strftime('%-d %b %H:%M')} #{l.duration_minutes}m #{l.status} credit=#{l.credit_uses.map { "#{_1.minutes}#{_1.status[0, 4]}" }} code=#{l.promo_code&.code} km=#{l.surcharge_cents} cards=#{l.card_payments.sort_by(&:created_at).map { |p| "#{p.status}:#{p.amount_cents}/#{p.charged_cents}" }} owed=#{l.unpaid_charge&.then { |u| "#{u.amount_cents} #{u.paid_to} #{u.paid?} cov=#{u.covered?}" }} earned=#{CoachEarning.where(lesson_id: l.id).pluck(:source, :amount_cents)}"
    end + CreditBatch.where(payer: @people).order(:created_at).map { |b| "      batch #{b.payer.name[0, 3]} #{b.source} #{b.minutes} left #{b.left_minutes} back #{b.paid_back_minutes}" }
  end

  def wrong(rule, details, sign = rule)
    sign = sign.gsub(/\d+(\.\d+)?/, "N").gsub(/\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)\b/, "D").gsub(/\bN (Jan|Feb|Mar|Apr)\b/, "DAY").gsub(/\b(Ann|Ben|Kit)\b/, "NAME").gsub(/\b(HC|MIA)[A-Z]+/, "CODE")
    return if @found.key?(sign)

    @found[sign] = [ rule, "#{stamp}: #{details}", @log.last(40) + (ENV["TELL"] ? [] : tell_all) ]
  end

  # --- what must always be true --------------------------------------------------------------------------------

  def price(lesson, minutes) = (lesson.rate_cents * minutes + 30) / 60
  def off(lesson, cents)
    code = lesson.promo_code or return 0
    o = code.percent_off ? cents * code.percent_off / 100 : code.amount_off_cents
    o = [ o, 8000 ].min if code.coach_profile_id.nil?
    [ o, cents ].min
  end
  def fee_of(lesson) = Fee.find(lesson.fee_id)
  def charge(lesson, due) = due.zero? ? 0 : [ due, minimum(fee_of(lesson)) ].max
  def minimum(f) = (@@least ||= {})[[ f.percent_hundredths, f.flat_cents ]] ||= (1..2000).find { |c| c >= pct(f, c) + f.flat_cents }
  def pct(f, c) = (c * f.percent_hundredths / 10_000r).ceil
  def nets(lesson, due) = (c = charge(lesson, due)).zero? ? 0 : c - pct(fee_of(lesson), c) - fee_of(lesson).flat_cents

  def check(settled: true, over: false)
    (@checks = (@checks || 0) + 1)
    lessons = nil
    read_all
  end

  # Charging and credits 2, 9, 10; Lesson packages.
  def check_credit(lessons)
    CreditBatch.where(coach_profile: @mia).includes(:credit_uses).each do |b|
      taken = b.credit_uses.reject(&:returned?).sum(&:minutes) + b.paid_back_minutes
      wrong "credit is never below zero (Charging and credits, 2)", "#{b.source} #{b.minutes}, taken #{taken}" if taken > b.minutes
    end
    lessons.each do |l|
      uses = l.credit_uses.reject(&:returned?)
      wrong "a lesson never uses more credit than its length (Charging and credits, 1)", "#{title(l)} #{uses.sum(&:minutes)} of #{l.duration_minutes}" if uses.sum(&:minutes) > l.duration_minutes
      wrong "credit used for a lesson is only that lesson's own payer's (9)", title(l) if uses.any? { _1.credit_batch.payer_id != l.payer_id }
      if %w[completed cancelled declined].include?(l.status) && uses.any?(&:reserved?)
        wrong "no credit stays reserved for a lesson that is over or cancelled (What happens to the held amount)", "#{title(l)} #{l.status}"
      end
      wrong "the lesson's own number is the credit it holds", "#{title(l)} says #{l.reserved_credit_minutes}, has #{uses.sum(&:minutes)}" if %w[confirmed waiting_for_coach completed].include?(l.status) && l.reserved_credit_minutes != uses.sum(&:minutes)
    end
    # Credit that is there is kept for what is booked (Charging and credits, 6).
    lessons.select { _1.status == "confirmed" && _1.starts_at > now && _1.rate_cents.positive? && _1.reserved_credit_minutes < _1.duration_minutes }.each do |l|
      next if l.card_payments.any? { |p| p.held? && p.taken_early_at }

      free = CreditBatch.of(payer_id: l.payer_id, coach_profile_id: @mia.id, sport_id: l.sport_id).bookable(now.in_time_zone(ZONE).to_date).includes(:credit_uses)
                        .reject { _1.lesson_id == l.id }.sum(&:left_minutes)
      wrong "free credit is kept at once for the lessons booked (Charging and credits, 6)", "#{title(l)} has #{l.reserved_credit_minutes} of #{l.duration_minutes}, #{free} free" if free.positive?
    end
  end

  def free_outcome?(l)
    return true if l.status == "declined"
    return false unless l.status == "cancelled"
    return true if price(l, l.duration_minutes).zero?

    c = l.cancellation
    !(c.reason == "weather" || (%w[student student_holiday].include?(c.reason) && c.inside_window))
  end

  # The part of the card's price paid as money taken early and split: [price, paid] each.
  def early_parts(l)
    l.credit_uses.select { _1.status == "used" && _1.credit_batch.package_purchase&.card_payment&.lesson_id == l.id }.map do |use|
      bought = use.credit_batch.package_purchase
      [ price(l, use.minutes), [ bought.charged_cents * use.minutes / use.credit_batch.minutes, price(l, use.minutes) ].min ]
    end
  end

  def check_lesson(l, settled)
    over = l.status == "completed" || (%w[cancelled declined].include?(l.status))
    over_for = l.status == "completed" ? now - l.ends_at : (now - (l.cancellation&.cancelled_at || l.updated_at))
    charged = l.card_payments.select { _1.status == "charged" }
    wrong "a card is charged once for a lesson (Charging and credits, 6)", title(l) if charged.size > 1
    return unless over && settled && over_for > 4.minutes && !@bank.down && (@up_at.nil? || now > @up_at + 3.hours)

    open = l.card_payments.select { CardPayment::OPEN_STATUSES.include?(_1.status) }
    unpaid = l.unpaid_charge
    open.reject! { _1.status != "held" && ((unpaid && !unpaid.paid?) || _1.updated_at > now - 20.minutes) }
    wrong "no hold is left for a lesson that is over, cancelled or paid (What happens to the held amount)", "#{title(l)} #{l.status}: #{open.map { [ _1.status, _1.amount_cents ] }}" if open.any?

    used = l.credit_uses.select { _1.status == "used" }.sum(&:minutes)
    entries = CoachEarning.where(lesson_id: l.id).to_a
    if free_outcome?(l)
      wrong "a lesson that isn't charged takes no money (What happens to the held amount)", "#{title(l)} #{charged.map(&:charged_cents)}" if charged.any?
      wrong "a lesson that isn't charged uses no credit", title(l) if used.positive?
      wrong "a lesson that isn't charged pays the coach nothing", "#{title(l)} #{entries.map { [ _1.source, _1.amount_cents ] }}" if entries.any?
      wrong "a lesson that isn't charged owes nothing", title(l) if unpaid && !unpaid.paid?
      return compare_said(l, 0, used)
    end

    trip = l.status == "completed" || l.surcharge_when_no_trip ? l.surcharge_cents : 0
    part = price(l, l.duration_minutes - used)
    early = early_parts(l)
    all_off = off(l, part + early.sum(&:first))
    now_off = (all_off - early.sum { _1 - _2 }).clamp(0, part)
    due = charge(l, part - now_off + trip)
    paid = charged.sum(&:earned_from_cents)
    owed = unpaid && !unpaid.paid? ? unpaid.amount_cents : 0
    outside = unpaid && unpaid.paid_to && unpaid.paid_to != "credit" ? unpaid.amount_cents : 0
    outside = 0 if charged.any?
    if paid + owed + outside != due
      wrong "card money and credit add up to the price less the code, once (Charging and credits, 6; Promo codes, 3)",
            "#{title(l)} #{l.status}: #{used} min of credit, so the card's part is #{due}; #{paid} charged, #{owed} owed, #{outside} settled outside"
    end

    # What the coach gets.
    hicoach = 0
    if l.promo_code&.coach_profile_id.nil? && l.promo_code
      hicoach = nets(l, part + trip) - nets(l, part - now_off + trip) + early.sum { nets(l, _1) - nets(l, _2) }
    end
    by_card = if charged.any? || unpaid&.covered? || unpaid&.paid_to == "hicoach" then nets(l, unpaid&.covered? || unpaid&.paid_to == "hicoach" ? unpaid.amount_cents : paid)
    else 0
    end
    got = entries.group_by(&:source).transform_values { |list| list.sum(&:amount_cents) }
    card_got = got.fetch("lesson_charge", 0) + got.fetch("cancellation_charge", 0)
    wrong "the coach gets the card's part less the fee, once (Fees and payments)", "#{title(l)}: #{card_got}, not #{by_card}" if card_got != by_card
    promo_got = got.fetch("promo_code", 0) + got.fetch("promo_code_returned", 0)
    wrong "HiCoach pays what its own code took off the coach's earning (HiCoach's own code on a lesson, 2)", "#{title(l)}: #{promo_got}, not #{hicoach}" if promo_got != hicoach
    back = -got.fetch("refund", 0)
    to_card = CardRefund.where(card_payment_id: charged.map(&:id)).sum(:amount_cents)
    from_cover = l.disagreement&.outcome == "refunded" && unpaid&.covered? ? nets(l, unpaid.amount_cents) : 0
    wrong "what goes back to the card comes off the coach (Reports and contests)", "#{title(l)}: #{to_card} to the card, #{back} off the wallet" if back != to_card + from_cover
    wrong "no more goes back to a card than it paid", "#{title(l)}: #{to_card} of #{paid}" if to_card > paid
    given_back(l, used, paid, part)
    compare_said(l, paid + owed + outside, used)
  end

  # Weather, waivers and decisions: the credit given back for a lesson is what the rules give, never more than its length.
  def given_back(l, _used, _paid, _part)
    batches = CreditBatch.where(lesson_id: l.id).where.not(source: "taken_early").to_a
    given = batches.sum(&:minutes)
    wrong "credit given back never passes the lesson's length (Weather; Coach-issued credit refunds)", "#{title(l)}: #{given} of #{l.duration_minutes}" if given > l.duration_minutes
    return if l.disagreement&.outcome == "refunded"

    rules = if l.cancellation&.reason == "weather" then l.duration_minutes
    elsif (w = l.weather_report)
      played = l.weather_step_minutes.to_i.zero? ? l.duration_minutes : [ ((w.stopped_at - l.starts_at) / 60.0 / l.weather_step_minutes).ceil * l.weather_step_minutes, l.duration_minutes ].min
      l.duration_minutes - played
    else 0
    end
    got = batches.select { _1.source == "weather" }.sum(&:minutes)
    wrong "weather gives back the lesson's length, or the time not played (Weather)", "#{title(l)}: #{got}, not #{rules}" if got != rules
  end

  # What the cancel page said, against what happened.
  def compare_said(l, card, _used)
    words, at, where = @said.delete(l.id)
    return unless words

    cents = words.scan(/(?:you pay|is charged|the) S\$([\d,.]+\d)(?! (?:already|distance))/).sum { |(s)| (s.delete(",").to_r * 100).to_i }
    cents = card if words.match?(/already taken from the card/)
    wrong "the page says what cancelling costs, and that is what it costs (Cancellations)", "#{title(l)}, #{where} at #{at.in_time_zone(ZONE)}: said \"#{words}\", the card paid or owes #{card}" if cents != card
  end

  # Airwallex and HiCoach agree; the wallet, the payouts and the packages add up.
  def check_money
    return if @bank.down

    taken = @bank.captured.sum(&:last) + @bank.early.values.sum
    recorded = CardPayment.where(status: %w[charged credited]).sum(:charged_cents) + CardPayment.where(status: "held").where.not(taken_early_at: nil).sum(:charged_cents) +
               PackagePurchase.packages.paid.sum(:charged_cents)
    wrong "every cent taken is on record, once", "Airwallex took #{taken}, HiCoach has #{recorded}" if taken != recorded
    bad = wrong_wallets(now)
    wrong "nothing is paid out twice, and the wallet adds up (Payouts and earnings)", bad.first if bad.any?
    PackagePurchase.paid.where(coach_profile: @mia).includes(:credit_batch).each do |p|
      got = p.coach_earnings.where(source: %w[package_upfront package_credit_used package_credit_expired]).sum(:amount_cents)
      f = p.fee
      whole = if p.charged_cents.zero? then 0
      elsif p.package? then p.charged_cents - pct(f, p.charged_cents) - f.package_flat_cents - f.package_hour_cents * p.hours
      else [ p.charged_cents - pct(f, p.charged_cents) - f.flat_cents, 0 ].max
      end
      wrong "a package pays the coach its price less the fee, once (Package money)", "#{got} of #{whole}, recorded #{p.paid_out_cents}" if got > whole || got != p.paid_out_cents
      used = p.credit_batch.credit_uses.select { _1.status == "used" }.sum(&:minutes)
      next if p.upfront? || p.settled?

      least, most = whole * 60 / p.minutes * used / 60, whole * used / p.minutes
      expired = p.expired_minutes.positive?
      wrong "each hour of credit pays the coach its part (Rounding a credit's value)", "#{got} for #{used} of #{p.minutes} min of #{whole}" if !expired && !got.between?(least - 3, most + 1)
      wrong "a package whose credit is all used has paid the coach all of it", "#{got} of #{whole}" if used >= p.minutes && got != whole
    end
  end

  # Promo codes 13, and once for each lesson.
  def check_codes(lessons)
    PromoCodeUse.counted.group(:promo_code_id, :user_id).count.each { |_, n| wrong "a login uses a code once (Promo codes, 13)", n.to_s if n > 1 }
    lessons.each do |l|
      next unless l.promo_code

      payment = Lessons::Payment.new(l, now: now)
      in_all = payment.promo_off_in_all_cents
      most = off(l, price(l, l.duration_minutes))
      wrong "a code comes off one lesson once (Promo codes, 3)", "#{title(l)}: #{in_all} off, the most is #{most}" if in_all > most
    end
  end

  # Every page of every lesson can be written, and says what the card pays.
  def pages(lessons)
    lessons.each do |l|
      page = Student::LessonPage.new(Lesson.find(l.id), l.payer, now: now)
      rows = page.rows.to_h
      page.intro
      l.status == "cancelled" ? page.cancelled_line : nil
      coach = Coach::LessonDetails.new(@mia, Lesson.find(l.id), now: now).call
      paid_line = rows["Payment"]
      next unless paid_line && l.status == "completed" && (charge = l.card_payments.find { _1.status == "charged" })

      said = paid_line.scan(/S\$([\d,.]*\d)/).flatten.map { |s| (s.delete(",").to_r * 100).to_i }
      wrong "the lesson's page says what the card paid", "#{title(l)}: \"#{paid_line}\", charged #{charge.charged_cents}" unless said.include?(charge.charged_cents)
      coach
    end
  end
end
