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

    def confirmed_link(repeats: false)
      params = ActionController::Parameters.new(student: { learner_id: learners(:chloe).id, payer_id: lisa.id },
                                                starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: repeats,
                                                place_chosen_by: "coach", location_name: "Condo court", court_booker: "student")
      link = LessonLinks::Create.new(coach, params, now: Time.current).call
      assert_equal :confirmed, LessonLinks::Confirm.new(link.reload, lisa, now: Time.current).call.status
      (link.lesson || link.recurring_series.lessons.order(:starts_at).first).reload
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
      assert_equal [ :no_card_yet, t("2026-12-15 08:00") ], [ card.note, card.at ], "Daniel reads that it is cancelled then"

      run_checks("2026-12-15 07:55")
      assert_equal "confirmed", lesson.reload.status
      run_checks("2026-12-15 08:00")
      assert_equal [ "cancelled", "failed_hold", false ], [ lesson.reload.status, lesson.cancellation.reason, lesson.cancellation.charged? ]
      assert_equal 60, batch.reload.left_minutes
      told = Notification.where(kind: "lesson_hold_failed", lesson: lesson)
      assert_equal [ lisa, coach.user ].sort_by(&:id), told.map(&:user).sort_by(&:id)
      assert told.all? { _1.data["no_card"] }
    end

    test "with a card from the old app that is declined: asked for another card, not told that there is none, and kept until 24 hours before" do
      credit(60)
      lesson = confirmed_link
      card = give_card(lisa)
      [ [ "users", lisa ], [ "payment_cards", card ] ].each { |table, row| V1Import.create!(v1_table: table, v1_id: SecureRandom.uuid, v2_table: table, v2_id: row.id, created_at: Time.current) }
      longer(lesson)
      @fake.decline_with = "insufficient_funds"
      run_checks("2026-12-12 09:00")
      asked = Notification.where(user: lisa, kind: "lesson_card_missing").sole
      assert_equal [ true, nil, "Add another card to keep Chloe's lesson on Wed 16 Dec" ], [ *asked.data.values_at("declined", "longer"), asked.title ]
      words = Emails::Urgent.new(asked).message.lines
      assert_equal "Your card was declined, so the payment for Chloe's lesson with Daniel on Wed 16 Dec, 8:00 am can't be held yet.", words.first
      run_checks("2026-12-15 07:55")
      assert_equal "confirmed", lesson.reload.status
      run_checks("2026-12-15 08:00")
      assert_equal "cancelled", lesson.reload.status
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

    # The reviewer's case: ten minutes before the start, with a holds check still to run.
    test "made longer after the time a card was needed by: never cancelled for it, taught, and the S$80 is owed" do
      credit(60)
      lesson = confirmed_link
      travel_to(t("2026-12-16 07:50")) { longer(lesson) }
      run_checks("2026-12-16 07:52")
      assert_equal "confirmed", lesson.reload.status
      asked = Notification.where(kind: "lesson_card_missing").sole
      assert_equal [ lisa, true, 8000 ], [ asked.user, asked.data["pay_now"], asked.data["amount_cents"] ]
      message = Emails::Urgent.message(asked)
      assert_equal "Add your card to pay for Chloe's lesson on Wed 16 Dec", message.subject
      assert_equal [ "Since HiCoach changed Chloe's lesson with Daniel on Wed 16 Dec, 8:00 am, S$80 of it isn't paid for yet, and you have no card saved.",
                     "The lesson goes ahead. Add your card now, and S$80 is taken when it ends." ], message.lines
      card = Coach::LessonCardMoney.new(lesson, Lessons::Payment.new(lesson, now: Time.current), now: t("2026-12-16 07:52")).call
      assert_equal :goes_ahead_no_card, card.note

      run_checks("2026-12-16 10:05")
      assert_equal [ "completed", 8000, "no_card" ], [ lesson.reload.status, *lesson.unpaid_charge.then { [ _1.amount_cents, _1.reason ] } ]
      assert_empty Notification.where(kind: "lesson_hold_failed")
    end

    test "after that time a card that is declined doesn't cancel it either" do
      credit(60)
      lesson = confirmed_link
      give_card(lisa)
      travel_to(t("2026-12-15 12:00")) { longer(lesson) }
      @fake.decline_with = "card_declined"
      run_checks("2026-12-15 12:05")
      run_checks("2026-12-16 10:05")
      assert_equal [ "completed", 8000 ], [ lesson.reload.status, lesson.unpaid_charge&.amount_cents ]
    end

    test "made longer before that time: Lisa is asked for a card at once and each morning, then it is cancelled" do
      credit(60)
      lesson = longer(confirmed_link)
      asked = -> { Notification.where(kind: "lesson_card_missing", user: lisa, lesson: lesson).order(:created_at) }
      run_checks("2026-12-12 08:50")
      run_checks("2026-12-12 08:55")
      assert_equal [ t("2026-12-15 08:00").iso8601 ], asked.call.map { _1.data["add_by"] }
      message = Emails::Urgent.message(asked.call.sole)
      assert_equal "Add your card to keep Chloe's lesson on Wed 16 Dec", message.subject
      assert_equal [ "Since HiCoach changed Chloe's lesson with Daniel on Wed 16 Dec, 8:00 am, S$80 of it isn't paid for yet, and you have no card saved.",
                     "Add your card by Tue 15 Dec, 8:00 am, or the lesson is cancelled." ], message.lines
      run_checks("2026-12-13 10:00")
      assert_equal 2, asked.call.count
      give_card(lisa)
      run_checks("2026-12-14 10:00")
      assert_equal [ 2, "held" ], [ asked.call.count, lesson.card_payments.sole.status ]
    end

    test "called off late after it was made longer: the S$80 is owed" do
      credit(60)
      lesson = confirmed_link
      travel_to(t("2026-12-15 12:00")) { longer(lesson) }
      travel_to(t("2026-12-15 12:01"))
      Lessons::CancelByStudent.new(lisa, lesson, scope: "this_lesson", now: Time.current).call
      assert lesson.reload.cancellation.charged?
      run_checks("2026-12-15 12:05")
      assert_equal 8000, lesson.reload.unpaid_charge&.amount_cents
    end

    # Confirmed while payments were off: any other weekly lesson with no card is sent as a link (Series::WeekAsLink).
    test "this and later lessons made longer: each week after counts, one made since too, not only the first" do
      credit(240)
      Payments.gateway = nil
      first = confirmed_link(repeats: true)
      Payments.gateway = @fake
      weeks = first.recurring_series.lessons.order(:starts_at)
      assert_equal [ 60 ] * 4, weeks.map(&:reserved_credit_minutes)
      travel_to(t("2026-12-12 09:00")) do
        Admin::ChangeLesson.call(weeks.second, by: @sam, now: Time.current, reason: "Both agreed", minutes: 120, scope: "all_later")
      end
      Series::Extend.new(first.recurring_series, now: t("2026-12-20 09:00")).call
      _, second, third, fourth, fifth = weeks.reload.to_a
      assert_equal [ 0, 8000, 8000, 8000, 16_000 ], weeks.map { card_cents(_1) }
      assert_equal [ true, false, false, false, false ], [ first, second, third, fourth, fifth ].map { PlaceHold.left_alone?(_1) }

      run_checks("2026-12-22 07:55")
      asked = Notification.where(user: lisa, kind: "lesson_card_missing").last
      assert_equal [ second.id, t("2026-12-22 08:00").iso8601 ], [ asked.lesson_id, asked.data["add_by"] ]
      run_checks("2026-12-22 08:00")
      assert_equal [ "cancelled", "failed_hold" ], second.reload.then { [ _1.status, _1.cancellation.reason ] }
      assert_equal 120, third.reload.reserved_credit_minutes, "the credit of the cancelled week pays for the next"
      run_checks("2026-12-30 10:05")
      run_checks("2027-01-06 10:05")
      assert_equal [ [ "completed", nil ], [ "completed", 8000 ] ], [ third, fourth ].map { [ _1.reload.status, _1.unpaid_charge&.amount_cents ] }
    end

    test "Lisa's own pages say by when the longer lesson needs a card, and nothing once she has one" do
      credit(60)
      lesson = confirmed_link
      page = -> { Student::LessonPage.new(lesson.reload, lisa.reload, now: Time.current).add_card_line }
      home = -> { Student::CardPage.missing_on_home(lisa.reload, now: Time.current) }
      assert_equal [ nil, nil ], [ page.call, home.call ], "credit pays for all of it"

      longer(lesson)
      assert_equal "This lesson is cancelled if there is no card by Tue 15 Dec, 8:00 am. Add your card in Account, Your card.", page.call
      assert_equal "Chloe's lesson with Daniel on Wed 16 Dec, 8:00 am is cancelled if there is no card by Tue 15 Dec, 8:00 am.", home.call[:line]

      give_card(lisa)
      assert_equal [ nil, nil ], [ page.call, home.call ]
    end

    test "with the check of the holds stopped, staff are told that no money is held for the longer lesson" do
      credit(60)
      lesson = longer(confirmed_link)
      travel_to t("2026-12-15 12:00")
      reports = capture_error_reports(MoneyWatchJob::LessonNotHeld) { MoneyWatchJob.perform_now }
      assert_equal [ "Lesson #{lesson.id} is on and no money is held for it" ], reports.map { _1.error.message }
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
