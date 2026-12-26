require "test_helper"

# Joshua, 12 Dec 2026: "Charges should no longer be possible" for an account that is switched off
# (spec, "Accounts that are switched off"). Switching off cancels what the account has booked, free,
# and no card of it is held or charged while it is off.
class SwitchedOffTest < ActiveJob::TestCase
  # Sat 12 Dec 2026, 8:45 am Singapore time: the sample world's "now".
  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)
  def daniel = users(:daniel)
  def sarah = users(:sarah_koh)

  setup { travel_to now }

  def switch_off(user) = Admin::AccountSwitches.off(user, reason: "Asked to be shut out", by: users(:nina), now: Time.current)
  def switch_on(user) = Admin::AccountSwitches.on(user, by: users(:nina), now: Time.current)

  # Off with nothing closed: a lesson that got past the switching off.
  def only_mark_off(user) = user.update_columns(switched_off_at: Time.current)

  PAYMENT_JOBS = [ CardHoldsJob, CardChargesJob, ClassPaymentsJob ].freeze

  # The jobs, at a time: the every-minute one that closes what a switched-off account still has, then
  # the 5-minute ones that hold and charge cards.
  def run_jobs(at = nil, jobs: [ LapseRequestsJob, *PAYMENT_JOBS ])
    travel_to at if at
    jobs.each(&:perform_now)
  end

  def lesson_for(learner = :sarah_koh, starts_at: t("2026-12-15 10:00"), **attributes)
    create_confirmed(learner: learner, starts_at: starts_at, ends_at: starts_at + 1.hour, **attributes)
  end

  def told(user, kind = SwitchedOff::NOTICE) = Notification.where(user: user, kind: kind)

  # Sarah books `hours` hours a day from Mon 14 Dec, and what each booking asks for is run.
  def book(*hours)
    hours.each_with_index do |h, n|
      perform_enqueued_jobs(only: RenewPackageJob) { lesson_for(starts_at: t("2026-12-14 09:00") + n.days, ends_at: t("2026-12-14 09:00") + n.days + h.hours) }
    end
  end
  def state(lesson) = [ lesson.reload.status, lesson.cancellation&.reason ]
  def off = [ "cancelled", "account_switched_off" ]

  def make_class(by: coach, **overrides)
    CoachSport.find_or_create_by!(coach_profile: by, sport: sports(:tennis)) { _1.hourly_rate_cents = 8000 }
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre",
               capacity: 4, min_students: 1, title: "Beginners' clinic",
               rates: (1..4).map { { students: _1, hourly_rate_cents: 6000 } } }.merge(overrides)
    GroupClasses::Create.new(by, ActionController::Parameters.new(params), now: Time.current).call
  end

  def join(group_class, user, **more) = GroupClasses::Join.new(group_class, users(user), now: Time.current, myself: true, **more).call

  test "a lesson whose card is already held is cancelled, the hold is let go and nothing is ever charged" do
    give_card(sarah)
    lesson = lesson_for
    with_payments do |fake|
      run_jobs
      assert_equal [ 8000 ], fake.held.map(&:last)

      switch_off(sarah)
      assert_equal off, state(lesson)
      assert_nil lesson.cancellation.cancelled_by
      assert_not lesson.cancellation.charged?

      run_jobs
      assert_empty fake.held
      assert_equal [ "released" ], lesson.card_payments.pluck(:status)

      run_jobs(t("2026-12-15 11:05"))
      assert_empty fake.captured
      assert_empty fake.held
    end
    assert_equal "cancelled", lesson.reload.status
    assert_empty CoachEarning.where(lesson: lesson)
    assert_empty PenaltyPoint.where(lesson: lesson)
    assert_empty UnpaidCharge.where(lesson: lesson)
  end

  test "reserved credit goes back to its batch with the expiry it had, and no new credit is given" do
    batch = give_credit(sarah, 120, expires_on: Date.new(2027, 3, 1))
    lesson = lesson_for
    assert_equal [ 60, 60 ], [ lesson.reload.reserved_credit_minutes, batch.reload.left_minutes ]

    switch_off(sarah)
    assert_equal off, state(lesson)
    assert_equal [ 120, Date.new(2027, 3, 1) ], [ batch.reload.left_minutes, batch.expires_on ]
    assert_equal [ batch ], CreditBatch.where(payer: sarah).to_a
  end

  test "inside the coach's cancellation window nothing is charged either, and the coach gets no penalty point" do
    give_card(sarah)
    # Tomorrow at 8:00 am: free cancellation ended at 8:00 this morning.
    lesson = lesson_for(starts_at: t("2026-12-13 08:00"), location_name: "Kallang Tennis Centre")
    with_payments do |fake|
      run_jobs
      assert_equal [ 8000 ], fake.held.map(&:last)

      switch_off(sarah)
      assert_equal off, state(lesson)
      assert lesson.cancellation.inside_window
      run_jobs
      run_jobs(t("2026-12-13 09:05"))
      assert_empty fake.captured
      assert_empty fake.held
    end
    assert_empty CoachEarning.where(lesson: lesson)
    assert_empty PenaltyPoint.where(lesson: lesson)
    assert_empty CreditBatch.where(payer: sarah)
  end

  test "a weekly lesson ends with no strike, its later weeks aren't made, and the coach is told once" do
    chen = users(:sarah_chen)
    series = recurring_series(:sarah_chen_thursdays)
    weeks = [ lessons(:sarah_chen_dec_17), lessons(:sarah_chen_dec_31) ]
    give_card(chen)
    with_payments do |fake|
      run_jobs
      assert_equal [ 8000 ], fake.held.map(&:last), "Thu 17 Dec is within 6 days"

      switch_off(chen)
      assert_equal "cancelled", series.reload.status
      assert_equal [ off, off ], weeks.map { state(_1) }
      assert_empty Cancellation.where(reason: %w[failed_hold series_cancelled], lesson: series.lessons)

      run_jobs
      assert_empty fake.held
      travel_to t("2026-12-20 03:17")
      assert_no_difference -> { series.lessons.count } do
        ExtendSeriesJob.perform_now
      end
      run_jobs(t("2026-12-31 19:05"))
      assert_empty fake.captured
    end

    notice = told(daniel).sole
    assert_equal [ series, nil ], [ notice.recurring_series, notice.lesson ]
    assert_equal [ true, "Sarah Chen", 2 ], [ notice.data["weekly"], notice.data["learner_name"], notice.data["lessons"].size ]
    assert_empty told(chen), "the person whose account it is gets no notification"
    assert_empty Notification.where(kind: %w[lesson_hold_failed lesson_cancelled_by_student series_cancelled_by_student])
  end

  test "what was still waiting for an answer is closed: a booking, a weekly request, a lesson link and a move" do
    request = lessons(:james_wu_request)
    switch_off(users(:james_wu))
    assert_equal off, state(request)
    assert_equal [ request ], told(daniel).map(&:lesson)

    weekly = recurring_series(:sarah_koh_wednesdays)
    switch_off(sarah)
    assert_equal "cancelled", weekly.reload.status
    assert_empty weekly.lessons.where(status: Lesson::OPEN_STATUSES)
    assert_equal [ [ request, nil ], [ nil, weekly ] ].to_set, told(daniel).map { [ _1.lesson, _1.recurring_series ] }.to_set

    link = lesson_for(:marcus, status: "waiting_for_student", created_via: "payment_link")
    LessonLink.create!(coach_profile: coach, lesson: link, for_child: false, place_chosen_by: "coach")
    switch_off(users(:marcus))
    assert_equal off, state(link)
    assert_equal off, state(lessons(:marcus_today))

    move = reschedule_requests(:alex_moves_sunday)
    missed = -> { Admin::ResponseTimes.new(now: Time.current).overall[:moves].missed }
    assert_no_difference missed do
      switch_off(users(:alex))
    end
    assert_equal "withdrawn", move.reload.status, "nobody failed to answer it"
    assert_equal off, state(lessons(:alex_next_sunday))
  end

  test "a move asked for a week of a weekly lesson that has started goes with the weekly lesson, and isn't one the coach missed" do
    chen = users(:sarah_chen)
    started = lessons(:sarah_chen_dec_17)
    starts_at = t("2026-12-18 19:00")
    move = RescheduleRequest.create!(lesson: started, requested_by: chen, scope: "this_lesson", status: "waiting",
                                     new_starts_at: starts_at, new_ends_at: starts_at + 1.hour)
    travel_to started.starts_at + 10.minutes
    switch_off(chen)
    assert_equal [ "confirmed", "withdrawn" ], [ started.reload.status, move.reload.status ]
  end

  test "a coach whose account is off too isn't told that a student left the class" do
    group_class = make_class
    join(group_class, :sarah_koh)
    only_mark_off(daniel)
    switch_off(sarah)
    run_jobs
    assert_equal "cancelled", group_class.places.find_by!(learner: learners(:sarah_koh)).status
    assert_empty told(daniel, "class_left")
  end

  test "a place in a group class is given up free: its hold is let go and the others are charged as usual" do
    # Neither has a lesson booked that would be held for as well.
    [ sarah, users(:james_wu) ].each { give_card(_1) }
    with_payments do |fake|
      group_class = make_class
      %i[sarah_koh james_wu].each { join(group_class, _1) }
      assert_equal [ 6000, 6000 ], fake.held.map(&:last)

      # Tue 15 Dec, 9:00 am: less than 24 hours before the class, when leaving costs the place's price.
      travel_to t("2026-12-15 09:00")
      switch_off(sarah)
      place = group_class.places.find_by!(learner: learners(:sarah_koh))
      assert_equal [ "cancelled", nil ], [ place.status, place.late_charge_cents ]
      left = told(daniel, "class_left").sole
      assert_equal [ "Sarah Koh", true, nil ], left.data.values_at("learner_name", "account_switched_off", "for_everyone")
      assert_empty Notification.where(kind: %w[class_place_lost class_late_charge])

      run_jobs
      assert_equal [ 6000 ], fake.held.map(&:last), "James's only"
      run_jobs(t("2026-12-16 09:00"))
      assert_equal [ 6000 ], fake.captured.map(&:last)
      assert_equal [ learners(:james_wu) ], CoachEarning.where(source: "class_charge").map { _1.group_class_place.learner }
    end
  end

  test "a month of a weekly class paid before monthly payments were taken out: the student leaves the class and nothing more is taken" do
    give_card(users(:marcus))
    with_payments do |fake|
      group_class = make_class(repeats: true)
      series = group_class.group_class_series
      give_month(series, learner: learners(:marcus), payer: users(:marcus), now: Time.current)
      paid = fake.captured.dup
      assert_equal 1, paid.size, "December's classes that are left"
      member = series.members.find_by!(learner: learners(:marcus))

      switch_off(users(:marcus))
      assert_equal "cancelled", member.reload.status
      assert_empty GroupClassPlace.where(learner: learners(:marcus), status: "confirmed")
      assert_equal "active", series.reload.status, "the class goes on for the others"
      assert_equal 1, told(daniel, "class_left").size, "once for the weekly class, not for each of its weeks"

      travel_to t("2026-12-31 03:23")
      GroupClasses::ExtendWeekly.new(series, now: Time.current).call
      run_jobs(t("2027-01-01 00:05"))
      assert_equal paid, fake.captured
      assert_empty fake.held
      assert_empty ClassMonth.where(learner: learners(:marcus), month: Date.new(2027, 1, 1))
      assert_empty Notification.where(kind: %w[class_month_unpaid class_month_lost])
    end
  end

  # 1 Jan, as the code of before monthly payments were taken out left it: January of a weekly class
  # wasn't paid, and waits for Marcus.
  def january_waiting_for_marcus
    series = make_class(repeats: true).group_class_series
    give_month(series, learner: learners(:marcus), payer: users(:marcus), now: Time.current)
    travel_to t("2026-12-31 03:23")
    GroupClasses::ExtendWeekly.new(series, now: Time.current).call
    travel_to t("2027-01-01 00:02")
    give_month(series, learner: learners(:marcus), payer: users(:marcus), now: Time.current, status: "unpaid")
  end

  test "a month of a class the student was about to pay with their bank is dropped, and its payment is let go at Airwallex" do
    marcus = users(:marcus)
    give_card(marcus)
    with_payments do |fake|
      january = january_waiting_for_marcus
      # He opens the page to pay it.
      intent = GroupClasses::PayMonth.new(january, now: Time.current).start.fetch(:intent_id)

      switch_off(marcus)
      assert_equal [ "failed", "stopped" ], [ january.reload.status, january.failure_code ]
      assert_includes fake.released, intent
      assert_empty fake.held
    end
  end

  test "a package stops renewing by itself, and switching on again doesn't start it again" do
    package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    give_card(sarah)
    with_payments do |fake|
      purchase = Packages::Buy.new(PackageLink.create!(coach_profile: coach, package: package), sarah, now: Time.current, auto_renew: true).call
      assert purchase.reload.auto_renew
      fake.captured.clear

      switch_off(sarah)
      assert_not purchase.reload.auto_renew
      assert_empty told(sarah, "package_renewal_off"), "she can't read it, and it is her own account"
      switch_on(sarah)
      assert_not purchase.reload.auto_renew

      # All 10 hours booked: with auto-renew on, the last of them buys the package again.
      book(3, 3, 3, 1)
      Packages::Renew.sweep(now: Time.current)
      assert_empty fake.captured
      assert_nil purchase.reload.renewal
      assert_empty Notification.where(user: sarah, kind: %w[package_renews_soon package_renewed])
    end
  end

  test "a coach who is switched off: who has a package that would have renewed hears once that it won't, and nobody reads why" do
    package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    lisa = users(:lisa)
    buy = ->(user) { Packages::Buy.new(PackageLink.create!(coach_profile: coach, package: package), user, now: Time.current, auto_renew: true).call }
    [ sarah, lisa ].each { give_card(_1) }
    with_payments do
      renews = buy.call(sarah)
      # Lisa's renewed long ago: its next one is another purchase.
      over = buy.call(lisa)
      over.update!(renewed_at: Time.current)

      switch_off(daniel)
      SwitchedOff.sweep(now: 1.minute.from_now)
      assert_equal [ false, false ], [ renews, over ].map { _1.reload.auto_renew }
      notice = Notification.where(kind: "package_renewal_off").sole
      assert_equal [ sarah, "Your package with Daniel won't renew", "HiCoach turned off automatic renewal for your 10 hours of tennis with Daniel. " \
                                                                    "Nothing is charged for it when the last hour is booked.", "/my/packages" ],
                   [ notice.user, notice.title, notice.body, Push::Words.for(notice).address ]
    end
  end

  test "a coach who is switched off: every lesson, weekly lesson and class is cancelled and no student is charged" do
    %i[marcus sarah_chen priya].each { give_card(users(_1)) }
    package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    give_card(sarah)
    with_payments do |fake|
      group_class = make_class
      join(group_class, :priya)
      purchase = Packages::Buy.new(PackageLink.create!(coach_profile: coach, package: package), sarah, now: Time.current, auto_renew: true).call
      fake.captured.clear
      run_jobs
      assert_operator fake.held.size, :>=, 3

      upcoming = Lesson.where(coach_profile: coach, status: Lesson::OPEN_STATUSES).where("starts_at > ?", now).to_a
      assert_includes upcoming, lessons(:marcus_today), "at 9:00 am, inside every cancellation window"
      switch_off(daniel)

      assert_equal [ off ], upcoming.map { state(_1) }.uniq
      assert_empty RecurringSeries.where(coach_profile: coach, status: %w[active waiting_for_coach waiting_for_student])
      assert_equal [ "cancelled", "account_switched_off" ], [ group_class.reload.status, group_class.cancelled_reason ]
      assert_equal "HiCoach cancelled this class. Nobody is charged.", GroupClasses::Details.call(group_class, now: Time.current)[:cancelled_line]
      assert_not purchase.reload.auto_renew, "his students' packages don't renew with him"
      assert_empty PenaltyPoint.where(coach_profile: coach, lesson: upcoming)
      assert_empty PenaltyPoint.where(group_class: group_class)
      assert_empty told(daniel)

      # One notice for Chloe's weekly lesson (3 lessons), one for a lesson on its own.
      assert_equal [ [ recurring_series(:chloe_saturdays).id, 3 ] ], told(users(:lisa)).map { [ _1.recurring_series_id, _1.data["lessons"].size ] }
      assert_equal [ lessons(:marcus_today) ], told(users(:marcus)).map(&:lesson)
      assert_equal 1, told(users(:priya), "class_cancelled").count

      run_jobs
      assert_empty fake.held
      run_jobs(t("2027-01-05 09:00"))
      assert_empty fake.captured
    end
    assert_empty Notification.where(kind: %w[lesson_cancelled_by_coach coach_holiday lesson_hold_failed])
  end

  test "a lesson the coach taught before being switched off is still charged to the student" do
    give_card(sarah)
    lesson = lesson_for(starts_at: t("2026-12-12 10:00"))
    with_payments do |fake|
      run_jobs
      travel_to t("2026-12-12 11:02")
      switch_off(daniel)
      assert_equal "confirmed", lesson.reload.status
      run_jobs
      assert_equal [ 8000 ], fake.captured.map(&:last)
    end
    assert_equal "completed", lesson.reload.status
    assert_equal 1, CoachEarning.where(lesson: lesson).count
  end

  test "a lesson already taught isn't charged while the account is off; staff see it, and it is charged once it is on again" do
    give_card(sarah)
    lesson = lesson_for(starts_at: t("2026-12-12 10:00"))
    with_payments do |fake|
      run_jobs
      assert_equal [ 8000 ], fake.held.map(&:last)

      travel_to t("2026-12-12 11:02")
      switch_off(sarah)
      run_jobs
      run_jobs(t("2026-12-13 11:00"))
      assert_empty fake.captured
      assert_equal [ "confirmed", [ "held" ] ], [ lesson.reload.status, lesson.card_payments.pluck(:status) ]
      assert_empty CoachEarning.where(lesson: lesson)
      assert_empty UnpaidCharge.where(lesson: lesson)
      assert_equal [ [ "Lesson taught", 8000, lesson ] ], SwitchedOff.not_charged(sarah, now: Time.current).map { _1.values_at(:what, :cents, :lesson) }

      switch_on(sarah)
      run_jobs(t("2026-12-13 11:05"))
      assert_equal [ 8000 ], fake.captured.map(&:last)
      assert_equal "completed", lesson.reload.status
      assert_equal 1, CoachEarning.where(lesson: lesson).count
      assert_empty SwitchedOff.not_charged(sarah, now: Time.current)
    end
  end

  test "what isn't charged is listed for staff in order of date, lessons and classes together" do
    give_card(sarah)
    with_payments do
      join(make_class, :sarah_koh)
      lesson_for(starts_at: t("2026-12-16 10:00"))
      lesson_for(starts_at: t("2026-12-15 10:00"))
      travel_to t("2026-12-16 11:02")
      assert_equal [ "Lesson taught", "Group class", "Lesson taught" ], SwitchedOff.not_charged(sarah, now: Time.current).map { _1[:what] }
    end
  end

  # The hold of a lesson taught on Sat 12 Dec runs out at Airwallex while the account is off, and
  # Airwallex's message about it never arrives. The account is switched on again on Sun 20 Dec.
  def taught_then_hold_runs_out(fake)
    lesson = lesson_for(starts_at: t("2026-12-12 10:00"))
    run_jobs
    travel_to t("2026-12-12 11:02")
    switch_off(sarah)
    run_jobs
    fake.intent_becomes(lesson.card_payments.sole.intent_id, "CANCELLED")
    run_jobs(t("2026-12-19 11:00"))
    assert_equal [ "confirmed", [ "held" ] ], [ lesson.reload.status, lesson.card_payments.pluck(:status) ]
    travel_to t("2026-12-20 11:00")
    lesson
  end

  test "a hold that ran out while the account was off: once it is on again the saved card is charged afresh and the coach is paid" do
    give_card(sarah)
    with_payments do |fake|
      lesson = taught_then_hold_runs_out(fake)
      switch_on(sarah)
      run_jobs(t("2026-12-20 11:05"))

      assert_equal "completed", lesson.reload.status
      assert_equal %w[released charged], lesson.card_payments.order(:created_at).pluck(:status)
      assert_equal [ 8000 ], fake.captured.map(&:last)
      assert_empty fake.held
      assert_equal 1, CoachEarning.where(lesson: lesson).count
      assert_empty UnpaidCharge.where(lesson: lesson)
      assert_empty SwitchedOff.not_charged(sarah, now: Time.current)
    end
  end

  test "a hold that ran out while the account was off, and a card that then says no: the lesson is recorded unpaid, not left waiting" do
    give_card(sarah)
    with_payments do |fake|
      lesson = taught_then_hold_runs_out(fake)
      switch_on(sarah)
      fake.decline_with = "issuer_declined"
      run_jobs(t("2026-12-20 11:05"))

      assert_equal "completed", lesson.reload.status
      assert_equal %w[released failed], lesson.card_payments.order(:created_at).pluck(:status)
      assert_empty fake.captured
      assert_equal [ 8000 ], UnpaidCharge.where(lesson: lesson).pluck(:amount_cents)
      assert_empty CoachEarning.where(lesson: lesson)
    end
  end

  test "a hold that ran out, and no card left to try: the lesson is recorded unpaid" do
    card = give_card(sarah)
    with_payments do |fake|
      lesson = taught_then_hold_runs_out(fake)
      card.update!(status: "disabled")
      switch_on(sarah)
      run_jobs(t("2026-12-20 11:05"))

      assert_equal [ "completed", [ "released" ] ], [ lesson.reload.status, lesson.card_payments.pluck(:status) ]
      assert_equal [ 8000 ], UnpaidCharge.where(lesson: lesson).pluck(:amount_cents)
      assert_empty fake.captured
    end
  end

  test "a late cancellation whose hold ran out while the account was off is charged afresh, or recorded unpaid when the card says no" do
    give_card(sarah)
    lessons = [ t("2026-12-13 07:00"), t("2026-12-13 08:00") ].map { lesson_for(starts_at: _1, location_name: "Kallang Tennis Centre") }
    with_payments do |fake|
      run_jobs
      lessons.each { Lessons::CancelByStudent.new(sarah, _1, scope: "this_lesson", now: Time.current).call }
      only_mark_off(sarah)
      lessons.each { fake.intent_becomes(_1.card_payments.sole.intent_id, "CANCELLED") }
      run_jobs(t("2026-12-20 11:00"))
      assert_equal [ [ "held" ], [ "held" ] ], lessons.map { _1.card_payments.pluck(:status) }

      switch_on(sarah)
      first, second = lessons
      Payments::Charge.new(first, now: Time.current).call
      assert_equal [ 8000 ], fake.captured.map(&:last)

      fake.decline_with = "issuer_declined"
      run_jobs(t("2026-12-20 11:05"))
      assert_equal [ 8000 ], fake.captured.map(&:last), "the first isn't charged twice"
      assert_equal %w[released failed], second.card_payments.order(:created_at).pluck(:status)
      assert_equal [ [ second.id, 8000 ] ], UnpaidCharge.where(lesson: lessons).pluck(:lesson_id, :amount_cents)
    end
  end

  test "a hold that ran out isn't asked about while the account is off, and Airwallex not answering leaves the lesson for the next run" do
    give_card(sarah)
    with_payments do |fake|
      lesson = taught_then_hold_runs_out(fake)
      switch_on(sarah)
      fake.down = true
      run_jobs(t("2026-12-20 11:05"))
      assert_equal [ "confirmed", [ "held" ] ], [ lesson.reload.status, lesson.card_payments.pluck(:status) ]

      fake.down = false
      run_jobs(t("2026-12-20 11:10"))
      assert_equal [ "completed", [ 8000 ] ], [ lesson.reload.status, fake.captured.map(&:last) ]
    end
  end

  test "a lesson paid in full with credit that has ended is completed while the account is off: no card is involved" do
    give_credit(sarah, 60)
    lesson = lesson_for(starts_at: t("2026-12-12 10:00"))
    with_payments do |fake|
      travel_to t("2026-12-12 11:02")
      switch_off(sarah)
      run_jobs
      assert_equal "completed", lesson.reload.status
      assert_empty fake.captured
      assert_empty SwitchedOff.not_charged(sarah, now: Time.current)
    end
  end

  test "a late cancellation not charged yet waits too, and is listed for staff" do
    give_card(sarah)
    lesson = lesson_for(starts_at: t("2026-12-13 08:00"), location_name: "Kallang Tennis Centre")
    with_payments do |fake|
      run_jobs
      Lessons::CancelByStudent.new(sarah, lesson, scope: "this_lesson", now: Time.current).call
      assert lesson.reload.cancellation.charged?
      only_mark_off(sarah)

      run_jobs
      assert_empty fake.captured
      assert_equal [ 8000 ], fake.held.map(&:last)
      assert_equal [ [ "Lesson cancelled late", 8000 ] ], SwitchedOff.not_charged(sarah, now: Time.current).map { _1.values_at(:what, :cents) }

      switch_on(sarah)
      run_jobs
      assert_equal [ 8000 ], fake.captured.map(&:last)
    end
  end

  test "the guard on its own: a lesson that got past the switching off gets no hold, and is cancelled the same way" do
    give_card(sarah)
    lesson = lesson_for
    only_mark_off(sarah)
    with_payments do |fake|
      assert_raises(Payments::AccountOff) { Payments::PlaceHold.new(lesson.reload, now: Time.current).call }
      assert_empty fake.held

      # The jobs that hold and charge leave it alone, at the deadline too, where a lesson with no hold
      # is cancelled as a failed hold.
      run_jobs(jobs: PAYMENT_JOBS)
      run_jobs(t("2026-12-14 10:00"), jobs: PAYMENT_JOBS)
      assert_empty fake.held
      assert_empty CardPayment.where(lesson: lesson)
      assert_equal "confirmed", lesson.reload.status

      # The job that closes what a switched-off account still has cancels it as it would have been.
      run_jobs
      assert_equal off, state(lesson)
      assert_equal 2, told(daniel).count, "her lesson, and the weekly lesson she asked for: everything is closed"
      run_jobs(t("2026-12-15 11:05"))
      assert_empty fake.held
      assert_empty fake.captured
    end
    assert_empty Notification.where(kind: %w[lesson_hold_failed lesson_needs_approval lesson_unpaid])
    assert_empty Cancellation.where(reason: "failed_hold")
    assert_empty UnpaidCharge.where(lesson: lesson)
  end

  test "the guard on its own: a hold already there isn't captured, and a lesson with none isn't charged at its end" do
    give_card(sarah)
    held = lesson_for(starts_at: t("2026-12-12 10:00"))
    with_payments do |fake|
      run_jobs
      bare = lesson_for(:marcus, starts_at: t("2026-12-12 10:00"))
      give_card(users(:marcus))
      [ sarah, users(:marcus) ].each { only_mark_off(_1) }

      run_jobs(t("2026-12-12 11:02"))
      assert_empty fake.captured
      assert_equal [ 8000 ], fake.held.map(&:last), "no new hold for the lesson that had none"
      assert_equal %w[confirmed confirmed], [ held, bare ].map { _1.reload.status }
      assert_empty UnpaidCharge.all
      assert_empty Notification.where(kind: %w[lesson_unpaid lesson_hold_failed])
    end
  end

  test "the guard on its own: a package isn't bought again, and a month of a class isn't taken" do
    package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    give_card(sarah)
    give_card(users(:marcus))
    with_payments do |fake|
      purchase = Packages::Buy.new(PackageLink.create!(coach_profile: coach, package: package), sarah, now: Time.current, auto_renew: true).call
      series = make_class(repeats: true).group_class_series
      give_month(series, learner: learners(:marcus), payer: users(:marcus), now: Time.current)
      fake.captured.clear
      only_mark_off(sarah)
      only_mark_off(users(:marcus))

      # All 10 hours booked: the last of them is what buys the package again.
      book(3, 3, 3, 1)
      Packages::Renew.sweep(now: Time.current)
      assert_nil purchase.reload.renewal
      assert_empty fake.captured
      assert_equal %w[package_bought_by_you], Notification.where(user: sarah).pluck(:kind), "only what she bought herself, before"

      travel_to t("2026-12-31 03:23")
      GroupClasses::ExtendWeekly.new(series, now: Time.current).call
      travel_to t("2027-01-01 00:05")

      # No month is taken any more, and the place isn't held for as a class either: Marcus leaves the
      # class, as he would have when the account was switched off.
      run_jobs(jobs: PAYMENT_JOBS)
      assert_empty fake.captured
      assert_empty fake.held
      run_jobs
      assert_empty fake.captured
      assert_empty fake.held
      assert_empty ClassMonth.where(month: Date.new(2027, 1, 1))
      assert_equal "cancelled", series.members.find_by!(learner: learners(:marcus)).status
      assert_empty Notification.where(kind: %w[class_month_unpaid class_month_lost package_renewal_declined])
    end
  end

  test "the guard on its own: a class that ends with a switched-off student's hold charges the others, and that place waits" do
    [ sarah, users(:james_wu) ].each { give_card(_1) }
    with_payments do |fake|
      group_class = make_class
      # Sarah joined first, so her place is the first the class settles.
      join(group_class, :sarah_koh)
      travel 1.minute
      join(group_class, :james_wu)
      only_mark_off(sarah)

      # The class ends with Sarah's hold still there: James is charged, Sarah isn't.
      run_jobs(t("2026-12-16 09:00"))
      assert_equal [ 6000 ], fake.captured.map(&:last)
      assert_equal [ learners(:james_wu) ], CoachEarning.where(source: "class_charge").map { _1.group_class_place.learner }
      assert_nil group_class.reload.settled_at, "it waits for Sarah's place"
      assert_equal [ [ "Group class", 6000 ] ], SwitchedOff.not_charged(sarah, now: Time.current).map { _1.values_at(:what, :cents) }
      assert_empty Notification.where(kind: %w[class_place_lost class_unpaid])

      switch_on(sarah)
      run_jobs(t("2026-12-16 09:05"))
      assert_equal [ 6000, 6000 ], fake.captured.map(&:last)
      assert_not_nil group_class.reload.settled_at
    end
  end

  test "the guard on its own: a class place with no hold yet gets none, and is given up free, not lost to a card" do
    give_card(sarah)
    with_payments do |fake|
      # Wed 23 Dec: too far ahead for a hold when she joins.
      group_class = make_class(starts_at: "2026-12-23T08:00:00+08:00")
      join(group_class, :sarah_koh)
      assert_empty fake.held
      only_mark_off(sarah)

      # 6 days before the class, when its hold is due; then past the deadline for it. The jobs that
      # hold and charge leave the place alone, and the job that closes gives it up.
      place = group_class.places.find_by!(learner: learners(:sarah_koh))
      run_jobs(t("2026-12-17 08:05"), jobs: PAYMENT_JOBS)
      run_jobs(t("2026-12-22 08:05"), jobs: PAYMENT_JOBS)
      assert_empty fake.held
      assert_equal "confirmed", place.reload.status
      run_jobs
      place.reload
      assert_equal [ "cancelled", nil, nil ], [ place.status, place.cancelled_reason, place.late_charge_cents ]
      assert_equal [ true ], told(daniel, "class_left").map { _1.data["account_switched_off"] }
      assert_empty Notification.where(kind: %w[class_place_lost class_needs_approval class_late_charge])
    end
  end

  # A job loads its batch, and a request its signed-in user, before the account is switched off.
  test "a payer loaded before the account was switched off gets no hold: the switch is read afresh where money moves" do
    give_card(sarah)
    lesson = lesson_for
    loaded = Lesson.includes(:payer).find(lesson.id)
    with_payments do |fake|
      switch_off(User.find(sarah.id))
      assert_not Identity::Access.refused?(loaded.payer), "the copy in hand is from before"

      assert_raises(Payments::AccountOff) { Payments::PlaceHold.new(loaded, now: Time.current).call }
      assert_empty fake.held
      assert_empty CardPayment.where(lesson: lesson)
    end
  end

  test "a package loaded before its payer was switched off isn't bought again" do
    package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    give_card(sarah)
    with_payments do |fake|
      Packages::Buy.new(PackageLink.create!(coach_profile: coach, package: package), sarah, now: Time.current, auto_renew: true).call
      fake.captured.clear
      book(3, 3, 3)
      loaded = PackagePurchase.includes(:payer).sole
      User.where(id: sarah.id).update_all(switched_off_at: Time.current)
      # The last hour is booked: what buys the package again.
      lesson_for(starts_at: t("2026-12-17 09:00"))

      Packages::Renew.new(loaded, now: Time.current).call
      assert_equal [ loaded ], PackagePurchase.all.to_a
      assert_empty fake.captured
    end
  end

  test "what a switched-off account still has is closed by the job that runs every minute; an account that is on is left alone" do
    lesson = lesson_for
    other = lesson_for(:james_wu)
    only_mark_off(sarah)

    LapseRequestsJob.perform_now
    assert_equal off, state(lesson)
    assert_equal "confirmed", other.reload.status
    assert_equal 2, told(daniel).count, "her lesson, and the weekly lesson she asked for"

    LapseRequestsJob.perform_now
    assert_equal 2, told(daniel).count, "nobody is told twice"
  end

  test "a request of a switched-off account that reaches its deadline is closed as HiCoach's, not lapsed as one the coach missed" do
    request = create_request(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
    only_mark_off(sarah)

    travel_to request.answer_by + 1.minute
    LapseRequestsJob.perform_now
    assert_equal off, state(request)
    assert_empty Cancellation.where(reason: "no_answer_from_coach")
  end

  # Sarah's lesson already has a cancellation though it is confirmed, so it can't be cancelled as the
  # others are.
  def lesson_that_cant_be_closed
    lesson_for.tap { Cancellation.create!(lesson: _1, reason: "coach", inside_window: false, cancelled_at: Time.current) }
  end

  # Requests::BookingHolds.undo removes a request whose card was declined, here after the closing has listed it.
  test "a request that a declined card removes as the account is closed isn't reported, and a lesson that is missing is" do
    # Her weekly lesson would be closed first, before her other lessons are listed.
    RecurringSeries.where(payer: sarah).update_all(status: "cancelled")
    lock = CoachLock.method(:with)
    close_as_it_goes = lambda do |lesson|
      CoachLock.stub(:with, ->(coach, &work) { Lesson.where(id: lesson.id).destroy_all; lock.call(coach, &work) }) { switch_off(sarah) }
    end
    kept = lesson_for(starts_at: t("2026-12-16 10:00"))
    asked = lesson_for.tap { _1.update_columns(status: "waiting_for_coach") }
    assert_no_error_reported { close_as_it_goes.call(asked) }
    assert_equal off, state(kept)

    switch_on(sarah)
    missing = lesson_for
    assert_error_reported(ActiveRecord::RecordNotFound) { close_as_it_goes.call(missing) }
  end

  test "one record that can't be closed doesn't keep the others open, and is reported once for each run" do
    [ sarah, users(:james_wu) ].each { give_card(_1) }
    stuck = lesson_that_cant_be_closed
    mine = lesson_for(starts_at: t("2026-12-16 10:00"))
    other = lesson_for(:james_wu)
    with_payments do |fake|
      [ sarah, users(:james_wu) ].each { only_mark_off(_1) }

      reports = capture_error_reports(ActiveRecord::RecordInvalid) { run_jobs }
      assert_equal [ [ "Lesson #{stuck.id}" ] ], reports.map { _1.context[:switched_off_not_closed] }
      assert_equal [ off, off ], [ state(mine), state(other) ]
      assert_equal "confirmed", stuck.reload.status
      assert_empty fake.held
      assert_equal "Not cancelled yet: 1 upcoming lesson. HiCoach keeps trying; look again in a few minutes.",
                   SwitchedOff::Booked.new(sarah, now: Time.current).left_line
    end
  end

  test "the line staff read counts what is left when no lesson, place or class is" do
    package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    mei = coach_profiles(:mei)
    left = -> { SwitchedOff::Booked.new(sarah, now: Time.current).left_line }
    give_card(sarah)
    # What the sample data books for Sarah is closed first.
    only_mark_off(sarah)
    run_jobs
    sarah.update_columns(switched_off_at: nil)
    with_payments do
      assert_nil left.call
      GroupClassWait.create!(group_class: make_class(by: mei, starts_at: "2026-12-22T08:00:00+08:00"), learner: learners(:sarah_koh), payer: sarah)
      assert_equal "Not cancelled yet: 1 waiting list place. HiCoach keeps trying; look again in a few minutes.", left.call

      Packages::Buy.new(PackageLink.create!(coach_profile: coach, package: package), sarah, now: Time.current, auto_renew: true).call
      assert_equal "Not cancelled yet: 1 waiting list place and 1 package that still renews by itself. " \
                   "HiCoach keeps trying; look again in a few minutes.", left.call
      only_mark_off(sarah)
      run_jobs
      assert_nil left.call
      SwitchedOff::Booked.new(sarah, now: Time.current).then { assert_equal "Nothing is booked, so nothing is cancelled.", _1.line }
    end
  end

  test "a lesson that can't be closed doesn't go ahead: from 24 hours before, it is cancelled all the same, credit goes back and the coach is told" do
    give_card(sarah)
    batch = give_credit(sarah, 30)
    stuck = lesson_that_cant_be_closed
    assert_equal 0, batch.reload.left_minutes
    code = PromoCode.create!(code: "SUMMER10", coach_profile: stuck.coach_profile, percent_off: 50)
    stuck.update_columns(promo_code_id: code.id)
    use = code.uses.create!(user: sarah, lesson: stuck)
    move = RescheduleRequest.create!(lesson: stuck, requested_by: sarah, scope: "this_lesson", status: "waiting",
                                     new_starts_at: t("2026-12-15 16:00"), new_ends_at: t("2026-12-15 17:00"))
    with_payments do |fake|
      only_mark_off(sarah)
      assert_error_reported(ActiveRecord::RecordInvalid) { run_jobs(t("2026-12-14 09:55")) }
      assert_equal "confirmed", stuck.reload.status

      # Mon 14 Dec, 10:00 am: a day before, when a lesson must have its money held.
      run_jobs(t("2026-12-14 10:00"))
      assert_equal off, state(stuck)
      assert_equal 30, batch.reload.left_minutes
      assert use.reload.given_back_at, "the promo code's use is given back, as for any free cancellation"
      assert_equal "withdrawn", move.reload.status, "not left to lapse as one the coach missed"
      assert_equal [ stuck.id ], told(daniel).filter_map(&:lesson_id)
      assert_equal 1, LessonEvent.where(lesson: stuck, kind: "cancelled").where("data->>'reason' = ?", "account_switched_off").count
      assert_nil SwitchedOff::Booked.new(sarah, now: Time.current).left_line

      run_jobs(t("2026-12-15 11:05"))
      assert_empty fake.held
      assert_empty fake.captured
      assert_empty Cancellation.where(reason: "failed_hold")
      assert_empty UnpaidCharge.where(lesson: stuck)
      assert_equal 1, told(daniel).where(lesson: stuck).count
    end
  end

  test "credit a lesson cancelled as a last resort couldn't give back at once goes back at the next run, the account on again or not" do
    batch = give_credit(sarah, 30)
    stuck = lesson_for
    assert_equal 0, batch.reload.left_minutes
    only_mark_off(sarah)

    # Giving this lesson's credit back fails, so it can't be closed as the others are, and is forced.
    settle = Credits::Settle.method(:new)
    broken = ->(lesson, **more) { lesson.id == stuck.id ? raise("credit can't be given back") : settle.call(lesson, **more) }
    Credits::Settle.stub(:new, broken) do
      assert_error_reported(RuntimeError) { run_jobs(t("2026-12-14 10:00"), jobs: [ LapseRequestsJob ]) }
    end
    assert_equal off, state(stuck)
    assert_equal 0, batch.reload.left_minutes

    sarah.update_columns(switched_off_at: nil)
    run_jobs(t("2026-12-14 10:01"), jobs: [ LapseRequestsJob ])
    assert_equal 30, batch.reload.left_minutes
    assert_equal [ "returned" ], CreditUse.where(lesson: stuck).pluck(:status)
  end

  # The accounts that were off when a closing began. By the time it gets to their records they are
  # on again.
  def read_while_off(*people)
    people.each { only_mark_off(_1) }
    Identity::Access.shut.ids.tap { people.each { |user| user.update_columns(switched_off_at: nil) } }
  end

  test "an account switched on again keeps what it has and books, though a closing that began while it was off is still running" do
    marcus = users(:marcus)
    mei = coach_profiles(:mei)
    [ sarah, marcus ].each { give_card(_1) }
    package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    with_payments do
      began_for = read_while_off(sarah, marcus, daniel)

      lesson = lesson_for
      weekly = make_class(repeats: true)
      give_month(weekly.group_class_series, learner: learners(:marcus), payer: marcus, now: Time.current)
      join(make_class(by: mei, starts_at: "2026-12-21T08:00:00+08:00"), :sarah_koh)
      wait = GroupClassWait.create!(group_class: make_class(by: mei, starts_at: "2026-12-22T08:00:00+08:00"),
                                    learner: learners(:sarah_koh), payer: sarah)
      purchase = Packages::Buy.new(PackageLink.create!(coach_profile: coach, package: package), sarah, now: Time.current, auto_renew: true).call

      assert_no_difference -> { Notification.where(kind: [ SwitchedOff::NOTICE, "class_left", "class_cancelled" ]).count } do
        assert SwitchedOff.close(began_for, now: Time.current)
      end
      assert_equal [ "confirmed", nil ], state(lesson)
      assert_equal "active", recurring_series(:sarah_chen_thursdays).reload.status, "Daniel teaches it, and he is on again"
      assert_equal [ "open", "active" ], [ weekly.reload.status, weekly.group_class_series.status ]
      assert_equal [ "confirmed" ], weekly.group_class_series.members.pluck(:status)
      assert_equal [ "confirmed" ], GroupClassPlace.where(payer: [ sarah, marcus ]).distinct.pluck(:status)
      assert_equal "waiting", wait.reload.status
      assert purchase.reload.auto_renew
    end
  end

  test "an account switched on again keeps a month of a class it is about to pay, though a closing began while it was off" do
    marcus = users(:marcus)
    give_card(marcus)
    with_payments do |fake|
      january = january_waiting_for_marcus

      assert SwitchedOff.close(read_while_off(marcus), now: Time.current)
      assert_equal "unpaid", january.reload.status
    end
  end

  test "the account is off, and what it has is closed, though the open chats couldn't be cut" do
    lesson = lesson_for
    Chat::Live.stub(:cut, ->(*) { raise "the live connection is down" }) do
      assert_error_reported(RuntimeError) { switch_off(sarah) }
    end
    assert Identity::Access.refused_now?(sarah)
    assert_equal off, state(lesson)
  end

  test "switching off holds when something the account has can't be cancelled: the rest is closed, and it is reported" do
    stuck = lesson_that_cant_be_closed
    other = lesson_for(starts_at: t("2026-12-16 10:00"))

    assert_error_reported(ActiveRecord::RecordInvalid) { switch_off(sarah) }
    assert Identity::Access.refused_now?(sarah)
    assert_equal [ "switched_off" ], AccountSwitch.where(user: sarah).pluck(:action)
    assert_equal off, state(other)
    assert_equal "confirmed", stuck.reload.status
  end

  test "switching off holds when nothing at all can be closed" do
    lesson = lesson_for
    SwitchedOff::Close.stub(:new, ->(*, **) { raise ActiveRecord::Deadlocked, "stopped" }) do
      assert_error_reported(ActiveRecord::Deadlocked) { switch_off(sarah) }
    end
    assert Identity::Access.refused_now?(sarah)
    assert_equal "confirmed", lesson.reload.status

    LapseRequestsJob.perform_now
    assert_equal off, state(lesson)
  end

  test "a lesson that breaks a newer rule, as one moved from v1 might, is cancelled all the same" do
    lesson = lesson_for
    lesson.update_columns(weather_step_minutes: 7)
    weekly = recurring_series(:sarah_koh_wednesdays)
    weekly.update_columns(weather_step_minutes: 7)
    assert_not lesson.reload.valid?
    assert_not weekly.reload.valid?

    switch_off(sarah)
    assert_equal off, state(lesson)
    assert_equal "cancelled", weekly.reload.status
  end

  test "a group class the student started is cancelled when their account is switched off" do
    group_class = make_class
    group_class.update_columns(started_by_id: learners(:sarah_koh).id)
    %i[sarah_koh james_wu].each { join(group_class, _1) }

    switch_off(sarah)
    assert_equal [ "cancelled", "account_switched_off" ], [ group_class.reload.status, group_class.cancelled_reason ]
    assert_equal true, told(daniel, "class_left").sole.data["for_everyone"], "the coach is told there is no class"
  end

  test "someone only on a coach's waiting list is taken off it" do
    theirs = make_class(by: coach_profiles(:mei), starts_at: "2026-12-21T08:00:00+08:00")
    wait = GroupClassWait.create!(group_class: theirs, learner: learners(:sarah_koh), payer: sarah)

    switch_off(sarah)
    assert_equal "left", wait.reload.status
  end

  test "a place just being given to them from the waiting list is taken back" do
    group_class = make_class(by: coach_profiles(:mei), starts_at: "2026-12-21T08:00:00+08:00")
    place = group_class.place_for(learners(:sarah_koh), sarah)
    place.update!(payer: sarah, status: "giving")

    switch_off(sarah)
    assert_equal "cancelled", place.reload.status
  end

  # Chloe has a login of her own, and her mother Lisa pays. Chloe's login is switched off; Lisa's isn't.
  test "a learner's own login is switched off while the parent pays: the learner's lessons are cancelled and the parent is never charged for them" do
    lisa = users(:lisa)
    chloe = User.create!(email: "chloe.moh@example.sg", name: "Chloe Moh", password: "correct-horse", roles: [ "student" ])
    learners(:chloe).update!(user: chloe)
    give_card(lisa)
    taught = lesson_for(:chloe, payer: lisa, starts_at: t("2026-12-12 09:00"))
    upcoming = lesson_for(:chloe, payer: lisa, starts_at: t("2026-12-15 10:00"))
    weekly = recurring_series(:chloe_saturdays)
    with_payments do |fake|
      run_jobs
      assert_equal [ 8000, 8000 ], fake.held.map(&:last)

      travel_to t("2026-12-12 10:02")
      switch_off(chloe)
      assert_equal off, state(upcoming)
      assert_equal "cancelled", weekly.reload.status
      assert_empty weekly.lessons.where(status: Lesson::OPEN_STATUSES).where("starts_at > ?", Time.current)
      assert_equal "confirmed", taught.reload.status, "it has been taught"
      assert_not Identity::Access.refused?(lisa.reload)
      assert_equal [ [ upcoming.id, nil ], [ nil, weekly.id ] ].to_set, told(lisa).map { [ _1.lesson_id, _1.recurring_series_id ] }.to_set
      assert_empty Notification.where(user: chloe)

      # Lisa's account is on, so the lesson Chloe was taught is charged to her as usual. The cancelled
      # ones never are: the hold is let go, and nothing is taken when they would have ended.
      run_jobs(t("2026-12-12 10:05"))
      assert_equal [ [ taught.card_payments.sole.intent_id, 8000 ] ], fake.captured
      assert_empty fake.held
      run_jobs(t("2027-01-05 09:00"))
      assert_equal 1, fake.captured.size
      assert_empty UnpaidCharge.where(lesson: [ upcoming, *weekly.lessons ])
      assert_empty CoachEarning.where(lesson: [ upcoming, *weekly.lessons ]).where(earned_at: t("2026-12-12 10:02")..)
    end
  end

  test "switching off twice is refused and tells nobody again; closing again changes nothing" do
    lesson = lesson_for
    switch_off(sarah)
    assert_equal 2, told(daniel).count, "her lesson, and the weekly lesson she asked for"

    assert_raises(Admin::Refused) { switch_off(sarah) }
    SwitchedOff::Close.new(sarah, now: Time.current).call
    assert_equal 2, told(daniel).count
    assert_equal 1, Cancellation.where(lesson: lesson).count
  end

  test "what staff read before they confirm" do
    line = ->(user) { SwitchedOff::Booked.new(users(user), now: Time.current).line }
    assert_equal "This cancels 3 upcoming lessons and ends 1 weekly lesson. Nothing is charged.", line.(:lisa)
    assert_equal "This closes 1 request or lesson link still waiting for an answer. Nothing is charged.", line.(:james_wu)
    assert_equal "Nothing is booked, so nothing is cancelled.", line.(:new_coach)
    lesson_for
    assert_equal "This cancels 1 upcoming lesson and closes 1 request or lesson link still waiting for an answer. Nothing is charged.",
                 line.(:sarah_koh)

    switch_off(sarah)
    assert_nil SwitchedOff::Booked.new(sarah, now: Time.current).left_line, "nothing is left once it is off"
  end

  test "the reason reads as its own wherever it is shown, never as a student's or a coach's cancellation" do
    chen = users(:sarah_chen)
    lesson = lessons(:sarah_chen_dec_17)
    switch_off(chen)

    # The coach and the student read one line, which never says whose account; staff read why.
    line = "HiCoach cancelled this lesson. Nothing is charged."
    coach_reads = -> { Coach::LessonDetails.new(coach, lesson.reload, now: Time.current).call[:cancellation].values_at(:reason_line, :cancelled_by) }
    assert_equal [ line, nil ], coach_reads.call
    step = Admin::LessonTimeline.new(lesson).rows.last
    assert_equal [ "Cancelled because the account was switched off. Nothing is charged.", "HiCoach" ], [ step.what, step.who ]
    history = Coach::StudentHistory.new(coach, learners(:sarah_chen).id, page: 1).call[:lessons].find { _1[:id] == lesson.id }
    assert_equal "Cancelled by HiCoach", history[:outcome]
    lost = Coach::LostLessons.new(coach, range: t("2026-12-01 00:00")...t("2027-01-01 00:00"))
    assert_equal [ "account", "account" ], lost.call.select { _1.lesson_id.in?(recurring_series(:sarah_chen_thursdays).lesson_ids) }.map(&:reason)
    assert_equal "Cancelled by HiCoach", Coach::LostLessons::REASONS.fetch("account")

    # The same once the account is on again, when the student can read it.
    switch_on(chen)
    assert_equal line, Student::LessonPage.new(lesson.reload, chen.reload, now: Time.current).intro
    assert_equal [ line, nil ], coach_reads.call

    # And for a student whose coach's account was the one switched off, while it is off and after.
    switch_off(daniel)
    lisa_reads = -> { Student::LessonPage.new(lessons(:chloe_dec_19).reload, users(:lisa), now: Time.current).intro }
    assert_equal line, lisa_reads.call
    switch_on(daniel)
    assert_equal line, lisa_reads.call
  end
end
