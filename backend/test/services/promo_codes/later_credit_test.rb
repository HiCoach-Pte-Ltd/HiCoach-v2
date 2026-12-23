require "test_helper"

module PromoCodes
  # Credit that arrives after a lesson was booked with a promo code (Joshua's M135 and M4). Sarah books an hour with
  # Daniel at S$80 on Wed 16 Dec 7:00 am, from Sat 12 Dec 8:45 am. His package is 2 hours for S$160: after the fee of
  # S$7.26 an hour of it brings Daniel S$76.37, half an hour S$38.18, and what is left over goes with its last minutes.
  class LaterCreditTest < ActiveSupport::TestCase
    include ActiveJob::TestHelper

    START = "2026-12-16 07:00".freeze

    setup do
      travel_to t("2026-12-12 08:45")
      CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
      @bank = Payments.gateway = Payments::Fake.new
      give_card(sarah)
      @package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 2, price_cents: 16_000)
    end
    teardown { Payments.gateway = nil }

    def daniel = coach_profiles(:daniel)
    def sarah = users(:sarah_koh)
    def code(**attributes) = @code ||= PromoCode.create!({ code: "FORTY", coach_profile: daniel, amount_off_cents: 4000 }.merge(attributes))
    def uses = code.uses.counted.count

    def buy(auto_renew: false)
      Packages::Buy.new(PackageLink.create!(coach_profile: daniel, package: @package), sarah, now: Time.current, auto_renew: auto_renew).call
                   .tap { @bank.captured.clear }
    end

    def book(at = START, with: code)
      Requests::Book.new(sarah, daniel, times: [ t(at) ], now: Time.current, promo_code: with&.code).call.lessons.sole
    end

    # Daniel accepts, and the package is renewed at once when that took its last hour.
    def accept(lesson)
      perform_enqueued_jobs(only: RenewPackageJob) { Requests::AcceptBooking.new(daniel, lesson, now: Time.current).call }
      lesson.reload
    end

    # A package that renews with 30 minutes left: 1 h 30 min of it is booked on Tue 15 Dec.
    def half_an_hour_left
      buy(auto_renew: true).tap do
        create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 14:00"), ends_at: t("2026-12-15 15:30"))
      end
    end

    def finish(lesson)
      travel_to lesson.ends_at + 5.minutes
      CardHoldsJob.perform_now
      CardChargesJob.perform_now
      lesson.reload
    end

    # The lesson ended and the card's part wasn't paid.
    def owed(day = "2026-12-08", **more)
      lesson = create_confirmed(learner: :sarah_koh, starts_at: t("#{day} 09:00"), ends_at: t("#{day} 10:00"), status: "completed", promo_code: code, **more)
      code.uses.create!(user: sarah, lesson: lesson)
      Payments::Unpaid.record(lesson, nil, now: lesson.ends_at)
      lesson
    end

    def paid_with(lesson) = Lessons::Payment.new(lesson.reload, now: Time.current).then { [ _1.credit_minutes, _1.card_cents ] }
    def left = Credits.balance(payer_id: sarah.id, coach_profile_id: daniel.id, sport_id: sports(:tennis).id, now: Time.current).minutes
    def earnings(lesson) = CoachEarning.where(lesson: lesson).order(:source).pluck(:source, :amount_cents)

    test "30 min of credit and a S$40 code pay for the hour: the package that renews at once leaves it as the booking page showed" do
      first = half_an_hour_left
      lesson = book
      assert_equal [ [ 30, 0 ], 0, 1 ], [ paid_with(lesson), left, uses ]

      accept(lesson)
      assert_equal "paid", first.reload.renewal.status
      assert_equal [ [ 30, 0 ], 120, 1 ], [ paid_with(lesson), left, uses ], "the 2 new hours are all hers to book"

      # The day before's lesson is charged on its own day, as the job does: the last cent goes with the lesson charged last.
      finish(Lesson.find_by!(starts_at: t("2026-12-15 14:00")))
      finish(lesson)
      assert_equal [ [ first.renewal.intent_id, 16_000 ] ], @bank.captured, "nothing but the package was paid by card"
      # The last of that package: S$152.74 less the S$114.55 its first 1 h 30 min brought.
      assert_equal [ [ "package_credit_used", 3819 ] ], earnings(lesson)
      assert_equal [ [ 30, 0 ], 120, 1 ], [ paid_with(lesson), left, uses ]
    end

    test "the same when she buys the package herself a day later, or credit comes back from a lesson she cancels" do
      give_credit(sarah, 30)
      lesson = accept(book)
      travel 1.day
      buy
      assert_equal [ [ 30, 0 ], 120, 1 ], [ paid_with(lesson), left, uses ]

      other = accept(book("2026-12-16 08:00", with: nil))
      assert_equal 60, left
      Lessons::CancelByStudent.new(sarah, other, scope: "this_lesson", now: Time.current).call
      assert_equal [ [ 30, 0 ], 120, 1 ], [ paid_with(lesson), left, uses ]
    end

    test "after the lesson's end too: a renewal pays what she owes, but not an hour the code paid, only its distance charge stays owed" do
      code(amount_off_cents: 8000)
      purchase = buy
      lesson = owed(surcharge_cents: 1500)
      assert_equal 1500, lesson.unpaid_charge.amount_cents
      assert_empty Packages::PayOwed.call(purchase, now: Time.current)
      assert_equal [ [ 0, 1500 ], 120, 1, 1500 ], [ paid_with(lesson), left, uses, lesson.unpaid_charge.reload.amount_cents ]
    end

    test "a code that paid a part comes back once later credit pays for the whole lesson, and can be typed again" do
      lesson = accept(book)
      assert_equal [ [ 0, 4000 ], 1 ], [ paid_with(lesson), uses ]
      buy
      assert_equal [ [ 60, 0 ], 60, 0 ], [ paid_with(lesson), left, uses ]

      # A status that changes later doesn't count it again.
      finish(lesson)
      assert_equal 0, uses
      # S$80 less the fee of S$7.26 over 2 hours: an hour of the package.
      assert_equal [ [ "package_credit_used", 7637 ] ], earnings(lesson)
      CreditBatch.where(payer: sarah).update_all(expires_on: Date.new(2026, 12, 15))
      assert_equal [ 0, 4000 ], paid_with(book("2026-12-23 07:00"))
      assert_equal 1, uses
    end

    test "a request still waiting gets its credit and the code back, and the coach's yes doesn't count it again" do
      lesson = book
      buy
      assert_equal [ [ 60, 0 ], 0 ], [ paid_with(lesson), uses ]
      accept(lesson)
      assert_equal 0, uses
    end

    test "credit that pays for only some of what the code leaves to the card keeps the code's use" do
      lesson = accept(book)
      # S$40 off an hour leaves S$40. 15 min of credit leaves S$60, and S$20 after the code.
      Credits::TopUp.call(give_credit(sarah, 15))
      assert_equal [ [ 15, 2000 ], 1 ], [ paid_with(lesson), uses ]
      # 15 min more, and the code pays the rest. What comes after that isn't taken.
      Credits::TopUp.call(give_credit(sarah, 15))
      Credits::TopUp.call(give_credit(sarah, 45))
      assert_equal [ [ 30, 0 ], 45, 1 ], [ paid_with(lesson), left, uses ]
    end

    test "a lesson she owes S$40 for after the code: the credit that pays it gives the code back" do
      purchase = buy
      lesson = owed
      assert_equal 4000, lesson.unpaid_charge.amount_cents
      Packages::PayOwed.call(purchase, now: Time.current)
      assert_equal [ [ 60, 0 ], UnpaidCharge::CREDIT, 0 ], [ paid_with(lesson), lesson.unpaid_charge.reload.paid_to, uses ]
    end

    test "HiCoach's code: what HiCoach paid for a lesson the code made free stays; for one that credit pays it comes off, and the code is back" do
      code(coach_profile: nil, amount_off_cents: nil, percent_off: 100)
      free = accept(book)
      Credits::TopUp.call(give_credit(sarah, 60))
      finish(free)
      assert_equal [ [ [ "promo_code", 7612 ] ], 60, 1 ], [ earnings(free), left, uses ]

      @code = nil
      code(code: "HALF", coach_profile: nil, amount_off_cents: nil, percent_off: 50)
      CreditBatch.where(payer: sarah).delete_all
      purchase = buy
      half = owed
      assert_equal [ [ "promo_code", 3856 ] ], earnings(half)
      Packages::PayOwed.call(purchase, now: Time.current)
      assert_equal [ [ "package_credit_used", 7637 ], [ "promo_code", 3856 ], [ "promo_code_returned", -3856 ] ], earnings(half)
      assert_equal 0, uses
    end

    test "cancelled free afterwards: the 30 min and the code come back, and booked again it is as it was" do
      half_an_hour_left
      lesson = accept(book)
      Lessons::CancelByStudent.new(sarah, lesson, scope: "this_lesson", now: Time.current).call
      assert_equal [ 150, 0 ], [ left, uses ]

      lesson.reload.cancellation.destroy!
      lesson.reload.update!(status: "confirmed")
      assert_equal [ [ 30, 0 ], 120, 1 ], [ paid_with(lesson), left, uses ]
    end

    test "cancelled late afterwards: the 30 min are used and the code stays used, nothing is charged" do
      half_an_hour_left
      lesson = accept(book)
      travel_to t("2026-12-16 05:00")
      Lessons::CancelByStudent.new(sarah, lesson, scope: "this_lesson", now: Time.current).call
      assert_equal [ 120, 1 ], [ left, uses ]
      assert_equal [ [ "package_credit_used", 3818 ] ], earnings(lesson)
    end

    test "a code that came back can be somebody else's last use: the lesson keeps its price if a card pays for it again" do
      code(max_uses: 1)
      lesson = accept(book)
      batch = give_credit(sarah, 60)
      Credits::TopUp.call(batch)
      assert_equal 0, uses
      lisas = create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-16 12:00"), ends_at: t("2026-12-16 13:00"))
      Uses.count!(code, payer: users(:lisa), on: lisas)
      assert_equal 1, uses

      # Staff make it 2 hours: S$80 less S$40 for the hour without credit, as booked (rule 15, and M6).
      lesson.update!(ends_at: lesson.ends_at + 1.hour)
      assert_equal [ [ 60, 4000 ], 2 ], [ paid_with(lesson), uses ]
    end

    test "a weekly lesson keeps its one use" do
      Requests::Book.new(sarah, daniel, times: [ t(START) ], now: Time.current, repeat: true, promo_code: code.code).call
      assert_equal 1, uses
      Credits::TopUp.call(give_credit(sarah, 600))
      assert_equal 1, uses
    end
  end
end
