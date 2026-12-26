require "test_helper"

# Each job that holds, charges, pays out or pays back goes on when a record fails, and keeps what it couldn't do for the
# panel's Timed work page (KeepsFailures, Admin::TimedWork). Sat 12 Dec 2026, 8:45 am is the sample world's "now".
class KeepsFailuresTest < ActiveJob::TestCase
  include IdsChecked
  def now = t("2026-12-12 08:45")
  def daniel = coach_profiles(:daniel)
  def sarah = users(:sarah_koh)

  def lesson(day, **attributes)
    starts_at = t("2026-12-#{day} 10:00")
    create_confirmed(learner: :sarah_koh, starts_at: starts_at, ends_at: starts_at + 1.hour, **attributes)
  end

  def runs(job, at: now) = travel_to(at) { job.perform_now }

  # How the page says a job's last run went; nil when nothing failed in it.
  def said(work, at: now)
    run = Admin::TimedWork.new(now: at).runs.find { _1.work == work }
    run.failed if run.failed_last?
  end

  # The records kept as failing, whether or not for long enough to be named.
  def failing = JobRun.failing.map { _1.details.values_at("type", "id") }.sort

  # While the block runs, the service fails for this one record with an error nobody expected.
  def failing_for(service, bad, method: :new)
    before = service.method(method)
    failing = ->(about, *rest, **with) { about == bad ? raise(KeyError) : before.call(about, *rest, **with) }
    service.stub(method, failing) { capture_error_reports(KeyError) { yield } }
  end

  def a_class(joined: [])
    CoachSport.find_or_create_by!(coach_profile: daniel, sport: sports(:tennis)) { _1.hourly_rate_cents = 8000 }
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2, min_students: 2,
               title: "Beginners' clinic", rates: [ { students: 2, hourly_rate_cents: 6000 } ] }
    group_class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: now).call
    joined.each do |user|
      give_card(users(user))
      travel_to(now) { GroupClasses::Join.new(group_class, users(user), now: now, myself: true).call }
    end
    group_class
  end

  test "holds: a lesson that failed is counted among those the run had to hold, until a run holds it" do
    give_card(sarah)
    bad, = [ lesson("15"), lesson("16") ]
    with_payments do
      failing_for(Payments::PlaceHold, bad) { runs(CardHoldsJob) }
      assert_equal [ "1 of 2 lessons failed", [ [ "Lesson", bad.id ] ] ], [ said("Card holds"), failing ]

      runs(CardHoldsJob, at: now + 5.minutes)
      assert_equal [ nil, [] ], [ said("Card holds"), failing ]
      last = Admin::TimedWork.new(now: now).runs.first
      assert_equal [ "1 of 2 lessons failed", now, now + 5.minutes ], [ last.failed, last.failed_at, last.last_at ], "the page still says when it was"
    end
  end

  test "holds: a run that staff's stop of the cards ended early leaves the list of what failed as it was" do
    give_card(sarah)
    bad = lesson("15")
    with_payments do
      failing_for(Payments::PlaceHold, bad) { runs(CardHoldsJob) }
      Pause.create!(reason: "Wrong amounts", cards_stopped: true, started_at: now)
      runs(CardHoldsJob, at: now + 5.minutes)
      assert_equal [ "1 of 1 lesson failed", [ [ "Lesson", bad.id ] ] ], [ said("Card holds"), failing ]
    end
  end

  test "holds: with a bad key every lesson fails, and the run says so though it finished" do
    give_card(sarah)
    lessons = [ lesson("15"), lesson("16") ]
    with_payments do |fake|
      fake.down = true
      runs(CardHoldsJob)
      assert_equal now, JobRun.finished_at(CardHoldsJob::RUN_NAME)
      assert_equal [ "2 of 2 lessons failed", lessons.map { [ "Lesson", _1.id ] }.sort ], [ said("Card holds"), failing ]
    end
  end

  test "charges: a lesson that can't be charged is counted" do
    give_card(sarah)
    Lesson.where(status: "confirmed").update_all(status: "completed")
    bad, = [ lesson("13"), lesson("14") ]
    with_payments do |fake|
      runs(CardHoldsJob)
      ended = t("2026-12-14 11:00")
      failing_for(Payments::Charge, bad) { runs(CardChargesJob, at: ended) }
      assert_equal [ "1 of 2 lessons failed", [ [ "Lesson", bad.id ] ] ], [ said("Lesson charges"), failing ]

      fake.down = true
      runs(CardChargesJob, at: ended + 5.minutes)
      assert_equal "1 of 1 lesson failed", said("Lesson charges")
      fake.down = false
      runs(CardChargesJob, at: ended + 10.minutes)
      assert_equal [ nil, [] ], [ said("Lesson charges"), failing ]
    end
  end

  test "class payments: a class that can't be charged for is counted, and a run that broke off says so" do
    with_payments do |fake|
      group_class = a_class(joined: %i[marcus priya])
      ended = t("2026-12-16 09:00")
      fake.down = true
      runs(ClassPaymentsJob, at: ended)
      assert_equal [ "1 of 1 class failed", [ [ "GroupClass", group_class.id ] ] ], [ said("Class payments"), failing ]

      fake.down = false
      failing_for(GroupClasses::Settle, group_class) { runs(ClassPaymentsJob, at: ended + 1.minute) }
      assert_equal [ "1 of 1 class failed", [ [ "GroupClass", group_class.id ] ] ], [ said("Class payments"), failing ]

      fake.down = true
      GroupClasses::Subscriptions.stub(:new, ->(**) { raise KeyError }) { assert_raises(KeyError) { runs(ClassPaymentsJob, at: ended + 5.minutes) } }
      assert_equal "1 of 1 class failed, and part of the work stopped before it was done", said("Class payments")

      fake.down = false
      runs(ClassPaymentsJob, at: ended + 10.minutes)
      assert_equal [ nil, [] ], [ said("Class payments"), failing ]
    end
  end

  test "class waiting lists: a class whose free place can't be given is counted, also when Airwallex doesn't answer" do
    with_payments do |fake|
      group_class = a_class(joined: %i[marcus priya])
      give_card(users(:lisa))
      travel_to(now) { GroupClasses::JoinWaitingList.new(group_class, users(:lisa), way: "automatic", now: now, myself: true).call }
      failing_for(GroupClasses::GivePlaces, group_class) { runs(GiveClassPlacesJob) }
      assert_equal [ "1 of 1 class failed", [ [ "GroupClass", group_class.id ] ] ], [ said("Class waiting lists"), failing ]

      runs(GiveClassPlacesJob, at: now + 10.minutes)
      assert_equal [ nil, [] ], [ said("Class waiting lists"), failing ]

      group_class.places.find_by!(payer: users(:marcus)).update!(status: "cancelled")
      fake.down = true
      runs(GiveClassPlacesJob, at: now + 20.minutes)
      assert_equal "1 of 1 class failed", said("Class waiting lists")
    end
  end

  test "packages: expired credit that can't be paid is counted, and a step that stopped is said" do
    package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500, expiry_weeks: 4)
    purchase = PackagePurchase.create!(package: package, coach_profile: daniel, sport: sports(:tennis), payer: sarah, hours: 10,
                                       price_cents: 95_500, expiry_weeks: 4, payout: "per_lesson")
    Packages::Buy.grant(purchase, charged_cents: 95_500, now: t("2026-12-01 10:00"))
    expired = t("2026-12-30 00:09")
    failing_for(Packages::Earn, purchase, method: :pay) { runs(PackageCreditsJob, at: expired) }
    assert_equal [ "1 package failed", [ [ "PackagePurchase", purchase.id ] ] ], [ said("Packages"), failing ]

    Packages::Earn.stub(:expired, ->(**) { raise KeyError }) { capture_error_reports(KeyError) { runs(PackageCreditsJob, at: expired + 1.hour) } }
    assert_equal "part of the work stopped before it was done", said("Packages")
    assert_equal [ [ "PackagePurchase", purchase.id ] ], failing, "that run didn't come to it, so it isn't known to be done"

    runs(PackageCreditsJob, at: expired + 2.hours)
    assert_equal [ nil, [] ], [ said("Packages"), failing ]
  end

  test "packages: a payment Airwallex can't be asked about is counted from the first hour" do
    purchase = PackagePurchase.create!(coach_profile: daniel, sport: sports(:tennis), payer: sarah, hours: 10, price_cents: 95_500, expiry_weeks: 4,
                                       payout: "per_lesson", status: "starting", intent_id: "int_lost", created_at: now - 1.hour,
                                       package: Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500, expiry_weeks: 4))
    with_payments do |fake|
      fake.down = true
      runs(PackageCreditsJob)
      assert_equal [ "1 package failed", [ [ "PackagePurchase", purchase.id ] ] ], [ said("Packages"), failing ]
    end
  end

  test "refunds: one that can't be sent is counted" do
    give_card(sarah)
    with_payments do |fake|
      booked = lesson("15")
      runs(CardHoldsJob)
      refunds = [ 1000, 2000 ].map { booked.card_payments.sole.card_refunds.create!(amount_cents: _1) }
      failing_for(Payments::SendRefund, refunds.first) { runs(CardRefundsJob) }
      assert_equal [ "1 of 2 refunds failed", [ [ "CardRefund", refunds.first.id ] ] ], [ said("Refunds"), failing ]

      # Airwallex gives no answer: the run stops at the first one it asks about, in any order.
      fake.down = true
      runs(CardRefundsJob, at: now + 10.minutes)
      assert_equal "1 of 1 refund failed, and part of the work stopped before it was done", said("Refunds")
      assert_includes failing, [ "CardRefund", refunds.first.id ]
    end
  end

  test "a run that stopped early forgets the failures of what it did, and keeps those of what it didn't come to" do
    give_card(sarah)
    with_payments do
      booked = lesson("15")
      runs(CardHoldsJob)
      mended, down = [ 1000, 2000 ].map { booked.card_payments.sole.card_refunds.create!(amount_cents: _1) }
      failing_for(Payments::SendRefund, mended) { runs(CardRefundsJob) }

      send = Payments::SendRefund.method(:new)
      out_of_reach = ->(refund) { refund == down ? raise(Payments::OutOfReach, "down") : send.call(refund) }
      down.update_columns(status: "starting", airwallex_id: nil)
      Payments::SendRefund.stub(:new, out_of_reach) { runs(CardRefundsJob, at: now + 10.minutes) }
      assert_includes failing, [ "CardRefund", down.id ]
      # The order is by chance: the run came to it before it stopped, or not.
      assert_equal mended.reload.status == "starting", failing.include?([ "CardRefund", mended.id ])
    end
  end

  test "payouts: one that can't be sent is counted" do
    with_payments do |fake|
      Coach::Withdraw.new(daniel, now: now).call
      StaffMember.create!(email: "lisa@hicoach.app", user: users(:lisa), approves_payouts: true)
      sunday = t("2026-12-13 10:00")
      payout = travel_to(sunday) { Payouts::Approve.new(staff: users(:lisa), now: sunday).call.sole }
      failing_for(Payouts::Send, payout) { runs(PayoutsJob, at: sunday + 5.minutes) }
      assert_equal [ "1 of 1 payout failed", [ [ "Payout", payout.id ] ] ], [ said("Payouts"), failing ]

      fake.down = true
      runs(PayoutsJob, at: sunday + 10.minutes)
      assert_equal "1 of 1 payout failed, and part of the work stopped before it was done", said("Payouts")
      fake.down = false
      runs(PayoutsJob, at: sunday + 15.minutes)
      assert_equal [ nil, [] ], [ said("Payouts"), failing ]
    end
  end

  test "a record is named once every run for three hours has failed it, and not again until then after a run that did it" do
    give_card(sarah)
    lesson("15")
    named = ->(at) { Admin::TimedWork.new(now: at).failing.map { _1.since } }
    with_payments do |fake|
      fake.down = true
      runs(CardHoldsJob)
      runs(CardHoldsJob, at: now + 175.minutes)
      assert_empty named[now + 179.minutes]
      assert_equal [ now ], named[now + 180.minutes]

      fake.down = false
      runs(CardHoldsJob, at: now + 185.minutes)
      assert_empty named[now + 186.minutes]
    end
  end

  test "a payer whose account is switched off waits for a person, so it isn't a failure" do
    give_card(sarah)
    lesson("15")
    with_payments do
      Payments::PlaceHold.stub(:new, ->(*, **) { raise Payments::AccountOff, "off" }) { runs(CardHoldsJob) }
      assert_equal [ nil, [] ], [ said("Card holds"), failing ]
    end
  end

  test "a job asked for one class says nothing of the others, and what fails outside such a job isn't kept" do
    runs(GiveClassPlacesJob)
    kept = JobRun.pluck(:name, :finished_at)
    travel_to(now + 1.minute) { GiveClassPlacesJob.perform_now(SecureRandom.uuid) }
    KeepsFailures.not_done("Lesson #{SecureRandom.uuid}", KeyError.new)
    assert_equal kept, JobRun.pluck(:name, :finished_at)
  end
end
