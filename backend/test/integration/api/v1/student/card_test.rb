require "test_helper"

# "Your card" in the app (piece A5, server part): hicoach.app/account/card as JSON, through the same services
# (Payments::StartCard, Payments::SaveCard, Payments::Unpaid) and Student::CardPage's sentences. Sat 12 Dec 2026,
# 8:45 am. Lisa Moh pays for her daughter Chloe's lessons with Daniel; Tom Lee is Chloe's father; Alex is from
# another family. Payments::Fake stands in for Airwallex.
class StudentCardApiTest < ActionDispatch::IntegrationTest
  CARD = "/api/v1/student/card".freeze
  SAFE = "Your card details go straight to Airwallex, the payment company HiCoach uses. HiCoach never sees your card number. " \
         "Only cards issued in Singapore are taken.".freeze
  TAKE_OFF = "To take this card off, add another in its place or close your account.".freeze

  LAST_FAILED = { "title" => "Your last payment didn't go through",
                  "line" => "S$80 for Chloe's lesson on Wed 16 Dec, 10:00 am was declined by your bank on Thu 10 Dec. Nothing was taken.",
                  "button" => "See the lesson", "address" => "/my/lessons/00000000-0000-4000-8000-000000000311" }.freeze

  setup { travel_to t("2026-12-12 08:45") }

  def lisa = users(:lisa)
  def daniel = coach_profiles(:daniel)
  def body = response.parsed_body
  def error = body["error"].values_at("code", "message")

  def auth(name)
    users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    super
  end

  def tom_headers
    @tom_headers ||= begin
      tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse")
      ParentLinks.accept(ParentLinks.create(lisa, learners(:chloe), now: Time.current), tom, now: Time.current)
      post "/api/v1/sessions", params: { email: tom.email, password: "correct-horse" }, as: :json
      bearer(response.parsed_body.fetch("token"))
    end
  end

  # Chloe's lesson on Thu 10 Dec, paid by Lisa, whose card was declined after it: S$80 owed.
  def owed_lesson(reason: "issuer_declined")
    lesson = create_confirmed(learner: :chloe, payer: lisa, status: "completed",
                              starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    UnpaidCharge.create!(lesson: lesson, payer: lisa, amount_cents: 8000, reason: reason)
  end

  # Starts Airwallex's card screen for the login and returns the session the app is given.
  def start(headers)
    post "#{CARD}/setup", headers: headers
    assert_response :ok
    body.fetch("session")
  end

  def finish(headers, intent_id)
    post CARD, params: { intent_id: intent_id }, headers: headers, as: :json
  end

  # Everything a card request can change: saved cards, payments, what is owed, earnings and who was told.
  def money
    [ PaymentCard.order(:id).pluck(:user_id, :consent_id, :status), CardPayment.order(:id).pluck(:lesson_id, :status, :amount_cents),
      UnpaidCharge.order(:id).pluck(:id, :paid_at), CoachEarning.order(:id).pluck(:lesson_id, :amount_cents),
      Notification.order(:id).pluck(:user_id, :kind) ]
  end

  test "Home says what is owed, to the one who pays" do
    owed_lesson
    with_payments do
      get "/api/v1/student/home", headers: auth(:lisa)
      assert_equal({ "title" => "S$80 to pay", "line" => "You can't book another lesson until this is paid.", "button" => "See what's owed" },
                   response.parsed_body["to_pay"])
    end
    get "/api/v1/student/home", headers: auth(:lisa)
    assert_nil response.parsed_body.fetch("to_pay")
  end

  test "Home says the card has expired, only while something booked is still to be held on it" do
    give_card(lisa, expiry_month: 11, expiry_year: 2026)
    Lesson.where(payer: lisa).update_all(status: "completed")
    with_payments do
      get "/api/v1/student/home", headers: auth(:lisa)
      assert_nil body.fetch("expired_card")

      create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2027-01-06 10:00"), ends_at: t("2027-01-06 11:00"))
      get "/api/v1/student/home", headers: auth(:lisa)
      assert_equal({ "title" => "Your card has expired", "line" => "Add a new one, or your booked lessons may be cancelled.",
                     "button" => "Change your card" }, body["expired_card"])
    end
  end

  test "Home asks somebody from the old app whose card didn't move for one, in the app and on hicoach.app" do
    Lesson.where(payer: lisa).update_all(status: "completed")
    V1Import.create!(v1_table: "users", v1_id: SecureRandom.uuid, v2_table: "users", v2_id: lisa.id)
    create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2027-01-06 10:00"), ends_at: t("2027-01-06 11:00"))
    line = "Chloe's lesson with Daniel on Wed 6 Jan, 10:00 am is cancelled if there is no card by Tue 5 Jan, 10:00 am."
    with_payments do
      get "/api/v1/student/home", headers: auth(:lisa)
      assert_equal({ "title" => "Add your card", "line" => line, "button" => "Add a card" }, body["expired_card"])

      post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: "/home" }
      get "/home"
      assert_select ".web-ask h2", text: "Add your card"
      assert_select ".web-ask p", text: line
      assert_select ".web-ask a[href='/account/card']", text: "Add a card"
    end
  end

  test "signed out is 401 for the screen and for everything it can do" do
    with_payments do
      get CARD
      assert_response :unauthorized
      [ "#{CARD}/setup", CARD, "#{CARD}/pay" ].each do |path|
        post path, params: { intent_id: "int_1" }, as: :json
        assert_response :unauthorized
      end
    end
  end

  test "while payments are off the screen says so, and nothing can be started" do
    give_card(lisa)
    owed_lesson
    headers = auth(:lisa)
    before = money
    get CARD, headers: headers
    assert_response :ok
    assert_equal [ false, "Your card", "Cards can't be added here yet.", nil, nil, nil, nil, nil, nil ],
                 body.values_at("payments_on", "title", "off_line", "card", "owed", "add_button", "facts_line", "browser_line", "web_url")

    [ "#{CARD}/setup", CARD, "#{CARD}/pay" ].each do |path|
      post path, params: { intent_id: "int_1" }, headers: headers, as: :json
      assert_response :conflict
      assert_equal [ "cards_off", "Cards can't be added here yet." ], error
    end
    assert_equal before, money
  end

  test "with no card yet: the website's sentences, and the three facts" do
    with_payments do
      get CARD, headers: auth(:lisa)
      assert_response :ok
      assert_equal [ true, "Your card", nil, nil, "Lessons are paid by card. Add yours once and it is used for every lesson you book.", nil,
                     "Add a card", "Opening the card form", "That card couldn't be saved. Check the details and try again.",
                     "Nothing is taken when you add a card. #{SAFE}" ],
                   body.values_at("payments_on", "title", "off_line", "card", "none_line", "owed", "add_button", "opening_label",
                                  "form_failed_line", "facts_line")
      # For the app opened in a browser, where Airwallex's card screen can't be shown.
      assert_equal [ "The app can't open the card form in a browser. Add or change your card on hicoach.app.", "https://hicoach.app/account/card" ],
                   body.values_at("browser_line", "web_url")
    end
  end

  test "Lisa adds a card: Airwallex's screen is given what it needs, the card is checked with Airwallex and kept" do
    with_payments do |fake|
      headers = auth(:lisa)
      session = start(headers)
      assert_matches_example "student_card_setup.json", body
      assert_equal({ "kind" => "save_card", "environment" => "demo", "intent_id" => session["intent_id"],
                     "client_secret" => "secret_#{session['intent_id']}", "customer_id" => lisa.reload.airwallex_customer_id,
                     "currency" => "SGD", "country_code" => "SG", "amount_cents" => 0, "amount" => 0.0,
                     "next_triggered_by" => "merchant", "merchant_trigger_reason" => "unscheduled" }, session)
      assert_predicate session["customer_id"], :present?
      # Nothing is saved or taken until Airwallex says the card passed.
      assert_equal 0, PaymentCard.count

      fake.complete_setup(session["intent_id"])
      finish(headers, session["intent_id"])
      assert_response :ok
      assert_equal({ "label" => "Visa ending 4242", "brand" => "visa", "last4" => "4242", "expiry" => "12/30",
                     "expiry_line" => "Expires 12/30", "expired" => false, "expired_line" => nil }, body["card"])
      assert_equal [ nil, "Use a different card", "Nothing is taken when you add a card. #{SAFE} #{TAKE_OFF}" ], body.values_at("none_line", "add_button", "facts_line")
      assert_equal [ [ "active", "4242", "SG" ] ], lisa.payment_cards.pluck(:status, :last4, :issuer_country)
      assert_empty fake.held
      assert_empty fake.captured

      get CARD, headers: headers
      assert_equal "Visa ending 4242", body.dig("card", "label")
    end
  end

  def with_env(settings)
    was = settings.keys.index_with { ENV[_1] }
    ENV.update(settings)
    yield
  ensure
    ENV.update(was)
  end

  test "Apple Pay and Google Pay are offered in the app each by its own switch, and hicoach.app's don't turn them on" do
    wallets = lambda do |settings|
      with_env({ "AIRWALLEX_APPLE_MERCHANT_ID" => nil, "AIRWALLEX_APP_GOOGLE_PAY" => nil }.merge(settings)) do
        get CARD, headers: @headers ||= auth(:lisa)
        body.fetch("wallets").map { _1["kind"] }
      end
    end
    both = { "AIRWALLEX_APPLE_MERCHANT_ID" => "merchant.example.hicoach", "AIRWALLEX_APP_GOOGLE_PAY" => "1" }
    with_payments do
      assert_empty wallets.call({ "AIRWALLEX_APPLE_PAY" => "1", "AIRWALLEX_GOOGLE_PAY" => "1" })
      assert_empty wallets.call({ "AIRWALLEX_APPLE_MERCHANT_ID" => "", "AIRWALLEX_APP_GOOGLE_PAY" => "0" })
      assert_equal %w[google_pay], wallets.call({ "AIRWALLEX_APP_GOOGLE_PAY" => "1" })
      assert_equal %w[apple_pay], wallets.call({ "AIRWALLEX_APPLE_MERCHANT_ID" => "merchant.example.hicoach" })
      assert_equal %w[apple_pay google_pay], wallets.call(both)
      assert_matches_example "student_card_wallets.json", body
      apple = body["wallets"].first
      assert_equal [ "merchant.example.hicoach", [ "SG" ] ], apple.values_at("merchant_id", "countries")
    end
    assert_empty wallets.call(both), "payments are off"
  end

  test "Google Pay saved in the app is the login's card: what is owed is held on it and then taken" do
    owed = owed_lesson
    with_payments do |fake|
      headers = auth(:lisa)
      intent = start(headers)["intent_id"]
      fake.complete_setup(intent, wallet: "google_pay")
      post CARD, params: { intent_id: intent, shown_cents: 8000 }, headers: headers, as: :json
      assert_response :ok
      assert_equal "Google Pay (Visa ending 4242)", body.dig("card", "label")
      assert_equal [ 8000 ], fake.captured.map(&:last)
      assert_predicate owed.reload, :paid?
    end
  end

  test "a foreign card picked in Google Pay is refused with the sentence, and its permission is ended" do
    with_payments do |fake|
      headers = auth(:lisa)
      intent = start(headers)["intent_id"]
      consent = fake.complete_setup(intent, wallet: "google_pay", issuer_country: "MY")
      finish(headers, intent)
      assert_response :conflict
      assert_equal [ "card_not_singapore", "HiCoach only takes cards issued in Singapore. Use a card from a Singapore bank." ], error
      assert_equal 0, PaymentCard.count
      assert_equal [ consent ], fake.disabled
    end
  end

  test "the same finish sent twice keeps one card, and ends no permission" do
    with_payments do |fake|
      headers = auth(:lisa)
      intent = start(headers)["intent_id"]
      fake.complete_setup(intent)
      finish(headers, intent)
      assert_response :ok
      first = body
      before = money

      finish(headers, intent)
      assert_response :ok
      assert_equal first, body
      assert_equal before, money
      assert_equal 1, lisa.payment_cards.count
      assert_empty fake.disabled
    end
  end

  test "a card screen closed halfway leaves nothing saved and nothing taken" do
    with_payments do |fake|
      headers = auth(:lisa)
      intent = start(headers)["intent_id"]
      # The screen was closed: Airwallex never checked a card.
      get CARD, headers: headers
      assert_nil body["card"]

      # The app says it finished all the same: Airwallex is asked, and says it didn't.
      finish(headers, intent)
      assert_response :conflict
      assert_equal [ "card_not_saved", "That card wasn't saved. Try adding it again." ], error
      assert_equal 0, PaymentCard.count
      assert_equal 0, CardPayment.count
      assert_empty fake.held
      assert_empty fake.captured
    end
  end

  test "a card issued outside Singapore isn't saved: the card saved before stays, and the new one's permission is ended" do
    saved = give_card(lisa)
    with_payments do |fake|
      headers = auth(:lisa)
      intent = start(headers)["intent_id"]
      consent = fake.complete_setup(intent, issuer_country: "MY", last4: "1111")
      finish(headers, intent)
      assert_response :conflict
      assert_equal [ "card_not_singapore", "HiCoach only takes cards issued in Singapore. Use a card from a Singapore bank." ], error
      assert_equal [ [ saved.id, "active" ] ], lisa.payment_cards.pluck(:id, :status)
      assert_equal [ consent ], fake.disabled

      # A card whose country Airwallex doesn't give is refused the same way.
      intent = start(headers)["intent_id"]
      fake.complete_setup(intent, issuer_country: nil)
      finish(headers, intent)
      assert_equal "card_not_singapore", error.first
      assert_equal [ [ saved.id, "active" ] ], lisa.payment_cards.pluck(:id, :status)
    end
  end

  test "a set-up that is someone else's, or no set-up at all, saves nothing" do
    with_payments do |fake|
      alexs = start(auth(:alex))["intent_id"]
      fake.complete_setup(alexs)

      headers = auth(:lisa)
      start(headers)
      [ alexs, "", nil ].each do |intent|
        finish(headers, intent)
        assert_response :conflict
        assert_equal "card_not_saved", error.first, "for #{intent.inspect}"
      end
      # An id Airwallex doesn't know: it can't be checked, so nothing is saved.
      finish(headers, "int_nothing")
      assert_response :service_unavailable
      assert_equal "card_unavailable", error.first
      assert_equal 0, PaymentCard.count
    end
  end

  test "adding another card replaces the first, and ends its permission at Airwallex" do
    old = give_card(lisa)
    with_payments do |fake|
      headers = auth(:lisa)
      intent = start(headers)["intent_id"]
      fake.complete_setup(intent, brand: "mastercard", last4: "5100")
      finish(headers, intent)
      assert_response :ok
      assert_equal "Mastercard ending 5100", body.dig("card", "label")
      assert_equal "replaced", old.reload.status
      assert_equal [ old.consent_id ], fake.disabled
      assert_equal 1, lisa.payment_cards.active.count
    end
  end

  test "an expired card is shown as expired, and counts as no card to pay with" do
    give_card(lisa, expiry_month: 11, expiry_year: 2026)
    owed_lesson
    with_payments do
      get CARD, headers: auth(:lisa)
      assert_equal [ "11/26", true, "This card has expired. Add a new one to keep booking lessons." ],
                   body["card"].values_at("expiry", "expired", "expired_line")
      assert_equal [ "You can't book another lesson until this is paid. It is taken from the card you add.", nil ],
                   body["owed"].values_at("hint", "pay_button")
    end
  end

  test "a lesson that isn't paid for is shown, and Pay now pays it with the saved card" do
    give_card(lisa)
    owed = owed_lesson
    with_payments do |fake|
      headers = auth(:lisa)
      get CARD, headers: headers
      assert_response :ok
      assert_equal({ "title" => "S$80 to pay",
                     "lines" => [ { "line" => "S$80 for Chloe's lesson on Thu 10 Dec, 10:00 am isn't paid: your card was declined.", "approve" => nil } ],
                     "hint" => "You can't book another lesson until this is paid. Pay now with your card, or use a different card: " \
                               "it is taken from the card you add.",
                     "pay_button" => "Pay S$80 now", "help" => nil }, body["owed"])
      assert_equal "#{SAFE} #{TAKE_OFF}", body["facts_line"], "with something owed, it no longer says nothing is taken"

      post "#{CARD}/pay", headers: headers
      assert_response :ok
      assert_equal [ "S$80 paid. Thank you.", nil, nil ], [ body["notice"], body["approve"], body.dig("screen", "owed") ]
      assert_equal "Nothing is taken when you add a card. #{SAFE} #{TAKE_OFF}", body.dig("screen", "facts_line")
      assert_equal t("2026-12-12 08:45"), owed.reload.paid_at
      assert_equal [ 8000 ], fake.captured.map(&:last)
      assert_equal 7612, daniel.coach_earnings.find_by!(lesson: owed.lesson).amount_cents
    end
  end

  test "Pay now sent twice takes the money once" do
    give_card(lisa)
    owed = owed_lesson
    with_payments do |fake|
      headers = auth(:lisa)
      post "#{CARD}/pay", headers: headers
      assert_response :ok
      before = money

      post "#{CARD}/pay", headers: headers
      assert_response :ok
      assert_equal [ nil, nil, nil ], [ body["notice"], body["approve"], body.dig("screen", "owed") ]
      assert_equal before, money
      assert_equal [ 8000 ], fake.captured.map(&:last)
      assert_equal [ 7612 ], CoachEarning.where(lesson: owed.lesson).pluck(:amount_cents), "Daniel is paid once"
    end
  end

  test "Pay now with a card Airwallex itself refuses says to try a different one; when the card isn't what it refuses, to try again" do
    give_card(lisa)
    owed = owed_lesson
    no = ->(status, code) { ->(*, **) { raise Payments::Unavailable.new("refused", status: status, code: code) } }
    press = -> { post("#{CARD}/pay", headers: auth(:lisa)) && error }
    with_payments do |fake|
      again = [ "card_hold_unavailable", "Your card couldn't be checked right now. Try again in a minute." ]
      fake.stub(:confirm_hold, no.(403, "forbidden")) { assert_equal again, press.call }
      fake.stub(:intent, no.(404, "resource_not_found")) { assert_equal again, press.call }
      fake.stub(:confirm_hold, no.(400, "invalid_status_for_operation")) { assert_equal again, press.call }

      fake.stub(:confirm_hold, no.(404, "resource_not_found")) do
        assert_equal [ "payment_not_taken", "That payment didn't go through. Try a different card." ], press.call
        assert_response :conflict
      end
      assert_empty fake.captured
      assert_nil owed.reload.paid_at

      # It works again: paid, once.
      2.times { post "#{CARD}/pay", headers: auth(:lisa) }
      assert_equal [ 8000 ], fake.captured.map(&:last)
      assert owed.reload.paid_at
    end
  end

  test "Pay now with a card that is declined again says so, and it stays owed; so it does when Airwallex can't be reached" do
    give_card(lisa)
    owed = owed_lesson
    with_payments do |fake|
      headers = auth(:lisa)
      fake.decline_with = "issuer_declined"
      post "#{CARD}/pay", headers: headers
      assert_response :conflict
      assert_equal [ "payment_not_taken", "That payment didn't go through. Try a different card." ], error
      assert_nil owed.reload.paid_at
      assert_empty fake.captured

      fake.decline_with = nil
      fake.down = true
      post "#{CARD}/pay", headers: headers
      assert_response :service_unavailable
      assert_equal [ "card_hold_unavailable", "Your card couldn't be checked right now. Try again in a minute." ], error
      assert_nil owed.reload.paid_at

      post "#{CARD}/setup", headers: headers
      assert_response :service_unavailable
      assert_equal [ "card_unavailable", "Cards can't be added right now. Try again in a minute." ], error

      fake.down = false
      get CARD, headers: headers
      assert_equal "Pay S$80 now", body.dig("owed", "pay_button")
    end
  end

  test "the last payment on the card says what for, when and why it didn't go through, until another one does" do
    card = give_card(lisa)
    lesson = create_confirmed(learner: :chloe, payer: lisa, status: "cancelled", starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"))
    failed = CardPayment.create!(lesson: lesson, payer: lisa, payment_card: card, amount_cents: 8000, status: "failed", failure_code: "issuer_declined",
                                 created_at: t("2026-12-10 10:00"), settled_at: t("2026-12-10 10:00"))
    with_payments do
      headers = auth(:lisa)
      last = -> { get(CARD, headers: headers) && body["last_failed"] }
      assert_equal LAST_FAILED.merge("address" => "/my/lessons/#{lesson.id}"), last.call
      # Tom, her other parent, has his own card: nothing of Lisa's.
      get CARD, headers: tom_headers
      assert_nil body["last_failed"]

      # A word HiCoach doesn't know says no more than it was declined.
      failed.update!(failure_code: "something_new")
      assert_includes last.call["line"], "10:00 am was declined on Thu 10 Dec."

      unpaid = UnpaidCharge.create!(lesson: lesson, payer: lisa, amount_cents: 8000, reason: "issuer_declined")
      assert_nil last.call, "what is owed has its own line"
      unpaid.destroy!
      later = CardPayment.create!(lesson: create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-17 10:00"), ends_at: t("2026-12-17 11:00")),
                                  payer: lisa, payment_card: card, amount_cents: 8000, status: "held")
      assert_nil last.call, "the card has paid since"
      later.destroy!
      assert last.call
      card.update!(status: "replaced")
      give_card(lisa)
      assert_nil last.call, "another card is saved now"
    end
  end

  test "a class's payment that didn't go through leads to the class, and is said for 4 weeks" do
    card = give_card(lisa)
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    rates = [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 } ]
    group_class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(starts_at: "2026-12-20T10:00:00+08:00", duration_minutes: 60,
      location_name: "Kallang Tennis Centre", capacity: 3, min_students: 2, title: "Beginners", rates: rates), now: Time.current).call
    place = GroupClassPlace.create!(group_class: group_class, learner: learners(:chloe), payer: lisa, status: "cancelled")
    CardPayment.create!(group_class_place: place, payer: lisa, payment_card: card, amount_cents: 5000, status: "failed", failure_code: "authentication_declined",
                        settled_at: 27.days.ago)
    with_payments do
      page = Student::CardPage.new(lisa, now: Time.current)
      assert_match "class on", page.last_failed.line
      assert_match "wasn't approved with your bank", page.last_failed.line
      get CARD, headers: auth(:lisa)
      assert_equal [ "See the class", "/my/classes/#{group_class.id}" ], body["last_failed"].values_at("button", "address")
      assert_nil Student::CardPage.new(lisa, now: 2.days.from_now).last_failed
    end
  end

  test "when the bank wants to approve the payment, Pay now names the app's screen for it, and so does the owed line" do
    give_card(lisa)
    owed = owed_lesson(reason: "needs_approval")
    with_payments do |fake|
      headers = auth(:lisa)
      approve = { "kind" => "lesson", "id" => owed.lesson.id, "label" => "Approve it with your bank",
                  "api_path" => "/api/v1/student/payments/lessons/#{owed.lesson.id}" }
      get CARD, headers: headers
      # The example has a last payment that failed too, which is tested on its own.
      assert_matches_example "student_card.json", body.merge("last_failed" => LAST_FAILED)
      assert_equal [ { "line" => "S$80 for Chloe's lesson on Thu 10 Dec, 10:00 am isn't paid: your bank wanted you to approve the payment.",
                       "approve" => approve } ], body.dig("owed", "lines")

      fake.needs_action = true
      post "#{CARD}/pay", headers: headers
      assert_response :ok
      assert_matches_example "student_card_paid.json", body
      assert_equal [ nil, approve, "S$80 to pay" ], [ body["notice"], body["approve"], body.dig("screen", "owed", "title") ]
      assert_nil owed.reload.paid_at
      assert_empty fake.captured

      get approve["api_path"], headers: headers
      assert_response :ok
      assert_equal "Approve your payment", body["title"]
    end
  end

  test "a place in a class that isn't paid for is owed the same way, and names the class place to approve" do
    give_card(lisa)
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-10T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2,
               min_students: 2, title: "Beginners' clinic", rates: [ { students: 2, hourly_rate_cents: 6000 } ] }
    group_class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: t("2026-12-08 08:45")).call
    place = group_class.places.create!(learner: learners(:chloe), payer: lisa, status: "confirmed")
    UnpaidCharge.create!(group_class_place: place, payer: lisa, amount_cents: 6000, reason: "needs_approval")
    with_payments do
      get CARD, headers: auth(:lisa)
      assert_equal [ { "line" => "S$60 for Chloe's class on Thu 10 Dec, 8:00 am isn't paid: your bank wanted you to approve the payment.",
                       "approve" => { "kind" => "class_place", "id" => place.id, "label" => "Approve it with your bank",
                                      "api_path" => "/api/v1/student/payments/class_places/#{place.id}" } } ], body.dig("owed", "lines")
    end
  end

  test "adding a card pays what is owed at once, and the same finish sent twice pays it once" do
    owed = owed_lesson
    with_payments do |fake|
      headers = auth(:lisa)
      get CARD, headers: headers
      assert_equal [ "You can't book another lesson until this is paid. It is taken from the card you add.", nil ],
                   body["owed"].values_at("hint", "pay_button")
      # With no card there is nothing for Pay now to try.
      post "#{CARD}/pay", headers: headers
      assert_response :conflict
      assert_equal "payment_not_taken", error.first
      assert_equal 0, CardPayment.count

      intent = start(headers)["intent_id"]
      fake.complete_setup(intent)
      finish(headers, intent)
      assert_response :ok
      assert_equal [ "Visa ending 4242", nil ], [ body.dig("card", "label"), body["owed"] ]
      assert owed.reload.paid?
      before = money

      finish(headers, intent)
      assert_response :ok
      assert_equal before, money
      assert_equal [ 8000 ], fake.captured.map(&:last)
    end
  end

  test "a new card that is declined for what is owed is still saved, and it stays owed" do
    owed = owed_lesson
    with_payments do |fake|
      headers = auth(:lisa)
      intent = start(headers)["intent_id"]
      fake.complete_setup(intent)
      fake.decline_with = "issuer_declined"
      finish(headers, intent)
      assert_response :ok
      assert_equal [ "Visa ending 4242", "Pay S$80 now" ], [ body.dig("card", "label"), body.dig("owed", "pay_button") ]
      assert_nil owed.reload.paid_at
    end
  end

  test "a card and what is owed are each login's own: a stranger, the coach and the other parent see and pay nothing of Lisa's" do
    give_card(lisa)
    owed = owed_lesson
    with_payments do |fake|
      [ auth(:alex), auth(:daniel), tom_headers ].each do |headers|
        get CARD, headers: headers
        assert_response :ok
        assert_equal [ true, nil, nil ], body.values_at("payments_on", "card", "owed")

        post "#{CARD}/pay", headers: headers
        assert_response :ok
        assert_equal [ nil, nil ], body.values_at("notice", "approve")
      end
      assert_nil owed.reload.paid_at
      assert_empty fake.captured

      # Tom's own card is his: Lisa's stays hers, and what Lisa owes isn't taken from his.
      intent = start(tom_headers)["intent_id"]
      fake.complete_setup(intent, last4: "7777")
      finish(tom_headers, intent)
      assert_response :ok
      assert_equal [ "Visa ending 7777", nil ], [ body.dig("card", "label"), body["owed"] ]
      assert_equal [ "4242" ], lisa.payment_cards.active.pluck(:last4)
      assert_nil owed.reload.paid_at
      assert_empty fake.captured
    end
  end

  # Request limits count in the cache, and tests run with none: this gives the block a real one.
  test "starting, finishing and paying share the website's 10 a minute for each login" do
    with_payments do
      lisas = auth(:lisa)
      alexs = auth(:alex)
      store = ActiveSupport::Cache::MemoryStore.new
      ActionController::Base.cache_store.stub(:increment, ->(*args, **options) { store.increment(*args, **options) }) do
        9.times { post "#{CARD}/setup", headers: lisas }
        post "#{CARD}/pay", headers: lisas
        assert_response :ok
        post "#{CARD}/setup", headers: lisas
        assert_response :too_many_requests
        assert_equal [ "slow_down", "That's a lot at once. Wait a minute, then try again." ], error

        # The screen itself, and another login, aren't held up by it.
        get CARD, headers: lisas
        assert_response :ok
        post "#{CARD}/setup", headers: alexs
        assert_response :ok
      end
    end
  end

  test "a card whose answer was lost: the screen shows it when opened, and it pays nothing by itself" do
    owed_lesson
    with_payments do |fake|
      headers = auth(:lisa)
      fake.complete_setup(start(headers)["intent_id"])
      get CARD, headers: headers
      assert_equal [ "Visa ending 4242", "Pay S$80 now" ], [ body.dig("card", "label"), body.dig("owed", "pay_button") ]
      assert_equal 0, CardPayment.count
      assert_empty fake.held
    end
  end

  test "a card whose answer was lost: Add a card finds it, with the screen in place of a session" do
    with_payments do |fake|
      headers = auth(:lisa)
      fake.complete_setup(start(headers)["intent_id"])
      post "#{CARD}/setup", headers: headers
      assert_response :ok
      assert_nil body.fetch("session")
      assert_equal "Visa ending 4242", body.dig("screen", "card", "label")
      assert_equal 1, lisa.payment_cards.count
    end
  end
end
