require "test_helper"

module PromoCodes
  # HiCoach's part of a lesson booked with one of HiCoach's own codes (spec, "Promo codes", rules 8, 10, 16
  # and 17; slice 11, piece 13). Sarah Koh's own one-hour lesson with Daniel at S$80, Tue 15 Dec 10:00 to
  # 11:00. At S$80 Daniel receives S$76.12 after the fee; at S$40, S$37.56.
  class HicoachPaysTest < ActiveSupport::TestCase
    def booked_at = t("2026-12-12 08:45")
    def sarah = users(:sarah_koh)
    def daniel = coach_profiles(:daniel)
    def half = @half ||= PromoCode.create!(code: "HALF50", percent_off: 50)
    def all = @all ||= PromoCode.create!(code: "FREE100", percent_off: 100)

    def lesson(**attributes)
      create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"), **attributes)
    end

    def payment(lesson) = Lessons::Payment.new(lesson.reload, now: booked_at)
    def earnings(lesson) = daniel.coach_earnings.where(lesson: lesson).order(:source).pluck(:source, :amount_cents)

    def finish(at: "2026-12-15 11:02")
      travel_to(t(at)) { CardChargesJob.perform_now }
    end

    test "what HiCoach pays is what the code took off the coach's earning: the coach gets what the full price brings" do
      assert_equal [ 4000, 3856 ], [ payment(lesson(promo_code: half)).card_cents, payment(lesson(promo_code: half)).hicoach_pays_cents ]
      assert_equal [ 0, 7612 ], [ payment(lesson(promo_code: all)).card_cents, payment(lesson(promo_code: all)).hicoach_pays_cents ]
      own = PromoCode.create!(code: "SUMMER10", coach_profile: daniel, percent_off: 50)
      assert_equal [ 4000, 0 ], [ payment(lesson(promo_code: own)).card_cents, payment(lesson(promo_code: own)).hicoach_pays_cents ]
      assert_equal 0, payment(lesson).hicoach_pays_cents
    end

    test "credit, the minimum charge and an amount larger than the price: the coach never gets more than the full price brings" do
      part = lesson(promo_code: half, reserved_credit_minutes: 30)
      # Credit pays 30 minutes. The card pays half of the other S$40: S$20 brings S$18.28, and S$40 would bring S$37.56.
      assert_equal [ 30, 2000, 3756 - 1828 ], [ part.reload.reserved_credit_minutes, payment(part).card_cents, payment(part).hicoach_pays_cents ]

      # 99% leaves S$0.80, raised to the S$1.04 minimum (rule 9), which is all fee: HiCoach pays the whole S$76.12.
      nearly = lesson(promo_code: PromoCode.create!(code: "NEARLY", percent_off: 99))
      assert_equal [ 104, 0, 7612 ], [ payment(nearly).card_cents, nearly.fee.coach_receives_cents(80), payment(nearly).hicoach_pays_cents ]
      big = lesson(promo_code: PromoCode.create!(code: "THOUSAND", amount_off_cents: 100_000))
      assert_equal [ 0, 7612 ], [ payment(big).card_cents, payment(big).hicoach_pays_cents ]
    end

    test "the distance charge is never part of it: the card still pays it in full" do
      with_trip = lesson(promo_code: all, surcharge_cents: 500)
      # The card pays S$5 (Daniel receives S$3.82 of it); the full S$85 would bring S$80.94.
      assert_equal [ 500, 8094 - 382 ], [ payment(with_trip).card_cents, payment(with_trip).hicoach_pays_cents ]
    end

    test "the coach's card says what the lesson earns and what HiCoach pays of it" do
      assert_equal "You earn S$76.12 (HiCoach pays S$38.56)", Coach::LessonMoney.for(lesson(promo_code: half), now: booked_at)[:line]
      free = Coach::LessonMoney.for(lesson(promo_code: all), now: booked_at)
      assert_equal [ "You earn S$76.12 (HiCoach pays S$76.12)", 0, 7612 ], free.values_at(:line, :card_cents, :coach_receives_cents)
    end

    test "the lesson's page says what HiCoach pays while the lesson is to come, what it paid after, and neither for a lesson that brought nothing" do
      used = "Sarah used HiCoach's code HALF50: S$40 off."
      coming = lesson(promo_code: half)
      assert_equal used, Coach::LessonDetailLines.promo_note(payment(coming)), "payments are off: nothing is promised"
      with_payments do
        assert_equal "#{used} HiCoach pays you S$38.56 for it, so you earn what the full price brings.", Coach::LessonDetailLines.promo_note(payment(coming))
        coming.update!(status: "completed")
        assert_equal "#{used} HiCoach paid you S$38.56 for it.", Coach::LessonDetailLines.promo_note(payment(coming))

        declined = lesson(promo_code: half, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"))
        declined.update!(status: "declined")
        assert_equal used, Coach::LessonDetailLines.promo_note(payment(declined))
      end
    end

    test "when the lesson ends the student's part and HiCoach's part reach the wallet, once" do
      give_card(sarah)
      ended = lesson(promo_code: half)
      with_payments do |fake|
        Payments::PlaceHold.new(ended, now: booked_at).call
        2.times { finish }
        assert_equal [ 4000 ], fake.captured.map(&:last)
        assert_equal [ [ "lesson_charge", 3756 ], [ "promo_code", 3856 ] ], earnings(ended)
        row = Coach::Wallet.new(daniel, now: t("2026-12-15 11:05")).call[:earnings].find { _1[:amount_cents] == 3856 }
        assert_equal [ "HiCoach paid for HALF50, Sarah Koh", "2026-12-15" ], row.values_at(:title, :dated_on)
      end
    end

    test "a 100% code: nothing is held or charged, and HiCoach pays the coach the full price less the fee" do
      give_card(sarah)
      ended = lesson(promo_code: all)
      with_payments do |fake|
        assert_not Payments::PlaceHold.due?(ended, booked_at)
        2.times { finish }
        assert_equal [ "completed", [], [ [ "promo_code", 7612 ] ] ], [ ended.reload.status, fake.captured, earnings(ended) ]
      end
    end

    test "a late cancellation still pays the coach HiCoach's part; a free one pays nothing" do
      with_payments do
        late = lesson(promo_code: all)
        Cancellation.create!(lesson: late, reason: "student", inside_window: true, cancelled_by: sarah, cancelled_at: booked_at)
        late.update!(status: "cancelled")
        assert late.cancellation.charged?
        assert_equal [ [ "promo_code", 7612 ] ], earnings(late)

        # Before the weather below gives Sarah an hour of credit, which would pay for this one.
        free = lesson(promo_code: all, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"))
        Cancellation.create!(lesson: free, reason: "student", inside_window: false, cancelled_by: sarah, cancelled_at: booked_at)
        free.update!(status: "cancelled")
        assert_empty earnings(free)

        # Weather is charged as a late cancellation is, and the student gets the hour back as credit (rule 11).
        rained = lesson(promo_code: all, starts_at: t("2026-12-17 10:00"), ends_at: t("2026-12-17 11:00"))
        Cancellation.create!(lesson: rained, reason: "weather", inside_window: true, cancelled_by: daniel.user, cancelled_at: booked_at)
        rained.update!(status: "cancelled")
        assert_equal [ [ "promo_code", 7612 ] ], earnings(rained)
      end
    end

    test "a coach's own code, and a lesson while payments are off, record nothing from HiCoach" do
      own = lesson(promo_code: PromoCode.create!(code: "SUMMER10", coach_profile: daniel, percent_off: 50))
      with_payments { own.update!(status: "completed") }
      assert_empty earnings(own)

      off = lesson(promo_code: all, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"))
      off.update!(status: "completed")
      assert_empty earnings(off)
    end

    test "what a lesson is worth to the coach is the full price with HiCoach's code" do
      coded = lesson(promo_code: half)
      assert_equal 7612, Coach::LessonWorth.new([ coded ]).cents(coded)
    end

    test "a weekly lesson asks each week about the code's lesson days" do
      series = recurring_series(:chloe_saturdays)
      series.update!(promo_code: PromoCode.create!(code: "JANUARY", percent_off: 50, lessons_to: Date.new(2027, 1, 31)))
      assert_equal [ "JANUARY", nil ], [ t("2027-01-30 11:00"), t("2027-02-06 11:00") ].map { series.promo_code_for(_1)&.code }
      assert_nil series.coach_promo_code_for(t("2027-01-30 11:00")), "HiCoach's code takes nothing off what the coach gets"
      # The student pays S$40 that week; what the coach gets is worked out on S$80.
      assert_equal [ 4000, 8000 ], [ false, true ].map { Price.week_cents(series, t("2027-01-30 11:00"), 60, coach: _1) }
    end

    test "a week not booked yet costs what its lesson will: HiCoach's code takes off no more than the weekly lesson keeps as the most" do
      series = recurring_series(:chloe_saturdays)
      series.update!(promo_code: half, rate_cents: 20_000, promo_most_cents: 8000)
      assert_equal 12_000, Price.week_cents(series, t("2027-01-30 11:00"), 60), "S$80 off S$200, not half"
      series.update_columns(promo_most_cents: nil)
      assert_equal 10_000, Price.week_cents(series, t("2027-01-30 11:00"), 60), "booked before there was a most"
    end
  end
end
