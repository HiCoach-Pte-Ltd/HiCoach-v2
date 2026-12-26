require "test_helper"

# The money a lesson's admin page shows, for lessons that went through the real holds, charges,
# refunds and decisions. Sarah Koh pays for her own lesson with Daniel, Tue 15 Dec, 10:00 to 11:00, S$80.
module Admin
  class LessonMoneyTest < ActiveJob::TestCase
    def sarah = users(:sarah_koh)
    def daniel = coach_profiles(:daniel)

    def staff
      @staff ||= User.create!(email: "sam@hicoach.app", name: "Sam Staff", roles: [ "admin" ], password: "correct-horse").tap do |user|
        StaffMember.create!(email: user.email, user: user, approves_payouts: true)
      end
    end

    attr_reader :lesson

    def book(credit: 0, **attributes)
      travel_to t("2026-12-12 08:45")
      give_card(sarah) if sarah.payment_cards.empty?
      give_credit(sarah, credit) if credit.positive?
      @lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"), **attributes)
    end

    def hold
      travel_to t("2026-12-12 09:00")
      Payments::PlaceHold.new(lesson, now: Time.current).call if Payments::PlaceHold.due?(lesson, Time.current)
    end

    def teach(**attributes)
      book(**attributes)
      hold
      travel_to t("2026-12-15 11:01")
      CardChargesJob.perform_now
    end

    def decide_all_back
      travel_to t("2026-12-15 12:00")
      disagreement = Disagreements::Write.new(lesson.reload, user: sarah, side: "student", text: "It was half the time.", now: Time.current).call
      travel_to t("2026-12-15 15:00")
      Disagreements::Decide.new(disagreement.reload, choice: "refunded-60", decision: "The photos show it.", by: staff, now: Time.current).call
    end

    def lines
      fresh = Lesson.includes(:unpaid_charge, card_payments: [ :card_refunds, :card_disputes ]).find(lesson.id)
      LessonMoney.new(fresh).lines.map { "#{_1.label}: #{_1.value}" }
    end

    test "a lesson on credit from the old app says so, as its coach has no earning for it" do
      book
      batch = give_credit(sarah, 60, source: "moved")
      Credits::TopUp.call(batch)
      credit = ->(label) { LessonMoney.new(lesson.reload).lines.find { _1.label == label }&.value }
      assert_equal "1 h, from the old app", credit.("Credit held")
      batch.update!(source: "refund")
      assert_equal "1 h", credit.("Credit held")
    end

    test "a lesson charged at its end shows the charge and the coach's earning after the fee" do
      with_payments do
        teach
        assert_equal [ "Charged to the card: S$80", "Coach's earning: S$76.12" ], lines
      end
    end

    test "a payment disputed with the bank says so, but not among the payer's lines, which the evidence page has" do
      with_payments do
        teach
        CardDispute.create!(card_payment: lesson.card_payments.sole, airwallex_id: "dst_1", stage: "CHARGEBACK", status: "REQUIRES_RESPONSE",
                            amount_cents: 8000, opened_at: t("2026-12-16 09:00"))
        assert_equal [ "Charged to the card: S$80", "Disputed with their bank: S$80. Needs HiCoach's answer", "Coach's earning: S$76.12" ], lines
        assert_equal [ "Charged to the card" ], LessonMoney.new(lesson.reload).payer_lines.map(&:label)
      end
    end

    test "money taken that paid for nothing says so until staff have settled it, but not among the payer's lines" do
      with_payments do
        teach
        left = LeftOverPayment.create!(card_payment: lesson.card_payments.sole, amount_cents: 1000, why: LeftOverPayment::OTHER_PLACE)
        what = "S$10: the distance charge for an earlier place: the lesson's place was changed since"
        assert_includes lines, "Left over, to settle on the Unpaid page: #{what}"
        assert_not LessonMoney.new(lesson.reload).payer_lines.any? { _1.label.start_with?("Left over") }
        left.update!(card_refund: left.card_payment.card_refunds.create!(amount_cents: 1000))
        assert_includes lines, "Left over, goes back to the card: #{what}"
        left.update!(card_refund: nil, settled_at: Time.current, settled_by: staff)
        line = LessonMoney.new(Lesson.find(lesson.id)).lines.find { _1.label == "Left over, settled" }
        assert_equal [ what, "Sam Staff" ], [ line.value, line.by ]
      end
    end

    test "a lesson HiCoach gave all of back: the refund where it stands, and the coach bears the fee" do
      with_payments do |fake|
        teach
        decide_all_back
        assert_equal [ "Charged to the card: S$80", "To go back to the card: S$80, not with Airwallex yet",
                       "Coach's earning: S$76.12", "Off the coach after HiCoach's decision: -S$80",
                       "Coach's earning in all: -S$3.88" ], lines
        CardRefundsJob.perform_now
        fake.refund_becomes(fake.refunds.keys.sole, "ACCEPTED")
        CardRefundsJob.perform_now
        assert_includes lines, "Given back to the card: S$80, sent to the card"
      end
    end

    test "S$50 given back at Airwallex before the decision is among the payer's lines, and so is a refund for the bank's enquiry" do
      with_payments do |fake|
        teach
        payment = lesson.card_payments.sole
        disagreement = Disagreements::Write.new(lesson.reload, user: sarah, side: "student", text: "It was half the time.", now: Time.current).call
        fake.refund_in_web_app(payment.intent_id, 5000)
        Disagreements::Decide.new(disagreement, choice: "unchanged", decision: "S$50 went back already.", by: staff, now: Time.current,
                                                by_hand_cents: 5000, by_hand_paid_by: "coach").call
        CardDispute.create!(card_payment: payment, airwallex_id: "dst_1", stage: "RFI", status: "ACCEPTED", amount_cents: 8000, opened_at: Time.current,
                            refunded_cents: 3000, refund_recorded_by: staff, refund_recorded_at: Time.current)
        payer = LessonMoney.new(Lesson.find(lesson.id)).payer_lines.map { "#{_1.label}: #{_1.value}" }
        assert_equal [ "Charged to the card: S$80", "Given back at Airwallex: S$50, before HiCoach's decision",
                       "Given back at Airwallex: S$30, for the bank's enquiry" ], payer
        assert_equal payer, lines.first(3)
        assert_equal "S$80 charged, S$80 given back", Students::Page.new(sarah, now: Time.current).paid_line(Lesson.find(lesson.id))
      end
    end

    test "the S$50 given back at Airwallex that HiCoach pays after all, once it won the dispute: not said to be off the coach" do
      with_payments do
        teach
        CoachEarning.create!(coach_profile: daniel, lesson: lesson, source: "refund", amount_cents: -5000, earned_at: 1.minute.from_now)
        CoachEarning.create!(coach_profile: daniel, lesson: lesson, source: "refund", amount_cents: 5000, earned_at: 2.minutes.from_now)
        assert_equal [ "Off the coach after HiCoach's decision: -S$50", "Back to the coach: HiCoach pays it: S$50",
                       "Coach's earning in all: S$76.12" ], lines.last(3)
      end
    end

    test "a lesson paid with credit that HiCoach gave back: the credit both ways and no card" do
      with_payments do
        teach(credit: 60)
        decide_all_back
        assert_equal [ "Paid with credit: 1 h", "Given back as credit: 1 h" ], lines
      end
    end

    test "credit is held while the lesson is booked, paid once it has been taught, and given back once it is cancelled free" do
      with_payments do
        book(credit: 60)
        assert_equal [ "Credit held: 1 h" ], lines
        travel_to t("2026-12-15 11:01")
        CardChargesJob.perform_now
        assert_equal [ "Paid with credit: 1 h" ], lines

        give_credit(sarah, 60)
        @lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-18 10:00"), ends_at: t("2026-12-18 11:00"))
        assert_equal [ "Credit held: 1 h" ], lines
        Lessons::CancelByStudent.new(sarah, lesson, scope: "this_lesson", now: Time.current).call
        assert_equal [ "Credit held, then given back: 1 h" ], lines
      end
    end

    test "credit is paid for a lesson cancelled late" do
      with_payments do
        book(credit: 60)
        travel_to t("2026-12-15 08:00")
        Lessons::CancelByStudent.new(sarah, lesson, scope: "this_lesson", now: Time.current).call
        assert_equal [ "Paid with credit: 1 h" ], lines
      end
    end

    test "the hour paid with credit and the distance charge by card" do
      with_payments do
        teach(credit: 60, surcharge_cents: 1000, surcharge_km: 5)
        assert_equal [ "Charged to the card: S$10", "Paid with credit: 1 h", "Coach's earning: S$8.64" ], lines
      end
    end

    test "a hold not yet charged shows what is held" do
      with_payments do
        book
        hold
        assert_equal [ "Held on the card: S$80" ], lines
      end
    end

    test "a promo code is named with what it took off, for a price charged in part or not at all" do
      with_payments do
        teach(promo_code: PromoCode.create!(code: "HALF4", coach_profile: daniel, percent_off: 50))
        assert_equal [ "Promo code: HALF4, the coach's own: S$40 off S$80", "Charged to the card: S$40", "Coach's earning: S$37.56" ], lines
      end
    end

    test "a lesson a promo code paid for in full isn't one without money, and one cancelled free used no code" do
      with_payments do
        teach(promo_code: PromoCode.create!(code: "FREE4", percent_off: 100))
        assert_equal "Promo code: FREE4, HiCoach's: S$80 off S$80", lines.first
        lesson.update_columns(status: "cancelled")
        Cancellation.create!(lesson: lesson, reason: "coach", inside_window: false, cancelled_at: Time.current)
        assert_empty lines.grep(/Promo code/)
      end
    end

    test "a hold lost close to the lesson says so, with the coach's answer, until the lesson starts" do
      book
      lost = CardPayment.create!(lesson: lesson, payer: sarah, payment_card: sarah.payment_cards.first, amount_cents: 8000, status: "released",
                                 intent_id: "int_lost", held_at: t("2026-12-12 09:00"), settled_at: t("2026-12-14 15:00"))
      record = LostHold.create!(lesson: lesson, card_payment: lost, status: "waiting")
      travel_to t("2026-12-14 15:10")
      assert_equal [ "Can't be held on the card: S$80. The coach hasn't said yet whether to teach it" ], lines
      record.update!(status: "teaching")
      assert_equal [ "Can't be held on the card: S$80. The coach teaches it, and the card is tried again when it ends" ], lines
      travel_to t("2026-12-15 11:01")
      assert_empty lines
    end

    test "a lesson cancelled for weather is charged, but not as a late cancellation" do
      with_payments do
        book
        hold
        travel_to t("2026-12-15 09:30")
        Lessons::CancelByCoach.new(daniel, lesson, reason: "weather", note: nil, scope: "this_lesson", now: Time.current).call
        travel_to t("2026-12-15 11:01")
        CardChargesJob.perform_now
        assert_includes lines, "Coach's earning for the lesson cancelled for weather: S$76.12"
        lesson.cancellation.update_columns(reason: "student")
        assert_includes lines, "Coach's earning for the late cancellation: S$76.12"
      end
    end

    test "a lesson moved from the old app says whether the old app was paid for it" do
      book
      lesson.update!(paid_in_old_app: true)
      assert_equal [ "Payment: Paid in the old app" ], lines
      lesson.update!(paid_in_old_app: false)
      assert_equal [ "Payment: Not paid in the old app" ], lines
    end

    test "a lesson cancelled in the old app says where to look for its payment" do
      book
      V1Import.create!(v1_table: "bookings", v1_id: SecureRandom.uuid, v2_table: "lessons", v2_id: lesson.id, created_at: 1.hour.from_now)
      Cancellation.create!(lesson: lesson, reason: "coach", inside_window: false)
      lesson.update!(status: "cancelled")
      assert_equal [ "Payment: Cancelled in the old app: look there for its payment" ], lines
      assert_equal "This lesson was cancelled in the old app, so nothing can go back from here. Look there for its payment.",
                   Disagreements::GiveBack.new(lesson, now: Time.current).problem
    end

    test "a lesson that finished in the old app, which gave its money back or still owed it, says where to look" do
      book
      lesson.update_columns(status: "completed")
      assert_empty lines
      V1Import.create!(v1_table: "bookings", v1_id: SecureRandom.uuid, v2_table: "lessons", v2_id: lesson.id, created_at: lesson.ends_at + 1.day)
      assert_equal [ "Payment: Given back in the old app, or still to be: look there for its payment" ], lines
    end

    test "a lesson the old app was paid for, whose coach didn't show up, says what to give back by hand" do
      book
      lesson.update!(paid_in_old_app: true)
      travel_to t("2026-12-15 10:30")
      NoShows::Report.new(sarah, lesson, now: Time.current).call
      NoShows::Answer.new(lesson, agree: true, now: Time.current, by: daniel.user).call
      assert_equal [ "Payment: Paid in the old app", "To give back by hand, in Stripe: S$80: the coach didn't show up" ], lines
    end

    test "a card that said no: what is owed, then HiCoach paying the coach meanwhile" do
      with_payments do |fake|
        fake.decline_with = "insufficient_funds"
        teach
        assert_equal [ "Owed: S$80 (the card was declined, Airwallex says: insufficient funds)" ], lines
        Payments::Unpaid.cover(lesson.reload.unpaid_charge, by: staff, now: Time.current)
        assert_equal [ "Owed: S$80 (the card was declined, Airwallex says: insufficient funds), HiCoach paid the coach meanwhile", "Coach's earning: S$76.12" ], lines
      end
    end

    test "a debt paid to the coach in cash says so, with no earning" do
      with_payments do |fake|
        fake.decline_with = "insufficient_funds"
        teach
        Payments::Unpaid.mark_paid(lesson.reload.unpaid_charge, to: "coach", by: staff, now: Time.current)
        assert_equal [ "Was owed: S$80 (the card was declined, Airwallex says: insufficient funds), paid to the coach outside the app" ], lines
      end
    end
  end
end
