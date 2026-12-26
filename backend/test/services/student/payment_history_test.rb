require "test_helper"
require "support/paid_pages"

# "Payments" (docs/requirements.md, "Payments page"): Lisa Moh's December 2026, matched with her card statement. Chloe
# is her child, and James Wu is another login.
module Student
  class PaymentHistoryTest < ActiveSupport::TestCase
    setup { travel_to t("2026-12-31 20:00") }

    def lisa = users(:lisa)
    def daniel = coach_profiles(:daniel)
    def card = @card ||= give_card(lisa)
    def page(user = lisa, **) = PaymentHistory.new(user, **)
    def rows(...) = page(...).months.flat_map(&:rows)
    # "8 Dec", title, who, lines, amount.
    def words(row) = [ row.day, row.title, row.who, *row.lines, row.amount ]

    def lesson(at, learner: :chloe, **attributes)
      create_confirmed(learner: learner, payer: lisa, starts_at: t(at), ends_at: t(at) + 1.hour, status: "completed", **attributes)
    end

    def charge(subject, cents, at, **attributes)
      CardPayment.create!({ (subject.is_a?(Lesson) ? :lesson : :group_class_place) => subject, payer: lisa, payment_card: card, status: "charged",
                            amount_cents: cents, charged_cents: cents, held_at: t(at), settled_at: t(at), intent_id: "int_#{SecureRandom.hex(4)}" }.merge(attributes))
    end

    def refund(paid, cents, at, status: "done", **attributes)
      paid.card_refunds.create!(amount_cents: cents, status: status, created_at: t(at), updated_at: t(at), **attributes)
    end

    def package(cents, at, **attributes)
      offer = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: cents)
      PackagePurchase.create!({ package: offer, coach_profile: daniel, sport: sports(:tennis), payer: lisa, hours: 10, price_cents: cents, expiry_weeks: 52,
                                payout: "per_lesson", status: "paid", charged_cents: cents, paid_at: t(at), intent_id: "int_#{SecureRandom.hex(4)}" }.merge(attributes))
    end

    def class_place
      group = GroupClass.create!(coach_profile: daniel, sport: sports(:tennis), title: "Rally class", starts_at: t("2026-12-22 10:00"), ends_at: t("2026-12-22 11:00"),
                                 capacity: 4, min_students: 1, location_name: "Kallang Tennis Centre", cancellation_window_hours: 24,
                                 rates: { "1" => 4600, "2" => 4600, "3" => 4600, "4" => 4600 })
      group.places.create!(learner: learners(:chloe), payer: lisa, status: "confirmed")
    end

    test "a month adds up to the card statement: by the day the money moved, with packages, refunds and charges" do
      charge(lesson("2026-11-30 23:00"), 8200, "2026-12-01 00:03")
      refund(charge(lesson("2026-12-08 09:00"), 8100, "2026-12-08 10:03"), 4050, "2026-12-10 09:00")
      charge(lesson("2026-12-09 09:00"), 12_300, "2026-12-09 10:03")
      late = lesson("2026-12-11 09:00", status: "cancelled")
      Cancellation.create!(lesson: late, cancelled_by: lisa, reason: "student", inside_window: true, cancelled_at: t("2026-12-11 01:00"))
      charge(late, 8300, "2026-12-11 01:05")
      owed = lesson("2026-12-03 09:00")
      charge(owed, 8500, "2026-12-15 09:00")
      UnpaidCharge.create!(lesson: owed, payer: lisa, amount_cents: 8500, reason: "card_declined", paid_at: t("2026-12-15 09:00"))
      charge(class_place, 4600, "2026-12-22 11:03")
      package(75_000, "2026-12-24 02:58")
      # Not hers, or not taken.
      charge(lesson("2026-12-12 09:00"), 8400, "2026-12-12 10:03", payer: users(:james_wu), payment_card: give_card(users(:james_wu)))
      charge(lesson("2027-01-02 09:00", status: "confirmed"), 8000, "2026-12-27 09:00", status: "held", charged_cents: nil, settled_at: nil)

      month = page.months.sole
      assert_equal [ "December 2026", "Total S$1,209.50", nil ], [ month.name, month.total_line, month.ways_line ]
      assert_equal [
        [ "Thu 24 Dec", "10 hours of tennis with Daniel", nil, "Card", "S$750" ],
        [ "Tue 22 Dec", "Rally class with Daniel", "Chloe", "Class on Tue 22 Dec, 10:00 am", "Visa ending 4242", "S$46" ],
        [ "Tue 15 Dec", "Tennis with Daniel", "Chloe", "Lesson on Thu 3 Dec, 9:00 am", "Visa ending 4242", "S$85" ],
        [ "Fri 11 Dec", "Tennis with Daniel", "Chloe", "Cancelled lesson on Fri 11 Dec, 9:00 am", "Visa ending 4242", "S$83" ],
        [ "Thu 10 Dec", "Refund: Tennis with Daniel", "Chloe", "Lesson on Tue 8 Dec, 9:00 am", "Sent back", "-S$40.50" ],
        [ "Wed 9 Dec", "Tennis with Daniel", "Chloe", "Lesson on Wed 9 Dec, 9:00 am", "Visa ending 4242", "S$123" ],
        [ "Tue 8 Dec", "Tennis with Daniel", "Chloe", "Lesson on Tue 8 Dec, 9:00 am", "Visa ending 4242", "S$81" ],
        [ "Tue 1 Dec", "Tennis with Daniel", "Chloe", "Lesson on Mon 30 Nov, 11:00 pm", "Visa ending 4242", "S$82" ]
      ], month.rows.map { words(_1) }
      assert_equal Admin::Students::Page.new(lisa, now: Time.current).spent_cents, month.cents, "what staff read as Spent"
    end

    test "what was paid by PayNow, or straight to the coach or HiCoach, is said apart from the card" do
      charge(lesson("2026-12-08 09:00"), 8000, "2026-12-08 10:00")
      package(75_000, "2026-12-09 09:00", paynow: true)
      %w[coach hicoach].each_with_index do |to, i|
        UnpaidCharge.create!(lesson: lesson("2026-12-1#{i} 09:00"), payer: lisa, amount_cents: 8500, reason: "card_declined", paid_at: t("2026-12-15 09:0#{i}"), paid_to: to)
      end
      # Neither is money: HiCoach let it go, and a package's credit paid it.
      [ UnpaidCharge::NOBODY, UnpaidCharge::CREDIT ].each_with_index do |to, i|
        UnpaidCharge.create!(lesson: lesson("2026-12-1#{i + 2} 09:00"), payer: lisa, amount_cents: 9900, reason: "card_declined", paid_at: t("2026-12-15 09:00"), paid_to: to)
      end
      month = page.months.sole
      assert_equal [ "Total S$1,000", "S$80 by card, S$750 by PayNow, S$170 paid directly" ], [ month.total_line, month.ways_line ]
      assert_equal [ "Paid directly to HiCoach", "Paid directly to Daniel", "PayNow", "Visa ending 4242" ], month.rows.map { _1.lines.last }
    end

    test "with two people paid for, a line says how much for each, with packages by themselves, and adds up" do
      ben = learners(:chloe).dup.tap { _1.update!(name: "Ben Moh") }
      charge(lesson("2026-12-08 09:00"), 8000, "2026-12-08 10:00")
      assert_nil page.months.sole.names_line, "one person"
      package(75_000, "2026-12-09 09:00", paynow: true)
      assert_nil page.months.sole.names_line, "one person and a package"
      refund(charge(lesson("2026-12-10 09:00").tap { _1.update!(learner: ben) }, 5000, "2026-12-10 10:00"), 2000, "2026-12-11 09:00")
      month = page.months.sole
      assert_equal [ "Total S$860", "Ben\u00A0S$30, Chloe\u00A0S$80, Packages\u00A0S$750" ], [ month.total_line, month.names_line ]

      # Two with one first name are said by their whole names.
      ben.update!(name: "Chloe Tan")
      learners(:chloe).update!(name: "Chloe Moh")
      assert_equal "Chloe Moh\u00A0S$80, Chloe Tan\u00A0S$30, Packages\u00A0S$750", page.months.sole.names_line
      # A month apart has no line of its own unless it has two people too.
      charge(lesson("2026-11-10 09:00").tap { _1.update!(learner: ben) }, 5000, "2026-11-10 10:00")
      assert_nil page.months.last.names_line
      ben.update!(name: LessonLinks::Create::NEW_STUDENT)
      assert_nil page.months.first.names_line
    end

    test "credit used is S$0 and says what paid for it, and so is credit given back" do
      bought = package(75_000, "2026-12-01 09:00")
      batch = give_credit(lisa, 600, source: "package", package_purchase: bought)
      used = lesson("2026-12-08 09:00", reserved_credit_minutes: 60)
      CreditUse.where(lesson: used).delete_all
      CreditUse.create!(credit_batch: batch, lesson: used, minutes: 60, status: "used", created_at: t("2026-12-02 09:00"))
      assert_equal [ "reserved" ], lesson("2027-01-05 09:00", status: "confirmed").credit_uses.map(&:status), "booked with, and not used yet"
      give_credit(lisa, 30, source: "waiver", lesson: used, added_at: t("2026-12-09 09:00"))
      shown = rows
      assert_equal [ "Wed 9 Dec", "Refund: Tennis with Daniel", "Chloe", "Lesson on Tue 8 Dec, 9:00 am", "0.5 credits refunded", "S$0" ], words(shown[0])
      assert_equal [ "Tue 8 Dec", "Tennis with Daniel", "Chloe", "Lesson on Tue 8 Dec, 9:00 am", "1 credit used, from 10 hours of tennis bought on Tue 1 Dec", "S$0" ], words(shown[1])
      assert_equal [ 3, "Total S$750", nil ], [ shown.size, page.months.sole.total_line, page.months.sole.ways_line ]
    end

    test "credit nobody booked by its last day is said on that day, S$0, but not what a lesson still holds" do
      bought = package(75_000, "2026-12-01 09:00")
      batch = give_credit(lisa, 240, source: "package", package_purchase: bought, expires_on: "2026-12-31")
      assert_equal %w[used reserved], [ [ "2026-12-08 09:00", "completed" ], [ "2027-01-05 09:00", "confirmed" ] ].map { |at, status|
        held = lesson(at, status: status, reserved_credit_minutes: 60)
        CreditUse.where(lesson: held).delete_all
        CreditUse.create!(credit_batch: batch, lesson: held, minutes: 60, status: status == "completed" ? "used" : "reserved").status
      }
      give_credit(lisa, 30, source: "waiver", expires_on: "2026-12-30", paid_back_minutes: 30)
      expired = -> { rows.select { _1.lines.last.include?("expired") } }
      assert_empty expired.call, "it can still be booked with on its last day, and what went back as money didn't expire"

      travel_to t("2027-01-01 00:01")
      assert_equal [ [ "Thu 31 Dec", "Tennis credit with Daniel", nil, "2 credits expired unused, from 10 hours of tennis bought on Tue 1 Dec", "S$0" ] ], expired.call.map { words(_1) }
      assert_equal "Total S$750", page.months.sole.total_line
      assert_empty rows(users(:james_wu)), "each login sees its own"
    end

    test "an hour that came back is taken off credit already past its last day, not off credit that ends that day" do
      used = lesson("2026-12-14 09:00", status: "cancelled")
      give_credit(lisa, 60, expires_on: "2026-12-10")
      give_credit(lisa, 30, expires_on: "2026-12-12")
      give_credit(lisa, 60, source: Credits::KEPT_SOURCE, lesson: used, added_at: t("2026-12-12 09:00"), expires_on: "2027-01-09")
      expired = rows.select { _1.lines.last.include?("expired") }
      assert_equal [ [ "Sat 12 Dec", "0.5 credits expired unused" ] ], expired.map { [ _1.day, _1.lines.last[/\A.*unused/] ] }
    end

    test "a refund counts once it hasn't failed, and money a bank took back comes off" do
      paid = charge(lesson("2026-12-08 09:00"), 8000, "2026-12-08 10:00")
      refund(paid, 1000, "2026-12-09 09:00", status: "sent")
      refund(paid, 2000, "2026-12-10 09:00", status: "failed", failure_reason: "closed")
      refund(paid, 500, "2026-12-11 09:00", status: "failed", settled_at: t("2026-12-12 09:00"), settled_by: users(:sarah_koh), settled_note: "PayNow")
      other = charge(lesson("2026-12-07 09:00"), 6000, "2026-12-07 10:00")
      dispute = CardDispute.create!(card_payment: other, airwallex_id: "dst_1", stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 6000,
                                    opened_at: t("2026-12-13 09:00"), taken_at: t("2026-12-15 09:00"))
      assert_equal "Tue 15 Dec", rows.first.day, "the day the bank took it, not the day it first asked"
      assert_equal [ [ "Taken back by your bank", "-S$60" ], [ "S$5 was settled another way", "S$0" ], [ "S$20 couldn't be sent back", "S$0" ],
                     [ "On its way back", "-S$10" ], [ "Visa ending 4242", "S$80" ], [ "Visa ending 4242", "S$60" ] ], rows.map { [ _1.lines.last, _1.amount ] }
      assert_equal "Total S$70", page.months.sole.total_line
      dispute.update!(status: "WON")
      assert_equal "Total S$130", page.months.sole.total_line
    end

    test "money taken before its lesson, for a try that failed, or for nothing that was owed is here too" do
      early = charge(lesson("2027-01-05 09:00", status: "confirmed"), 8000, "2026-12-20 09:00", status: "held", taken_early_at: t("2026-12-20 09:00"), settled_at: nil)
      assert_equal [ "Sun 20 Dec", "Visa ending 4242, taken before the lesson", "S$80" ], words(rows.sole).values_at(0, 4, 5)
      early.update!(status: "charged", settled_at: t("2027-01-05 10:00"))
      assert_equal "Sun 20 Dec", rows.sole.day, "the day it left the card"

      refund(package(75_000, "2026-12-21 09:00", status: "failed", paid_at: nil, charged_cents: 0), 75_000, "2026-12-21 09:00")
      stray = charge(class_place, 4600, "2026-12-22 09:00", status: "needs_action", charged_cents: nil, settled_at: nil)
      LeftOverPayment.create!(card_payment: stray, amount_cents: 4600, why: "nothing was owed", created_at: t("2026-12-22 09:00"))
      assert_equal %w[S$46 -S$750 S$750 S$80].sort, rows.map(&:amount).sort
      assert_equal "Total S$126", page.months.sole.total_line

      stray.update!(created_at: t("2026-12-22 08:50"))
      assert_equal "Visa ending 4242", rows.find { _1.cents == 4600 }.lines.last
      stray.update!(created_at: t("2026-12-18 09:00"))
      assert_equal "Visa ending 4242, may have been taken on an earlier day", rows.find { _1.cents == 4600 }.lines.last, "HiCoach heard of it days after"
    end

    test "more payments are no more questions to the database" do
      pay = ->(day) { refund(charge(lesson("2026-12-#{day} 09:00"), 8000, "2026-12-#{day} 10:00"), 100, "2026-12-#{day} 11:00") }
      asked = -> { count = 0; ActiveSupport::Notifications.subscribed(->(*) { count += 1 }, "sql.active_record") { rows }; count }
      pay.("08")
      asked.call # the first time in a run, Rails also asks how its tables look
      one = asked.call
      %w[09 10 11 12].each(&pay)
      assert_equal one, asked.call
    end

    test "one year at a time: the newest with something in it, unless another is asked for" do
      assert_equal [ PaymentHistory::NONE, [], nil ], [ page.none_line, page.months, page.year ]
      charge(lesson("2025-12-31 23:00"), 8000, "2026-01-01 00:03")
      charge(lesson("2025-12-30 10:00"), 7000, "2025-12-30 11:03")
      assert_equal [ 2026, [ 2025 ], [ "January 2026" ] ], [ page.year, page.other_years, page.months.map(&:name) ]
      assert_equal [ 2025, [ 2026 ], [ "December 2025" ] ], page(year: "2025").then { [ _1.year, _1.other_years, _1.months.map(&:name) ] }
      assert_equal 2026, page(year: "nonsense").year
    end

    test "what was paid in the old app is said not to be here" do
      assert_nil page.old_app_line
      lesson("2026-10-08 09:00", paid_in_old_app: true)
      assert_equal PaymentHistory::OLD_APP, page.old_app_line
    end
  end
end
