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

  # The 5-minute jobs, at a time.
  def run_jobs(at = nil)
    travel_to at if at
    [ CardHoldsJob, CardChargesJob, ClassPaymentsJob ].each(&:perform_now)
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

  def make_class(**overrides)
    CoachSport.find_or_create_by!(coach_profile: coach, sport: sports(:tennis)) { _1.hourly_rate_cents = 8000 }
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre",
               capacity: 4, min_students: 1, title: "Beginners' clinic",
               rates: (1..4).map { { students: _1, hourly_rate_cents: 6000 } } }.merge(overrides)
    GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: Time.current).call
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
    switch_off(users(:alex))
    assert_equal "lapsed", move.reload.status
    assert_equal off, state(lessons(:alex_next_sunday))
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
      assert_equal [ "Sarah Koh", true ], left.data.values_at("learner_name", "account_switched_off")
      assert_empty Notification.where(kind: %w[class_place_lost class_late_charge])

      run_jobs
      assert_equal [ 6000 ], fake.held.map(&:last), "James's only"
      run_jobs(t("2026-12-16 09:00"))
      assert_equal [ 6000 ], fake.captured.map(&:last)
      assert_equal [ learners(:james_wu) ], CoachEarning.where(source: "class_charge").map { _1.group_class_place.learner }
    end
  end

  test "paying monthly for a weekly class stops: the student leaves it and the next month isn't taken" do
    give_card(users(:marcus))
    with_payments do |fake|
      group_class = make_class(repeats: true, monthly_price_cents: 18_000)
      series = group_class.group_class_series
      GroupClasses::Join.new(group_class, users(:marcus), now: Time.current, monthly: true, myself: true).call
      paid = fake.captured.dup
      assert_equal 1, paid.size, "December's classes that are left"
      member = series.members.find_by!(learner: learners(:marcus))

      switch_off(users(:marcus))
      assert_equal "cancelled", member.reload.status
      assert_empty GroupClassPlace.where(learner: learners(:marcus), status: "confirmed")
      assert_equal "active", series.reload.status, "the class goes on for the others"

      travel_to t("2026-12-31 03:23")
      GroupClasses::ExtendWeekly.new(series, now: Time.current).call
      run_jobs(t("2027-01-01 00:05"))
      assert_equal paid, fake.captured
      assert_empty fake.held
      assert_empty ClassMonth.where(learner: learners(:marcus), month: Date.new(2027, 1, 1))
      assert_empty Notification.where(kind: %w[class_month_unpaid class_month_lost])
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

      run_jobs
      assert_empty fake.held
      assert_empty CardPayment.where(lesson: lesson)
      assert_equal off, state(lesson)
      assert_equal 2, told(daniel).count, "her lesson, and the weekly lesson she asked for: everything is closed"

      # At the deadline, where a lesson with no hold would be cancelled as a failed hold.
      run_jobs(t("2026-12-14 10:00"))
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
      group_class = make_class(repeats: true, monthly_price_cents: 18_000)
      series = group_class.group_class_series
      GroupClasses::Join.new(group_class, users(:marcus), now: Time.current, monthly: true, myself: true).call
      fake.captured.clear
      only_mark_off(sarah)
      only_mark_off(users(:marcus))

      # All 10 hours booked: the last of them is what buys the package again.
      book(3, 3, 3, 1)
      Packages::Renew.sweep(now: Time.current)
      assert_nil purchase.reload.renewal
      assert_empty fake.captured
      assert_empty Notification.where(user: sarah)

      travel_to t("2026-12-31 03:23")
      GroupClasses::ExtendWeekly.new(series, now: Time.current).call
      travel_to t("2027-01-01 00:05")
      january = CoachLock.with(coach) do
        GroupClasses::PayMonth.open(series, learner: learners(:marcus), payer: users(:marcus), joining: false, now: Time.current)
      end
      assert_raises(Payments::AccountOff) { GroupClasses::PayMonth.new(january, now: Time.current).call }
      assert_empty fake.held

      # The job doesn't try: Marcus leaves the class, as he would have when the account was switched off.
      run_jobs
      assert_empty fake.captured
      assert_empty fake.held
      assert_equal [ "failed", "stopped" ], [ january.reload.status, january.failure_code ]
      assert_equal "cancelled", series.members.find_by!(learner: learners(:marcus)).status
      assert_empty Notification.where(kind: %w[class_month_unpaid class_month_lost package_renewal_declined])
    end
  end

  test "the guard on its own: a class that ends with a switched-off student's hold charges the others, and that place waits" do
    [ sarah, users(:james_wu) ].each { give_card(_1) }
    with_payments do |fake|
      group_class = make_class
      %i[sarah_koh james_wu].each { join(group_class, _1) }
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

      # 6 days before the class, when its hold is due; then past the deadline for it.
      run_jobs(t("2026-12-17 08:05"))
      run_jobs(t("2026-12-22 08:05"))
      assert_empty fake.held
      place = group_class.places.find_by!(learner: learners(:sarah_koh))
      assert_equal [ "cancelled", nil, nil ], [ place.status, place.cancelled_reason, place.late_charge_cents ]
      assert_equal [ true ], told(daniel, "class_left").map { _1.data["account_switched_off"] }
      assert_empty Notification.where(kind: %w[class_place_lost class_needs_approval class_late_charge])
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
  end

  test "the reason reads as its own wherever it is shown, never as a student's or a coach's cancellation" do
    chen = users(:sarah_chen)
    lesson = lessons(:sarah_chen_dec_17)
    switch_off(chen)

    details = Coach::LessonDetails.new(coach, lesson.reload, now: Time.current).call[:cancellation]
    assert_equal [ "Sarah's account is switched off. Nothing is charged.", nil ], details.values_at(:reason_line, :cancelled_by)
    step = Admin::LessonTimeline.new(lesson).rows.last
    assert_equal [ "Cancelled because the account was switched off. Nothing is charged.", "HiCoach" ], [ step.what, step.who ]
    history = Coach::StudentHistory.new(coach, learners(:sarah_chen).id, page: 1).call[:lessons].find { _1[:id] == lesson.id }
    assert_equal "Cancelled, account switched off", history[:outcome]
    lost = Coach::LostLessons.new(coach, range: t("2026-12-01 00:00")...t("2027-01-01 00:00"))
    assert_equal [ "account", "account" ], lost.call.select { _1.lesson_id.in?(recurring_series(:sarah_chen_thursdays).lesson_ids) }.map(&:reason)
    assert_equal "Account switched off", Coach::LostLessons::REASONS.fetch("account")

    switch_on(chen)
    assert_equal "This lesson was cancelled on Sat 12 Dec because the account was switched off. Nothing is charged.",
                 Student::LessonPage.new(lesson.reload, chen.reload, now: Time.current).intro
    assert_equal "The account was switched off. Nothing is charged.",
                 Coach::LessonDetails.new(coach, lesson.reload, now: Time.current).call.dig(:cancellation, :reason_line)

    # A student isn't told that their coach's account was switched off.
    switch_off(daniel)
    assert_equal "This lesson was cancelled on Sat 12 Dec because Daniel isn't taking bookings on HiCoach right now. Nothing is charged.",
                 Student::LessonPage.new(lessons(:chloe_dec_19), users(:lisa), now: Time.current).intro
  end
end
