require "test_helper"

# Staff named to approve payouts have HiCoach pay the coach for a lesson that a switched-off account
# isn't charged for (SwitchedOff.cover; spec, "Accounts that are switched off", Recommended: Claude's
# choice, 12 Dec 2026). Lisa Moh pays for Chloe's lessons with Daniel Reyes; Nina Park approves payouts.
class SwitchedOffCoverTest < ActiveJob::TestCase
  def lisa = users(:lisa)
  def sarah = users(:sarah_koh)
  def nina = users(:nina)
  def coach = coach_profiles(:daniel)

  setup { StaffMember.create!(email: "nina@hicoach.app", user: nina, approves_payouts: true) }

  def switch_off(user) = Admin::AccountSwitches.off(user, reason: "Asked to be shut out", by: nina, now: Time.current)
  def switch_on(user) = Admin::AccountSwitches.on(user, by: nina, now: Time.current)
  def run_jobs = [ LapseRequestsJob, CardHoldsJob, CardChargesJob, ClassPaymentsJob ].each(&:perform_now)
  def cover(subject, by: nina) = SwitchedOff.cover(subject, by: by, now: Time.current)
  def earnings(lesson) = CoachEarning.where(lesson: lesson).order(:source).pluck(:source, :amount_cents)

  # Chloe's lesson on Sat 12 Dec, 7 to 8 am, S$80, held on Lisa's card. Lisa's account is switched off
  # at 8:05 am, before the lesson is charged, and the jobs leave it as it is.
  def taught_while_off(learner: :chloe, payer: lisa)
    travel_to t("2026-12-12 06:30")
    lesson = create_confirmed(learner: learner, payer: payer, starts_at: t("2026-12-12 07:00"), ends_at: t("2026-12-12 08:00"))
    run_jobs
    travel_to t("2026-12-12 08:05")
    switch_off(payer)
    run_jobs
    assert_equal [ "confirmed", [ "held" ] ], [ lesson.reload.status, lesson.card_payments.pluck(:status) ]
    lesson
  end

  test "a lesson taught: Daniel is paid his usual S$76.12 now, Lisa still owes S$80, and she is told nothing" do
    give_card(lisa)
    with_payments do |fake|
      lesson = taught_while_off
      told = Notification.where(user: lisa).count

      charge = cover(lesson)

      # S$80 less HiCoach's fee of 3.6% (S$2.88) and S$1.
      assert_equal [ [ "lesson_charge", 7612 ] ], earnings(lesson)
      assert_equal "completed", lesson.reload.status
      assert_equal [ lisa, 8000, "account_switched_off", nina ], [ charge.payer, charge.amount_cents, charge.reason, charge.covered_by ]
      assert charge.covered?
      assert_not charge.paid?
      assert_equal "it wasn't charged at the time", charge.why
      assert_empty SwitchedOff.not_charged(lisa, now: Time.current)
      assert_empty fake.captured, "nothing is taken from the card while the account is off"
      assert_equal [ "held" ], lesson.card_payments.pluck(:status)
      assert_equal told, Notification.where(user: lisa).count
      assert_equal [ PAID ], coach_told
    end
  end

  PAID = [ "HiCoach has paid you", "Lisa hasn't paid for Chloe's lesson on Sat 12 Dec, 7:00 am yet. HiCoach has paid you for it." ].freeze
  def coach_told = Notification.where(user: coach.user, kind: %w[lesson_not_paid_yet lesson_paid_later]).order(:created_at).map { [ _1.title, _1.body ] }

  test "Daniel is told once that HiCoach has paid him: not again when it is pressed again, nor when Lisa's card pays later" do
    give_card(lisa)
    with_payments do |fake|
      lesson = taught_while_off
      charge = cover(lesson)
      assert_raises(Admin::Refused) { cover(lesson) }
      assert_raises(Admin::Refused) { Payments::Unpaid.cover(charge, by: nina, now: Time.current) }
      switch_on(lisa)
      travel 10.minutes
      run_jobs
      assert charge.reload.paid?
      assert_equal [ 8000 ], fake.captured.map(&:last)
      assert_equal [ PAID ], coach_told
    end
  end

  test "a notice for Daniel that fails undoes nothing, and he isn't told late when Lisa's debt is marked paid" do
    give_card(lisa)
    with_payments do
      lesson = taught_while_off
      charge = Notify.stub(:record, ->(**) { raise "no notices today" }) { cover(lesson) }
      assert_equal [ true, [ [ "lesson_charge", 7612 ] ] ], [ charge.reload.covered?, earnings(lesson) ]
      Payments::Unpaid.mark_paid(charge, to: "hicoach", by: nina, now: Time.current)
      assert_empty coach_told
    end
  end

  # A package of 10 hours for S$955, paid per lesson: each hour used pays Daniel S$91.51.
  def package_for(payer)
    package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500, payout: "per_lesson", expiry_weeks: 52)
    purchase = PackagePurchase.create!(package: package, coach_profile: coach, sport: sports(:tennis), payer: payer, hours: 10,
                                       price_cents: 95_500, expiry_weeks: 52, payout: "per_lesson")
    Packages::Buy.grant(purchase, charged_cents: 95_500, now: Time.current)
  end

  test "a lesson paid half with credit: Daniel gets what a charged lesson gives him for both halves, once" do
    [ lisa, sarah ].each { give_card(_1) }
    with_payments do |fake|
      travel_to t("2026-12-12 06:00")
      [ lisa, sarah ].each { package_for(_1) }
      # Each has 30 minutes of the package left by the lesson's end, so the card pays the other half.
      [ lisa, sarah ].each { CreditBatch.where(payer: _1).update_all(minutes: 30) }
      lesson = taught_while_off
      # Sarah's lesson, the same, charged as usual.
      travel_to t("2026-12-12 07:00")
      charged = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-12 07:30"), ends_at: t("2026-12-12 08:30"))
      run_jobs
      travel_to t("2026-12-12 08:35")
      run_jobs
      assert_equal "completed", charged.reload.status
      assert_equal [ 4000 ], fake.captured.map(&:last)

      charge = cover(lesson)
      run_jobs

      assert_equal earnings(charged), earnings(lesson)
      assert_equal [ [ "lesson_charge", 3756 ], [ "package_credit_used", 4575 ] ], earnings(lesson)
      assert_equal 4000, charge.amount_cents
      assert_equal [ "used" ], CreditUse.where(lesson: lesson).pluck(:status)
      assert_equal 0, Credits.balance(payer_id: lisa.id, coach_profile_id: coach.id, sport_id: sports(:tennis).id, now: Time.current).minutes
    end
  end

  test "a late cancellation: Daniel is paid the cancellation's usual earning and Lisa still owes it" do
    give_card(lisa)
    with_payments do |fake|
      travel_to t("2026-12-12 08:45")
      lesson = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-13 08:00"), ends_at: t("2026-12-13 09:00"),
                                location_name: "Kallang Tennis Centre")
      run_jobs
      Lessons::CancelByStudent.new(lisa, lesson, scope: "this_lesson", now: Time.current).call
      switch_off(lisa)
      run_jobs
      assert_equal [ [ "Lesson cancelled late", 8000 ] ], SwitchedOff.not_charged(lisa, now: Time.current).map { _1.values_at(:what, :cents) }

      charge = cover(lesson)

      assert_equal [ [ "cancellation_charge", 7612 ] ], earnings(lesson)
      assert_equal "cancelled", lesson.reload.status
      assert_equal [ 8000, false ], [ charge.amount_cents, charge.paid? ]
      assert_empty SwitchedOff.not_charged(lisa, now: Time.current)
      assert_empty fake.captured

      # Switched on again, the hold is taken and the money is HiCoach's.
      switch_on(lisa)
      run_jobs
      assert_equal [ 8000 ], fake.captured.map(&:last)
      assert charge.reload.paid?
      assert_equal [ [ "cancellation_charge", 7612 ] ], earnings(lesson)
    end
  end

  test "pressed twice: the second is refused and pays nothing more" do
    give_card(lisa)
    with_payments do
      lesson = taught_while_off
      cover(lesson)

      assert_raises(Admin::Refused) { cover(lesson.reload) }
      assert_equal [ [ "lesson_charge", 7612 ] ], earnings(lesson)
      assert_equal 1, UnpaidCharge.where(lesson: lesson).count
    end
  end

  test "only staff named to approve payouts can do it" do
    give_card(lisa)
    sam = users(:james_wong)
    StaffMember.create!(email: "sam@hicoach.app", user: sam)
    with_payments do
      lesson = taught_while_off

      assert_raises(Admin::Refused) { cover(lesson, by: sam) }
      assert_equal "confirmed", lesson.reload.status
      assert_empty earnings(lesson)
      assert_empty UnpaidCharge.where(lesson: lesson)
    end
  end

  test "refused for a payer whose account is on: the lesson is charged as usual" do
    give_card(sarah)
    with_payments do
      travel_to t("2026-12-12 06:30")
      lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-12 07:00"), ends_at: t("2026-12-12 08:00"))
      CardHoldsJob.perform_now
      travel_to t("2026-12-12 08:01")

      assert_raises(Admin::Refused) { cover(lesson) }
      assert_equal "confirmed", lesson.reload.status
      assert_empty earnings(lesson)
      assert_empty UnpaidCharge.where(lesson: lesson)
    end
  end

  test "refused for a lesson that isn't in the list: one cancelled free when the account was switched off" do
    give_card(lisa)
    with_payments do
      travel_to t("2026-12-12 06:30")
      free = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-13 10:00"), ends_at: t("2026-12-13 11:00"))
      taught_while_off
      assert_equal [ "cancelled", false ], [ free.reload.status, free.cancellation.charged? ]

      assert_raises(Admin::Refused) { cover(free) }
      assert_empty earnings(free)
      assert_empty UnpaidCharge.where(lesson: free)
    end
  end

  test "refused while Lisa's report that Daniel didn't show up waits for an answer: nobody is paid for it yet" do
    give_card(lisa)
    with_payments do
      travel_to t("2026-12-12 06:30")
      lesson = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-12 07:00"), ends_at: t("2026-12-12 08:00"))
      run_jobs
      travel_to t("2026-12-12 07:40")
      NoShows::Report.new(lisa, lesson, now: Time.current).call
      travel_to t("2026-12-12 08:05")
      switch_off(lisa)
      run_jobs

      error = assert_raises(Admin::Refused) { cover(lesson) }
      assert_match(/didn't show up/, error.message)
      assert_equal "confirmed", lesson.reload.status
      assert_empty earnings(lesson)
      assert_nil lesson.unpaid_charge
    end
  end

  test "refused when credit Lisa got since the last charging run pays for the whole lesson: nothing is owed and nobody is paid by HiCoach" do
    give_card(lisa)
    with_payments do
      lesson = taught_while_off
      give_credit(lisa, 60)

      assert_empty SwitchedOff.not_charged(lisa, now: Time.current)
      assert_raises(Admin::Refused) { cover(lesson) }
      assert_equal "confirmed", lesson.reload.status
      assert_empty UnpaidCharge.where(lesson: lesson)
      assert_empty earnings(lesson)
    end
  end

  test "credit Lisa got since the last charging run pays for half: staff read the half that is owed before HiCoach pays, and that is what is recorded" do
    give_card(lisa)
    with_payments do
      lesson = taught_while_off
      give_credit(lisa, 30)
      listed = SwitchedOff.not_charged(lisa, now: Time.current).map { _1.values_at(:lesson, :cents) }

      assert_equal [ [ lesson, 4000 ] ], listed
      assert_equal 0, lesson.reload.reserved_credit_minutes, "reading the list takes no credit"
      assert_equal 4000, cover(lesson).amount_cents
    end
  end

  test "switched on again with the hold still there: it is taken once, and Daniel isn't paid a second time" do
    give_card(lisa)
    with_payments do |fake|
      lesson = taught_while_off
      charge = cover(lesson)

      switch_on(lisa)
      run_jobs
      travel 5.minutes
      run_jobs

      assert_equal [ 8000 ], fake.captured.map(&:last)
      assert charge.reload.paid?
      assert_equal [ [ "lesson_charge", 7612 ] ], earnings(lesson)
    end
  end

  test "switched on again with the hold gone: Lisa owes, can't book, and Pay now pays it with no second earning" do
    give_card(lisa)
    with_payments do |fake|
      lesson = taught_while_off
      charge = cover(lesson)
      # Airwallex says the hold has run out, as most cards drop one after 7 days.
      hold = lesson.card_payments.sole
      fake.intent_becomes(hold.intent_id, "CANCELLED")
      Payments::Sync.new(hold, now: Time.current).call
      assert_equal "released", hold.reload.status

      travel_to t("2026-12-20 10:00")
      switch_on(lisa)
      run_jobs
      assert_empty fake.captured
      assert_not charge.reload.paid?
      CoachSport.find_or_create_by!(coach_profile: coach, sport: sports(:tennis)) { _1.hourly_rate_cents = 8000 }
      error = assert_raises(Requests::Refused) do
        Requests::Book.new(lisa, coach, times: [ t("2026-12-26 09:00") ], now: Time.current, learner_id: learners(:chloe).id).call
      end
      assert_equal "payment_owed", error.code

      assert_equal [ charge ], Payments::Unpaid.pay(lisa, now: Time.current)
      assert charge.reload.paid?
      assert_equal [ 8000 ], fake.captured.map(&:last)
      assert_equal [ [ "lesson_charge", 7612 ] ], earnings(lesson)
    end
  end

  test "a place in a group class that has ended: Daniel is paid for it, Sarah still owes, and the class is settled" do
    [ sarah, users(:james_wu) ].each { give_card(_1) }
    with_payments do |fake|
      travel_to t("2026-12-12 08:45")
      CoachSport.find_or_create_by!(coach_profile: coach, sport: sports(:tennis)) { _1.hourly_rate_cents = 8000 }
      params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 4,
                 min_students: 1, title: "Beginners' clinic", rates: (1..4).map { { students: _1, hourly_rate_cents: 6000 } } }
      group_class = GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: Time.current).call
      [ sarah, users(:james_wu) ].each { GroupClasses::Join.new(group_class, _1, now: Time.current, myself: true).call }
      place = GroupClassPlace.find_by!(group_class: group_class, payer: sarah)
      # Sarah's account is switched off during the class, so when it ends James is charged and her
      # place waits.
      travel_to t("2026-12-16 08:30")
      sarah.update_columns(switched_off_at: Time.current)
      travel_to t("2026-12-16 09:00")
      run_jobs
      assert_equal [ 6000 ], fake.captured.map(&:last)
      assert_equal [ [ "Group class", 6000 ] ], SwitchedOff.not_charged(sarah, now: Time.current).map { _1.values_at(:what, :cents) }

      charge = cover(place)
      run_jobs

      assert_equal [ 6000, "account_switched_off", true ], [ charge.amount_cents, charge.reason, charge.covered? ]
      assert_equal 2, CoachEarning.where(source: "class_charge").count
      assert_equal 5684, CoachEarning.find_by!(group_class_place: place).amount_cents
      assert_not_nil group_class.reload.settled_at
      assert_equal [ 6000 ], fake.captured.map(&:last), "only James's card"

      switch_on(sarah)
      run_jobs
      assert_equal [ 6000, 6000 ], fake.captured.map(&:last)
      assert charge.reload.paid?
      assert_equal 1, CoachEarning.where(group_class_place: place).count
    end
  end
end
