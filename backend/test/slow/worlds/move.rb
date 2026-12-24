# The first month after the move (MOVE=1): people, cards, credit and lessons as the import makes them from a made-up v1,
# by the import's own commands (import, fill forward, cards, check), live from the first morning. Nobody here is real.
require "bcrypt"
require "#{APP}/test/support/v1_database"
V1Database::ROWS.clear

module Moved
  V = V1Database
  HOURS = [ 0.33, 1, 1.17, 2, 2.75, 3.5, 5.5, 7.08, 10, 4.25 ].freeze
  CARDS_HEAD = "Airwallex consent ID,Airwallex customer ID,Airwallex payment method ID,External Card ID,External customer ID,Migration failure reason,Migration finish time,Is verified,Card issuing country".freeze

  def build_world(coaches:, students:)
    Payments.gateway = @bank = SimBank.new(Random.new(SEED + 77))
    Places.finder = Places::Fake.new
    Trips.meter = @trips = Trips::Fake.new
    ActiveJob::Base.queue_adapter = @queue = SimQueue.new
    Rails.error.subscribe(@errors = SimErrors.new)
    @tennis = Sport.create!(name: "Tennis")
    @staff = User.create!(email: "ops@hicoach.app", name: "Ops")
    StaffMember.create!(email: @staff.email, user: @staff, approves_payouts: true)
    @places = Places::Fake::PLACES.map { |id, (name, address, _)| Place.create!(google_place_id: id, address: "#{name}, #{address}") }
    old_app(coaches, students)
    the_night
    @coaches = coaches.times.map { |i| CoachProfile.find_by!(user: User.find_by!(email: "coach#{i}@example.sg")) }
    @students = students.times.map { |i| User.find_by!(email: "student#{i}@example.sg") }
    @coaches.each_with_index { |c, i| Coach::SaveBankAccount.new(c, bank: "dbs", account_number: format("00123%05d", i), account_name: c.user.name, now: now).call }
    @students.each { |s| (c = customer(s)) && chance(0.25) && (@bank.declines[c] = "insufficient_funds") } # one card in four is refused at first
    note("cards refused at first: #{@bank.declines.size} of #{PaymentCard.count}")
  end

  # --- the old app -------------------------------------------------------------------------------------
  def id(name) = V.id(name)
  def stamps(at = @start - 1.year) = { created_at: at.utc, updated_at: at.utc }

  def old_app(coaches, students)
    hash = BCrypt::Password.create("sim-password-1", cost: 4).to_s
    person = ->(key, email, first, last) { V.add("users", [ { id: id(key), email: email, first_name: first, last_name: last, encrypted_password: hash, confirmed_at: (@start - 1.year).utc }.merge(stamps) ]) }
    V.add("roles", %w[admin coach student].map { { id: id("role-#{_1}"), name: _1 }.merge(stamps) })
    V.add("platform_settings", [ { id: id("late"), key: "late_policy", value: "12" }.merge(stamps) ])
    @taken_slots = Hash.new { |h, k| h[k] = [] }
    @v1 = { charged: {}, credit: Hash.new(0), left: {} }
    @old_rates = coaches.times.map { [ 80, 65.5, 95, 110 ][_1 % 4] }
    coaches.times do |i|
      person.("c#{i}", "coach#{i}@example.sg", "Coach#{i}", World::FIRST[i])
      V.add("users_roles", [ { user_id: id("c#{i}"), role_id: id("role-coach") } ])
      V.add("coaches", [ { id: id("coach-#{i}"), user_id: id("c#{i}"), hourly_rate: @old_rates[i], verified: true, bio: "Tennis." }.merge(stamps) ])
      V.add("schedules", [ { id: id("schedule-#{i}"), coach_id: id("coach-#{i}"), same_time_everyday: true, buffer_time_minutes: 0 }.merge(stamps) ])
      (7..21).each { |h| V.add("daily_availabilities", [ { id: id("hours-#{i}-#{h}"), schedule_id: id("schedule-#{i}"), start_time: Time.utc(2025, 6, 2) + (h - 8).hours, end_time: Time.utc(2025, 6, 2) + (h - 7).hours }.merge(stamps) ]) }
      [ [ 10, 15 ], [ 5, 7 ], [ 3, 0 ] ].each { |n, off| V.add("lesson_packages", [ { id: id("pack-#{i}-#{n}"), name: "Pack #{n}", coach_id: id("coach-#{i}"), credits: n, discount_rate: off }.merge(stamps) ]) }
    end
    @cards = []
    students.times do |i|
      person.("s#{i}", "student#{i}@example.sg", World::FIRST[i % 26], "#{i} Tan")
      V.add("users_roles", [ { user_id: id("s#{i}"), role_id: id("role-student") } ])
      V.add("students", [ { id: id("student-#{i}"), user_id: id("s#{i}"), phone_code: "+65", phone_number: format("9%07d", i) }.merge(stamps) ])
      if chance(0.8) # one in five has no card that moves
        V.add("payment_methods", [ { id: id("card-#{i}"), user_id: id("s#{i}"), provider: "stripe", payment_method_id: "pm_#{i}", brand: "visa", last_4: "4242", expiry_month: 12, expiry_year: 2030, is_default: true, active: true }.merge(stamps) ])
        V.add("stripe_credentials", [ { id: id("stripe-#{i}"), user_id: id("s#{i}"), customer_id: "cus_s#{i}" }.merge(stamps) ])
        @cards << i
      end
      old_lessons(i, i % coaches)
    end
  end

  # A free hour of the coach, on the half hour, from 8 am (v1's slots can't cross 8 am in Singapore).
  def old_slot(coach, minutes, days)
    40.times do
      at = (@start.to_date + days.to_a[@r.rand(days.count)]).in_time_zone + (8 * 60 + 30 * @r.rand(26)).minutes
      next if at < @start + 45.minutes && at + minutes.minutes > @start - 1.hour
      return at.tap { @taken_slots[coach] << [ at, at + minutes.minutes ] } if free?(coach, at, minutes)
    end
    nil
  end
  # Weekly lessons keep their hour in every week.
  def free?(coach, at, minutes) = @taken_slots[coach].none? { |a, b| (-9..9).any? { |w| at < b + w.weeks && at + minutes.minutes > a + w.weeks } }

  def old_booking(key, coach, student, at, minutes, status: "upcoming", credit: false, charged: false, **more)
    cents = credit ? 0 : @old_rates[coach] * minutes / 60.0
    V.add("bookings", [ { id: id("b-#{key}"), coach_id: id("coach-#{coach}"), student_id: id("student-#{student}"), status: status, sub_total: cents.round(2), payment_type: credit ? "credit" : "card",
                          start_at: at.utc, **stamps(at - 4.days) }.merge(more) ])
    (minutes / 60.0).ceil.times { |h| V.add("booking_items", [ { id: id("bi-#{key}-#{h}"), booking_id: id("b-#{key}"), bookable_type: "LessonSession", bookable_id: id("slot-#{key}-#{h}"), price: @old_rates[coach], duration_minutes: [ minutes - h * 60, 60 ].min, **stamps(at - 4.days) } ]) }
    return unless charged
    V.add("payment_transactions", [ { id: id("tx-#{key}"), amount: (cents * 100).round, currency: "sgd", status: "succeeded", transaction_type: "captured", user_id: id("s#{student}"), coach_id: id("coach-#{coach}"), payable_type: "Booking", payable_id: id("b-#{key}"), **stamps(at + 30.minutes) } ])
    @v1[:charged][id("b-#{key}")] = key
  end

  def old_lessons(i, coach)
    # Past ones, all charged or paid with credit.
    @r.rand(4).times { |n| (at = old_slot(coach, 60, -20..-2)) && old_booking("past-#{i}-#{n}", coach, i, at, 60, status: "completed", credit: (c = chance(0.4)), charged: !c) }
    wallet = chance(0.55)
    if wallet
      hours = HOURS[@r.rand(HOURS.size)]
      ends = @start.to_date + (chance(0.3) ? 3 + @r.rand(25) : 60 + @r.rand(200))
      V.add("wallets", [ { id: id("wallet-#{i}"), coach_id: id("coach-#{coach}"), student_id: id("student-#{i}"), available_credits: hours, total_credits: 10, expired_at: Time.utc(ends.year, ends.month, ends.day, 23, 59, 59) }.merge(stamps) ])
      @v1[:left]["student#{i}@example.sg"] = Rational(hours.to_s) * 60
    end
    # Under way as the move is made: v1 takes the money 30 minutes after the start.
    if i < @coaches_n && @start.hour >= 8
      early = i.odd?
      old_booking("now-#{i}", coach, i, @start - (early ? 45 : 15).minutes, 60, charged: early)
      @taken_slots[coach] << [ @start - 1.hour, @start + 1.hour ]
    end
    # Taken ahead of the lesson: one v1 moved after it was charged.
    if chance(0.15) && (at = old_slot(coach, 60, 0..20)) then old_booking("ahead-#{i}", coach, i, at, 60, charged: true) end
    @r.rand(3).times do |n|
      minutes = [ 60, 60, 90, 120, 60 ][@r.rand(5)]
      at = old_slot(coach, minutes, 0..13) or next
      old_booking("single-#{i}-#{n}", coach, i, at, minutes, credit: wallet && chance(0.5), status: chance(0.15) ? "waiting_for_confirmation" : "upcoming")
    end
    return unless chance(0.45)
    # v1 books each week 32 to 56 hours ahead, so the next one is booked only when it is that close.
    minutes = [ 60, 60, 120, 90 ][@r.rand(4)]
    first = old_slot(coach, minutes, 0..6) or return
    credit = wallet && chance(0.6)
    begun = first - (4 + @r.rand(4)).weeks
    booked = first < @start + 48.hours
    hhmm = ->(t) { t.utc.strftime("%H:%M") }
    slots = (0...minutes).step(60).map { |m| { start_time: hhmm.(first + m.minutes), end_time: hhmm.(first + [ m + 60, minutes ].min.minutes) } }
    V.add("recurring_lessons", [ { id: id("weekly-#{i}"), coach_id: id("coach-#{coach}"), student_id: id("student-#{i}"), status: "processing", interval: "weekly", start_time: begun.utc,
                                   next_time: (booked ? first + 1.week : first).utc, recurrence_times: slots.to_json, **stamps(begun - 3.days) } ])
    weeks = (1..2).map { first - _1.weeks }.reverse
    weeks << first if booked
    weeks.each_with_index do |at, n|
      over = at < @start
      old_booking("week-#{i}-#{n}", coach, i, at, minutes, status: over ? "completed" : "upcoming", credit: credit, charged: over && !credit, weekly_repeat: true)
      V.add("recurring_lesson_items", [ { id: id("item-#{i}-#{n}"), status: "paid", booking_id: id("b-week-#{i}-#{n}"), recurring_lesson_id: id("weekly-#{i}"), **stamps(at - 40.hours) } ])
    end
  end

  # --- the night ----------------------------------------------------------------------------------------
  def the_night
    V.build!
    Import::V1::Source.connect!(V.config)
    say = ->(what) { @log.puts what.to_s; puts what.to_s.lines.grep(/NO-GO|passes|left out|written/).first(12) }
    say.(Import::V1::Run.call(write: true))
    say.(Import::V1::FillForward.call(write: true))
    say.(Import::V1::Cards.call(list: cards_list, write: true))
    check = Import::V1::Checks.call
    say.(check)
    wrong!("the go or no-go check says no: #{check}") unless check.go?
    @old = V1Import.where(v1_table: "bookings", v2_table: "lessons").pluck(:v1_id, :v2_id).to_h
    @done_before = Lesson.where(id: @old.values).where.not(status: Lesson::OPEN_STATUSES).pluck(:id).to_set
    @charged_before = @v1[:charged].filter_map { |v1, _| @old[v1] }
    wrong!("#{@v1[:charged].size} bookings were charged in the old app, #{@charged_before.size} came over") if @charged_before.size != @v1[:charged].size
    ahead = Lesson.where(id: @charged_before, status: Lesson::OPEN_STATUSES).count
    puts "MOVE #{V1Import.where(v1_table: 'bookings').where.not(v2_id: nil).count} bookings, #{@charged_before.size} charged before (#{ahead} still to end), #{RecurringSeries.count} weekly, #{CreditBatch.sum(:minutes)} min of credit, #{PaymentCard.count} cards of #{User.count - 1 - @coaches_n}"
    if ENV["PLANT"] # the check must find both: a lesson the old app charged that nobody marked, and half an hour of credit too much
      Lesson.where(id: @charged_before, status: "confirmed", payer_id: PaymentCard.select(:user_id)).order(:starts_at).first.update_columns(paid_in_old_app: nil)
      CreditBatch.where(source: "moved").order(:id).first.increment!(:minutes, 30)
    end
    # The credit, from v1's hours and not from the import: what is left after what v1's own credit lessons hold. Card lessons can have
    # taken some of it since (the fill forward), and that is counted back.
    @v1[:left].each do |email, minutes|
      u = User.find_by!(email: email)
      batches = CreditBatch.where(payer: u, source: "moved")
      v1_credit = V1Database::ROWS["bookings"].select { |b| b[:payment_type] == "credit" && b[:status] != "completed" }.map { _1[:id] }
      held = CreditUse.where(credit_batch: batches, status: "reserved").where.not(lesson_id: @old.values_at(*v1_credit).compact).sum(:minutes)
      free = batches.sum(:minutes) - CreditUse.where(credit_batch: batches, status: "reserved").sum(:minutes)
      wrong!("#{email} had #{minutes.to_f.round(1)} min in the old app, and has #{free} free + #{held} on lessons") if ((free + held) - minutes).abs > Rational(1, 2)
    end
  end

  def cards_list
    rows = @cards.map do |i|
      customer, consent = "cus_sims#{format('%06d', i)}", "cst_sims#{format('%06d', i)}"
      @bank.consent_becomes(consent, "VERIFIED", customer_id: customer)
      [ consent, customer, "mtd_sims#{format('%06d', i)}", "pm_#{i}", "cus_s#{i}", "NULL", "2027-02-20T03:00:00Z", "TRUE", "SG" ].join(",")
    end
    [ CARDS_HEAD, *rows ].map { "#{_1}\r\n" }.join
  end

  # --- every day after it ---------------------------------------------------------------------------------
  # What the old app charged is never charged again, in any way.
  def one_lesson(l, earned, codes)
    return @counts[[ "under way at the move, no card: nobody pays", l.status ]] += 1 if nobody_pays?(l, earned)
    return super unless @charged_before.include?(l.id) || @done_before.include?(l.id)
    taken = l.card_payments.sum { @bank.book[_1.intent_id]&.taken.to_i }
    held = l.card_payments.select { @bank.status(_1.intent_id) == "REQUIRES_CAPTURE" }.size
    credit = l.credit_uses.reject { _1.status == "returned" }.sum(&:minutes)
    money = earned.sum(&:amount_cents)
    wrong!("#{name_of(l)} was paid in the old app: #{taken} taken, #{held} held, #{l.unpaid_charge&.amount_cents.inspect} owed, #{credit} min of credit, #{money} to the coach") if taken.positive? || held.positive? || l.unpaid_charge || credit.positive? || money != 0
    @counts[[ "charged in the old app", l.status ]] += 1
  end

  # A lesson under way at the move that the old app hadn't charged, whose payer has no card when it ends: nothing is charged and
  # the coach gets nothing (docs/decisions-to-check.md, M114). Change this when Joshua answers otherwise.
  def nobody_pays?(l, earned)
    l.starts_at < @start && l.ends_at > @start && @old.value?(l.id) && l.card_payments.none? && l.unpaid_charge.nil? && earned.empty? &&
      l.credit_uses.none? && !@charged_before.include?(l.id) && PaymentCard.where(user_id: l.payer_id, created_at: ..l.ends_at).none?
  end

  def check_lessons(since) = super(Time.at(0))

  # Every coach asks for their money every week.
  def sunday
    live_coaches.each { |c| call(:post, coach_user(c), "coach/withdrawals") if Coach::Wallet.available_cents(c, now).positive? }
    super
  end

  def initialize(coaches:, **o)
    @coaches_n = coaches
    super
  end
end
Sim.prepend(Moved)
