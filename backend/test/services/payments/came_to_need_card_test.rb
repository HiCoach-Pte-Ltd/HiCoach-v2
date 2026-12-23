require "test_helper"

module Payments
  # A lesson that needed no card when it was booked, because credit paid for all of it, and that staff then made longer.
  # Sat 12 Dec 2026, 8:45 am. Lisa has never saved a card, so Airwallex doesn't know her, and she didn't come from the
  # old app. Daniel's lesson link is for Chloe on Wed 16 Dec, 8:00 am, 1 h at S$80.
  class CameToNeedCardTest < ActiveJob::TestCase
    def coach = coach_profiles(:daniel)
    def lisa = users(:lisa)

    setup do
      travel_to t("2026-12-12 08:45")
      CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
      CoachStudent.create!(coach_profile: coach, payer: lisa, learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
      @sam = User.create!(email: "sam@hicoach.app", name: "Sam Staff", roles: [])
      @fake = Payments.gateway = Payments::Fake.new
      assert_nil lisa.airwallex_customer_id
    end
    teardown { Payments.gateway = nil }

    def credit(minutes)
      CreditBatch.create!(payer: lisa, coach_profile: coach, sport: sports(:tennis), source: "weather", minutes: minutes,
                          added_at: t("2026-12-01 10:00"), expires_on: Date.new(2030, 1, 1))
    end

    def confirmed_link
      params = ActionController::Parameters.new(student: { learner_id: learners(:chloe).id, payer_id: lisa.id },
                                                starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: false,
                                                place_chosen_by: "coach", location_name: "Condo court", court_booker: "student")
      link = LessonLinks::Create.new(coach, params, now: Time.current).call
      assert_equal :confirmed, LessonLinks::Confirm.new(link.reload, lisa, now: Time.current).call.status
      link.lesson.reload
    end

    def longer(lesson, minutes = 120)
      Admin::ChangeLesson.call(lesson, by: @sam, now: Time.current, reason: "Both agreed", minutes: minutes)
      lesson.reload
    end

    def run_checks(at) = travel_to(t(at)) { [ CardHoldsJob, CardChargesJob ].each(&:perform_now) }
    def card_cents(lesson) = Lessons::Payment.new(lesson, now: Time.current).card_cents

    test "paid by credit and made longer: kept until 24 hours before, then cancelled for having no card, and both are told" do
      batch = credit(60)
      lesson = longer(confirmed_link)
      assert_equal [ 60, 8000 ], [ lesson.reserved_credit_minutes, card_cents(lesson) ]

      card = Coach::LessonCardMoney.new(lesson, Lessons::Payment.new(lesson, now: Time.current), now: Time.current).call
      assert_equal [ :not_held_yet, t("2026-12-15 08:00") ], [ card.note, card.at ], "Daniel reads that it is cancelled then"

      run_checks("2026-12-15 07:55")
      assert_equal "confirmed", lesson.reload.status
      run_checks("2026-12-15 08:00")
      assert_equal [ "cancelled", "failed_hold", false ], [ lesson.reload.status, lesson.cancellation.reason, lesson.cancellation.charged? ]
      assert_equal 60, batch.reload.left_minutes
      told = Notification.where(kind: "lesson_hold_failed", lesson: lesson)
      assert_equal [ lisa, coach.user ].sort_by(&:id), told.map(&:user).sort_by(&:id)
      assert told.all? { _1.data["no_card"] }
    end

    test "made longer just before it starts, with no check in between: taught, and the S$80 is owed" do
      credit(60)
      lesson = confirmed_link
      travel_to(t("2026-12-16 07:58")) { longer(lesson) }
      run_checks("2026-12-16 10:05")
      assert_equal [ "completed", 8000, "no_card" ], [ lesson.reload.status, *lesson.unpaid_charge&.then { [ _1.amount_cents, _1.reason ] } ]
    end

    test "the same for someone Airwallex knows, who has no card saved" do
      lisa.update!(airwallex_customer_id: "cus_lisa")
      credit(60)
      lesson = confirmed_link
      travel_to(t("2026-12-16 07:58")) { longer(lesson) }
      run_checks("2026-12-16 10:05")
      assert_equal [ 8000, "no_card" ], lesson.reload.unpaid_charge.then { [ _1.amount_cents, _1.reason ] }
    end

    test "with a card added in time it is held and charged like any other" do
      credit(60)
      lesson = longer(confirmed_link)
      give_card(lisa)
      run_checks("2026-12-14 08:00")
      assert_equal [ "held", 8000 ], lesson.card_payments.sole.then { [ _1.status, _1.amount_cents ] }
      run_checks("2026-12-16 10:05")
      assert_equal [ "completed", "charged" ], [ lesson.reload.status, lesson.card_payments.sole.status ]
    end

    test "more credit pays for the longer lesson: nothing changes for it" do
      credit(120)
      lesson = longer(confirmed_link)
      run_checks("2026-12-15 08:00")
      run_checks("2026-12-16 10:05")
      assert_equal [ "completed", 120, nil ], [ lesson.reload.status, lesson.reserved_credit_minutes, lesson.unpaid_charge ]
    end

    test "a lesson booked before payments were on is still left alone, also when staff change it" do
      lesson = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-16 08:00"), ends_at: t("2026-12-16 09:00"))
      longer(lesson)
      run_checks("2026-12-15 08:00")
      run_checks("2026-12-16 10:05")
      assert_equal [ "completed", nil ], [ lesson.reload.status, lesson.unpaid_charge ]
    end
  end
end
