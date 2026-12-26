require "test_helper"

# "Approve your payment" in the app (piece A5, server part): hicoach.app/account/pay/<lesson> and
# /account/pay/class/<place> as JSON, through Payments::Approval and Payments::ClassApproval. Sat 12 Dec 2026,
# 8:45 am. Lisa Moh pays for her daughter Chloe's lesson with Daniel on Tue 15 Dec, S$80 by card; Tom Lee is
# Chloe's father; Alex is from another family. Payments::Fake stands in for Airwallex.
class StudentPaymentsApiTest < ActionDispatch::IntegrationTest
  setup { travel_to t("2026-12-12 08:45") }

  def lisa = users(:lisa)
  def daniel = coach_profiles(:daniel)
  def body = response.parsed_body
  def error = body["error"].values_at("code", "message")
  def path(lesson) = "/api/v1/student/payments/lessons/#{lesson.id}"
  def place_path(place) = "/api/v1/student/payments/class_places/#{place.id}"

  def auth(name)
    users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    super
  end

  def tom_headers
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse")
    ParentLinks.accept(ParentLinks.create(lisa, learners(:chloe), now: Time.current), tom, now: Time.current)
    post "/api/v1/sessions", params: { email: tom.email, password: "correct-horse" }, as: :json
    bearer(response.parsed_body.fetch("token"))
  end

  # Chloe's lesson on Tue 15 Dec, which Lisa pays for: within 6 days, so its S$80 is due to be held.
  def chloes_lesson(**attributes)
    create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"), **attributes)
  end

  # Starts Airwallex's screen for the payment and returns the session the app is given.
  def start(at, headers)
    post "#{at}/setup", headers: headers
    assert_response :ok
    body.fetch("session")
  end

  def finish(at, headers, intent_id)
    post at, params: { intent_id: intent_id }, headers: headers, as: :json
  end

  # Everything approving can change: payments, what is owed, earnings and the lesson.
  def money
    [ CardPayment.order(:id).pluck(:lesson_id, :group_class_place_id, :status, :amount_cents), UnpaidCharge.order(:id).pluck(:id, :paid_at),
      CoachEarning.order(:id).pluck(:lesson_id, :amount_cents), Lesson.order(:id).pluck(:id, :status) ]
  end

  test "signed out is 401, and while payments are off there is nothing to approve" do
    give_card(lisa)
    lesson = chloes_lesson
    get path(lesson)
    assert_response :unauthorized

    headers = auth(:lisa)
    get path(lesson), headers: headers
    assert_response :not_found
    post "#{path(lesson)}/setup", headers: headers
    assert_response :not_found
    finish(path(lesson), headers, "int_1")
    assert_response :not_found
    assert_equal 0, CardPayment.count
  end

  test "Home lists what the bank wants to approve, a lesson and a class place, to its payer only and with payments on" do
    give_card(lisa)
    lesson = chloes_lesson
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    group_class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(
      starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang", capacity: 4, min_students: 2, title: "Drills",
      rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 }, { students: 4, hourly_rate_cents: 5000 } ]
    ), now: Time.current).call
    place = group_class.places.create!(learner: learners(:chloe), payer: lisa, status: "confirmed")
    home = lambda do |headers|
      get "/api/v1/student/home", headers: headers
      body.fetch("to_approve")
    end
    with_payments do |fake|
      fake.needs_action = true
      CardHoldsJob.perform_now
      ClassPaymentsJob.perform_now

      waiting = home.call(auth(:lisa))
      assert_equal "2 payments to approve", waiting["title"]
      assert_equal "Your bank wants you to approve the payment for Chloe's lesson on Tue 15 Dec, 10:00 am. " \
                   "Approve it by Mon 14 Dec, 10:00 am, or the lesson is cancelled.", waiting["payments"].first["line"]
      assert_match(/payment for Chloe's class on Wed 16 Dec, 8:00 am\. Approve it by .*, or the place is given up\./, waiting["payments"].last["line"])
      assert_equal [ path(lesson), place_path(place) ], waiting["payments"].map { _1["approve"]["api_path"] }
      assert_equal [ "Approve the payment" ], waiting["payments"].map { _1["approve"]["label"] }.uniq
      get place_path(place), headers: auth(:lisa)
      assert_response :ok
      assert_nil home.call(tom_headers)
    end
    assert_nil home.call(auth(:lisa))
  end

  test "Home lists a hold lost close to the lesson, with the way to fix it, until it is held again or the lesson starts" do
    card = give_card(lisa)
    lesson = chloes_lesson
    lost = CardPayment.create!(lesson: lesson, payer: lisa, payment_card: card, amount_cents: 8000, status: "released", intent_id: "int_lost",
                               held_at: t("2026-12-12 08:00"), settled_at: t("2026-12-14 15:00"))
    record = LostHold.create!(lesson: lesson, card_payment: lost, status: "waiting")
    travel_to t("2026-12-14 15:10")
    home = lambda do |headers|
      get "/api/v1/student/home", headers: headers
      body.fetch("to_approve")
    end
    line = "We can't hold the payment for Chloe's lesson on Tue 15 Dec, 10:00 am any more. "
    with_payments do
      assert_equal({ "title" => "1 payment to fix", "payments" => [
                     { "line" => "#{line}Fix it now: until it's held, Daniel can call the lesson off.",
                       "approve" => { "label" => "Fix the payment", "api_path" => path(lesson) } } ] }, home.call(auth(:lisa)))
      assert_nil home.call(tom_headers)
      record.update!(status: "teaching")
      assert_equal "#{line}Daniel is still teaching it. Fix it now, or your card is tried again when the lesson ends.",
                   home.call(auth(:lisa))["payments"].sole["line"]

      # The bank wants to approve the new hold: still one line. Another lesson waits for the bank too.
      CardPayment.create!(lesson: lesson, payer: lisa, payment_card: card, amount_cents: 8000, status: "needs_action", intent_id: "int_again")
      assert_equal "1 payment to fix", home.call(auth(:lisa))["title"]
      other = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-17 10:00"), ends_at: t("2026-12-17 11:00"))
      CardPayment.create!(lesson: other, payer: lisa, payment_card: card, amount_cents: 8000, status: "needs_action", intent_id: "int_other")
      both = home.call(auth(:lisa))
      assert_equal [ "2 payments need you", [ "Fix the payment", "Approve the payment" ] ],
                   [ both["title"], both["payments"].map { _1["approve"]["label"] } ]
      other.card_payments.sole.update!(status: "held", held_at: Time.current)

      lesson.card_payments.find_by!(intent_id: "int_again").update!(status: "held", held_at: Time.current)
      assert_nil home.call(auth(:lisa))
      lesson.card_payments.find_by!(intent_id: "int_again").update!(status: "failed")
      travel_to t("2026-12-15 10:01")
      assert_nil home.call(auth(:lisa))
    end
  end

  test "only whoever pays has it: a stranger, the coach and the other parent get not found, and so does an id that is no lesson" do
    give_card(lisa)
    lesson = chloes_lesson
    with_payments do |fake|
      [ auth(:alex), auth(:daniel), tom_headers ].each do |headers|
        get path(lesson), headers: headers
        assert_response :not_found
        assert_equal [ "not_found", "That payment isn't one of yours." ], error.first(2)
        post "#{path(lesson)}/setup", headers: headers
        assert_response :not_found
        finish(path(lesson), headers, "int_1")
        assert_response :not_found
      end
      assert_equal 0, CardPayment.count
      assert_empty fake.held

      headers = auth(:lisa)
      get path(lesson), headers: headers
      assert_response :ok
      get "/api/v1/student/payments/lessons/not-a-lesson", headers: headers
      assert_response :not_found
      get place_path(lesson), headers: headers
      assert_response :not_found
      get "/api/v1/student/payments/months/#{lesson.id}", headers: headers
      assert_response :not_found
    end
  end

  test "a hold waiting for the bank: Lisa's screen, Airwallex's screen is given what it needs, and approving holds the money" do
    give_card(lisa)
    lesson = chloes_lesson
    with_payments do |fake|
      fake.needs_action = true
      Payments::PlaceHold.new(lesson, now: Time.current).call
      waiting = lesson.card_payments.sole
      assert_equal "needs_action", waiting.status

      headers = auth(:lisa)
      # The lesson's page in the app has the button under its alert, with this screen.
      get "/api/v1/student/lessons/#{lesson.id}", headers: headers
      assert_equal({ "label" => "Approve the payment", "api_path" => path(lesson) }, body["approve"])
      assert_equal 1, body["alerts"].size

      get path(lesson), headers: headers
      assert_response :ok
      assert_matches_example "student_payment.json", body
      assert_equal({ "kind" => "lesson", "id" => lesson.id, "title" => "Approve your payment",
                     "coach" => { "name" => "Daniel Reyes", "photo_url" => daniel.photo_link }, "about" => "Tennis lesson",
                     "deadline_line" => "Approve it by Mon 14 Dec, 10:00 am, or the lesson is cancelled.",
                     "rows" => [ { "label" => "When", "value" => "Tue 15 Dec, 10:00 am" }, { "label" => "For", "value" => "Chloe" },
                                 { "label" => "Amount", "value" => "S$80" } ],
                     "nothing_line" => nil,
                     "money_line" => "Your bank wants you to approve this payment. Once you have, S$80 is held on your card, not taken. " \
                                     "It is charged when the lesson ends.",
                     "button" => "Approve with your bank", "shown_cents" => 8000, "opening_label" => "Opening the payment form",
                     "failed_line" => "The payment wasn't approved. Try again, or use a different card.",
                     "facts_line" => "Your card details go straight to Airwallex, the payment company HiCoach uses. HiCoach never sees " \
                                     "your card number. Only cards issued in Singapore are taken. This test site only takes test cards.",
                     "not_now_label" => "Not now",
                     "browser_line" => "The app can't open your bank's approval in a browser. Approve this payment on hicoach.app.",
                     "web_url" => "https://hicoach.app/account/pay/#{lesson.id}" }, body)

      session = start(path(lesson), headers)
      assert_matches_example "student_payment_setup.json", body
      assert_equal({ "kind" => "payment", "environment" => "demo", "intent_id" => session["intent_id"],
                     "client_secret" => "secret_#{session['intent_id']}", "customer_id" => lisa.reload.airwallex_customer_id,
                     "currency" => "SGD", "country_code" => "SG", "amount_cents" => 8000, "amount" => 80.0, "auto_capture" => false }, session)
      # The try made without Lisa is let go, so S$80 isn't asked for twice.
      assert_equal [ waiting.intent_id ], fake.released
      assert_equal "released", waiting.reload.status

      fake.approve(session["intent_id"])
      finish(path(lesson), headers, session["intent_id"])
      assert_response :ok
      assert_equal({ "done" => true, "notice" => "Payment for Tue 15 Dec, 10:00 am approved. S$80 is held on your card, not taken." }, body)
      held = lesson.card_payments.find_by!(intent_id: session["intent_id"])
      assert_equal [ "held", 8000, lisa ], [ held.status, held.amount_cents, held.payer ]
      assert_equal [ [ session["intent_id"], 8000 ] ], fake.held
      assert_empty fake.captured

      get "/api/v1/student/lessons/#{lesson.id}", headers: headers
      assert_equal [ [], nil ], body.values_at("alerts", "approve")

      # Nothing is left to approve: the screen says so, and nothing more can be started.
      get path(lesson), headers: headers
      assert_equal [ "There is nothing to approve for this lesson.", nil, nil, nil ],
                   body.values_at("nothing_line", "money_line", "button", "browser_line")
      post "#{path(lesson)}/setup", headers: headers
      assert_response :conflict
      assert_equal "nothing_to_approve", error.first
      assert_equal [ [ session["intent_id"], 8000 ] ], fake.held
    end
  end

  test "a booking whose hold the bank wants to approve: the lesson's page has the button for Lisa, and none for Tom" do
    card = give_card(lisa)
    lesson = create_request(learner: :chloe, payer: lisa, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
    CardPayment.create!(lesson: lesson, payer: lisa, payment_card: card, amount_cents: 8000, status: "needs_action",
                        intent_id: "int_waiting")

    get "/api/v1/student/lessons/#{lesson.id}", headers: auth(:lisa)
    assert_response :ok
    assert_equal [ "Your bank wants you to approve the payment for this lesson. Approve it now, so the lesson can go ahead " \
                   "when Daniel accepts." ], body["alerts"]
    assert_equal({ "label" => "Approve the payment", "api_path" => path(lesson) }, body["approve"])

    # Chloe's father sees her lesson, but the payment is Lisa's: the line says Lisa approves it, and no button.
    get "/api/v1/student/lessons/#{lesson.id}", headers: tom_headers
    assert_response :ok
    assert_equal [ [ "Lisa's bank wants Lisa to approve the payment for this lesson. Ask Lisa to approve it now, so the " \
                     "lesson can go ahead when Daniel accepts." ], nil ], body.values_at("alerts", "approve")
  end

  test "a confirmed lesson's hold waits for Lisa's bank, then is lost: Lisa has each button, and Tom has no line and no button" do
    card = give_card(lisa)
    lesson = chloes_lesson
    tom = tom_headers
    with_payments do
      waiting = CardPayment.create!(lesson: lesson, payer: lisa, payment_card: card, amount_cents: 8000, status: "needs_action",
                                    intent_id: "int_waiting")
      get "/api/v1/student/lessons/#{lesson.id}", headers: auth(:lisa)
      assert_equal [ [ "Your bank wants you to approve the payment for this lesson. Approve it by Mon 14 Dec, 10:00 am, or the lesson " \
                       "is cancelled." ], { "label" => "Approve the payment", "api_path" => path(lesson) } ], body.values_at("alerts", "approve")
      get "/api/v1/student/lessons/#{lesson.id}", headers: tom
      assert_response :ok
      assert_equal [ [], nil ], body.values_at("alerts", "approve")

      # The hold was lost close to the lesson (LostHold): "Fix the payment" is Lisa's alone too.
      waiting.update!(status: "released", held_at: t("2026-12-12 08:00"), settled_at: t("2026-12-14 15:00"))
      LostHold.create!(lesson: lesson, card_payment: waiting, status: "waiting")
      travel_to t("2026-12-14 15:10")
      get "/api/v1/student/lessons/#{lesson.id}", headers: auth(:lisa)
      assert_equal [ 1, { "label" => "Fix the payment", "api_path" => path(lesson) } ], [ body["alerts"].size, body["approve"] ]
      get "/api/v1/student/lessons/#{lesson.id}", headers: tom
      assert_response :ok
      assert_equal [ [], nil ], body.values_at("alerts", "approve")
    end
  end

  test "a lesson still owed for says where to pay it" do
    lesson = create_confirmed(learner: :chloe, payer: lisa, status: "completed", starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    UnpaidCharge.create!(lesson: lesson, payer: lisa, amount_cents: 8000, reason: "issuer_declined")
    with_payments { get "/api/v1/student/lessons/#{lesson.id}", headers: auth(:lisa) }
    assert_equal [ [ "This lesson isn't paid yet: your card was declined. Pay it on Your card." ],
                   { "label" => "See what's owed", "api_path" => "/api/v1/student/card" } ], body.values_at("alerts", "approve")
  end

  test "two lessons whose payments wait for the bank: approving the first goes on to the second, as hicoach.app's page does" do
    give_card(lisa)
    first = chloes_lesson
    second = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"))
    with_payments do |fake|
      fake.needs_action = true
      CardHoldsJob.perform_now
      headers = auth(:lisa)
      approve = lambda do |lesson|
        intent = start(path(lesson), headers)["intent_id"]
        fake.approve(intent)
        finish(path(lesson), headers, intent)
        assert_response :ok
        body["next"]
      end
      assert_equal({ "api_path" => path(second) }, approve.call(first))
      assert_nil approve.call(second)
      assert_equal [ 8000, 8000 ], fake.held.map(&:last)
    end
  end

  test "starting twice asks for the price once, and finishing twice holds it once" do
    give_card(lisa)
    lesson = chloes_lesson
    with_payments do |fake|
      headers = auth(:lisa)
      first = start(path(lesson), headers)["intent_id"]
      second = start(path(lesson), headers)["intent_id"]
      assert_not_equal first, second
      assert_equal [ first ], fake.released
      assert_equal [ %w[needs_action], %w[released] ],
                   [ lesson.card_payments.where(intent_id: second).pluck(:status), lesson.card_payments.where(intent_id: first).pluck(:status) ]

      fake.approve(second)
      finish(path(lesson), headers, second)
      assert_response :ok
      before = money

      finish(path(lesson), headers, second)
      assert_response :ok
      assert_equal [ true, nil ], body.values_at("done", "next")
      assert_equal before, money
      assert_equal [ [ second, 8000 ] ], fake.held
    end
  end

  test "pressed again before HiCoach heard that the bank approved: the app reads that it is held, and nothing is let go" do
    give_card(lisa)
    lesson = chloes_lesson
    with_payments do |fake|
      headers = auth(:lisa)
      intent = start(path(lesson), headers)["intent_id"]
      fake.approve(intent)
      post "#{path(lesson)}/setup", headers: headers
      assert_response :conflict
      assert_equal [ "nothing_to_approve", "Payment for Tue 15 Dec, 10:00 am approved. S$80 is held on your card, not taken." ], error
      assert_equal [ [ [ intent, 8000 ] ], [] ], [ fake.held, fake.released ]
      get path(lesson), headers: headers
      assert_nil body["button"]
    end
  end

  test "a payment the bank didn't approve, or that isn't this lesson's, records nothing" do
    give_card(lisa)
    lesson = chloes_lesson
    other = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"))
    with_payments do |fake|
      headers = auth(:lisa)
      intent = start(path(lesson), headers)["intent_id"]
      # Airwallex's screen was closed before the bank approved.
      finish(path(lesson), headers, intent)
      assert_response :conflict
      assert_equal [ "payment_not_approved", "The payment wasn't approved. Try again, or use a different card." ], error
      [ "int_nothing", "", nil ].each do |sent|
        finish(path(lesson), headers, sent)
        assert_response :conflict
        assert_equal "payment_not_approved", error.first
      end
      # This lesson's approved payment doesn't count for another lesson.
      fake.approve(intent)
      finish(path(other), headers, intent)
      assert_response :conflict
      assert_equal 0, other.card_payments.count
      assert_empty fake.captured
    end
  end

  test "approving with a card issued outside Singapore is refused, and the money is let go at once" do
    give_card(lisa)
    lesson = chloes_lesson
    with_payments do |fake|
      headers = auth(:lisa)
      intent = start(path(lesson), headers)["intent_id"]
      fake.approve(intent, issuer_country: "US")
      finish(path(lesson), headers, intent)
      assert_response :conflict
      assert_equal [ "card_not_singapore", "HiCoach only takes cards issued in Singapore. Use a card from a Singapore bank." ], error
      assert_equal [ intent ], fake.released
      assert_empty fake.held
    end
  end

  test "when Airwallex can't be reached it says to try again, and without a card it says to add one" do
    lesson = chloes_lesson
    with_payments do |fake|
      headers = auth(:lisa)
      post "#{path(lesson)}/setup", headers: headers
      assert_response :conflict
      assert_equal [ "card_needed", "Add a card first." ], error

      give_card(lisa)
      fake.down = true
      post "#{path(lesson)}/setup", headers: headers
      assert_response :service_unavailable
      assert_equal [ "card_hold_unavailable", "Your card couldn't be checked right now. Try again in a minute." ], error
      finish(path(lesson), headers, "int_1")
      assert_response :conflict
    end
  end

  test "a lesson that is still unpaid is paid by approving it, once, and the coach's earning is recorded" do
    give_card(lisa)
    lesson = chloes_lesson(status: "completed", starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    owed = UnpaidCharge.create!(lesson: lesson, payer: lisa, amount_cents: 8000, reason: "needs_approval")
    with_payments do |fake|
      headers = auth(:lisa)
      get path(lesson), headers: headers
      assert_equal [ "This lesson isn't paid for yet. Pay for it here, and your bank can approve the payment with you. " \
                     "S$80 is taken from your card.", nil ], body.values_at("money_line", "deadline_line")

      intent = start(path(lesson), headers)["intent_id"]
      fake.approve(intent)
      finish(path(lesson), headers, intent)
      assert_response :ok
      assert_equal "S$80 paid. Thank you.", body["notice"]
      assert_equal t("2026-12-12 08:45"), owed.reload.paid_at
      assert_equal [ 8000 ], fake.captured.map(&:last)
      assert_equal [ 7612 ], daniel.coach_earnings.where(lesson: lesson).pluck(:amount_cents)
      before = money

      finish(path(lesson), headers, intent)
      assert_response :ok
      assert_equal before, money
      assert_equal [ 8000 ], fake.captured.map(&:last)

      get "/api/v1/student/card", headers: headers
      assert_nil body["owed"]
    end
  end

  test "Pay now on another screen as the bank approves: this one says that it is paid, or that it may be, never that it wasn't approved" do
    give_card(lisa)
    lesson = chloes_lesson(status: "completed", starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    owed = UnpaidCharge.create!(lesson: lesson, payer: lisa, amount_cents: 8000, reason: "needs_approval")
    with_payments do |fake|
      headers = auth(:lisa)
      intent = start(path(lesson), headers)["intent_id"]
      fake.approve(intent)
      # The other press has let this payment go, and its own isn't on record yet; then it is, without an answer.
      Payments::ReleaseHold.new(CardPayment.find_by!(intent_id: intent), now: Time.current, set_aside: true).call
      finish(path(lesson), headers, intent)
      assert_equal "payment_let_go", error.first
      travel 1.minute
      finish(path(lesson), headers, intent)
      assert_equal "payment_not_approved", error.first, "no other payment came in the minute the words speak of"
      travel_to t("2026-12-12 08:45")
      other = CardPayment.create!(lesson: lesson, payer: lisa, payment_card: lisa.payment_cards.first, amount_cents: 8000, status: "starting")
      finish(path(lesson), headers, intent)
      assert_response :conflict
      assert_equal [ "payment_let_go", "That payment may or may not have gone through. Look at Your card in a minute before you try again." ], error

      # It is declined: this one wasn't used, and trying again is right.
      other.update!(status: "failed")
      finish(path(lesson), headers, intent)
      assert_equal "payment_not_approved", error.first

      assert_equal "S$80 paid. Thank you.", Student::CardPage.pay(lisa, now: Time.current).notice
      finish(path(lesson), headers, intent)
      assert_response :ok
      assert_equal "S$80 paid. Thank you.", body["notice"]
      assert_equal [ 8000 ], fake.captured.map(&:last)
      assert owed.reload.paid?
    end
  end

  # Airwallex's screen holds the money only because the app tells it to (auto_capture false). If an app
  # ever doesn't, Airwallex takes the money as the bank approves, and no hold is ever seen.
  test "an unpaid lesson whose money Airwallex's screen took, not held, is paid once and never asked for again" do
    give_card(lisa)
    lesson = chloes_lesson(status: "completed", starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    owed = UnpaidCharge.create!(lesson: lesson, payer: lisa, amount_cents: 8000, reason: "needs_approval")
    with_payments do |fake|
      headers = auth(:lisa)
      intent = start(path(lesson), headers)["intent_id"]
      fake.approve(intent)
      fake.intent_becomes(intent, "SUCCEEDED")

      finish(path(lesson), headers, intent)
      assert_response :ok
      assert_equal t("2026-12-12 08:45"), owed.reload.paid_at
      assert_equal [ [ "charged", 8000, 8000 ] ], lesson.card_payments.pluck(:status, :amount_cents, :charged_cents)
      assert_equal [ 7612 ], daniel.coach_earnings.where(lesson: lesson).pluck(:amount_cents)
      before = money

      # Sent again, and Pay now after it: nothing more is recorded, and HiCoach takes nothing itself.
      finish(path(lesson), headers, intent)
      assert_response :ok
      post "/api/v1/student/card/pay", headers: headers
      assert_response :ok
      assert_equal before, money
      assert_empty fake.captured

      get "/api/v1/student/card", headers: headers
      assert_nil body["owed"]
    end
  end

  test "an unpaid place in a class whose money Airwallex's screen took is paid once the same way" do
    give_card(lisa)
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-10T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2,
               min_students: 2, title: "Beginners' clinic", rates: [ { students: 2, hourly_rate_cents: 6000 } ] }
    group_class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: t("2026-12-08 08:45")).call
    place = group_class.places.create!(learner: learners(:chloe), payer: lisa, status: "confirmed")
    owed = UnpaidCharge.create!(group_class_place: place, payer: lisa, amount_cents: 6000, reason: "needs_approval")
    with_payments do |fake|
      headers = auth(:lisa)
      intent = start(place_path(place), headers)["intent_id"]
      fake.approve(intent)
      fake.intent_becomes(intent, "SUCCEEDED")

      finish(place_path(place), headers, intent)
      assert_response :ok
      assert owed.reload.paid?
      assert_equal [ [ "charged", 6000 ] ], place.card_payments.pluck(:status, :charged_cents)
      assert_equal 1, CoachEarning.where(group_class_place: place).count
      assert_empty fake.captured
    end
  end

  test "money Airwallex's screen took for a lesson that only needed a hold pays for the lesson, and the app says so" do
    give_card(lisa)
    lesson = chloes_lesson
    with_payments do |fake|
      headers = auth(:lisa)
      intent = start(path(lesson), headers)["intent_id"]
      fake.approve(intent)
      fake.intent_becomes(intent, "SUCCEEDED")

      finish(path(lesson), headers, intent)
      assert_response :ok
      assert_equal [ [ "held", 8000 ] ], lesson.card_payments.pluck(:status, :charged_cents)
      assert_equal 0, CoachEarning.where(lesson: lesson).count
      get "/api/v1/student/lessons/#{lesson.id}", headers: headers
      assert_includes response.body, "S$80 was already taken from your card. It pays for this lesson, and nothing more is taken."
    end
  end

  test "a place in a class that is still unpaid is approved and paid the same way, by whoever pays for it" do
    give_card(lisa)
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-10T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2,
               min_students: 2, title: "Beginners' clinic", rates: [ { students: 2, hourly_rate_cents: 6000 } ] }
    group_class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: t("2026-12-08 08:45")).call
    place = group_class.places.create!(learner: learners(:chloe), payer: lisa, status: "confirmed")
    owed = UnpaidCharge.create!(group_class_place: place, payer: lisa, amount_cents: 6000, reason: "needs_approval")
    with_payments do |fake|
      get place_path(place), headers: tom_headers
      assert_response :not_found

      headers = auth(:lisa)
      get place_path(place), headers: headers
      assert_response :ok
      assert_equal [ "class_place", place.id, "Beginners' clinic", "S$60" ],
                   body.values_at("kind", "id", "about").push(body["rows"].find { _1["label"] == "Amount" }["value"])
      assert_equal "This class isn't paid for yet. Pay for it here, and your bank can approve the payment with you. S$60 is taken from your card.",
                   body["money_line"]
      assert_equal "https://hicoach.app/account/pay/class/#{place.id}", body["web_url"]

      session = start(place_path(place), headers)
      assert_equal [ "payment", 6000, 60.0, false ], session.values_at("kind", "amount_cents", "amount", "auto_capture")
      fake.approve(session["intent_id"])
      finish(place_path(place), headers, session["intent_id"])
      assert_response :ok
      assert owed.reload.paid?
      assert_equal [ 6000 ], fake.captured.map(&:last)
    end
  end

  test "a lesson paid another way while the bank's screen was open, then taken again: it says so, not that it wasn't approved" do
    give_card(lisa)
    lesson = chloes_lesson(status: "completed", starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    owed = UnpaidCharge.create!(lesson: lesson, payer: lisa, amount_cents: 8000, reason: "needs_approval")
    with_payments do |fake|
      headers = auth(:lisa)
      intent = start(path(lesson), headers)["intent_id"]
      owed.update!(paid_at: Time.current)
      fake.intent_becomes(intent, "SUCCEEDED")

      finish(path(lesson), headers, intent)
      taken = "S$80 was taken from your card for this lesson. HiCoach is sorting it out, so there is nothing to approve here."
      assert_equal [ "money_taken", taken ], error
      get path(lesson), headers: headers
      assert_equal taken, body["nothing_line"]
    end
  end

  test "a class paid another way while the bank's screen was open, then taken again: the page doesn't say it was only to be held" do
    give_card(lisa)
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-10T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2,
               min_students: 2, title: "Beginners' clinic", rates: [ { students: 2, hourly_rate_cents: 6000 } ] }
    group_class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: t("2026-12-08 08:45")).call
    place = group_class.places.create!(learner: learners(:chloe), payer: lisa, status: "confirmed")
    owed = UnpaidCharge.create!(group_class_place: place, payer: lisa, amount_cents: 6000, reason: "needs_approval")
    with_payments do |fake|
      headers = auth(:lisa)
      intent = start(place_path(place), headers)["intent_id"]
      owed.update!(paid_at: Time.current)
      fake.intent_becomes(intent, "SUCCEEDED")

      finish(place_path(place), headers, intent)
      assert_equal [ "money_taken", "S$60 was taken from your card for this class. HiCoach is sorting it out, so there is nothing to approve here." ], error

      # Still owed: asked for once staff have settled the money taken, not before.
      owed.update!(paid_at: nil)
      get place_path(place), headers: headers
      assert_nil body["money_line"]
      LeftOverPayment.sole.update!(settled_at: Time.current)
      get place_path(place), headers: headers
      assert_equal [ nil, "S$60 is taken from your card." ], [ body["nothing_line"], body["money_line"].to_s[/S\$60 is taken.*/] ]
    end
  end

  # The money can't count as the place's payment yet (spec, "Money taken early", M127). Until staff have settled it, whoever
  # paid is told so, and isn't asked again for a payment that can't be started.
  test "a place in a class given up while the bank's screen was open, whose money was then taken: every page says so, and none asks to approve again" do
    travel_to t("2026-12-08 08:45")
    give_card(lisa)
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-12T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2,
               min_students: 1, title: "Beginners' clinic", rates: [ { students: 1, hourly_rate_cents: 7000 }, { students: 2, hourly_rate_cents: 6000 } ] }
    group_class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: Time.current).call
    place = group_class.places.create!(learner: learners(:chloe), payer: lisa, status: "confirmed")
    taken = "S$70 was taken from your card for this class. It was only meant to be held. HiCoach is sorting it out, so there is nothing to approve here."
    with_payments do |fake|
      headers = auth(:lisa)
      session = start(place_path(place), headers)
      get "/api/v1/student/home", headers: headers
      assert_includes response.body, place_path(place)
      place.update!(status: "cancelled", cancelled_at: Time.current)
      fake.intent_becomes(session["intent_id"], "SUCCEEDED")

      finish(place_path(place), headers, session["intent_id"])
      assert_equal [ 409, [ "money_taken", taken ] ], [ response.status, error ]
      get place_path(place), headers: headers
      assert_equal [ taken, nil, nil, nil ], body.values_at("nothing_line", "money_line", "button", "deadline_line")
      post "#{place_path(place)}/setup", headers: headers
      assert_equal [ 409, [ "money_taken", taken ] ], [ response.status, error ]
      get "/api/v1/student/home", headers: headers
      assert_not_includes response.body, place_path(place)

      # Taken again, it is paid for anew: her card is held.
      place.update!(status: "confirmed", cancelled_reason: nil, cancelled_at: nil)
      ClassPaymentsJob.perform_now
      assert_empty Notification.where(user: lisa, kind: "class_needs_approval")
      travel_to Payments::ClassHold.deadline(group_class) + 1.minute
      ClassPaymentsJob.perform_now
      assert_equal [ "confirmed", 1 ], [ place.reload.status, fake.held.size ]
      get place_path(place), headers: headers
      assert_equal "There is nothing to approve for this class.", body["nothing_line"]
      # The first S$70 goes back by itself (Payments::PlaceMoneyBack).
      assert_equal [ [ 7000 ], 0 ], [ CardRefund.pluck(:amount_cents), LeftOverPayment.open.count ]
    end
  end

  # Request limits count in the cache, and tests run with none: this gives the block a real one.
  test "starting and finishing share the website's 10 a minute for each login" do
    give_card(lisa)
    lesson = chloes_lesson
    with_payments do
      headers = auth(:lisa)
      store = ActiveSupport::Cache::MemoryStore.new
      ActionController::Base.cache_store.stub(:increment, ->(*args, **options) { store.increment(*args, **options) }) do
        10.times { post "#{path(lesson)}/setup", headers: headers }
        assert_response :ok
        post "#{path(lesson)}/setup", headers: headers
        assert_response :too_many_requests
        assert_equal [ "slow_down", "That's a lot at once. Wait a minute, then try again." ], error
        get path(lesson), headers: headers
        assert_response :ok
      end
    end
  end
end
