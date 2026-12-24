# The real size after a year (REAL=1): 58 coaches and about 1,500 students, with 12 months behind them, and then days of
# usual life on top with the clock of every job. The 12 months are written straight into the tables, with Airwallex's books
# to match, because living them would take days. The checks at the end of each day go over all of it, so a sum that is wrong
# in the history shows too.
#
# For each job it prints how long its slowest run took here, how many questions it asked the database and how many times it
# asked Airwallex. The stand-in answers at once; WAIT (0.8 s, a guess, not measured) is counted for each time in "with Airwallex".
module RealSize
  WAIT = ENV.fetch("WAIT", "0.8").to_f
  WEEKS = 52
  # Lessons are in the evening and at the weekend.
  HOURS = (0..6).to_h { |d| [ d, d.zero? || d == 6 ? [ 8, 9, 9, 10, 10, 11, 12, 14, 15, 16, 16, 17, 17, 18 ] : [ 7, 8, 10, 15, 16, 17, 18, 18, 19, 19, 20, 20 ] ] }.freeze

  def build_world(coaches:, students:)
    super
    began = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    @rows, @made, @cards = Hash.new { |h, k| h[k] = [] }, 0, {}
    @fee_id = Fees.now.id
    @rate = fee_of(@fee_id)
    @coaches.each_with_index { |c, i| a_year(c, i) }
    # What others point to goes first.
    first = %w[payment_cards recurring_series lessons package_purchases credit_batches withdrawals conversations]
    @rows.keys.sort_by { first.index(_1) || first.size }.each { write(_1, @rows[_1]) }
    ActiveRecord::Base.connection.execute("ANALYZE")
    puts "HISTORY #{@rows.map { |t, r| "#{t} #{r.size}" }.join(', ')}; taken #{@bank.book.values.sum(&:taken)}, in #{(Process.clock_gettime(Process::CLOCK_MONOTONIC) - began).round} s"
    $stdout.flush
    @rows = nil
  end

  def new_id = Digest::MD5.hexdigest("history-#{SEED}-#{@made += 1}").then { "#{_1[0, 8]}-#{_1[8, 4]}-#{_1[12, 4]}-#{_1[16, 4]}-#{_1[20, 12]}" }
  def row(table, at, **values) = { id: new_id, created_at: at, updated_at: at }.merge(values).tap { @rows[table] << _1 }

  # Rows of one table can have different columns: those with the same go together.
  def write(table, rows)
    model = Class.new(ActiveRecord::Base) { self.table_name = table.to_s; self.inheritance_column = nil }
    rows.group_by(&:keys).each_value { |same| same.each_slice(2000) { |some| model.insert_all!(some, record_timestamps: false) } }
  end

  def a_year(coach, i)
    theirs = @students.each_index.select { _1 % @coaches.size == i }.map { |n| [ @students[n], n ] }
    theirs.each { |s, n| a_person(coach, s, n) }
    theirs.select! { |s, _| @cards[s.id] } # nobody without a card has a lesson
    place, sport = @places[i % @places.size], coach.coach_sports.order(:created_at, :id).first
    pack = Package.where(coach_profile: coach, hours: 10).first
    slots = HOURS.flat_map { |d, hours| hours.map { [ d, _1 ] } }.shuffle(random: @r).uniq.first(16 + @r.rand(9))
    weekly = slots.first(7).each_with_index.to_h { |(d, h), k| [ [ d, h ], theirs[k] ] }
    series = weekly.to_h { |(d, h), (s, _)| [ [ d, h ], a_series(coach, sport, place, s, d, h) ] }
    others = theirs.drop(weekly.size)
    earned, @credit = [], {}
    sunday = @start.to_date.beginning_of_week(:sunday)
    (-WEEKS..3).each do |w|
      slots.sort.each_with_index do |(d, h), k|
        starts = (sunday + w.weeks + d).in_time_zone.change(hour: h)
        next if starts.between?(@start - 70.minutes, @start + 1.hour) || starts > @start + 4.weeks - 1.day
        s, n = weekly[[ d, h ]] || (chance(w >= 1 ? 0.4 : 0.85) && w < 2 ? others[(k + w * 5) % others.size] : nil)
        a_lesson(coach, sport, place, pack, s, n, starts, series[[ d, h ]], earned) if s
      end
    end
    pay_out(coach, earned)
  end

  def a_person(coach, s, n)
    since = @start - WEEKS.weeks - 3.days
    row("coach_students", since, coach_profile_id: coach.id, payer_id: s.id, learner_id: learner(s).id, joined_on: since.to_date)
    talk = row("conversations", since, coach_profile_id: coach.id, person_id: s.id, last_message_at: @start - 1.day, coach_read_at: @start - 1.hour, person_read_at: @start - 1.hour)
    60.times { |m| by = m.even? ? "person" : "coach"; row("messages", since + (m * 6).days, conversation_id: talk[:id], sent_by: by, sender_id: m.even? ? s.id : coach.user_id, body: "See you at the court, message #{m}.") }
    return if n % 12 == 5 # no card
    s.update_columns(airwallex_customer_id: "cus_h#{n}")
    @bank.consent_becomes("cst_h#{n}", "VERIFIED", customer_id: "cus_h#{n}")
    @cards[s.id] = row("payment_cards", since, user_id: s.id, consent_id: "cst_h#{n}", payment_method_id: "mtd_h#{n}", brand: "visa", last4: "4242", expiry_month: 12, expiry_year: 2030, status: "active", issuer_country: "SG")[:id]
  end

  def a_series(coach, sport, place, s, day, hour)
    since = @start - WEEKS.weeks - 2.days
    row("recurring_series", since, coach_profile_id: coach.id, sport_id: sport.sport_id, learner_id: learner(s).id, payer_id: s.id, weekday: day.zero? ? 7 : day, start_minute: hour * 60, duration_minutes: 60, repeats: "weekly",
        status: "active", starts_on: since.to_date, location_name: place.address, rate_cents: sport.hourly_rate_cents, cancellation_window_hours: coach.cancellation_window_hours, court_booker: "coach",
        lessons_created_until: @start.to_date + 27, weather_step_minutes: coach.weather_step_minutes, place_id: place.id)[:id]
  end

  def a_lesson(coach, sport, place, pack, s, n, starts, series, earned)
    ends, booked = starts + 1.hour, [ starts - 12.days, @start - 1.day ].min
    card, past = @cards[s.id], ends < @start
    credit = n % 10 < 3
    off = past && chance(0.12)
    batch = credit && !off ? credit_for(coach, sport, pack, s, starts, past, earned) : nil
    l = row("lessons", booked, coach_profile_id: coach.id, sport_id: sport.sport_id, learner_id: learner_id(s), payer_id: s.id, recurring_series_id: series, series_usual_starts_at: series && starts, starts_at: starts, ends_at: ends,
            location_name: place.address, place_id: place.id, court_booker: "coach", status: off ? "cancelled" : past ? "completed" : "confirmed", created_via: series ? "series" : "student_booking", rate_cents: sport.hourly_rate_cents,
            cancellation_window_hours: coach.cancellation_window_hours, weather_step_minutes: coach.weather_step_minutes, reserved_credit_minutes: batch ? 60 : 0, fee_id: @fee_id)
    l[:updated_at] = off ? starts - 4.days : ends + 3.minutes if past
    row("lesson_events", booked, lesson_id: l[:id], user_id: s.id, kind: "made", at: booked, data: { status: "waiting_for_coach", created_via: l[:created_via] })
    row("lesson_events", booked, lesson_id: l[:id], user_id: coach.user_id, kind: "accepted", at: booked, data: { from: "waiting_for_coach" })
    tell(coach.user_id, "booking_requested", l, booked, "coach")
    tell(s.id, "booking_accepted", l, booked, "student")
    if past && !off then [ s.id, coach.user_id ].each { row("reminders", starts - 3.hours, kind: "lesson_reminder", record_id: l[:id], user_id: _1, reminded_at: starts - 3.hours) } end
    if off
      at = starts - 4.days
      row("cancellations", at, lesson_id: l[:id], cancelled_by_id: s.id, reason: "student", inside_window: false, cancelled_at: at)
      row("lesson_events", at, lesson_id: l[:id], user_id: s.id, kind: "cancelled", at: at, data: { reason: "student" })
      tell(coach.user_id, "lesson_cancelled_by_student", l, at, "coach")
    end
    if batch
      row("credit_uses", booked, credit_batch_id: batch[:row][:id], lesson_id: l[:id], minutes: 60, status: past ? "used" : "reserved")
      use(batch, coach, l, ends + 3.minutes, earned) if past
    elsif starts - 6.days < @start then pay(coach, l, s, card, price(l[:rate_cents], 60), starts, ends, off, past, earned)
    end
  end

  def learner_id(s) = (@learner_ids ||= {})[s.id] ||= learner(s).id
  def tell(user, kind, l, at, side) = row("notifications", at, user_id: user, kind: kind, lesson_id: l[:id], side: side, read_at: at + 1.hour, title: kind.humanize, body: "About the lesson.", data: { starts_at: l[:starts_at].iso8601, ends_at: l[:ends_at].iso8601 })

  # Held 6 days before, taken at the end, let go when it was cancelled.
  def pay(coach, l, s, card, cents, starts, ends, off, past, earned)
    held = starts - 6.days
    intent = "int_h#{@made += 1}"
    state = off ? "released" : past ? "charged" : "held"
    done = off ? starts - 4.days : ends + 3.minutes
    row("card_payments", held, lesson_id: l[:id], payer_id: s.id, payment_card_id: card, intent_id: intent, amount_cents: cents, status: state, held_at: held,
        **(state == "held" ? {} : { settled_at: done, updated_at: done }), **(state == "charged" ? { charged_cents: cents } : {}))
    @bank.lived(intent, s, cents, held: held, taken: (done if state == "charged"), let_go: off)
    earned << [ row("coach_earnings", done, coach_profile_id: coach.id, lesson_id: l[:id], amount_cents: @rate.coach(cents), source: "lesson_charge", earned_at: done), ends + 48.hours ] if state == "charged"
  end

  # The student's 10 hours, bought again when they are used up. One to come is paid by card when none is left.
  def credit_for(coach, sport, pack, s, starts, past, earned)
    b = @credit[s.id]
    if b.nil? || b[:left].zero?
      return nil unless past
      at, intent, cents = starts - 13.days, "int_h#{@made += 1}", pack.price_cents
      upfront = @students.index(s).odd?
      share = @rate.pack(cents, 10)
      p = row("package_purchases", at, package_id: pack.id, coach_profile_id: coach.id, sport_id: sport.sport_id, payer_id: s.id, hours: 10, price_cents: cents, expiry_weeks: 78, payout: upfront ? "upfront" : "per_lesson", status: "paid",
              intent_id: intent, paid_at: at, charged_cents: cents, paid_out_cents: upfront ? share : 0, earned_minutes: upfront ? 600 : 0, settled_at: (at if upfront), fee_id: @fee_id, told_at: at)
      b = @credit[s.id] = { left: 600, share: share, sent: 0, bought: p, upfront: upfront,
                            row: row("credit_batches", at, payer_id: s.id, coach_profile_id: coach.id, sport_id: sport.sport_id, source: "package", minutes: 600, added_at: at, expires_on: at.to_date + 78.weeks, package_purchase_id: p[:id]) }
      @bank.lived(intent, s, cents, held: at, taken: at)
      earned << [ row("coach_earnings", at, coach_profile_id: coach.id, package_purchase_id: p[:id], amount_cents: share, source: "package_upfront", earned_at: at), at ] if upfront
    end
    b[:left] -= 60
    b
  end

  # An hour is a tenth of the coach's share, rounded down, and the last hour has the cents left over (spec, "Rounding a credit's value").
  def use(b, coach, l, at, earned)
    return if b[:upfront]
    cents = b[:left].zero? ? b[:share] - b[:sent] : b[:share] / 10
    b[:sent] += cents
    b[:bought].merge!(paid_out_cents: b[:sent], earned_minutes: 600 - b[:left], settled_at: (at if b[:left].zero?), updated_at: at)
    earned << [ row("coach_earnings", at, coach_profile_id: coach.id, lesson_id: l[:id], package_purchase_id: b[:bought][:id], amount_cents: cents, source: "package_credit_used", earned_at: at), l[:ends_at] + 48.hours ]
  end

  # Asked for every Thursday evening, paid on Sunday.
  def pay_out(coach, earned)
    account = CoachBankAccount.find_by!(coach_profile_id: coach.id)
    waiting = earned.sort_by(&:last)
    (-WEEKS..-1).each do |w|
      asked = (@start.to_date.beginning_of_week(:sunday) + w.weeks + 4).in_time_zone.change(hour: 20)
      sent = (asked.to_date + 3).in_time_zone.change(hour: 10)
      break if sent > @start - 1.day
      ready = waiting.take_while { _1.last <= asked }
      waiting = waiting.drop(ready.size)
      next if ready.empty?
      cents = ready.sum { _1.first[:amount_cents] }
      r = row("withdrawals", asked, coach_profile_id: coach.id, amount_cents: cents, requested_at: asked, paid_on: sent.to_date, status: "paid", updated_at: sent)
      ready.each { _1.first[:withdrawal_id] = r[:id] }
      request = new_id
      out = @bank.sent_before("tfr_h#{@made += 1}", recipient: account.recipient_id, cents: cents, request: request)
      row("payouts", sent, withdrawal_id: r[:id], staff_id: @staff.id, amount_cents: cents, recipient_id: account.recipient_id, bank: "dbs", last4: account.last4, request_id: request, airwallex_id: out, status: "paid", airwallex_status: "PAID", paid_at: sent)
    end
    # insert_all wants the same columns in rows that go together.
    earned.each { |e, _| e[:withdrawal_id] ||= nil }
  end

  # --- the clock ------------------------------------------------------------------------------------------
  def run_job(name)
    return super if @timing
    @timing, calls, asked = true, @bank.asked, 0
    began = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    ActiveSupport::Notifications.subscribed(->(*, sql) { asked += 1 unless sql[:cached] || sql[:name] == "SCHEMA" }, "sql.active_record") { super }
  ensure
    if began
      @timing = false
      (@clock ||= Hash.new { |h, k| h[k] = [] })[name.to_s] << [ Process.clock_gettime(Process::CLOCK_MONOTONIC) - began, asked, @bank.asked - calls, Time.current ]
    end
  end

  def report
    puts format("%-26s %6s %9s %9s %8s %7s %10s  %s", "JOB", "runs", "usual s", "slowest s", "queries", "to bank", "with bank", "when")
    @clock.sort_by { |_, runs| -runs.map { _1[0] + _1[2] * WAIT }.max }.each do |name, runs|
      s, asked, calls, at = runs.max_by { _1[0] + _1[2] * WAIT }
      puts format("%-26s %6d %9.2f %9.2f %8d %7d %10.1f  %s", name, runs.size, runs.map(&:first).sort[runs.size / 2], s, asked, calls, s + calls * WAIT, at.in_time_zone.strftime("%a %H:%M"))
    end
    super
  end
end

class SimBank
  def lived(id, person, cents, held:, taken: nil, let_go: false)
    customer = person.airwallex_customer_id
    @intents[id] = Payments::Intent.new(id: id, status: taken ? "SUCCEEDED" : let_go ? "CANCELLED" : "REQUIRES_CAPTURE", customer_id: customer, consent_id: customer.sub("cus", "cst"), amount_cents: cents, issuer_country: "SG")
    @book[id] = Book.new(id, customer, "history", cents, held, taken ? cents : 0, taken, let_go, 0)
    return unless taken
    @captured << [ id, cents ]
    @balance += cents
    (@lines ||= []) << [ id, "PAYMENT", cents, (cents * BigDecimal("0.033")).round + 50, taken ]
  end

  def sent_before(id, recipient:, cents:, request:)
    @payouts[id] = { recipient_id: recipient, amount_cents: cents, request_id: request, reference: "HiCoach", state: "PAID", failure_reason: nil }
    @balance -= cents
    id
  end

  # How many times HiCoach asked Airwallex for something: every one of them goes through check!.
  def asked = @asked.to_i
  def check! = (@asked = asked + 1; super)
end
Sim.prepend(RealSize)
