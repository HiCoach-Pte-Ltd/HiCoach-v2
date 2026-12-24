require "test_helper"
require_relative "admin_test_helper"

# The payments on a student's page in the admin panel: what staff read when somebody says that money was taken twice.
class AdminStudentPaymentsTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  def sarah = users(:sarah_koh)
  def daniel = coach_profiles(:daniel)

  setup do
    sign_in_staff
    @card = give_card(sarah)
  end

  def lesson(day) = create_confirmed(learner: :sarah_koh, status: "completed", starts_at: t("2026-12-#{day} 10:00"), ends_at: t("2026-12-#{day} 11:00"))

  def payment(lesson, **more)
    CardPayment.create!({ lesson: lesson, payer: sarah, payment_card: @card, amount_cents: 8000, status: "charged", charged_cents: 8000,
                          intent_id: "int_#{SecureRandom.hex(3)}", held_at: t("2026-12-02 09:00") }.merge(more))
  end

  # The rows of the Payments card as [when, what for, amount, what happened, paid with, id].
  def rows(**params)
    get admin_student_path(sarah, **params)
    assert_response :ok
    css_select("#payments tbody tr").map { |row| row.css("td").map { _1.text.squish } }
  end

  test "each payment says when it was taken, for what, on which card and Airwallex's id, newest first" do
    first = lesson("08")
    payment(first, intent_id: "int_1", settled_at: t("2026-12-08 11:01"))
    payment(lesson("09"), intent_id: "int_2", settled_at: t("2026-12-09 11:01"))
    payment(lesson("10"), intent_id: "int_3", status: "released", charged_cents: nil, settled_at: t("2026-12-07 12:00"))
    payment(lesson("11"), intent_id: "int_4", status: "held", charged_cents: nil, held_at: t("2026-12-05 09:00"))

    assert_equal [
      [ "Wed 9 Dec 2026, 11:01 am", "Lesson on Wed 9 Dec 2026, 10:00 am with Daniel Reyes, for Sarah Koh", "S$80", "Taken", "Visa ending 4242", "int_2" ],
      [ "Tue 8 Dec 2026, 11:01 am", "Lesson on Tue 8 Dec 2026, 10:00 am with Daniel Reyes, for Sarah Koh", "S$80", "Taken", "Visa ending 4242", "int_1" ],
      [ "Mon 7 Dec 2026, 12:00 pm", "Lesson on Thu 10 Dec 2026, 10:00 am with Daniel Reyes, for Sarah Koh", "S$80", "Held, then let go: not taken", "Visa ending 4242", "int_3" ],
      [ "Sat 5 Dec 2026, 9:00 am", "Lesson on Fri 11 Dec 2026, 10:00 am with Daniel Reyes, for Sarah Koh", "S$80", "Held, not taken", "Visa ending 4242", "int_4" ]
    ], rows
    assert_select "#payments a[href=?]", admin_lesson_path(first)
  end

  test "a hold being taken while Airwallex hasn't answered yet doesn't read as not taken" do
    payment(lesson("08"), status: "held", charged_cents: 8000)
    assert_equal "Being taken: Airwallex hasn't answered yet", rows.sole[3]
  end

  test "a payment that came in for something already paid reads as taken, with where to settle it" do
    taught = lesson("08")
    payment(taught, intent_id: "int_1", settled_at: t("2026-12-08 11:01"))
    second = payment(taught, intent_id: "int_2", status: "failed", failure_code: "declined", charged_cents: nil, settled_at: t("2026-12-08 11:00"))
    left = LeftOverPayment.record(second, 8000, "another payment has already paid for it")

    assert_equal "Taken, and it paid for nothing S$80 left over (another payment has already paid for it): settle it on Unpaid", rows.last[3]
    assert_select "#payments a[href=?]", admin_unpaid_lessons_path

    left.update!(settled_at: t("2026-12-09 10:00"), settled_by: User.find_by!(email: "sam@hicoach.app"))
    assert_includes rows.last[3], "settled by Sam Staff, Wed 9 Dec 2026, 10:00 am"
  end

  test "a payment that paid for its lesson and left something over reads as taken, with what is left" do
    paid = payment(lesson("08"), charged_cents: 16_000, settled_at: t("2026-12-08 11:01"))
    LeftOverPayment.record(paid, 8000, LeftOverPayment::CHANGED)

    assert_equal "S$160", rows.sole[2]
    assert rows.sole[3].start_with?("Taken S$80 left over"), rows.sole[3]
  end

  test "a refund and a dispute are told under the payment they are of" do
    paid = payment(lesson("08"), settled_at: t("2026-12-08 11:01"))
    CardRefund.create!(card_payment: paid, amount_cents: 4000, status: "done", created_at: t("2026-12-09 12:00"))
    CardDispute.create!(card_payment: paid, airwallex_id: "dst_1", stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 8000, opened_at: t("2026-12-10 08:00"))

    assert_equal "Taken Given back S$40, decided Wed 9 Dec 2026, 12:00 pm: sent to the card " \
                 "S$80 disputed with their bank, Thu 10 Dec 2026, 8:00 am: Needs HiCoach's answer", rows.sole[3]
  end

  test "packages are there too, by card and by PayNow, and a try that never went through says so" do
    bought = { coach_profile: daniel, sport: sports(:tennis), payer: sarah, hours: 10, price_cents: 75_000, expiry_weeks: 52, payout: "per_lesson",
               package: Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 75_000), fee_id: Fees.now.id }
    PackagePurchase.create!(**bought, status: "paid", charged_cents: 75_000, paid_at: t("2026-12-08 10:00"), intent_id: "int_p1", paynow: true)
    PackagePurchase.create!(**bought, status: "failed", intent_id: "int_p2", updated_at: t("2026-12-07 10:00"))

    assert_equal [ [ "Package: 10 hours of tennis with Daniel Reyes", "S$750", "Taken", "PayNow", "int_p1" ],
                   [ "Package: 10 hours of tennis with Daniel Reyes", "S$750", "Didn't go through: not taken", "", "int_p2" ] ], rows.map { _1.drop(1) }
  end

  test "a long list is cut off and says so, and somebody with no payment reads that" do
    assert_empty rows
    assert_select "#payments", /No payments yet/

    3.times { payment(lesson("0#{7 + _1}"), settled_at: t("2026-12-0#{7 + _1} 11:01")) }
    stub_const(Admin::StudentPayments, :SHOWN, 2) do
      assert_equal 2, rows.size
      assert_equal "All 3 payments", css_select("#payments a").last.text
      assert_equal 3, rows(payments: "all").size
    end
  end
end
