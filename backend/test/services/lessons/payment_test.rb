require "test_helper"

module Lessons
  class PaymentTest < ActiveSupport::TestCase
    # Sat 12 Dec 2026 8:45 am, the sample world's "now".
    def now
      t("2026-12-12 08:45")
    end

    test "payment: Chloe's lesson is 1 credit and no card; Priya's is S$80 on a card already held" do
      c = Lessons::Payment.new(lessons(:chloe_today), now: now)
      assert_equal [ 60, 0 ], [ c.credit_minutes, c.card_cents ]
      assert_not c.hold_placed?
      p = Lessons::Payment.new(lessons(:priya_next_sunday), now: now)
      assert_equal 8000, p.card_cents
      assert p.hold_placed?
      assert_not Lessons::Payment.new(lessons(:sarah_chen_dec_31), now: now).hold_placed?
    end

    test "the hold is placed 6 days before the lesson" do
      l = lessons(:sarah_chen_dec_17)
      assert Lessons::Payment.new(l, now: l.starts_at - 6.days).hold_placed?
      assert_not Lessons::Payment.new(l, now: l.starts_at - 6.days - 60).hold_placed?
    end

    test "a card part under S$1.04 shows as the S$1.04 that would be charged" do
      l = create_confirmed(learner: :marcus, starts_at: t("2026-12-14 07:00"), ends_at: t("2026-12-14 08:00"), rate_cents: 100, reserved_credit_minutes: 30)
      assert_equal 104, Lessons::Payment.new(l, now: now).card_cents
    end

    test "credits pay first and the card pays the rest of the price" do
      l = create_confirmed(learner: :marcus, starts_at: t("2026-12-14 07:00"), ends_at: t("2026-12-14 08:30"), reserved_credit_minutes: 60)
      payment = Lessons::Payment.new(l, now: now)
      assert_equal [ 60, 4000 ], [ payment.credit_minutes, payment.card_cents ]
    end

    test "the payer is named by first name: Lisa pays for Chloe" do
      assert_equal [ "Lisa", "Priya" ], [ lessons(:chloe_today), lessons(:priya_next_sunday) ].map { Lessons::Payment.new(_1, now: now).payer_first_name }
    end

    test "a lesson the old app was paid for costs the card nothing, whether it is cancelled late or not" do
      lesson = create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-17 10:00"), ends_at: t("2026-12-17 11:00"))
      assert_equal [ 8000, 8000 ], Payment.new(lesson, now: now).then { [ _1.card_cents, _1.no_trip_card_cents ] }
      lesson.paid_in_old_app = true
      assert_equal [ 0, 0 ], Payment.new(lesson, now: now).then { [ _1.card_cents, _1.no_trip_card_cents ] }
    end

    test "only a confirmed lesson has a hold: a lesson link waiting for the student has none yet" do
      link = create_confirmed(learner: :marcus, starts_at: t("2026-12-14 08:00"), ends_at: t("2026-12-14 09:00"), status: "waiting_for_student")
      assert_not Lessons::Payment.new(link, now: t("2026-12-12 08:45")).hold_placed?
    end
  end
end
