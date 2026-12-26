require "test_helper"

# hicoach.app/account/payments and GET /api/v1/student/payments: the same words from Student::PaymentHistory, whose own
# test has the sums. Lisa Moh pays for her child Chloe; James Wu is made her other parent.
class WebPaymentsPageTest < ActionDispatch::IntegrationTest
  setup do
    travel_to t("2026-12-12 08:45")
    lesson = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-08 09:00"), ends_at: t("2026-12-08 10:00"), status: "completed")
    pay(lesson, 8000, "2026-12-08 10:03")
    before = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2025-12-08 09:00"), ends_at: t("2025-12-08 10:00"), status: "completed", paid_in_old_app: true)
    pay(before, 7000, "2025-12-08 10:03")
    package = Package.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hours: 10, price_cents: 70_500)
    PackagePurchase.create!(package: package, coach_profile: coach_profiles(:daniel), sport: sports(:tennis), payer: lisa, hours: 10, price_cents: 70_500,
                            expiry_weeks: 52, payout: "per_lesson", status: "paid", charged_cents: 70_500, paid_at: t("2026-12-09 09:00"), paynow: true)
  end

  def lisa = users(:lisa)

  def web_sign_in(user)
    user.update!(password: "correct-horse")
    post "/auth/password", params: { email: user.email, password: "correct-horse", return_to: "/home" }
  end

  def pay(lesson, cents, at)
    CardPayment.create!(lesson: lesson, payer: lisa, payment_card: lisa.payment_cards.first || give_card(lisa), status: "charged", amount_cents: cents,
                        charged_cents: cents, settled_at: t(at), intent_id: "int_#{at}")
  end

  test "the page names who paid, each month's total and its payments, and leads to other years" do
    web_sign_in(lisa)
    get "/account/payments"
    assert_response :ok
    assert_select "h1", "Payments"
    assert_select ".web-head-line", "Paid by Lisa Moh"
    assert_select "h2", "December 2026"
    assert_select ".web-paid-total", "Total S$785"
    assert_select ".web-hint", "S$80 by card, S$705 by PayNow"
    assert_equal [ "Wed 9 Dec 10 hours of tennis with Daniel PayNow S$705", "Tue 8 Dec Tennis with Daniel Chloe Lesson on Tue 8 Dec, 9:00 am Visa ending 4242 S$80" ],
                 css_select(".web-past-row").map { _1.text.squish }
    assert_select ".web-hint", Student::PaymentHistory::OLD_APP

    get css_select(".web-history-pages a[href='/account/payments?year=2025']").sole["href"]
    assert_select ".web-paid-total", "Total S$70"
  end

  # "-S$33.33" broke after its minus sign on a small phone and with large text.
  test "an amount stays on one line" do
    web_sign_in(lisa)
    get "/account/payments"
    assert_select ".web-past-cost.web-paid-amount", "S$80"
    rule = Rails.root.join("app/assets/stylesheets/web.css").read[/^\.web-paid-amount \{([^}]*)\}/, 1]
    assert_includes rule.to_s, "white-space: nowrap"
  end

  # Its words print in Ink, so with "Background graphics" ticked an Ink band was a black box without words.
  test "printed, the page's heading has no band behind it" do
    print = Rails.root.join("app/assets/stylesheets/web.css").read[/^@media print \{.*?^\}/m]
    assert_match(/\.web-band, \.web-head \{ background: none; \}/, print)
    # Stronger than the light colours a coach's page gives its line, rating and marks in the band.
    assert_match(/\.web-head \* \{ color: var\(--ink\) !important; \}/, print)
  end

  test "printed, no lesson is cut between two pages, and nothing is there to be pressed" do
    print = Rails.root.join("app/assets/stylesheets/web.css").read[/^@media print \{.*?^\}/m]
    assert_match(/\.web-agenda \{ break-inside: avoid; \}/, print)
    assert_match(/\.web-button, \.web-actions, nav\.web-switch, .*\{ display: none; \}/, print)
  end

  test "each login reads its own: a child's other parent sees nothing of what the first paid" do
    GuardianLink.create!(parent: users(:james_wu), learner: learners(:chloe))
    web_sign_in(users(:james_wu))
    get "/account/payments?year=2026"
    assert_select ".web-empty-text", Student::PaymentHistory::NONE
    assert_select ".web-past-row", 0
  end

  test "signed out it asks to sign in, and comes back" do
    get "/account/payments"
    assert_select "input[name=return_to][value='/account/payments']"
    assert_select ".web-past-row", 0
    get "/api/v1/student/payments"
    assert_response :unauthorized
  end

  test "Account leads to it while payments are on, on the web and in the app" do
    web_sign_in(lisa)
    get "/account"
    assert_select "a[href='/account/payments']", 0
    with_payments do
      get "/account"
      assert_select "a[href='/account/payments']", "Payments"
    end
  end

  test "the app reads the same, with where to print it" do
    get "/api/v1/student/payments", headers: auth(:lisa)
    assert_response :ok
    assert_matches_example "student_payments.json", response.parsed_body
    assert_equal JSON.parse(Rails.root.join("../docs/api/examples/student_payments.json").read), response.parsed_body
    get "/api/v1/student/payments", params: { year: 2025 }, headers: auth(:lisa)
    assert_equal [ 2025, [ 2026 ], "Total S$70" ], [ *response.parsed_body.values_at("year", "other_years"), response.parsed_body.dig("months", 0, "total_line") ]
  end
end
