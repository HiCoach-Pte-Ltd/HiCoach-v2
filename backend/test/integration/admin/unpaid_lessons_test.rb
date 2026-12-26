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
    assert_equal "This lesson is on, so it isn't marked. If its money went back already, tell Joshua: nobody pays for the lesson now.", flash[:alert]
    NoShows::Report.new(lisa, lesson, now: t("2026-12-10 10:20")).call
    NoShows::Answer.new(lesson, agree: true, now: t("2026-12-10 10:30"), by: users(:daniel)).call
    get admin_unpaid_lessons_path
    assert_select "[aria-label='To give back by hand'] input[name=amount][value='80.00']", 1
    # The question is about what is typed, and says so when that isn't the lesson's price.
    form = css_select("form[action='#{admin_old_app_refunds_path}']").sole
    assert_equal "Mark S${amount} as given back to #{lisa.name}? This moves no money: do it once you have refunded it in Stripe.", form["data-ask"]
    assert_equal "The lesson was S$80, and you typed another amount.", form["data-ask-other"]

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

    get admin_unpaid_lessons_path
    assert_equal "Put #{lisa.name}'s S$84.50 back on the list to give back? This moves no money, and doesn't put the lesson on again.",
                 css_select("form[action='#{admin_old_app_refund_path(refund)}']").sole["data-ask"]
    delete admin_old_app_refund_path(refund)
    # A colleague whose page still has the button: who took it back, and when, stays.
    travel_to t("2026-12-12 09:30")
    sign_in_approver("kim@hicoach.app", name: "Kim Staff")
    delete admin_old_app_refund_path(refund)
    assert_equal [ sam, t("2026-12-12 08:45") ], [ refund.reload.undone_by, refund.undone_at ]
    assert_equal "#{lisa.name}'s S$84.50 is to give back again. The lesson isn't put on again.", flash[:notice]
    get admin_unpaid_lessons_path
    assert_includes response.body, "Unpaid (1)"
    assert_select "[aria-label='To give back by hand'] tbody tr", 1
    assert_select "[aria-label='Given back by hand'] tr", text: /Not given back after all: Sam Staff/
    assert_select "[aria-label='Given back by hand'] button", 0
    post admin_old_app_refunds_path, params: { lesson_id: lesson.id, amount: "80" }
    assert_equal [ 8000 ], OldAppRefund.standing.pluck(:amount_cents)
  end

  test "one the coach cancelled, and one the coach declined, say why, and the bar counts both until they are marked" do
    travel_to t("2026-12-14 08:00")
    sign_in_staff
    cancelled, declined = [ "10:00", "12:00" ].map do |at|
      create_confirmed(learner: :chloe, payer: lisa, paid_in_old_app: true, starts_at: t("2026-12-18 #{at}"), ends_at: t("2026-12-18 #{at}") + 1.hour)
    end
    Lessons::CancelByCoach.new(coach_profiles(:daniel), cancelled, reason: "other", scope: "this_lesson", now: Time.current).call
    declined.update!(status: "declined")
    get admin_unpaid_lessons_path
    assert_includes response.body, "Unpaid (2)"
    assert_equal [ "Cancelled by the coach", "Declined by the coach" ], css_select("#give-back ~ .admin-table-scroll:first-of-type td:nth-child(5)").map(&:text)

    travel_to t("2026-12-29 08:00")
    sign_in_staff
    get admin_unpaid_lessons_path
    assert_select "#give-back", 1
    assert_includes response.body, "Unpaid (2)"
    OldAppRefund.create!(lesson: cancelled, amount_cents: 8000, given_back_at: Time.current, given_back_by: users(:lisa))
    get admin_unpaid_lessons_path
    assert_includes response.body, "Unpaid (1)"
  end

  test "one that is on again since the page was opened isn't marked, and staff read what to do" do
    travel_to t("2026-12-14 08:00")
    sign_in_approver
    lesson = create_confirmed(learner: :chloe, payer: lisa, paid_in_old_app: true, starts_at: t("2026-12-18 10:00"), ends_at: t("2026-12-18 11:00"))
    post admin_old_app_refunds_path, params: { lesson_id: lesson.id, amount: "80.00" }
    assert_equal "This lesson is on, so it isn't marked. If its money went back already, tell Joshua: nobody pays for the lesson now.", flash[:alert]
    assert_empty OldAppRefund.all
    lesson.update_columns(paid_in_old_app: false, status: "cancelled")
    post admin_old_app_refunds_path, params: { lesson_id: lesson.id, amount: "80.00" }
    assert_equal "This lesson has nothing to give back.", flash[:alert]
  end

  # A class on Wed 16 Dec, 8 to 9 am, that needs 2 and has Marcus alone; its check at 8 pm the evening before never ran.
  def class_to_ask_about
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang", capacity: 4, min_students: 2,
               title: "Beginners' clinic", rates: [ 2, 3, 4 ].map { { students: _1, hourly_rate_cents: 6000 } } }
    group_class = GroupClasses::Create.new(coach_profiles(:daniel), ActionController::Parameters.new(params), now: Time.current).call
    give_card(users(:marcus))
    GroupClasses::Join.new(group_class, users(:marcus), now: Time.current, myself: true).call
    travel_to t("2026-12-16 09:05")
    group_class
  end

  test "a class whose check never ran is listed to ask the coach about, and an approver marks the answer" do
    with_payments do
      group_class = class_to_ask_about
      sign_in_staff
      get admin_unpaid_lessons_path
      assert_includes response.body, "Unpaid (1)"
      assert_select "#ask ~ div tbody tr", 1 do
        [ "Beginners' clinic", "Daniel Reyes", "1, needs 2", "S$60", "Wed 16 Dec 2026, 8:00 am" ].each { |text| assert_select "td", /#{Regexp.escape(text)}/ }
        assert_select "button", 0
      end
      post was_held_admin_group_class_path(group_class), params: { held: "no" }
      follow_redirect!
      assert_select "[data-refused]", /Only staff named to approve payouts/
      assert_equal "open", group_class.reload.status

      sign_in_approver
      get admin_unpaid_lessons_path
      assert_select "#ask ~ div button", /It was held|It wasn't held/
      assert_equal [ "Daniel Reyes says the class on Wed 16 Dec 2026, 8:00 am was held? Its students are charged S$60 each, and Daniel Reyes is paid as usual. It can't be undone.",
                     "Daniel Reyes says the class on Wed 16 Dec 2026, 8:00 am wasn't held? It is cancelled, nobody is charged, and the students and Daniel Reyes are told. It can't be undone." ],
                   css_select("#ask ~ div form").pluck("data-ask")
      post was_held_admin_group_class_path(group_class), params: { held: "maybe" }
      assert_response :bad_request
      post was_held_admin_group_class_path(group_class), params: { held: "no" }
      follow_redirect!
      assert_includes response.body, "is marked as not held. Nobody is charged, and they and the coach are told."
      assert_select "#ask", 0
      assert_equal "cancelled", group_class.reload.status
      get admin_group_class_path(group_class)
      assert_select ".admin-hint", /The coach said it wasn't held: marked by Sam Staff, Wed 16 Dec 2026, 9:05 am/
    end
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
      "Mark #{lisa.name}'s S$80 as paid to HiCoach? Daniel Reyes is paid S$76.12 as usual. It can't be undone.",
      "Pay Daniel Reyes S$76.12 from HiCoach for this lesson? #{lisa.name} still owes S$80. It can't be undone.",
      "Mark #{lisa.name}'s S$80 as paid to Daniel Reyes in person? HiCoach pays Daniel Reyes nothing for it and takes no fee. It can't be undone." ].each { assert_includes body, _1 }
    assert_not_includes body, "S$74", "what S$80 brings at the fee in force now"

    post cover_admin_unpaid_lesson_path(lesson_owed)
    assert_includes back_on_the_page, "HiCoach has paid Daniel Reyes S$76.12 for the lesson."
    post cover_admin_unpaid_lesson_path(credit_owed)
    assert_includes back_on_the_page, Payments::Unpaid::COACH_KEPT
  end

  test "an approver marks a lesson as paid to the coach in person" do
    owed = owed_lesson
    sign_in_approver
    page
    form = css_select("form").find { _1.text.strip == "Paid the coach directly" }
    post form["action"], params: form.css("input").to_h { [ _1["name"], _1["value"] ] }
    body = back_on_the_page
    assert_includes body, "#{lisa.name}'s S$80 is marked as paid to Daniel Reyes."
    assert_includes body, "To the coach in person, marked by Sam Staff"
    assert_not CoachEarning.exists?(lesson: owed.lesson)

    # Marking it again is refused.
    post paid_admin_unpaid_lesson_path(owed), params: { to: "hicoach" }
    assert_includes back_on_the_page, "That lesson is paid already."
  end

  test "a card still held for the lesson while Airwallex can't be reached: it isn't marked paid, and staff read to try again" do
    owed = owed_lesson
    CardPayment.create!(lesson: owed.lesson, payer: lisa, payment_card: give_card(lisa), status: "held", amount_cents: 8000, intent_id: "int_1")
    sign_in_approver
    with_payments do |fake|
      fake.down = true
      post paid_admin_unpaid_lesson_path(owed), params: { to: "hicoach" }
      assert_includes back_on_the_page, "Airwallex can't be reached just now, so it isn't marked yet. Try again in a few minutes."
      assert_not owed.reload.paid?
    end
  end

  test "what is owed the longest stands first, and what was given back last does" do
    sign_in_staff
    lessons = [ [ "2026-12-10 10:00", users(:marcus) ], [ "2026-12-09 10:00", lisa ] ].map do |at, payer|
      create_confirmed(learner: :chloe, payer: payer, status: "completed", starts_at: t(at), ends_at: t(at) + 1.hour)
    end
    lessons.zip([ "2026-12-11 09:00", "2026-12-10 09:00" ]) do |lesson, at|
      UnpaidCharge.create!(lesson: lesson, payer: lesson.payer, amount_cents: 8000, reason: "declined", created_at: t(at))
      OldAppRefund.create!(lesson: lesson, amount_cents: 8000, given_back_at: t(at), given_back_by: users(:nina))
    end
    page
    names = ->(table) { css_select("#{table} tbody tr").map { |row| row.text[/#{lisa.name}|#{users(:marcus).name}/] } }
    assert_equal [ lisa.name, users(:marcus).name ], names.call("table[class=admin-table]")
    assert_equal [ users(:marcus).name, lisa.name ], names.call("[aria-label='Given back by hand']")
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

  # Money taken from a card that paid for nothing (LeftOverPayment): S$10 of the S$90 taken early for Lisa's lesson, made
  # shorter while she was paying.
  def left_over
    lesson = create_confirmed(learner: :chloe, payer: lisa, status: "completed", starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    payment = CardPayment.create!(lesson: lesson, payer: lisa, payment_card: give_card(lisa), status: "charged", amount_cents: 9000,
                                  charged_cents: 9000, intent_id: "int_left", settled_at: Time.current)
    LeftOverPayment.record(payment, 1000, LeftOverPayment::CHANGED)
    LeftOverPayment.sole
  end

  test "money taken that paid for nothing is listed with whose it is and why, counted in the bar, and settled by an approver" do
    left = left_over
    sign_in_approver
    get admin_unpaid_lessons_path
    assert_includes response.body, "Unpaid (1)"
    row = css_select("div[aria-label='Money taken that paid for nothing'] tbody tr").text.squish
    [ lisa.name, lisa.email, "Daniel Reyes", "S$10", "S$90", "The lesson costs less than was taken: it was changed while the student was paying", "int_left" ].each { assert_includes row, _1 }

    assert_not_includes row, "The bank took"
    CardDispute.create!(card_payment: left.card_payment, airwallex_id: "dst_left", stage: "CHARGEBACK", status: "LOST", amount_cents: 1000, opened_at: Time.current)
    get admin_unpaid_lessons_path
    assert_includes CGI.unescapeHTML(response.body), "while the student was paying. The bank took S$10 of it back: don't give that to the student again"
    assert_no_difference([ "CoachEarning.count", "CardRefund.count" ]) { post settle_admin_left_over_payment_path(left) }
    follow_redirect!
    assert_includes response.body, "#{lisa.name}&#39;s S$10 is marked as settled."
    assert_not_includes response.body, "Money taken that paid for nothing"
    assert_not_nil left.reload.settled_by
  end

  test "part of it came back from the bank after staff had settled the rest: only that part is listed, and marked" do
    left = left_over
    left.update!(settled_at: t("2026-12-11 10:00"), settled_by: users(:nina))
    left.list_again(300)
    sign_in_approver
    get admin_unpaid_lessons_path
    row = css_select("div[aria-label='Money taken that paid for nothing'] tbody tr").text.squish
    [ "S$3", "S$90", "while the student was paying. S$7 of it was settled by hand before the rest came back from the bank" ].each { assert_includes row, _1 }
    assert_not_includes row, "S$10"
    assert_includes CGI.unescapeHTML(response.body), "Mark #{lisa.name}'s S$3 as settled?"
    post settle_admin_left_over_payment_path(left)
    assert_equal "#{lisa.name}'s S$3 is marked as settled.", flash[:notice]
    assert_empty LeftOverPayment.open
  end

  test "money for a class place the bank is asked about: the row says so in place of settling it" do
    left = left_over
    left.update!(why: LeftOverPayment::ONLY_HELD)
    dispute = CardDispute.create!(card_payment: left.card_payment, airwallex_id: "dst_1", stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 9000, opened_at: Time.current)
    sign_in_approver
    get admin_unpaid_lessons_path
    assert_includes response.body, "Lisa disputed this payment with the bank (see Disputes). Wait until the dispute is over"
    assert_select "form[action=?]", settle_admin_left_over_payment_path(left), 0

    dispute.update!(status: "LOST")
    get admin_unpaid_lessons_path
    assert_includes response.body, "The bank gave Lisa S$90 of this payment back (see Disputes), so nothing is left to give back. Mark it settled"
    assert_select "form[action=?]", settle_admin_left_over_payment_path(left), 1
  end

  test "money already on its way back to the card can't be marked settled" do
    left = left_over
    left.update!(card_refund: left.card_payment.card_refunds.create!(amount_cents: 1000))
    sign_in_approver
    post settle_admin_left_over_payment_path(left)
    assert_equal "#{lisa.name}'s S$10 goes back to the card by itself, so there is nothing to settle.", flash[:alert]
    assert_not left.reload.settled?
  end

  test "while the lesson is still owed for, the question at Settled says so" do
    left = left_over
    owed = UnpaidCharge.create!(lesson: left.card_payment.lesson, payer: lisa, amount_cents: 8000, reason: "needs_approval")
    sign_in_approver
    question = -> { page; css_select("form[action='#{settle_admin_left_over_payment_path(left)}']").attr("data-ask").value }
    assert_includes question.call, "S$80 is still owed for this lesson. If this money paid it, press Cancel and mark that paid to HiCoach first, or the student is asked for it again."
    owed.update!(paid_at: Time.current)
    assert_equal "Mark #{lisa.name}'s S$10 as settled? This moves no money: do it once you have dealt with it. It can't be undone.", question.call
  end

  test "money whose sum changed after the page was opened isn't settled, and the page says the sum now" do
    left = left_over
    sign_in_approver
    page
    button = "form[action='#{settle_admin_left_over_payment_path(left)}'] input[name=cents]"
    older = css_select(button).sole["value"]
    # Settled while the bank had S$3 of it, which came back.
    left.settle(by: users(:nina))
    left.list_again(300)
    post settle_admin_left_over_payment_path(left), params: { cents: older }
    assert_equal "Nothing was done: this money changed after you opened the page. S$3 is to settle now, not S$10.", flash[:alert]
    assert_not left.reload.settled?
    page
    post settle_admin_left_over_payment_path(left), params: { cents: css_select(button).sole["value"] }
    assert_equal "#{lisa.name}'s S$3 is marked as settled.", flash[:notice]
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
