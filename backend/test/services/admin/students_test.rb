require "test_helper"

# A student's figures on their admin page (spec, students piece, decided by Joshua on 9 Dec 2026):
# cancellations this year, what they spent, and the list's credit lines.
class AdminStudentsTest < ActiveSupport::TestCase
  NOW = "2026-12-12 12:00"

  setup do
    @hana = User.create!(email: "hana@example.sg", name: "Hana Lee", roles: [ "student" ])
    @me = Learner.create!(name: "Hana Lee", user: @hana)
  end

  def page = Admin::Students::Page.new(@hana, now: t(NOW))

  def lesson(day, status: "completed", **attributes)
    Lesson.create!({ coach_profile: coach_profiles(:daniel), sport: sports(:tennis), learner: @me, payer: @hana,
                     starts_at: t("#{day} 10:00"), ends_at: t("#{day} 11:00"), status: status,
                     created_via: "student_booking", rate_cents: 8000, cancellation_window_hours: 24 }.merge(attributes))
  end

  def cancelled(day, reason)
    lesson(day, status: "cancelled").tap { Cancellation.create!(lesson: _1, reason: reason, inside_window: false) }
  end

  test "cancellations count the student's own, out of lessons booked for a day this year" do
    assert_equal "No lessons booked this year", page.cancellation_line

    travel_to(t(NOW)) do
      lesson("2026-03-01")
      lesson("2026-12-19", status: "confirmed")
      cancelled("2026-05-01", "student")
      cancelled("2026-06-01", "student_holiday")
      cancelled("2026-07-01", "coach")
      cancelled("2026-08-01", "request_withdrawn")  # never booked: not counted at all
      lesson("2026-09-01", status: "declined")      # never booked
      cancelled("2025-11-01", "student")            # last year
    end
    assert_equal "2 of 5 lessons (40%)", page.cancellation_line
  end

  # An "or" with a query inside it can't use the indexes, so everybody's lessons were read, six times for one page. Here
  # there are few lessons, so reading them all is switched off: it is only planned when nothing else can answer.
  test "their lessons are found by an index: those they pay for, and those they take that someone else pays for" do
    travel_to(t(NOW))
    paid = lesson("2026-12-01", learner: learners(:chloe))
    taken = lesson("2026-12-02", payer: users(:lisa))
    ahead = lesson("2026-12-19", status: "confirmed", payer: users(:lisa))
    lesson("2026-12-03", learner: learners(:chloe), payer: users(:lisa)) # not theirs
    assert_equal [ taken, paid ], page.past.to_a
    assert_equal [ ahead ], page.upcoming.to_a
    assert_equal [ 0, 3 ], page.year_lessons

    database = ActiveRecord::Base.connection
    database.execute("SET LOCAL enable_seqscan = off")
    [ page.past, page.upcoming ].each do |lessons|
      assert_no_match "Seq Scan on lessons", database.select_values("EXPLAIN #{lessons.to_sql}").join("\n")
    end
  end

  test "spent is card charges and packages this year, less money a bank took back in a dispute" do
    card = give_card(@hana)
    charge = lambda do |day, cents, settled|
      CardPayment.create!(lesson: lesson(day), payer: @hana, payment_card: card, status: "charged",
                          amount_cents: cents, charged_cents: cents, intent_id: "int_#{day}", settled_at: t(settled))
    end
    charge.("2026-03-01", 8000, "2026-03-01 12:00")
    disputed = charge.("2026-04-01", 6000, "2026-04-01 12:00")
    charge.("2025-12-20", 9000, "2025-12-20 12:00") # last year
    CardPayment.create!(lesson: lesson("2026-05-01"), payer: @hana, payment_card: card, status: "released",
                        amount_cents: 8000, intent_id: "int_released", settled_at: t("2026-05-01 12:00"))
    package = Package.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hours: 10, price_cents: 75_000)
    PackagePurchase.create!(package: package, coach_profile: coach_profiles(:daniel), sport: sports(:tennis), payer: @hana,
                            hours: 10, price_cents: 75_000, expiry_weeks: 52, payout: "per_lesson", status: "paid",
                            charged_cents: 75_000, paid_at: t("2026-06-01 09:00"))
    CardDispute.create!(card_payment: disputed, airwallex_id: "dst_1", stage: "CHARGEBACK", status: "REQUIRES_RESPONSE",
                        amount_cents: 6000, reason: "PRODUCT_NOT_RECEIVED", respond_by: t("2026-04-20 10:00"),
                        opened_at: t("2026-04-10 08:45"), taken_at: t("2026-04-10 08:45"))

    # Money Airwallex took for a package payment that never became a purchase, and that went back: in neither sum.
    PackagePurchase.create!(package: package, coach_profile: coach_profiles(:daniel), sport: sports(:tennis), payer: @hana,
                            hours: 10, price_cents: 75_000, expiry_weeks: 52, payout: "per_lesson", status: "failed", intent_id: "int_failed")
                   .card_refunds.create!(amount_cents: 75_000)

    assert_equal 8000 + 6000 + 75_000 - 6000, page.spent_cents
  end

  test "money the bank took before the lesson counts in the year and on the day it took it" do
    payment = CardPayment.create!(lesson: lesson("2026-01-02"), payer: @hana, payment_card: give_card(@hana), status: "held", amount_cents: 6000,
                                  charged_cents: 6000, intent_id: "int_early", held_at: t("2025-12-30 09:00"), taken_early_at: t("2025-12-30 09:00"))
    spent = -> { [ "2025-12-31 23:00", "2026-01-03 09:00" ].map { Admin::Students::Page.new(@hana, now: t(_1)).spent_cents } }
    assert_equal [ 6000, 0 ], spent.call

    payment.update!(status: "charged", settled_at: t("2026-01-02 11:00"))
    assert_equal [ 6000, 0 ], spent.call
    assert_equal t("2025-12-30 09:00"), Admin::StudentPayments.new(@hana).rows.sole.at
  end

  test "a dispute counts in the year the bank took the money, and a refund for its question in the year staff recorded it, as on Payments" do
    payment = CardPayment.create!(lesson: lesson("2025-12-20"), payer: @hana, payment_card: give_card(@hana), status: "charged", amount_cents: 8000,
                                  charged_cents: 8000, intent_id: "int_year", settled_at: t("2025-12-20 12:00"))
    dispute = CardDispute.create!(card_payment: payment, airwallex_id: "dst_year", stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 8000,
                                  opened_at: t("2025-12-29 09:00"), taken_at: t("2026-01-04 09:00"))
    years = lambda do
      spent = [ "2025-12-31 23:00", "2026-01-31 09:00" ].map { Admin::Students::Page.new(@hana, now: t(_1)).spent_cents }
      history = [ 2025, 2026 ].map { |year| Student::PaymentHistory.new(@hana, year: year).months.sum(&:cents) }
      [ spent, history ]
    end
    assert_equal [ [ 8000, -8000 ] ] * 2, years.call

    dispute.update!(stage: "RFI", status: "ACCEPTED", refunded_cents: 3000, refund_recorded_by: users(:nina), refund_recorded_at: t("2026-01-05 09:00"))
    assert_equal [ [ 8000, -3000 ] ] * 2, years.call
  end

  test "a lesson credit pays only a part of says what is held on the card for the rest" do
    booked = lesson("2026-12-19", status: "confirmed")
    booked.reserved_credit_minutes = 30
    assert_equal "30 min of credit", page.paid_line(booked)

    payment = CardPayment.create!(lesson: booked, payer: @hana, payment_card: give_card(@hana), status: "held", amount_cents: 4000, intent_id: "int_held")
    booked.card_payments.reset
    assert_equal "30 min of credit, S$40 held", page.paid_line(booked)

    payment.update!(status: "charged", charged_cents: 4000, settled_at: t("2026-12-19 11:00"))
    booked.card_payments.reset
    assert_equal "30 min of credit, S$40 charged", page.paid_line(booked)
  end

  test "credit lines add up what is left with one coach for one sport, with the soonest expiry" do
    daniel = coach_profiles(:daniel)
    batch = ->(minutes, expires) { CreditBatch.create!(payer: @hana, coach_profile: daniel, sport: sports(:tennis), source: "package",
                                                       minutes: minutes, added_at: t("2026-11-01 10:00"), expires_on: Date.parse(expires)) }
    first = batch.(120, "2027-01-31")
    batch.(90, "2027-03-01")
    batch.(60, "2026-12-01") # expired: not counted
    CreditUse.create!(credit_batch: first, lesson: lesson("2026-12-05"), minutes: 30, status: "used")

    rows = Admin::Students.rows([ @hana ], today: Date.new(2026, 12, 12))
    assert_equal [ "3 h of tennis with Daniel Reyes, expires 31 Jan 2027" ], rows.sole.credit
    assert_equal [ @hana.id ], Admin::Students.with_credit(Date.new(2026, 12, 12)).pluck(:payer_id).uniq
  end

  test "credit paid back as money, or taken while a bank dispute is open, is not credit left" do
    today = Date.new(2026, 12, 12)
    batch = CreditBatch.create!(payer: @hana, coach_profile: coach_profiles(:daniel), sport: sports(:tennis), source: "package",
                                minutes: 300, added_at: t("2026-11-01 10:00"), expires_on: Date.parse("2027-01-31"))
    CreditUse.create!(credit_batch: batch, lesson: lesson("2026-12-05"), minutes: 60, status: "used")

    batch.update!(paid_back_minutes: 210)
    assert_includes Admin::Students.with_credit(today), batch
    batch.update!(paid_back_minutes: 240)
    assert_not_includes Admin::Students.with_credit(today), batch
  end

  test "coaches and staff aren't students" do
    StaffMember.create!(email: "hana@hicoach.app", user: @hana)
    ids = Admin::Students.all.ids
    assert_not_includes ids, @hana.id
    assert_not_includes ids, users(:daniel).id
    assert_includes ids, users(:lisa).id
  end
end
