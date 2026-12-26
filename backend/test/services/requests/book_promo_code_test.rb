require "test_helper"

module Requests
  # A promo code on a booking (spec, "Promo codes", the rules of 21 Dec 2026; slice 11, piece 13). Sat 12 Dec
  # 2026 8:45 am: Daniel teaches tennis at S$80 an hour and has his own code SUMMER10, 50% off. His Sun 13 Dec
  # 9:00 am and Wed 16 Dec 7:00 and 8:00 am are free.
  class BookPromoCodeTest < ActiveSupport::TestCase
    setup do
      CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
      @code = PromoCode.create!(code: "SUMMER10", coach_profile: coach, percent_off: 50, weekly_weeks: 1)
    end

    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)
    def marcus = users(:marcus)
    def sunday = t("2026-12-13 09:00")

    def request(*times, by: :marcus, at: now, promo_code: "summer 10", **options)
      Book.new(users(by), coach, times: times, now: at, promo_code: promo_code, **options)
    end

    def book(...) = request(...).call
    def refusal(...) = assert_raises(Refused) { book(...) }
    def payment(lesson) = Lessons::Payment.new(lesson.reload, now: now)
    def uses = @code.uses.counted.count

    test "the code comes off the lesson: half the price on the card, and the use is counted as the request is sent" do
      lesson = book(sunday).lessons.sole
      assert_equal @code, lesson.promo_code
      assert_equal [ 8000, 4000, 4000 ], [ lesson.price_cents, payment(lesson).promo_off_cents, payment(lesson).card_cents ]
      use = @code.uses.sole
      assert_equal [ marcus, lesson, nil ], [ use.user, use.lesson, use.given_back_at ]
      assert_equal "You earn S$37.56 with SUMMER10", Coach::LessonMoney.for(lesson, now: now)[:line]
    end

    # Requests::Book's again, which the app and hicoach.app both send.
    test "the same request with a code it didn't have, or without the one it had, isn't the same request" do
      book(sunday, promo_code: nil, again: true)
      assert_equal "book_asked_already", refusal(sunday, again: true).code, "the page showed S$40 and S$80 was booked"
      wednesday = t("2026-12-16 07:00")
      with_code = book(wednesday, again: true).lessons.sole
      assert_equal "book_asked_already", refusal(wednesday, promo_code: "", again: true).code
      assert_equal [ with_code ], book(wednesday, again: true).lessons, "a second press with the code"
      assert_equal 1, uses
    end

    test "it comes off the lesson's price only, never the distance charge" do
      lesson = book(sunday).lessons.sole
      lesson.update!(surcharge_cents: 500)
      assert_equal 4500, payment(lesson).card_cents
      assert_equal 500, payment(lesson).surcharge_cents
    end

    test "a login uses a code once: with several lessons it comes off the earliest, and a second request is refused" do
      first, second = book(t("2026-12-16 08:00"), sunday).lessons
      assert_equal [ sunday, @code, nil ], [ first.starts_at, first.promo_code, second.promo_code ]
      assert_equal [ 4000, 8000 ], [ payment(first).card_cents, payment(second).card_cents ]
      assert_equal 1, uses

      error = refusal(t("2026-12-16 07:00"))
      assert_equal [ "promo_code", "You've already used SUMMER10.", 422 ], [ error.code, error.message, error.http_status ]
      assert_equal 2, Lesson.where(payer: marcus, status: "waiting_for_coach").count, "the refused request booked nothing"
    end

    test "a code that can't be used books nothing and says why" do
      assert_equal "NOPE isn't a code we know. Check the spelling.", refusal(sunday, promo_code: "nope").message
      PromoCodes.stop!(@code)
      assert_equal "SUMMER10 has ended.", refusal(sunday).message
      assert_equal 0, Lesson.where(payer: marcus, status: "waiting_for_coach").count
      assert_equal 0, PromoCodeUse.count
    end

    test "one of HiCoach's own codes is taken too: the student pays less and the coach still earns the full price" do
      hicoach = PromoCode.create!(code: "HICOACH50", percent_off: 50)
      lesson = book(sunday, promo_code: "hicoach50").lessons.sole
      assert_equal [ hicoach, 4000, 3856, 1 ],
                   [ lesson.promo_code, payment(lesson).card_cents, payment(lesson).hicoach_pays_cents, hicoach.uses.counted.count ]
      assert_equal "You earn S$76.12 (HiCoach pays S$38.56)", Coach::LessonMoney.for(lesson, now: now)[:line]
      assert_equal "This lesson is S$40 (S$40 off with HICOACH50).", request(t("2026-12-16 07:00"), by: :priya, promo_code: "HICOACH50").promo_line
    end

    # HiCoach pays at most S$80 for each use (Joshua, 23 Dec 2026). Daniel here asks S$1,000 for the hour.
    def dear = coach.coach_sports.sole.update!(hourly_rate_cents: 100_000)
    def most = PromoCodes::HICOACH_MOST_CENTS
    def full = Fees.now.coach_receives_cents(100_000)

    test "one of HiCoach's codes takes at most S$80: the student reads it before asking and pays the rest, and the coach earns the full price" do
      dear
      code = PromoCode.create!(code: "FREE100", percent_off: 100)
      said = "This lesson is S$920 (S$80 off with FREE100). FREE100 takes at most S$80 off a lesson."
      asked = { promo_code: "free100" }
      assert_equal said, request(sunday, **asked).promo_line
      give_card(marcus)
      with_payments do |fake|
        assert_equal 92_000, request(sunday, **asked).held_cents
        lesson = book(sunday, **asked).lessons.sole
        assert_equal [ code, most, 92_000 ], [ lesson.promo_code, lesson.promo_most_cents, payment(lesson).card_cents ]
        AcceptBooking.new(coach, lesson, now: now).call
        travel_to(lesson.ends_at + 2.minutes) { CardChargesJob.perform_now }
        assert_equal [ 92_000 ], lesson.card_payments.where(status: "charged").map(&:amount_cents)
        assert_includes fake.captured.map(&:last), 92_000
        earned = CoachEarning.where(lesson: lesson).pluck(:source, :amount_cents).to_h
        assert_equal full, earned.values.sum
        assert_equal full - Fees.now.coach_receives_cents(92_000), earned["promo_code"]
        assert_operator earned["promo_code"], :<=, most
      end
    end

    test "S$80 comes off each lesson of a weekly one, and an amount code made before the most is held to it too" do
      dear
      PromoCode.create!(code: "HALF50", percent_off: 50)
      PromoCode.create!(code: "BIG500", amount_off_cents: 50_000)
      asked = { repeat: true }
      assert_equal "Every lesson is S$920 (S$80 off with HALF50). HALF50 takes at most S$80 off a lesson.", request(t("2026-12-16 07:00"), promo_code: "half50", **asked).promo_line
      assert_equal "This lesson is S$920 (S$80 off with BIG500). BIG500 takes at most S$80 off a lesson.", request(sunday, promo_code: "big500").promo_line
      series = book(t("2026-12-16 07:00"), promo_code: "half50", **asked).series.sole
      AcceptSeries.new(coach, series, now: now + 1.minute).call
      assert_equal [ 92_000 ], series.lessons.map { payment(_1).card_cents }.uniq
      assert_operator series.lessons.size, :>, 1
    end

    test "a coach's own code has no such limit, and neither has a HiCoach code that takes less" do
      dear
      assert_equal "This lesson is S$500 (S$500 off with SUMMER10).", request(sunday).promo_line
      coach.coach_sports.sole.update!(hourly_rate_cents: 8000)
      PromoCode.create!(code: "FREE100", percent_off: 100)
      assert_equal "This lesson is S$0 (S$80 off with FREE100).", request(sunday, promo_code: "free100").promo_line
    end

    test "what was booked with a code before there was a limit keeps what was agreed, the later lessons of a weekly one too" do
      dear
      PromoCode.create!(code: "HALF50", percent_off: 50)
      lesson = book(sunday, promo_code: "half50").lessons.sole
      lesson.update_columns(promo_most_cents: nil)
      assert_equal [ 50_000, full - Fees.now.coach_receives_cents(50_000) ], [ payment(lesson).card_cents, payment(lesson).hicoach_pays_cents ]

      series = book(t("2026-12-16 07:00"), by: :priya, promo_code: "half50", repeat: true).series.sole
      series.update_columns(promo_most_cents: nil)
      AcceptSeries.new(coach, series.reload, now: now + 1.minute).call
      assert_equal [ 50_000 ], series.lessons.map { payment(_1).card_cents }.uniq
    end

    test "no code typed books as before" do
      lesson = book(sunday, promo_code: "  ").lessons.sole
      assert_nil lesson.promo_code
      assert_equal 8000, payment(lesson).card_cents
    end

    test "the total limit holds, and the last use can't be taken twice" do
      @code.update!(max_uses: 1)
      book(sunday)
      assert_equal "SUMMER10 has been used as many times as it allows.", refusal(t("2026-12-16 07:00"), by: :priya).message
      assert_equal 1, uses
    end

    test "it comes off the card's part only: credit that pays a lesson in full leaves the code for the next lesson" do
      give_credit(marcus, 60)
      first, second = book(sunday, t("2026-12-16 07:00")).lessons
      assert_equal [ 60, nil, @code ], [ first.reload.reserved_credit_minutes, first.promo_code, second.promo_code ]
      assert_equal [ 0, 4000 ], [ payment(first).card_cents, payment(second).card_cents ]
    end

    test "a code for some lesson days is asked about the lesson it comes off, not the first lesson asked for" do
      PromoCode.create!(code: "SUNONLY", percent_off: 100, lessons_to: Date.new(2026, 12, 13))
      give_credit(marcus, 60)
      wednesday = t("2026-12-16 08:00")
      # Credit pays for Sunday, so the code would come off Wednesday, which is past its last lesson day.
      assert_equal "SUNONLY is for lessons until Sun 13 Dec.", request(sunday, wednesday, promo_code: "sunonly").promo_line
      with_payments { assert_equal 8000, request(sunday, wednesday, promo_code: "sunonly").held_cents, "the page holds Wednesday in full" }
      error = refusal(sunday, wednesday, promo_code: "sunonly")
      assert_equal [ "promo_code", "SUNONLY is for lessons until Sun 13 Dec." ], [ error.code, error.message ]
      assert_equal [ 0, 0 ], [ Lesson.where(payer: marcus, status: "waiting_for_coach").count, PromoCodeUse.count ]

      # A lesson past the code's days that credit pays for doesn't stand in the way of one inside them.
      PromoCode.create!(code: "WEDONLY", percent_off: 100, lessons_from: Date.new(2026, 12, 16))
      first, second = book(sunday, wednesday, promo_code: "wedonly").lessons
      assert_equal [ nil, "WEDONLY", 0, 7612 ], [ first.promo_code, second.promo_code.code, payment(second).card_cents, payment(second).hicoach_pays_cents ]
    end

    test "credit that pays for everything asked for refuses the code, and books nothing" do
      give_credit(marcus, 60)
      error = refusal(sunday)
      assert_equal [ "promo_no_card", 422 ], [ error.code, error.http_status ]
      assert_equal 0, uses
      assert_equal 0, CreditUse.count, "the credit is free again"
    end

    test "with no card saved, a code that can't be used is said before a card is asked for" do
      wednesday = t("2026-12-16 08:00")
      PromoCode.create!(code: "SUNONLY", percent_off: 50, lessons_to: Date.new(2026, 12, 13))
      with_payments do
        assert_equal "card_needed", refusal(sunday).code, "the code can be used"
        give_credit(marcus, 60)
        assert_equal "promo_no_card", refusal(sunday).code
        error = refusal(sunday, wednesday, promo_code: "sunonly")
        assert_equal [ "promo_code", "SUNONLY is for lessons until Sun 13 Dec." ], [ error.code, error.message ]
        assert_equal "card_needed", refusal(sunday, wednesday).code, "it comes off Wednesday, which a card pays"
      end
      assert_equal [ 0, 0 ], [ PromoCodeUse.count, CreditUse.count ]
    end

    test "credit that pays part: the code takes its half of what the card pays" do
      give_credit(marcus, 30)
      lesson = book(sunday).lessons.sole
      assert_equal [ 30, 4000, 2000, 2000 ],
                   [ lesson.reload.reserved_credit_minutes, payment(lesson).lesson_part_cents, payment(lesson).promo_off_cents, payment(lesson).card_cents ]
    end

    test "an amount code takes off no more than the price, and a free lesson holds nothing" do
      @code.update_columns(percent_off: nil, amount_off_cents: 10_000)
      lesson = book(sunday).lessons.sole
      assert_equal [ 8000, 0 ], [ payment(lesson).promo_off_cents, payment(lesson).card_cents ]
      assert_not Payments::PlaceHold.due?(lesson, now)
    end

    test "a price the code brings under S$1.04 is charged S$1.04" do
      @code.update_columns(percent_off: 99)
      lesson = book(sunday).lessons.sole
      assert_equal [ 80, 104 ], [ payment(lesson).card_lesson_cents, payment(lesson).card_cents ]
      assert_equal "S$0.80 (S$79.20 off with SUMMER10). HiCoach doesn't allow a payment below S$1.04, so your card pays S$1.04",
                   Copy.promo_price_of(payment(lesson))
    end

    test "never on a group class" do
      coach.coach_sports.sole.update!(class_rates: { "2" => 6000, "3" => 5000 })
      error = refusal(sunday, class_size: "3", location_name: "Kallang")
      assert_equal [ "promo_class", 422 ], [ error.code, error.http_status ]
      assert_equal Copy.refusal("promo_class"), request(sunday, class_size: "3", location_name: "Kallang").promo_line
      assert_equal [ 0, 0 ], [ Lesson.where(payer: marcus, starts_at: sunday).count, uses ]
    end

    test "the use is given back when the coach declines, the request lapses or it is taken back, and the code works again" do
      lesson = book(sunday).lessons.sole
      DeclineBooking.new(coach, lesson, now: now + 1.minute).call
      assert_equal [ 0, @code ], [ uses, lesson.reload.promo_code ]

      lesson = book(sunday).lessons.sole
      TakeBack.new(marcus, lesson, now: now + 2.minutes).call
      assert_equal 0, uses

      lesson = book(sunday).lessons.sole
      travel_to(sunday) { Lapse.new(now: sunday).call }
      assert_equal [ "cancelled", 0 ], [ lesson.reload.status, uses ]
    end

    test "a free cancellation gives the use back; a late one is charged at the discounted price and keeps it" do
      lesson = book(sunday).lessons.sole
      AcceptBooking.new(coach, lesson, now: now + 1.minute).call
      Cancellation.create!(lesson: lesson, reason: "student", inside_window: true, cancelled_by: marcus, cancelled_at: now + 2.minutes)
      lesson.update!(status: "cancelled")
      assert lesson.cancellation.charged?
      assert_equal [ 1, 4000 ], [ uses, payment(lesson).card_cents ]
      # The full price beside what the code took off, on hicoach.app and in the app.
      page = Student::LessonPage.new(lesson, marcus, now: now + 3.minutes)
      assert_equal [ [ "Price", "S$80" ], [ "Promo code", "SUMMER10: S$40 off" ] ], page.rows.select { %w[Price Promo\ code].include?(_1.first) }
      assert_includes Student::App::LessonScreen.new(page, marcus, now: now + 3.minutes).call[:rows],
                      { label: "Promo code", value: "SUMMER10: S$40 off", maps_url: nil }

      other = book(t("2026-12-16 07:00"), by: :priya).lessons.sole
      AcceptBooking.new(coach, other, now: now + 1.minute).call
      Cancellation.create!(lesson: other, reason: "student", inside_window: false, cancelled_by: users(:priya), cancelled_at: now + 2.minutes)
      other.update!(status: "cancelled")
      assert_not other.cancellation.charged?
      assert_equal [ marcus.id ], @code.uses.counted.pluck(:user_id)
      assert_empty Student::LessonPage.new(other, users(:priya), now: now + 3.minutes).rows.select { [ "Price", "Promo code" ].include?(_1.first) }
    end

    test "a lesson that is back on after it was cancelled free counts the use again, so the code can't be used on another one" do
      lesson = book(sunday).lessons.sole
      AcceptBooking.new(coach, lesson, now: now + 1.minute).call
      Cancellation.create!(lesson: lesson, reason: "student", inside_window: false, cancelled_by: marcus, cancelled_at: now + 2.minutes)
      lesson.update!(status: "cancelled")
      assert_equal 0, uses
      lesson.update!(status: "confirmed")
      assert_equal [ 1, "You've already used SUMMER10." ], [ uses, refusal(t("2026-12-16 07:00"), at: now + 3.minutes).message ]
    end

    test "the code stays on a lesson that moves" do
      lesson = book(sunday).lessons.sole
      lesson.move_to!(t("2026-12-16 07:00"), t("2026-12-16 08:30"))
      assert_equal [ @code, 12_000, 6000 ], [ lesson.reload.promo_code, lesson.price_cents, payment(lesson).card_cents ]
      PromoCodes.stop!(@code)
      assert_equal 6000, payment(lesson).card_cents, "a code that ended after the booking still applies"
    end

    test "weekly: the use is counted on the request, and the code goes on the lessons its weeks cover" do
      series = book(t("2026-12-16 07:00"), repeat: true).series.sole
      assert_equal [ @code, 1 ], [ series.promo_code, uses ]
      assert_equal series, @code.uses.sole.recurring_series
      AcceptSeries.new(coach, series, now: now + 1.minute).call
      lessons = series.lessons.order(:starts_at).to_a
      assert_operator lessons.size, :>=, 2
      assert_equal [ @code, nil ], lessons.first(2).map(&:promo_code), "the first lesson only"
      assert_equal [ 4000, 8000 ], lessons.first(2).map { payment(_1).card_cents }
    end

    test "weekly: a set number of weeks is counted from the first lesson, and every lesson has no end" do
      @code.update!(weekly_weeks: 2)
      series = book(t("2026-12-16 07:00"), repeat: true).series.sole
      first = series.first_starts_at
      assert_equal [ @code, @code, nil ], [ first, first + 1.week, first + 2.weeks ].map { series.promo_code_for(_1) }
      @code.update!(weekly_weeks: nil)
      assert_equal @code, series.reload.promo_code_for(first + 40.weeks)
    end

    test "weekly: a request declined, lapsed or taken back gives the use back" do
      series = book(t("2026-12-16 07:00"), repeat: true).series.sole
      DeclineSeries.new(coach, series, now: now + 1.minute).call
      assert_equal 0, uses
      series = book(t("2026-12-16 07:00"), repeat: true).series.sole
      TakeBack.new(marcus, series, now: now + 2.minutes).call
      assert_equal 0, uses
    end

    test "weekly: one the coach accepted keeps the use when it ends later" do
      series = book(t("2026-12-16 07:00"), repeat: true).series.sole
      AcceptSeries.new(coach, series, now: now + 1.minute).call
      series.reload.update!(status: "cancelled")
      assert_equal 1, uses
    end

    test "the booking page's line says what the code would do before anything is sent" do
      assert_equal "This lesson is S$40 (S$40 off with SUMMER10).", request(sunday).promo_line
      assert_equal "Your first lesson is S$40 (S$40 off with SUMMER10). A code comes off one lesson.",
                   request(sunday, t("2026-12-16 07:00")).promo_line
      assert_equal "The first lesson is S$40 (S$40 off with SUMMER10). After that, S$80 a lesson.",
                   request(t("2026-12-16 07:00"), repeat: true).promo_line
      assert_equal "NOPE isn't a code we know. Check the spelling.", request(sunday, promo_code: "nope").promo_line
      assert_nil request(sunday, promo_code: nil).promo_line
      assert_nil request.promo_line, "no time picked yet"
      assert_equal 0, PromoCodeUse.count
      assert_equal 0, Lesson.where(payer: marcus, status: "waiting_for_coach").count

      @code.update!(weekly_weeks: nil)
      assert_equal "Every lesson is S$40 (S$40 off with SUMMER10).", request(t("2026-12-16 07:00"), repeat: true).promo_line
      @code.update!(weekly_weeks: 4)
      assert_equal "Lessons in the first 4 weeks are S$40 (S$40 off with SUMMER10). After that, S$80 a lesson.",
                   request(t("2026-12-16 07:00"), repeat: true).promo_line
    end

    # Until 26 Dec 2026 it named only the code's price, though an hour of credit pays for the first lesson.
    test "weekly, with credit to use first: the line says so, and that the code only comes off what the card pays" do
      wednesday = t("2026-12-16 07:00")
      with_payments do
        give_credit(marcus, 60)
        line = "The first lesson is S$40 (S$40 off with SUMMER10). After that, S$80 a lesson. Your credit pays first, and SUMMER10 only comes off what your card pays."
        assert_equal line, request(wednesday, repeat: true).promo_line
        assert_equal line, request(wednesday).promo_line_if_weekly, "the question asked before sending"
        CreditBatch.where(payer: marcus).delete_all
        assert_not_includes request(wednesday, repeat: true).promo_line, "credit"
      end
    end

    test "what is held at booking is the price after the code" do
      with_payments do
        assert_equal 4000, request(sunday).held_cents
        assert_equal 12_000, request(sunday, t("2026-12-16 07:00")).held_cents
        assert_equal 8000, request(sunday, promo_code: "nope").held_cents
      end
    end
  end
end
