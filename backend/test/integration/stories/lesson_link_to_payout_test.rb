require "test_helper"
require_relative "../admin/admin_test_helper"

# The whole story, across the sides people use: Daniel sends Lisa a lesson link from the coach app,
# Lisa saves a card and confirms on hicoach.app, the lesson ends, Lisa is charged, and the money
# shows in Daniel's wallet and in the admin panel. Each step checks what that person sees.
#
# Money is never worked out here: what Lisa pays and what Daniel gets come from Fees and the lesson's
# own price, so a change to a fee rule is caught by Fees' tests, and this one checks the sides agree.
class LessonLinkToPayoutStoryTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  def daniel = coach_profiles(:daniel)
  def lisa = users(:lisa)

  # Daniel teaches tennis at S$80 an hour, and Chloe (Lisa's daughter) is already his student, as in
  # the coach lesson link tests.
  setup do
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: daniel, payer: lisa, learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
  end

  def wallet(headers)
    get "/api/v1/coach/wallet", headers: headers
    assert_response :ok
    response.parsed_body
  end

  # The holds Airwallex has had on the card Lisa saved (held, charged or let go), by intent id.
  def holds_on(fake, consent_id)
    (fake.held.map(&:first) + fake.captured.map(&:first) + fake.released).uniq.select { fake.intent(_1).consent_id == consent_id }
  end

  # The "Spent" figure on Lisa's admin page, in cents.
  def admin_spent_cents
    get admin_student_path(lisa)
    assert_response :ok
    text = css_select("#year strong").last&.text
    assert_match(/\AS\$[\d,]+(\.\d\d)?\z/, text, "the admin page shows no Spent figure for Lisa")
    (text.delete("S$,").to_d * 100).to_i
  end

  test "Daniel sends a lesson link, Lisa confirms with a card, the lesson ends, she is charged and Daniel is paid" do
    with_payments do |fake|
      # 1. Daniel, in the coach app, sends a lesson link for Chloe: Wed 16 Dec, 8 to 9 am.
      daniel_headers = nil
      link = lesson_id = nil
      travel_to(t("2026-12-12 08:45")) do
        daniel_headers = auth(:daniel)
        post "/api/v1/coach/lesson_links", headers: daniel_headers, as: :json,
                                           params: { student: { learner_id: learners(:chloe).id, payer_id: lisa.id },
                                                     starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: false,
                                                     place_chosen_by: "coach", location_name: "Condo court, East Coast",
                                                     court_booker: "student", title: "Chloe's serve" }
        assert_response :created, "Daniel couldn't send the lesson link: #{response.body}"
        link = response.parsed_body["link"]
        lesson_id = response.parsed_body["lesson_id"]
        assert link["message"].start_with?("Hi Lisa, here's Chloe's next lesson with me: Wed 16 Dec, 8:00 am")

        get "/api/v1/coach/lessons/#{lesson_id}", headers: daniel_headers
        assert_equal "Waiting for Lisa Moh to confirm", response.parsed_body.dig("link", "waiting_line")
      end

      lesson = Lesson.find(lesson_id)
      assert_equal 8000, lesson.price_cents, "an hour at Daniel's S$80 rate"
      price = Copy.money(lesson.price_cents)
      charge_cents = lesson.fee.charge_cents(lesson.price_cents)
      receives_cents = lesson.fee.coach_receives_cents(lesson.price_cents)

      # 2. Lisa opens the link on hicoach.app, signs in, adds a card, and confirms.
      path = URI(link["url"]).path
      lisa_card = nil
      travel_to(t("2026-12-12 09:00")) do
        get path
        assert_response :ok
        assert_select ".web-head-about", text: /Daniel Reyes\s*Chloe's serve/
        assert_includes response.body, price

        post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: path }
        assert_redirected_to path
        get path
        assert_includes response.body, "Add a card to accept"
        card_path = "/account/card?return_to=#{path}"
        assert_includes response.body, %(href="#{card_path}")

        get card_path
        assert_response :ok
        assert_includes response.body, "Add a card"
        post "/account/card/setup", as: :json
        assert_response :ok
        intent = response.parsed_body.fetch("intent_id")
        lisa_card = fake.complete_setup(intent)
        post "/account/card", params: { intent_id: intent }, as: :json
        assert_response :ok
        assert_equal "Visa ending 4242", response.parsed_body["card"]

        get path
        assert_includes response.body, "Paying with Visa ending 4242"
        assert_includes response.body, "#{price} is held on your card when you accept."
        post "#{path}/confirm"
        assert_redirected_to path
        follow_redirect!
        assert_includes response.body, "Your lesson is booked"
      end
      # The hold is at Airwallex; Lisa's page doesn't show it, so the fake gateway is asked.
      holds = holds_on(fake, lisa_card)
      assert_equal 1, holds.size, "Lisa's card should have one hold after she confirms"
      hold = holds.sole
      assert_equal charge_cents, fake.intent(hold).amount_cents, "the lesson's price wasn't held on Lisa's card"

      travel_to(t("2026-12-12 09:05")) do
        get "/api/v1/coach/lessons/#{lesson_id}", headers: daniel_headers
        assert_equal "confirmed", response.parsed_body.dig("lesson", "status")
      end

      # 3. The lesson ends at 9 am on Wed 16 Dec. The jobs run as production schedules them: the
      # charges every 5 minutes from :01, the holds every 5 minutes from :02. Runs before the end
      # take nothing from Lisa's card.
      travel_to(t("2026-12-15 09:01")) { CardChargesJob.perform_now }
      travel_to(t("2026-12-15 09:02")) { CardHoldsJob.perform_now }
      travel_to(t("2026-12-16 08:56")) { CardChargesJob.perform_now }
      assert_not fake.captured.any? { _1.first == hold }, "Lisa's card was charged before the lesson ended"

      spent_before = nil
      travel_to(t("2026-12-16 09:00")) do
        sign_in_staff
        spent_before = admin_spent_cents
      end
      travel_to(t("2026-12-16 09:01")) { CardChargesJob.perform_now }
      travel_to(t("2026-12-16 09:02")) { CardHoldsJob.perform_now }

      # 4. Lisa is charged the lesson's price, once, from the one hold on her card.
      assert_equal [ [ hold, charge_cents ] ], fake.captured.select { _1.first == hold }, "Lisa wasn't charged the lesson's price once"
      assert_equal [ hold ], holds_on(fake, lisa_card), "a second hold was placed on Lisa's card"

      travel_to(t("2026-12-16 09:10")) do
        # 5. Daniel's wallet shows the lesson and the money, pending until 48 hours after the lesson ends.
        body = wallet(daniel_headers)
        row = body["earnings"].find { _1["title"] == "Lesson with Chloe" && _1["dated_on"] == "2026-12-16" }
        assert row, "Daniel's wallet has no line for Chloe's lesson: #{body['earnings'].first(3).inspect}"
        assert_equal [ receives_cents, "2026-12-18" ], row.values_at("amount_cents", "available_on")
        pending = body["pending"].find { _1["available_on"] == "2026-12-18" }
        assert_equal "#{Copy.money(receives_cents)} available from Fri 18 Dec", pending&.fetch("line")

        get "/api/v1/coach/lessons/#{lesson_id}", headers: daniel_headers
        assert_equal "completed", response.parsed_body.dig("lesson", "status")

        # 6. The admin panel: Lisa's page lists the lesson as charged and her Spent goes up by it, and
        # the lesson's own page says it is completed.
        assert_equal charge_cents, admin_spent_cents - spent_before
        assert_select "#past tr", text: /Chloe, tennis.*Daniel Reyes.*Completed.*#{Regexp.escape(Copy.money(charge_cents))} charged/m
        get admin_lesson_path(lesson)
        assert_response :ok
        assert_select ".admin-hint", text: /Completed · paid by Lisa Moh/
        assert_includes response.body, "Student confirmed the lesson link"
        # The admin lesson page shows no amount (on the roadmap).

        # Lisa's own page for the lesson says it is completed and what her card paid.
        reset!
        post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: "/home" }
        assert_redirected_to "/home"
        get "/home/lessons/#{lesson_id}"
        assert_response :ok
        assert_includes response.body, "Completed"
        assert_includes response.body, "#{Copy.money(charge_cents)} charged to your card"
      end

      # Two days after the lesson (48 hours after its end) the money is Daniel's to withdraw.
      before = travel_to(t("2026-12-18 08:59")) { wallet(daniel_headers) }
      assert before["pending"].any? { _1["available_on"] == "2026-12-18" }, "Daniel's money stopped pending before 48 hours"
      after = travel_to(t("2026-12-18 09:01")) { wallet(daniel_headers) }
      assert_equal receives_cents, after["available_cents"] - before["available_cents"]
      assert_nil after["pending"].find { _1["available_on"] == "2026-12-18" }
    end
  end
end
