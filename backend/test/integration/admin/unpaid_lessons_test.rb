require "test_helper"
require_relative "admin_test_helper"

# Unpaid lessons in the admin panel (spec, "A lesson that is still unpaid", decided 9 Dec 2026):
# how HiCoach's staff are told about a lesson that went ahead and isn't paid for.
class AdminUnpaidLessonsTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  def lisa = users(:lisa)

  # Chloe's lesson on Thu 10 Dec, paid by Lisa, whose card was declined after it: S$80 owed.
  def owed_lesson
    lesson = create_confirmed(learner: :chloe, payer: lisa, status: "completed",
                              starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    UnpaidCharge.create!(lesson: lesson, payer: lisa, amount_cents: 8000, reason: "issuer_declined")
  end

  test "a lesson the old app was paid for, whose coach didn't show up, is listed with what to give back by hand" do
    travel_to t("2026-12-12 08:45") # the bar counts the last 14 days
    sign_in_staff
    lesson = create_confirmed(learner: :chloe, payer: lisa, paid_in_old_app: true, starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    get admin_unpaid_lessons_path
    assert_select "#give-back", 0

    NoShows::Report.new(lisa, lesson, now: t("2026-12-10 10:20")).call
    NoShows::Answer.new(lesson, agree: true, now: t("2026-12-10 10:30"), by: users(:daniel)).call
    get admin_unpaid_lessons_path
    assert_includes response.body, "Unpaid (1)"
    assert_select "h1", "Unpaid"
    assert_select "[aria-label='To give back by hand'] tbody tr", 1 do
      [ lisa.name, lisa.email, "Daniel Reyes", "S$80", "Thu 10 Dec 2026, 10:00 am" ].each { |text| assert_select "td", /#{Regexp.escape(text)}/ }
      assert_select "a[href=?]", admin_lesson_path(lesson)
    end

    # Not an approver: read only.
    assert_select "[aria-label='To give back by hand'] button", 0
    post admin_old_app_refunds_path, params: { lesson_id: lesson.id, amount: "80.00" }
    assert_equal "Only staff named to approve payouts can mark this.", flash[:alert]
    assert_equal 0, OldAppRefund.count
  end

  test "an approver marks what they gave back in Stripe, with who and when, and can take it back" do
    travel_to t("2026-12-12 08:45")
    sam = sign_in_approver
    lesson = create_confirmed(learner: :chloe, payer: lisa, paid_in_old_app: true, starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    post admin_old_app_refunds_path, params: { lesson_id: lesson.id, amount: "80.00" }
    assert_equal "This lesson has nothing to give back.", flash[:alert]
    NoShows::Report.new(lisa, lesson, now: t("2026-12-10 10:20")).call
    NoShows::Answer.new(lesson, agree: true, now: t("2026-12-10 10:30"), by: users(:daniel)).call
    get admin_unpaid_lessons_path
    assert_select "[aria-label='To give back by hand'] input[name=amount][value='80.00']", 1

    [ "", "0", "eighty", "-5", "80.5" ].each do |typed|
      post admin_old_app_refunds_path, params: { lesson_id: lesson.id, amount: typed }
      assert_equal "Type what you gave back in dollars, like 80 or 80.50.", flash[:alert]
    end
    # What Stripe shows is what counts. Pressed twice, it is one mark.
    post admin_old_app_refunds_path, params: { lesson_id: lesson.id, amount: "84.50" }
    assert_equal "S$84.50 is marked as given back to #{lisa.name}.", flash[:notice]
    post admin_old_app_refunds_path, params: { lesson_id: lesson.id, amount: "80.00" }
    assert_equal "Already marked: S$84.50, by Sam Staff on Sat 12 Dec 2026, 8:45 am.", flash[:notice]
    refund = OldAppRefund.sole
    assert_equal [ 8450, sam, Time.current ], [ refund.amount_cents, refund.given_back_by, refund.given_back_at ]

    get admin_unpaid_lessons_path
    assert_select "#give-back", 0
    assert_includes response.body, ">Unpaid</a>"
    assert_select "[aria-label='Given back by hand'] tr", text: /#{lisa.name}.*S\$84\.50.*Sam Staff, Sat 12 Dec 2026, 8:45 am/m
    get admin_lesson_path(lesson)
    assert_match(/Given back by hand, in Stripe.*S\$84\.50: the coach didn.*t show up/m, response.body)

    2.times { delete admin_old_app_refund_path(refund) }
    assert_equal "#{lisa.name}'s S$84.50 is to give back again.", flash[:notice]
    get admin_unpaid_lessons_path
    assert_includes response.body, "Unpaid (1)"
    assert_select "[aria-label='To give back by hand'] tbody tr", 1
    assert_select "[aria-label='Given back by hand'] tr", text: /Not given back after all: Sam Staff/
    assert_select "[aria-label='Given back by hand'] button", 0
    post admin_old_app_refunds_path, params: { lesson_id: lesson.id, amount: "80" }
    assert_equal [ 8000 ], OldAppRefund.standing.pluck(:amount_cents)
  end

  test "signed out, the page asks to sign in" do
    get admin_unpaid_lessons_path
    assert_redirected_to admin_sign_in_path
  end

  test "the page lists what is owed, the bar counts it, and a paid one moves down" do
    sign_in_staff
    get admin_unpaid_lessons_path
    assert_response :ok
    assert_select ".admin-empty", "Nothing is owed."
    assert_includes response.body, ">Unpaid</a>"

    owed = owed_lesson
    get admin_unpaid_lessons_path
    assert_includes response.body, "Unpaid (1)"
    [ lisa.name, lisa.email, learners(:chloe).name, "Daniel Reyes", "S$80", "issuer declined", "Thu 10 Dec 2026, 10:00 am" ].each do |text|
      assert_includes response.body, text
    end
    assert_select "table[class=admin-table] th", "Owed by"
    # Each name and the lesson open their own page.
    [ admin_lesson_path(owed.lesson), admin_student_path(lisa), admin_coach_path(coach_profiles(:daniel)) ].each { assert_select "tbody a[href=?]", _1 }
    assert_not_includes response.body, "Nothing is owed."
    assert_not_includes response.body, "Paid since"

    owed.update!(paid_at: t("2026-12-12 09:00"))
    get admin_unpaid_lessons_path
    assert_includes response.body, "Nothing is owed."
    assert_includes response.body, "Paid since"
    assert_includes response.body, "Sat 12 Dec 2026, 9:00 am"
    assert_includes response.body, ">Unpaid</a>"

    owed.update!(paid_to: UnpaidCharge::CREDIT)
    get admin_unpaid_lessons_path
    assert_includes response.body, "With credit from a renewed package"
  end

  test "the page says how many were paid when it doesn't show them all, and opens them all" do
    sign_in_staff
    owed_lesson.update!(paid_at: t("2026-12-12 09:00"))
    lesson = create_confirmed(learner: :chloe, payer: lisa, status: "completed", starts_at: t("2026-12-09 10:00"), ends_at: t("2026-12-09 11:00"))
    UnpaidCharge.create!(lesson: lesson, payer: lisa, amount_cents: 8000, reason: "declined", paid_at: t("2026-12-11 09:00"))
    assert_not_includes page, "are shown."
    stub_const(Admin::UnpaidLessonsController, :PAID_SHOWN, 1) do
      assert_includes page, "The last 1 are shown."
      assert_select "[aria-label='Paid since'] tbody tr", 1
      get css_select("a").find { _1.text == "All 2 paid" }["href"]
      assert_select "[aria-label='Paid since'] tbody tr", 2
      assert_not_includes response.body, "are shown."
    end
  end

  def page
    get admin_unpaid_lessons_path
    assert_response :ok
    CGI.unescapeHTML(response.body)
  end

  def back_on_the_page
    assert_redirected_to admin_unpaid_lessons_path
    follow_redirect!
    CGI.unescapeHTML(response.body)
  end

  test "an approver has HiCoach pay the coach, then marks the lesson paid to HiCoach" do
    owed = owed_lesson
    staff = sign_in_approver
    body = page
    [ "Paid to HiCoach", "Paid the coach directly", "HiCoach pays the coach",
      "Pay Daniel Reyes S$76.12 from HiCoach for this lesson? #{lisa.name} still owes S$80." ].each do |text|
      assert_includes body, text
    end
    assert_not_includes body, "Only staff named to approve payouts"
    # An apostrophe in the name is asked as it is written.
    assert_includes body, "Mark #{lisa.name}'s S$80 as paid to HiCoach? Daniel Reyes is paid S$76.12 as usual."

    post cover_admin_unpaid_lesson_path(owed)
    body = back_on_the_page
    assert_includes body, "HiCoach has paid Daniel Reyes S$76.12 for the lesson. #{lisa.name} still owes S$80."
    assert_includes body, "Paid by HiCoach (S$76.12): Sam Staff"
    assert_includes body, "Unpaid (1)"
    # The coach is paid already, so cash to the coach can't be marked, nor can HiCoach pay twice.
    assert_not_includes body, "Paid the coach directly"
    assert_not_includes body, "HiCoach pays the coach</button>"
    assert_equal [ staff, 7612 ], [ owed.reload.covered_by, coach_profiles(:daniel).coach_earnings.find_by!(lesson: owed.lesson).amount_cents ]

    post paid_admin_unpaid_lesson_path(owed), params: { to: "hicoach" }
    body = back_on_the_page
    assert_includes body, "#{lisa.name}'s S$80 is marked as paid to HiCoach."
    assert_includes body, "Nothing is owed."
    assert_includes body, "To HiCoach, marked by Sam Staff"
    assert_includes body, "HiCoach paid the coach first"
    assert_equal 1, CoachEarning.where(lesson: owed.lesson).count
  end

  test "after HiCoach's fee changes, a lesson booked before it shows the coach's pay at its own fee, beside a package's used credit" do
    travel_to t("2026-12-12 08:45")
    lesson_owed = owed_lesson
    sarah = users(:sarah_koh)
    package = Package.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hours: 10, price_cents: 95_500)
    purchase = PackagePurchase.create!(package: package, coach_profile: coach_profiles(:daniel), sport: sports(:tennis), payer: sarah,
                                       hours: 10, price_cents: 95_500, expiry_weeks: 52, payout: "upfront", status: "paid",
                                       charged_cents: 95_500, paid_at: Time.current)
    # The credit Sarah had used when her bank took the package's payment back (Packages::Chargeback).
    credit_owed = UnpaidCharge.create!(package_purchase: purchase, payer: sarah, amount_cents: 36_604, reason: UnpaidCharge::PACKAGE_DISPUTED)
    Fee.create!(percent_hundredths: 500, flat_cents: 200, package_flat_cents: 100, package_hour_cents: 75, starts_at: t("2027-01-05 00:00"))
    travel_to t("2027-01-06 09:00")
    assert_equal [ Fees.first, Fees.first, 7400 ], [ lesson_owed.fee, credit_owed.fee, Fees.now.coach_receives_cents(8000) ]

    sign_in_approver
    body = page
    [ "Unpaid (2)", "Credit used from 10 hours of tennis", "S$366.04", "the bank took back the payment for the package",
      "Mark Sarah Koh's S$366.04 as paid to HiCoach? Daniel Reyes was paid already.",
      "Mark #{lisa.name}'s S$80 as paid to HiCoach? Daniel Reyes is paid S$76.12 as usual.",
      "Pay Daniel Reyes S$76.12 from HiCoach for this lesson?" ].each { assert_includes body, _1 }
    assert_not_includes body, "S$74", "what S$80 brings at the fee in force now"

    post cover_admin_unpaid_lesson_path(lesson_owed)
    assert_includes back_on_the_page, "HiCoach has paid Daniel Reyes S$76.12 for the lesson."
    post cover_admin_unpaid_lesson_path(credit_owed)
    assert_includes back_on_the_page, Payments::Unpaid::COACH_KEPT
  end

  test "an approver marks a lesson as paid to the coach in person" do
    owed = owed_lesson
    sign_in_approver
    post paid_admin_unpaid_lesson_path(owed), params: { to: "coach" }
    body = back_on_the_page
    assert_includes body, "#{lisa.name}'s S$80 is marked as paid to Daniel Reyes."
    assert_includes body, "To the coach in person, marked by Sam Staff"
    assert_not CoachEarning.exists?(lesson: owed.lesson)

    # Marking it again is refused.
    post paid_admin_unpaid_lesson_path(owed), params: { to: "hicoach" }
    assert_includes back_on_the_page, "That lesson is paid already."
  end

  test "staff not named to approve payouts see the page but not the buttons, and can't use them" do
    owed = owed_lesson
    sign_in_staff
    body = page
    assert_includes body, "Only staff named to approve payouts can do these."
    assert_not_includes body, "Paid to HiCoach"

    post cover_admin_unpaid_lesson_path(owed)
    assert_includes back_on_the_page, Payments::Unpaid::APPROVERS_ONLY
    post paid_admin_unpaid_lesson_path(owed), params: { to: "coach" }
    assert_includes back_on_the_page, Payments::Unpaid::APPROVERS_ONLY
    assert_not owed.reload.covered?
    assert_not owed.paid?
  end

  test "signed out, nothing can be marked" do
    owed = owed_lesson
    post cover_admin_unpaid_lesson_path(owed)
    assert_redirected_to admin_sign_in_path
    post paid_admin_unpaid_lesson_path(owed), params: { to: "hicoach" }
    assert_redirected_to admin_sign_in_path
    assert_not owed.reload.paid?
  end

  # Money taken from a card that paid for nothing (LeftOverPayment): S$10 of the S$90 taken early for Lisa's lesson with a
  # distance charge, cancelled with no trip made.
  def left_over
    lesson = create_confirmed(learner: :chloe, payer: lisa, status: "completed", starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    payment = CardPayment.create!(lesson: lesson, payer: lisa, payment_card: give_card(lisa), status: "charged", amount_cents: 9000,
                                  charged_cents: 9000, intent_id: "int_left", settled_at: Time.current)
    LeftOverPayment.record(payment, 1000, LeftOverPayment::DISTANCE)
    LeftOverPayment.sole
  end

  test "money taken that paid for nothing is listed with whose it is and why, counted in the bar, and settled by an approver" do
    left = left_over
    sign_in_approver
    get admin_unpaid_lessons_path
    assert_includes response.body, "Unpaid (1)"
    row = css_select("div[aria-label='Money taken that paid for nothing'] tbody tr").text.squish
    [ lisa.name, lisa.email, "Daniel Reyes", "S$10", "S$90", "The distance charge: no trip was made, so nobody has earned it", "int_left" ].each { assert_includes row, _1 }

    assert_no_difference([ "CoachEarning.count", "CardRefund.count" ]) { post settle_admin_left_over_payment_path(left) }
    follow_redirect!
    assert_includes response.body, "#{lisa.name}&#39;s S$10 is marked as settled."
    assert_not_includes response.body, "Money taken that paid for nothing"
    assert_not_nil left.reload.settled_by
  end

  test "a colleague who marks the same money later reads who settled it and when, not that they did" do
    left = left_over
    travel_to t("2026-12-12 08:45")
    sam = sign_in_approver
    post settle_admin_left_over_payment_path(left)
    travel_to t("2026-12-12 09:30")
    sign_in_approver("kim@hicoach.app", name: "Kim Staff")
    post settle_admin_left_over_payment_path(left)
    assert_equal "#{lisa.name}'s S$10: already settled by #{sam.name} on Sat 12 Dec 2026, 8:45 am.", flash[:notice]
    assert_equal [ sam, t("2026-12-12 08:45") ], [ left.reload.settled_by, left.settled_at ]
  end

  test "staff who don't approve payouts see it, and can't mark it" do
    left = left_over
    sign_in_staff
    get admin_unpaid_lessons_path
    assert_select "form[action=?]", settle_admin_left_over_payment_path(left), 0
    post settle_admin_left_over_payment_path(left)
    assert_not left.reload.settled?
  end
end
