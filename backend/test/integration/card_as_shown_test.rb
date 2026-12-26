require "test_helper"

# "Paying with Visa ending 4242" stands on a screen, and the same person saves another card on another phone (Shown): the
# press takes nothing, says which card pays now, and one more press goes ahead. Sat 12 Dec 2026, 8:45 am. Lisa has a card.
class CardAsShownTest < ActionDispatch::IntegrationTest
  CHANGED = "The card that pays is now Mastercard ending 1111, so nothing is done yet. Check it and press again.".freeze

  def daniel = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def body = response.parsed_body
  def rates = (1..2).map { { students: _1, hourly_rate_cents: 6000 } }

  setup do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    CreditBatch.where(payer: lisa).update_all(expires_on: Date.new(2026, 12, 1))
    @visa = give_card(lisa)
    lisa.update!(password: "correct-horse")
    @headers = auth(:lisa)
  end

  # What saving another card leaves (Payments::SaveCard).
  def another_card
    @visa.update!(status: "replaced")
    give_card(lisa, brand: "mastercard", last4: "1111")
  end

  def assert_changed
    assert_response :conflict
    assert_equal [ "shown_changed", CHANGED ], body["error"].values_at("code", "message")
  end

  def package_link
    package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 72_000, expiry_weeks: 26)
    PackageLink.create!(coach_profile: daniel, package: package, payer: lisa)
  end

  def make_class
    GroupClasses::Create.new(daniel, ActionController::Parameters.new(
      starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: true, location_name: "Kallang Tennis Centre",
      capacity: 2, title: "Clinic", rates: rates
    ), now: Time.current).call
  end

  def fill(group_class)
    %i[marcus priya].each { give_card(users(_1)); GroupClasses::Join.new(group_class, users(_1), now: Time.current, myself: true).call }
  end

  # The step of the class's screen, and pressing it as the app does.
  def step(group_class, name)
    get "/api/v1/student/group_classes/#{group_class.shared_code}", headers: @headers
    body.fetch(name)
  end

  def press(step, **more)
    post step["api_path"], params: step.slice("shown", "shown_card", "one_week_class").merge(myself: true, **more), headers: @headers, as: :json
  end

  # hicoach.app's own form for that action, as the page drew it.
  def form(path, action)
    get path
    form = css_select("form[action$='/#{action}']").first
    [ form["action"], form.css("input[type=hidden]").to_h { [ _1["name"], _1["value"] ] } ]
  end

  def press_page((address, sent), **more)
    post address, params: sent.merge(more.stringify_keys)
    follow_redirect! while response.redirect?
  end

  def alerts = css_select("[role=alert]").map { _1.text.squish }.compact_blank
  def sign_in_page = post("/auth/password", params: { email: lisa.email, password: "correct-horse" })

  test "a package in the app: nothing is taken, and the next press takes it from the card named then" do
    with_payments do |fake|
      path = "/api/v1/student/package_links/#{package_link.display_code}"
      buy = -> { get path, headers: @headers; body.dig("package_link", "buy") || body.fetch("buy") }
      send = ->(from) { post "#{path}/buy", params: from.slice("shown_cents", "shown", "shown_card", "latest_purchase"), headers: @headers, as: :json }
      old = buy.call
      assert_equal [ "Paying with Visa ending 4242", "Visa ending 4242" ], old.values_at("paying_with", "shown_card")
      another_card
      assert_no_difference("PackagePurchase.count") { send.(old) }
      assert_changed
      assert_empty fake.held

      now = buy.call
      send.(now)
      assert_response :ok
      # Sent again after a lost answer, with another card saved once more.
      PaymentCard.active.where(user: lisa).update_all(status: "replaced")
      give_card(lisa)
      assert_no_difference("PackagePurchase.count") { send.(now) }
      assert_response :ok
      assert_equal 1, fake.captured.size
    end
  end

  test "a class in the app: nobody joins and nothing is held; sent again after a lost answer it reads as the first time" do
    with_payments do |fake|
      group_class = make_class
      old = step(group_class, "join")
      assert_equal "Visa ending 4242", old["shown_card"]
      another_card
      press(old)
      assert_changed
      assert_empty fake.held
      assert_empty group_class.places

      now = step(group_class, "join")
      press(now)
      assert_response :ok
      PaymentCard.active.where(user: lisa).update_all(status: "replaced")
      give_card(lisa)
      press(now)
      assert_response :ok
      assert_equal 1, group_class.places.count
    end
  end

  test "a class pressed again while the bank's approval waits: not on a card saved since" do
    with_payments do |fake|
      group_class = make_class
      fake.needs_action = true
      old = step(group_class, "join")
      press(old)
      assert_equal "card_needs_approval", body.dig("error", "code")
      another_card
      fake.needs_action = false
      press(old)
      assert_changed
      assert_empty fake.held

      press(step(group_class, "join"))
      assert_response :ok
      assert_equal 1, fake.held.size
    end
  end

  test "the waiting list: only 'Join automatically' pays, so only that is stopped" do
    with_payments do
      group_class = make_class
      fill(group_class)
      old = step(group_class, "wait")
      another_card
      press(old, way: "automatic")
      assert_changed
      assert_empty GroupClassWait.all
      press(old, way: "tell")
      assert_response :ok
    end
  end

  test "an app that doesn't send the card goes on as before" do
    with_payments do
      group_class = make_class
      old = step(group_class, "join").except("shown_card")
      another_card
      press(old)
      assert_response :ok
    end
  end

  test "hicoach.app: a package, a class and a lesson link say so on their page, and one more press goes ahead" do
    CoachStudent.create!(coach_profile: daniel, payer: lisa, learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    params = ActionController::Parameters.new(
      student: { learner_id: learners(:chloe).id, payer_id: lisa.id }, starts_at: "2026-12-17T08:00:00+08:00", duration_minutes: 60, repeats: false,
      place_chosen_by: "coach", location_name: "Condo court, East Coast", court_booker: "student", title: "Chloe's serve"
    )
    with_payments do |fake|
      sign_in_page
      group_class = make_class
      lesson_link = LessonLinks::Create.new(daniel, params, now: Time.current).call
      # The package last: its credit would pay for the lesson.
      { [ "/l/#{lesson_link.display_code}", "confirm" ] => {}, [ "/g/#{group_class.shared_code}", "join" ] => { myself: "1" },
        [ "/p/#{package_link.display_code}", "buy" ] => {} }.each do |page, more|
        PaymentCard.active.where(user: lisa).update_all(status: "replaced")
        @visa = give_card(lisa)
        old = form(*page)
        assert_equal "Visa ending 4242", old.last["shown_card"], page.first
        another_card
        assert_no_difference([ "CardPayment.count", "PackagePurchase.count", "GroupClassPlace.count" ]) { press_page(old, **more) }
        assert_equal [ CHANGED ], alerts, page.first
        press_page(form(*page), **more)
        assert_empty alerts, page.first
      end
      assert_equal [ 72_000 ], fake.captured.map(&:last)
      assert_equal "confirmed", lesson_link.first_lesson.reload.status
      assert group_class.places.confirmed.exists?(payer: lisa)
    end
  end
end
