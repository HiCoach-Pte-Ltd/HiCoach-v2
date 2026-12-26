require "test_helper"

# Money that has stopped moving is told to staff once a day (StuckMoneyJob), and nothing is done to it.
class StuckMoneyJobTest < ActiveSupport::TestCase
  def sarah = users(:sarah_koh)
  def daniel = coach_profiles(:daniel)

  setup do
    travel_to t("2026-12-15 11:02")
    @bank = Payments.gateway = Payments::Fake.new
    Lesson.where(status: "confirmed").update_all(status: "completed")
    give_card(sarah)
  end
  teardown { Payments.gateway = nil }

  def lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
  def told = assert_error_reported(StuckMoneyJob::Stuck) { StuckMoneyJob.perform_now }
  def quiet = assert_no_error_reported { StuckMoneyJob.perform_now }

  test "a payout is stuck after 3 days without a change, a refund after 7, and each is told once" do
    withdrawal = Withdrawal.create!(coach_profile: daniel, amount_cents: 10_000, status: "sending", requested_at: 1.day.ago, paid_on: Date.current)
    payout = withdrawal.payouts.create!(staff: users(:nina), amount_cents: 10_000, recipient_id: "ben_1", bank: "dbs", last4: "4321",
                                        request_id: "p-1", status: "sent")
    booked = lesson
    Payments::PlaceHold.new(booked, now: 2.hours.ago).call
    payment = Payments::Charge.new(booked, now: Time.current).call
    booked.update!(status: "completed")
    refund = payment.card_refunds.create!(amount_cents: 3000, status: "sent")

    travel 3.days
    quiet
    travel 1.minute
    report = told
    assert_equal [ "Money that has stopped moving: 1 payout", [ payout.id ], nil ], [ report.error.message, *report.context.values_at(:payouts, :refunds) ]

    travel 1.day
    quiet
    travel 3.days
    report = told
    assert_equal [ "Money that has stopped moving: 1 refund", [ refund.id ] ], [ report.error.message, report.context[:refunds] ]
    assert_equal %w[sent sent], [ payout.reload.status, refund.reload.status ]

    JobRun.delete_all
    assert_equal "Money that has stopped moving: 1 payout and 1 refund", told.error.message
    JobRun.delete_all
    payout.update!(status: "paid", paid_at: Time.current)
    refund.update!(status: "done")
    quiet
  end

  test "a lesson whose payment Airwallex says it doesn't have is told of a day after it ended" do
    booked = lesson
    Payments::PlaceHold.new(booked, now: 2.hours.ago).call
    gone = ->(*) { raise Payments::Unavailable.new("no such payment", code: "resource_not_found", status: 404) }
    @bank.stub(:intent, gone) { @bank.stub(:capture, gone) { CardChargesJob.perform_now } }
    assert_equal "confirmed", booked.reload.status
    travel_to booked.ends_at + 1.day
    quiet
    travel 1.minute
    assert_equal [ booked.id ], told.context[:lessons]
  end

  test "while staff have stopped the cards a lesson they left waiting isn't stuck, and one still waiting afterwards is" do
    booked = lesson
    pause = Pause.create!(reason: "Wrong amounts", cards_stopped: true, started_at: Time.current)
    travel_to booked.ends_at + 2.days
    quiet
    pause.update!(ended_at: Time.current)
    quiet
    travel 1.hour
    assert_equal [ booked.id ], told.context[:lessons]
  end

  test "what waits for a person isn't stuck: a report that the coach didn't come, and an account that is switched off" do
    reported = lesson
    NoShowReport.create!(lesson: reported, reported_by: sarah, status: "waiting", reported_at: Time.current)
    travel 3.days
    quiet

    NoShowReport.delete_all
    sarah.update!(switched_off_at: Time.current)
    quiet
  end

  test "a class that was never settled is told of" do
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    made = travel_to(t("2026-12-12 08:45")) do
      GroupClasses::Create.new(daniel, ActionController::Parameters.new(
        starts_at: "2026-12-15T12:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 4, min_students: 1,
        title: "Clinic", rates: (1..4).map { { students: _1, hourly_rate_cents: 6000 } }), now: Time.current).call
    end
    travel_to made.ends_at + 1.day + 1.minute
    assert_equal [ made.id ], told.context[:classes]
    JobRun.delete_all
    made.update!(settled_at: Time.current)
    quiet
  end

  test "a class with a place of someone whose account is switched off waits for a person, so it isn't told of" do
    made = GroupClass.create!(coach_profile: daniel, sport: sports(:tennis), title: "Clinic", starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"),
                              capacity: 4, status: "open", location_name: "Kallang", rates: (1..4).to_h { [ _1.to_s, 5000 ] })
    made.places.create!(learner: learners(:sarah_koh), payer: sarah, status: "confirmed")
    travel_to made.ends_at + 1.day + 1.minute
    sarah.update_columns(switched_off_at: Time.current)
    quiet
    sarah.update_columns(switched_off_at: nil)
    assert_equal [ made.id ], told.context[:classes]
  end

  test "with payments off nothing is looked at" do
    lesson
    Payments.gateway = nil
    travel 3.days
    quiet
  end
end
