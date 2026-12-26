require "test_helper"

# Accepting a lesson the coach sent, in the app (piece A7, server part): the same services as hicoach.app's
# /l/CODE. Sat 12 Dec 2026, 8:45 am. Daniel sent Lisa a lesson for her daughter Chloe on Wed 16 Dec at 8:00 am.
class StudentLessonLinkAcceptTest < ActionDispatch::IntegrationTest
  def coach = coach_profiles(:daniel)

  setup do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: coach, payer: users(:lisa), learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    @link = make_link
  end

  def make_link(**overrides)
    params = ActionController::Parameters.new({
      student: { learner_id: learners(:chloe).id, payer_id: users(:lisa).id },
      starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: false, place_chosen_by: "coach",
      location_name: "Condo court, East Coast", court_booker: "student", title: "Chloe's serve"
    }.merge(overrides))
    LessonLinks::Create.new(coach, params, now: Time.current).call
  end

  def auth(name)
    users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    super
  end

  def path(action = nil, link: @link) = [ "/api/v1/student/lesson_links/#{link.display_code}", action ].compact.join("/")
  def error = response.parsed_body["error"]
  def lesson = @link.lesson.reload
  def accept_screen = (get path, headers: auth(:lisa); response.parsed_body)
  def booked_price = accept_screen["rows"].find { _1["label"] == "Price" }["value"]

  def tom
    @tom ||= User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse").tap do |user|
      ParentLinks.accept(ParentLinks.create(users(:lisa), learners(:chloe), now: Time.current), user, now: Time.current)
    end
  end

  test "Lisa accepts Chloe's lesson: it is booked, Daniel is told, Lisa is a parent, and the screen reads booked" do
    users(:lisa).update!(roles: [])
    post path("accept"), headers: auth(:lisa)
    assert_response :ok
    body = response.parsed_body
    assert_equal "Daniel has been told. See you on Wed 16 Dec, 8:00 am. Free to cancel until Tue 15 Dec, 8:00 am.", body["notice"]
    assert_equal [ "confirmed", "Your lesson is booked" ], body["lesson_link"].values_at("state", "title")
    assert_nil body["lesson_link"]["accept"]
    assert_equal({ "id" => lesson.id, "label" => "See the lesson" }, body["lesson_link"]["lesson"])
    assert_equal "confirmed", lesson.status
    assert_equal [ "parent" ], users(:lisa).reload.roles
    assert_equal 1, Notification.where(user: users(:daniel), kind: "link_confirmed").count
  end

  test "the open link tells the app what accepting asks: nothing more for Chloe's lesson" do
    screen = accept_screen["accept"]
    assert_equal [ "#{path}/accept", nil, nil, nil, nil ], screen.values_at("api_path", "blocked", "name", "birth_year", "place")
  end

  test "sent twice, it answers as the first time did, and books, holds and tells once" do
    give_card(users(:lisa))
    with_payments do |fake|
      answers = Array.new(2) do
        post path("accept"), headers: auth(:lisa)
        assert_response :ok
        response.parsed_body
      end
      assert_equal answers.first, answers.last
      assert_equal 1, fake.held.size
      assert_equal 1, lesson.card_payments.count
    end
    assert_equal 1, Notification.where(kind: "link_confirmed").count
    assert_equal 1, CoachStudent.where(coach_profile: coach, payer: users(:lisa), learner: learners(:chloe)).count
  end

  test "a new student names themselves and a link for a child asks the name and birth year too" do
    @link = make_link(student: { new: true, for_child: true })
    screen = accept_screen["accept"]
    assert_equal [ "Your child's name", "So Daniel knows who the lesson is for.", nil, 80 ], screen["name"].values_at("label", "hint", "value", "max_length")
    assert_equal [ "Your child's birth year", (2009..2026).to_a.reverse ], screen["birth_year"].values_at("label", "years")

    post path("accept"), headers: auth(:lisa)
    assert_response :unprocessable_entity
    assert_equal "link_name", error["code"]
    post path("accept"), params: { learner_name: "Mia Lee" }, headers: auth(:lisa)
    assert_response :unprocessable_entity
    assert_equal [ "child_birth_year", "Choose Mia Lee's birth year." ], error.values_at("code", "message")
    assert_equal "waiting_for_student", lesson.status

    post path("accept"), params: { learner_name: "Mia Lee", birth_year: "2018" }, headers: auth(:lisa)
    assert_response :ok
    assert_equal "confirmed", response.parsed_body.dig("lesson_link", "state")
    assert_equal [ "Mia Lee", 2018 ], lesson.learner.then { [ _1.name, _1.birth_year ] }
    assert GuardianLink.exists?(parent: users(:lisa), learner: lesson.learner)
  end

  test "a new student's own name is offered as typed, and the account becomes a student" do
    @link = make_link(student: { new: true })
    users(:lisa).update!(roles: [])
    assert_equal [ "Your name", "Lisa Moh" ], accept_screen.dig("accept", "name").values_at("label", "value")
    assert_nil response.parsed_body.dig("accept", "birth_year")
    post path("accept"), params: { learner_name: "Lisa Moh" }, headers: auth(:lisa)
    assert_response :ok
    assert_equal "Lisa Moh", lesson.learner.name
    assert_equal [ "student" ], users(:lisa).reload.roles
  end

  test "Lisa's credit pays first: nothing is held on her card, and the credit is used" do
    give_credit(users(:lisa), 60)
    give_card(users(:lisa))
    with_payments do |fake|
      assert_equal "This lesson uses 1 h of your credit with Daniel. Nothing is charged to your card. Free to cancel until 24 hours before.", accept_screen["payment_line"]
      post path("accept"), headers: auth(:lisa)
      assert_response :ok
      assert_empty fake.held
    end
    assert_equal [ "confirmed", 60 ], [ lesson.status, lesson.reserved_credit_minutes ]
    assert_empty lesson.card_payments
    assert_equal "1 h of credit", booked_price
  end

  test "once booked, the price says what credit pays and what the card pays" do
    give_credit(users(:lisa), 30)
    give_card(users(:lisa))
    with_payments do |fake|
      post path("accept"), headers: auth(:lisa)
      assert_response :ok
      assert_equal [ 4000 ], fake.held.map(&:last)
      assert_equal "30 min of credit, S$40", booked_price
    end
  end

  test "with a saved card the price is held on it" do
    give_card(users(:lisa))
    with_payments do |fake|
      assert_equal "S$80 is held on your card when you accept. It is charged when the lesson ends. This test site only takes test cards. " \
                   "Free to cancel until 24 hours before.",
                   accept_screen["payment_line"]
      post path("accept"), headers: auth(:lisa)
      assert_response :ok
      payment = lesson.card_payments.sole
      assert_equal [ "held", 8000, [ [ payment.intent_id, 8000 ] ] ], [ payment.status, payment.amount_cents, fake.held ]
    end
  end

  test "credit gone since the screen was read: nothing is held or booked until Lisa sees what her card pays now" do
    credit = give_credit(users(:lisa), 60)
    give_card(users(:lisa))
    with_payments do |fake|
      assert_equal 0, accept_screen.dig("accept", "shown_cents")
      credit.update!(expires_on: Date.new(2026, 12, 11))
      post path("accept"), params: { shown_cents: 0 }, headers: auth(:lisa)
      assert_equal [ 409, "link_price_changed", "What your card pays for this lesson changed. Check it and try again." ],
                   [ response.status, *error.values_at("code", "message") ]
      assert_empty fake.held
      assert_empty lesson.card_payments
      assert_equal "waiting_for_student", lesson.status

      assert_equal 8000, accept_screen.dig("accept", "shown_cents")
      post path("accept"), params: { shown_cents: 8000 }, headers: auth(:lisa)
      assert_response :ok
      assert_equal [ 8000 ], fake.held.map(&:last)
    end
  end

  test "another place picked in a second window: the old price holds nothing" do
    give_card(users(:lisa))
    with_payments do |fake|
      shown = accept_screen.dig("accept", "shown_cents")
      lesson.update!(surcharge_cents: 3000)
      post path("accept"), params: { shown_cents: shown }, headers: auth(:lisa)
      assert_equal "link_price_changed", error["code"]
      assert_empty fake.held
      assert_equal 11_000, accept_screen.dig("accept", "shown_cents")
    end
  end

  test "a weekly lesson: a week the page left out isn't booked unseen, nor one fewer than it said" do
    @link = make_link(repeats: true, starts_at: "2026-12-17T08:00:00+08:00")
    changed = "The weeks of this weekly lesson have changed, so nothing is done yet. Check them and press again."
    accept = ->(shown) { post path("accept"), params: { shown: shown }, headers: auth(:lisa) }
    refused = lambda do |shown|
      accept.(shown)
      assert_equal [ 409, "shown_changed", changed ], [ response.status, *error.values_at("code", "message") ]
      assert_equal "waiting_for_student", @link.first_lesson.reload.status
    end

    old = accept_screen.dig("accept", "shown")
    holiday = CoachHoliday.create!(coach_profile: coach, starts_on: Date.new(2027, 1, 7), ends_on: Date.new(2027, 1, 7))
    refused.(old)
    old = accept_screen.dig("accept", "shown")
    holiday.destroy!
    refused.(old)

    2.times do
      accept.(accept_screen.dig("accept", "shown") || old)
      assert_response :ok
    end
    assert_equal "confirmed", @link.first_lesson.reload.status
  end

  # Daniel changes the link's lesson in his app.
  def daniel_changes(**changes)
    patch "/api/v1/coach/lessons/#{lesson.id}", params: changes, headers: auth(:daniel), as: :json
    assert_response :ok
  end

  test "another place, or another who books the court, isn't accepted unseen; one more press accepts it, also twice" do
    [ { location_name: "Bishan Sports Hall" }, { court_booker: "coach" }, { location_detail: "Court 3" } ].each do |change|
      old = accept_screen.dig("accept", "shown")
      daniel_changes(**change)
      post path("accept"), params: { shown: old }, headers: auth(:lisa)
      assert_equal [ 409, "shown_changed", "The place or who books the court has changed, so this lesson isn't booked yet. Check it and press again." ],
                   [ response.status, *error.values_at("code", "message") ]
      assert_equal "waiting_for_student", lesson.status
    end
    shown = accept_screen.dig("accept", "shown")
    daniel_changes(title: "Serve")
    2.times do
      post path("accept"), params: { shown: shown }, headers: auth(:lisa)
      assert_response :ok
    end
    assert_equal "confirmed", lesson.status
  end

  test "an app that doesn't send what the link said accepts as before" do
    daniel_changes(location_name: "Bishan Sports Hall")
    post path("accept"), headers: auth(:lisa)
    assert_response :ok
  end

  test "another place picked in a second window at the same price is not booked unseen" do
    @link = make_link(starts_at: "2026-12-17T08:00:00+08:00", place_chosen_by: "student", location_name: "")
    kallang = Place.create!(google_place_id: "ChIJkallang", address: "52 Stadium Rd, Singapore")
    lesson.update!(location_name: "Kallang Tennis Centre", place: kallang)
    post path("accept"), params: { shown_place: "Bishan ActiveSG" }, headers: auth(:lisa)
    assert_equal [ 409, "link_place_changed", "Nothing was done: somebody changed this, after you opened it. The place now: Kallang Tennis Centre." ],
                 [ response.status, *error.values_at("code", "message") ]
    assert_equal "waiting_for_student", lesson.reload.status
    post path("accept"), params: { shown_place: accept_screen.dig("accept", "place", "picked", "name") }, headers: auth(:lisa)
    assert_response :ok
  end

  test "a figure that isn't the price is refused, and an app that sends none accepts as before" do
    give_card(users(:lisa))
    with_payments do
      [ "S$80", "80", { a: 1 } ].each do |odd|
        post path("accept"), params: { shown_cents: odd }, headers: auth(:lisa)
        assert_equal "link_price_changed", error["code"]
      end
      post path("accept"), headers: auth(:lisa)
      assert_response :ok
    end
  end

  test "with no card, accepting is refused with the hicoach.app card page, and the screen says so" do
    with_payments do
      blocked = accept_screen.dig("accept", "blocked")
      assert_equal [ "Lessons are paid by card. Nothing is taken when you add your card.", "Add a card to accept",
                     "https://hicoach.app/account/card?return_to=/l/#{@link.display_code}" ],
                   blocked.values_at("line", "button", "web_url")
      post path("accept"), headers: auth(:lisa)
      assert_response :conflict
      assert_equal [ "card_needed", "Add a card first.", "https://hicoach.app/account/card?return_to=%2Fl%2F#{@link.display_code}" ],
                   error.values_at("code", "message", "web_url")
    end
    assert_equal "waiting_for_student", lesson.status
  end

  test "a declined card books nothing, says so and gives the card page to change it" do
    give_card(users(:lisa))
    with_payments do |fake|
      fake.decline_with = "issuer_declined"
      post path("accept"), headers: auth(:lisa)
      assert_response :conflict
      assert_equal [ "card_declined", "https://hicoach.app/account/card?return_to=%2Fl%2F#{@link.display_code}" ], error.values_at("code", "web_url")
    end
    assert_equal "waiting_for_student", lesson.status
  end

  test "a bank that wants Lisa's approval: the hold is let go, nothing is booked, and hicoach.app's approval page is given" do
    give_card(users(:lisa))
    with_payments do |fake|
      fake.needs_action = true
      post path("accept"), headers: auth(:lisa)
      assert_response :conflict
      assert_equal "card_needs_approval", error["code"]
      assert_equal "https://hicoach.app/account/pay/#{lesson.id}?return_to=%2Fl%2F#{@link.display_code}", error["web_url"]
      assert_equal [ "waiting_for_student", [ "released" ] ], [ lesson.status, lesson.card_payments.pluck(:status) ]

      # The app opens its own approval screen for that page; with the hold approved there, accepting again books it.
      headers = auth(:lisa)
      pay = "/api/v1/student/payments/lessons/#{lesson.id}"
      post "#{pay}/setup", headers: headers
      assert_response :ok
      intent = response.parsed_body.dig("session", "intent_id")
      fake.approve(intent)
      post pay, params: { intent_id: intent }, headers: headers, as: :json
      assert_equal [ true, nil ], response.parsed_body.values_at("done", "next")
      post path("accept"), headers: headers
      assert_response :ok
      assert_equal [ "confirmed", [ intent ] ], [ lesson.reload.status, fake.held.map(&:first) ]
    end
  end

  # What the app does when the bank wants an approval: the payment is held, and the link not accepted yet.
  def approve(fake, name)
    pay = "/api/v1/student/payments/lessons/#{lesson.id}"
    post "#{pay}/setup", headers: auth(name)
    assert_response :ok
    intent = response.parsed_body.dig("session", "intent_id")
    fake.approve(intent)
    post pay, params: { intent_id: intent }, headers: auth(name), as: :json
    assert_equal [ true, nil ], response.parsed_body.values_at("done", "next")
    intent
  end

  test "a payment approved for part of the price isn't used once the card pays all of it" do
    credit = give_credit(users(:lisa), 30)
    give_card(users(:lisa))
    with_payments do |fake|
      old = approve(fake, :lisa)
      assert_equal [ [ old, 4000 ] ], fake.held
      credit.update!(expires_on: Date.new(2026, 12, 11))
      post path("accept"), params: { shown_cents: 8000 }, headers: auth(:lisa)
      assert_response :ok
      assert_equal [ 8000 ], fake.held.map(&:last)
      assert_equal %w[held released], lesson.card_payments.pluck(:status).sort
    end
  end

  test "a payment approved before credit came to cover the lesson is let go as it is booked" do
    give_card(users(:lisa))
    with_payments do |fake|
      approve(fake, :lisa)
      give_credit(users(:lisa), 60)
      post path("accept"), params: { shown_cents: 0 }, headers: auth(:lisa)
      assert_response :ok
      assert_equal [ [], "confirmed", 60 ], [ fake.held, lesson.status, lesson.reserved_credit_minutes ]
    end
  end

  test "an old payment that can't be let go books nothing" do
    give_card(users(:lisa))
    with_payments do |fake|
      approve(fake, :lisa)
      lesson.update!(surcharge_cents: 3000)
      fake.stub(:release, ->(*) { raise Payments::Unavailable, "down" }) do
        post path("accept"), params: { shown_cents: 11_000 }, headers: auth(:lisa)
      end
      assert_equal [ "card_hold_unavailable", "waiting_for_student" ], [ error["code"], lesson.status ]
    end
  end

  test "one person's approved payment never pays for another's lesson: a new student's link opened by two people" do
    @link = make_link(student: { new: true })
    [ :lisa, :marcus ].each { give_card(users(_1)) }
    with_payments do |fake|
      approve(fake, :lisa)
      post path("accept"), params: { learner_name: "Marcus Tan", shown_cents: 8000 }, headers: auth(:marcus)
      assert_response :ok
      held = lesson.card_payments.open.sole
      assert_equal [ users(:marcus), users(:marcus) ], [ lesson.payer, held.payer ]
      assert_equal [ [ held.intent_id, 8000 ] ], fake.held
      assert_equal "released", CardPayment.find_by!(payer: users(:lisa), lesson: lesson).status
    end
  end

  # In the app and on hicoach.app: "Try again in a minute." and "That payment isn't one of yours." would lead nowhere.
  test "Marcus accepts while Lisa is at her bank: she reads that the link has closed, and what became of her money" do
    @link = make_link(student: { new: true })
    [ :lisa, :marcus ].each { give_card(users(_1)) }
    closed = "This link has closed: it can't be accepted or declined any more."
    came_back = "#{closed} The S$80 already taken from your card came back as 1 h of credit for booked or new lessons with Daniel."
    with_payments do |fake|
      headers = auth(:lisa)
      pay = "/api/v1/student/payments/lessons/#{lesson.id}"
      post "#{pay}/setup", headers: headers
      intent = response.parsed_body.dig("session", "intent_id")
      post path("accept"), params: { learner_name: "Marcus Tan", shown_cents: 8000 }, headers: auth(:marcus)
      assert_response :ok
      post pay, params: { intent_id: intent }, headers: headers, as: :json
      assert_response :conflict
      assert_equal [ "link_closed", closed ], error.values_at("code", "message")

      # Another link, and this time Lisa's bank takes the money at once.
      @link = make_link(student: { new: true }, starts_at: "2026-12-16T18:00:00+08:00")
      pay = "/api/v1/student/payments/lessons/#{lesson.id}"
      post "#{pay}/setup", headers: headers
      intent = response.parsed_body.dig("session", "intent_id")
      fake.approve(intent)
      fake.capture(intent, 8000)
      post path("accept"), params: { learner_name: "Marcus Tan", shown_cents: 8000 }, headers: auth(:marcus)
      assert_response :ok
      post pay, params: { intent_id: intent }, headers: headers, as: :json
      assert_equal [ "link_closed", came_back ], error.values_at("code", "message")
      post "#{pay}/setup", headers: headers
      assert_equal came_back, error["message"]

      post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "/home" }
      [ "", "/setup" ].each do |step|
        post "/account/pay/#{lesson.id}#{step}", params: { intent_id: intent }, as: :json
        assert_equal [ 422, came_back ], [ response.status, response.parsed_body["error"] ]
      end
      # Nobody else learns that there is such a link.
      post "#{pay}/setup", headers: auth(:sarah_koh)
      assert_equal [ 404, "not_found" ], [ response.status, error["code"] ]
    end
  end

  test "two people accepting at the same moment: the one booked pays, and the other's hold is let go" do
    @link = make_link(student: { new: true })
    [ :lisa, :marcus ].each { give_card(users(_1)) }
    with_payments do |fake|
      marcus = LessonLinks::Confirm.new(LessonLink.find(@link.id), users(:marcus), now: Time.current, learner_name: "Marcus Tan")
      lisa = LessonLinks::Confirm.new(LessonLink.find(@link.id), users(:lisa), now: Time.current, learner_name: "Lisa Moh")
      # Marcus's whole try happens between Lisa's hold and her confirmation.
      confirm = lisa.method(:confirm)
      lisa.define_singleton_method(:confirm) { |payment| marcus.call; confirm.unbind.bind_call(self, payment) }
      assert_raises(Requests::Refused) { lisa.call }
      assert_equal users(:marcus), lesson.payer
      assert_equal [ users(:marcus) ], lesson.card_payments.open.map(&:payer)
      assert_equal 1, fake.held.size
    end
  end

  test "someone who tries while another person's accept goes through keeps no hold on their card" do
    @link = make_link(student: { new: true })
    [ :lisa, :marcus ].each { give_card(users(_1)) }
    with_payments do
      lisa = LessonLinks::Confirm.new(LessonLink.find(@link.id), users(:lisa), now: Time.current, learner_name: "Lisa Moh")
      marcus = LessonLinks::Confirm.new(LessonLink.find(@link.id), users(:marcus), now: Time.current, learner_name: "Marcus Tan")
      # Lisa's whole try happens after Marcus's first check, before his card is held.
      leftovers = marcus.method(:leftovers)
      marcus.define_singleton_method(:leftovers) { |lesson| lisa.call; leftovers.unbind.bind_call(self, lesson) }
      assert_raises(Requests::Refused) { marcus.call }
      assert_equal users(:lisa), lesson.payer
      assert_empty lesson.card_payments.open.where(payer: users(:marcus))

      # Marcus's try let Lisa's hold go; the hold job puts it back on her card.
      CardHoldsJob.perform_now
      assert_equal [ users(:lisa), 8000 ], lesson.card_payments.open.sole.then { [ _1.payer, _1.amount_cents ] }
    end
  end

  test "someone with a lesson still unpaid is sent to the card page" do
    give_card(users(:lisa))
    with_payments do
      UnpaidCharge.stub(:owing_by?, true) do
        assert_equal [ "You still have something to pay. Pay it before you book another lesson.", "See what's owed" ],
                     accept_screen.dig("accept", "blocked").values_at("line", "button")
        post path("accept"), headers: auth(:lisa)
      end
      assert_equal [ 409, "payment_owed" ], [ response.status, error["code"] ]
      assert_match %r{\Ahttps://hicoach.app/account/card\?return_to=}, error["web_url"]
    end
  end

  test "a login HiCoach stopped from booking can't accept" do
    BookingStop.stub(:stopped?, true) do
      assert_equal [ Copy.refusal("account_stopped"), "Message HiCoach", "https://wa.me/6597375966" ],
                   accept_screen.dig("accept", "blocked").values_at("line", "button", "web_url")
      post path("accept"), headers: auth(:lisa)
    end
    assert_equal [ 409, "account_stopped" ], [ response.status, error["code"] ]
  end

  test "a link that leaves the place to Lisa: she picks it from the suggestions, sees the charge, then accepts" do
    home = Place.create!(google_place_id: "ChIJhome00", address: "1 Home Rd, Singapore")
    coach.update!(surcharge_tiers: [ { "km" => 5, "cents" => 3000 } ], trips_start_from: "1 Home Rd", trips_start_place: home)
    @link = make_link(starts_at: "2026-12-17T08:00:00+08:00", place_chosen_by: "student", location_name: "")
    with_places do
      with_trips do
        place = accept_screen.dig("accept", "place")
        assert_equal [ "Where would you like the lesson?", true, nil, "#{path}/place" ], place.values_at("label", "search", "picked", "place_path")
        assert_equal "Daniel adds a distance charge for a place 5 km or more away. You'll see the price before you accept.", place["hint"]

        post path("accept"), params: { location_name: "Kallang Tennis Centre" }, headers: auth(:lisa)
        assert_equal [ 422, "place_pick" ], [ response.status, error["code"] ]

        get "/api/v1/places", params: { q: "kallang tennis", session: "s1" }, headers: auth(:lisa)
        ticket = response.parsed_body["suggestions"].first["ticket"]
        post path("place"), params: { ticket: ticket, session: "s1" }, headers: auth(:lisa)
        assert_response :ok
        screen = response.parsed_body["lesson_link"]
        assert_equal({ "name" => "Kallang Tennis Centre", "address" => "Kallang Tennis Centre, 52 Stadium Rd, Singapore" }, screen.dig("accept", "place", "picked"))
        assert_includes screen["rows"].map { _1.values_at("label", "value") }, [ "Price", "S$110" ]
        assert_includes screen["lines"].join(" "), "a S$30 distance charge"

        post path("accept"), params: { location_detail: "Court 3" }, headers: auth(:lisa)
        assert_response :ok
      end
    end
    assert_equal [ "confirmed", "Kallang Tennis Centre", "Court 3", 3000 ],
                 lesson.then { [ _1.status, _1.location_name, _1.location_detail, _1.surcharge_cents ] }
  end

  test "while place search is off, the place is typed" do
    @link = make_link(place_chosen_by: "student", location_name: "")
    place = accept_screen.dig("accept", "place")
    assert_equal [ false, nil ], place.values_at("search", "picked")
    post path("accept"), headers: auth(:lisa)
    assert_equal "link_place_needed", error["code"]
    post path("accept"), params: { location_name: "Bishan ActiveSG courts" }, headers: auth(:lisa)
    assert_response :ok
    assert_equal "Bishan ActiveSG courts", lesson.location_name
    post path("place"), params: { ticket: "x" }, headers: auth(:lisa)
    assert_equal "link_closed", error["code"]
  end

  test "place search that stops before the pick refuses it, and the place stays unset" do
    @link = make_link(starts_at: "2026-12-17T08:00:00+08:00", place_chosen_by: "student", location_name: "")
    with_places do |fake|
      get "/api/v1/places", params: { q: "kallang tennis", session: "s1" }, headers: auth(:lisa)
      ticket = response.parsed_body["suggestions"].first["ticket"]
      fake.down = true
      post path("place"), params: { ticket: ticket, session: "s1" }, headers: auth(:lisa)
    end
    assert_equal [ 409, "places_unavailable" ], [ response.status, error["code"] ]
    assert_nil lesson.place_id
  end

  test "a place can't be picked for a link whose place Daniel chose" do
    post path("place"), params: { ticket: "x" }, headers: auth(:lisa)
    assert_response :conflict
    assert_equal "link_place_fixed", error["code"]
  end

  test "a weekly link: Lisa accepts the series, and sent again it answers the same" do
    @link = make_link(starts_at: "2026-12-17T09:00:00+08:00", repeats: true, student: { new: true })
    2.times do
      post path("accept"), params: { learner_name: "Lisa Moh" }, headers: auth(:lisa)
      assert_response :ok
      assert_equal [ "confirmed", "Your weekly lesson is booked", true, "Daniel has been told. Your lessons are on Thursdays at 9:00 am, from Thu 17 Dec." ],
                   response.parsed_body.then { [ _1.dig("lesson_link", "state"), _1.dig("lesson_link", "title"), _1.dig("lesson_link", "weekly"), _1["notice"] ] }
    end
    assert_equal "active", @link.recurring_series.reload.status
    assert_equal 1, Notification.where(kind: "link_confirmed").count
  end

  test "See the lesson: not before Accept or for anyone else, the next one of a weekly lesson, and still once cancelled" do
    assert_nil accept_screen["lesson"]
    post path("accept"), headers: auth(:lisa)
    get path, headers: auth(:priya)
    assert_equal [ "booked", nil ], response.parsed_body.values_at("state", "lesson")
    Lessons::CancelByCoach.new(coach, lesson, reason: "other", scope: "this_lesson", note: "Away", now: Time.current).call
    assert_equal [ "cancelled", lesson.id ], accept_screen.then { [ _1["state"], _1.dig("lesson", "id") ] }

    @link = make_link(starts_at: "2026-12-17T09:00:00+08:00", repeats: true)
    post path("accept"), headers: auth(:lisa)
    first, second = @link.recurring_series.lessons.order(:starts_at).first(2)
    assert_equal first.id, response.parsed_body.dig("lesson_link", "lesson", "id")
    travel_to first.ends_at + 1.hour
    assert_equal second.id, accept_screen.dig("lesson", "id")
  end

  test "a time taken meanwhile closes the link as taken, and the coach is told" do
    create_confirmed(learner: :marcus, starts_at: t("2026-12-16 08:00"), ends_at: t("2026-12-16 09:00"))
    users(:lisa).update!(roles: [])
    post path("accept"), headers: auth(:lisa)
    assert_response :ok
    assert_equal [ "taken", "This time has been taken" ], response.parsed_body["lesson_link"].values_at("state", "title")
    assert_equal "This time was taken before it was accepted. Pick a new time on Daniel's booking page.", response.parsed_body["notice"]
    assert_equal 1, Notification.where(kind: "link_taken").count
    assert_empty users(:lisa).reload.roles

    assert_same_when_sent_again
    assert_equal 1, Notification.where(kind: "link_taken").count
  end

  test "Tom, Chloe's other parent, is refused as the web page refuses him: the link is Lisa's to answer" do
    post "/api/v1/sessions", params: { email: tom.email, password: "correct-horse" }, as: :json
    headers = bearer(response.parsed_body.fetch("token"))
    get path, headers: headers
    assert_equal [ "other_account", nil ], response.parsed_body.values_at("state", "accept")
    post path("accept"), headers: headers
    assert_equal [ 409, "link_other_account" ], [ response.status, error["code"] ]
    assert_equal "waiting_for_student", lesson.status
  end

  test "a stranger is told it is another account's, and the coach that it is their own link; nothing changes" do
    post path("accept"), headers: auth(:marcus)
    assert_equal [ 409, "link_other_account" ], [ response.status, error["code"] ]
    post path("accept"), headers: auth(:daniel)
    assert_equal [ 409, "link_own" ], [ response.status, error["code"] ]
    assert_equal "waiting_for_student", lesson.status
    assert_equal 0, Notification.where(kind: "link_confirmed").count
  end

  test "once Lisa has accepted, anyone else who sends it is told the link has closed and sees nothing of the lesson" do
    post path("accept"), headers: auth(:lisa)
    assert_response :ok
    [ :marcus, :daniel ].each do |other|
      post path("accept"), headers: auth(other)
      assert_response :conflict
      assert_equal({ "error" => { "code" => "link_closed", "message" => Copy.refusal("link_closed") } }, response.parsed_body)
    end
    assert_equal 1, Notification.where(kind: "link_confirmed").count
  end

  test "an unknown code is not found, signed out is refused, and a link Daniel took back is closed" do
    post "/api/v1/student/lesson_links/AAAAABBBBB/accept", headers: auth(:lisa)
    assert_response :not_found
    post "/api/v1/student/lesson_links/AAAAABBBBB/place", headers: auth(:lisa)
    assert_response :not_found
    post path("accept")
    assert_response :unauthorized
    post path("place")
    assert_response :unauthorized
    LessonLinks::Withdraw.call(@link.lesson, now: Time.current)
    post path("accept"), headers: auth(:lisa)
    assert_equal [ 409, "link_closed" ], [ response.status, error["code"] ]
  end

  test "one Lisa declined can't be accepted afterwards" do
    post path("decline"), headers: auth(:lisa)
    post path("accept"), headers: auth(:lisa)
    assert_equal [ 409, "link_closed" ], [ response.status, error["code"] ]
  end
end
