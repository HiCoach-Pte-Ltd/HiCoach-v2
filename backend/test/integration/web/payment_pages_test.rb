require "test_helper"

# "Approve your payment", hicoach.app/account/pay/LESSON (spec, "Approving a payment with the bank"):
# the student pays for a lesson while they are there, so their bank can approve it with them.
class WebPaymentPagesTest < ActionDispatch::IntegrationTest
  # Sarah Koh has no lessons of her own in the fixtures, so only the lesson made here is touched.
  def sarah = users(:sarah_koh)
  def daniel = coach_profiles(:daniel)
  def at(time, &) = travel_to(t(time), &)
  def at_sample_time(&) = at("2026-12-12 08:45", &)

  def sign_in_sarah
    sarah.update!(password: "correct-horse")
    post "/auth/password", params: { email: sarah.email, password: "correct-horse", return_to: "/home" }
  end

  # Sarah's own lesson on Tue 15 Dec: S$80 by card.
  def sarahs_lesson(**attributes)
    create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"), **attributes)
  end

  def pay_path(lesson) = "/account/pay/#{lesson.id}"

  # Starts the form for the lesson and returns Airwallex's id for the new payment.
  def start(lesson)
    post "#{pay_path(lesson)}/setup", as: :json
    assert_response :ok
    response.parsed_body.fetch("intent_id")
  end

  test "the email's link opened after the lesson was cancelled says that it is, not only that nothing waits" do
    lesson = sarahs_lesson
    give_card(sarah)
    with_payments do
      at_sample_time do
        sign_in_sarah
        lesson.update_columns(status: "cancelled")
        get pay_path(lesson)
        assert_select "main p", "This lesson is cancelled. There is nothing to approve for this lesson."

        place = make_place(sarah)
        get "/account/pay/class/#{place.id}"
        assert_select "main p", "Sarah has no place in this class any more. There is nothing to approve for this class."
      end
    end
  end

  # A place that was given up, in a class of Daniel's.
  def make_place(user)
    group_class = GroupClass.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), capacity: 4, min_students: 1,
                                     starts_at: t("2026-12-16 08:00"), ends_at: t("2026-12-16 09:00"), location_name: "Kallang Tennis Centre",
                                     title: "Beginners' clinic", cancellation_window_hours: 24, rates: { "1" => 6000 })
    group_class.places.create!(learner: Learner.find_by!(user: user), payer: user, status: "cancelled")
  end

  test "there is no page while payments are off, signed out it asks to sign in, and someone else's lesson isn't there" do
    lesson = sarahs_lesson
    get pay_path(lesson)
    assert_response :not_found
    post "#{pay_path(lesson)}/setup", as: :json
    assert_response :not_found

    give_card(sarah)
    with_payments do
      at_sample_time do
        get pay_path(lesson)
        assert_response :ok
        assert_includes response.body, "Sign in to see this payment"
        assert_not_includes response.body, "Daniel Reyes"
        assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]
        post "#{pay_path(lesson)}/setup", as: :json
        assert_response :forbidden
        post pay_path(lesson), params: { intent_id: "int_1" }, as: :json
        assert_response :forbidden

        sign_in_sarah
        chloes = create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-15 12:00"), ends_at: t("2026-12-15 13:00"))
        get pay_path(chloes)
        assert_response :not_found
        post "#{pay_path(chloes)}/setup", as: :json
        assert_response :not_found
        get "/account/pay/not-a-lesson"
        assert_response :not_found
      end
    end
  end

  test "pressed again before HiCoach heard that the bank approved: no new form, and the next page says S$80 is held" do
    give_card(sarah)
    lesson = sarahs_lesson
    with_payments do |fake|
      at_sample_time do
        sign_in_sarah
        intent = start(lesson)
        fake.approve(intent)
        post "#{pay_path(lesson)}/setup", as: :json
        assert_response :ok
        assert_equal({ "saved" => true }, response.parsed_body)
        assert_equal [ [ [ intent, 8000 ] ], [] ], [ fake.held, fake.released ]
        get "/home/lessons/#{lesson.id}"
        assert_includes response.body, "Payment for Tue 15 Dec, 10:00 am approved. S$80 is held on your card, not taken."
      end
    end
  end

  test "a hold waiting for the bank: Sarah is told once, approves it, and the lesson has its hold" do
    give_card(sarah)
    lesson = sarahs_lesson
    with_payments do |fake|
      fake.needs_action = true
      at_sample_time { 2.times { CardHoldsJob.perform_now } }
      waiting = lesson.card_payments.sole
      assert_equal "needs_action", waiting.status
      note = Notification.where(user: sarah, kind: "lesson_needs_approval").sole
      assert_equal [ lesson, 8000, "2026-12-14T10:00:00+08:00" ], [ note.lesson, *note.data.values_at("amount_cents", "approve_by") ]

      at_sample_time do
        sign_in_sarah
        get "/home/lessons/#{lesson.id}"
        assert_includes response.body, "Your bank wants you to approve the payment for this lesson."
        assert_includes response.body, "Mon 14 Dec, 10:00 am"
        assert_includes response.body, "#{pay_path(lesson)}?return_to="

        get pay_path(lesson)
        assert_response :ok
        assert_select "noscript", text: "To approve this payment, turn on JavaScript in your browser."
        assert_select "#pay-start[hidden]", 1
        [ "Approve your payment", "Daniel Reyes", "Tue 15 Dec, 10:00 am", "S$80", "held on your card, not taken",
          "Approve it by", "Approve with your bank", "Only cards issued in Singapore are taken.",
          "This test site only takes test", %(data-busy="Opening the payment form") ].each do |text|
          assert_includes response.body, text
        end

        post "#{pay_path(lesson)}/setup", as: :json
        assert_response :ok
        setup = response.parsed_body
        assert_equal %w[client_secret currency customer_id env intent_id], setup.keys.sort
        assert_equal [ "SGD", sarah.reload.airwallex_customer_id ], setup.values_at("currency", "customer_id")
        # The try made without Sarah is let go, so S$80 isn't asked for twice.
        assert_equal [ waiting.intent_id ], fake.released
        assert_equal "released", waiting.reload.status

        fake.approve(setup["intent_id"])
        post pay_path(lesson), params: { intent_id: setup["intent_id"] }, as: :json
        assert_response :ok
        assert_equal true, response.parsed_body["done"]
        held = lesson.card_payments.find_by!(intent_id: setup["intent_id"])
        assert_equal [ "held", 8000, sarah ], [ held.status, held.amount_cents, held.payer ]
        # "Check again", when that answer never reached the page: the same payment, held once.
        assert_no_difference -> { lesson.card_payments.count } do
          post pay_path(lesson), params: { intent_id: setup["intent_id"] }, as: :json
        end
        assert_response :ok

        get "/home/lessons/#{lesson.id}"
        assert_not_includes response.body, "Your bank wants you to approve"
        get pay_path(lesson)
        assert_includes response.body, "There is nothing to approve for this lesson."
        assert_select "a.web-button[href='/home']", "Your lessons"
        post "#{pay_path(lesson)}/setup", as: :json
        assert_response :unprocessable_entity
      end

      at("2026-12-12 08:50") { CardHoldsJob.perform_now }
      assert_equal "confirmed", lesson.reload.status
      assert_equal %w[held released], lesson.card_payments.pluck(:status).sort
    end
  end

  test "a child's lesson cancelled while the bank's form is open is named as the child's" do
    lisa = users(:lisa)
    lisa.update!(password: "correct-horse")
    give_card(lisa)
    lesson = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-15 12:00"), ends_at: t("2026-12-15 13:00"))
    with_payments do |fake|
      at_sample_time do
        post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: "/home" }
        intent_id = start(lesson)
        Lessons::CancelByCoach.new(daniel, lesson, reason: "other", scope: "this_lesson", now: Time.current, note: "Unwell").call
        fake.approve(intent_id)
        post pay_path(lesson), params: { intent_id: intent_id }, as: :json
        get "/home/lessons/#{lesson.id}"
        assert_includes CGI.unescapeHTML(response.body), "Chloe's lesson on Tue 15 Dec, 12:00 pm isn't going ahead, so the S$80 your bank approved isn't taken."
      end
    end
  end

  test "cancelled by the coach while the bank's form is open: the page says the money is let go, not that it is held" do
    give_card(sarah)
    lesson = sarahs_lesson
    with_payments do |fake|
      at_sample_time do
        sign_in_sarah
        intent_id = start(lesson)
        Lessons::CancelByCoach.new(daniel, lesson, reason: "other", scope: "this_lesson", now: Time.current, note: "Unwell").call
        fake.approve(intent_id)
        post pay_path(lesson), params: { intent_id: intent_id }, as: :json
        assert_response :ok
        get "/home/lessons/#{lesson.id}"
        assert_includes CGI.unescapeHTML(response.body), "Your lesson on Tue 15 Dec, 10:00 am isn't going ahead, so the S$80 your bank approved isn't taken. " \
                                                         "The hold on your card is let go within a few minutes."
        assert_not_includes response.body, "S$80 is held on your card"

        CardHoldsJob.perform_now
        assert_includes fake.released, intent_id
        assert_empty fake.captured
      end
    end
  end

  test "moved to exactly 6 days ahead while the bank's form is open: the money stays held, and the page says so" do
    give_card(sarah)
    lesson = sarahs_lesson
    with_payments do |fake|
      at_sample_time do
        sign_in_sarah
        intent_id = start(lesson)
        lesson.reload.move_to!(Time.current + 6.days, Time.current + 6.days + 1.hour)
        fake.approve(intent_id)
        post pay_path(lesson), params: { intent_id: intent_id }, as: :json
        assert_response :ok
        get "/home/lessons/#{lesson.id}"
        assert_includes CGI.unescapeHTML(response.body), "Payment for Fri 18 Dec, 8:45 am approved. S$80 is held on your card, not taken."

        CardHoldsJob.perform_now
        assert_not_includes fake.released, intent_id
      end
    end
  end

  test "moved more than 6 days ahead while the bank's form is open: the page says the money is let go and held again later" do
    give_card(sarah)
    lesson = sarahs_lesson
    with_payments do |fake|
      at_sample_time do
        sign_in_sarah
        intent_id = start(lesson)
        lesson.reload.move_to!(t("2026-12-22 10:00"), t("2026-12-22 11:00"))
        fake.approve(intent_id)
        post pay_path(lesson), params: { intent_id: intent_id }, as: :json
        assert_response :ok
        get "/home/lessons/#{lesson.id}"
        assert_includes CGI.unescapeHTML(response.body), "Your lesson moved to Tue 22 Dec, 10:00 am, so the S$80 your bank approved isn't taken now. " \
                                                         "The hold on your card is let go within a few minutes, and the payment is held again on Wed 16 Dec."

        CardHoldsJob.perform_now
        assert_includes fake.released, intent_id
        assert_empty fake.captured
      end
    end
  end

  test "with Apple Pay on, the approval offers it too, and still only holds the amount" do
    give_card(sarah)
    lesson = sarahs_lesson
    ENV["AIRWALLEX_APPLE_PAY"] = "1"
    with_payments do |fake|
      fake.needs_action = true
      at_sample_time do
        CardHoldsJob.perform_now
        sign_in_sarah
        get pay_path(lesson)
      end
    end
    assert_includes response.body, 'methods: ["applepay", "card"]'
    assert_includes response.body, '"totalPriceType":"final","buttonType":"pay"}, autoCapture: false'
  ensure
    ENV.delete("AIRWALLEX_APPLE_PAY")
  end

  test "with Google Pay on, the approval offers it too, and still only holds the amount" do
    give_card(sarah)
    lesson = sarahs_lesson
    ENV["AIRWALLEX_GOOGLE_PAY"] = "1"
    with_payments do |fake|
      fake.needs_action = true
      at_sample_time do
        CardHoldsJob.perform_now
        sign_in_sarah
        get pay_path(lesson)
      end
    end
    assert_includes response.body, 'methods: ["googlepay", "card"]'
    assert_includes response.body, '"totalPriceStatus":"FINAL","buttonType":"pay"}, autoCapture: false'
  ensure
    ENV.delete("AIRWALLEX_GOOGLE_PAY")
  end

  # Airwallex's form lets a student type any card. Only one issued in Singapore is taken.
  test "approving with a card issued outside Singapore is refused, and the money is let go at once" do
    give_card(sarah)
    lesson = sarahs_lesson
    with_payments do |fake|
      at_sample_time do
        sign_in_sarah
        intent = start(lesson)
        fake.approve(intent, issuer_country: "US")
        post pay_path(lesson), params: { intent_id: intent }, as: :json
        assert_response :unprocessable_entity
        assert_equal "HiCoach only takes cards issued in Singapore. Use a card from a Singapore bank.", response.parsed_body["error"]
        refused = lesson.card_payments.sole
        assert_equal [ "failed", "card_not_singapore" ], [ refused.status, refused.failure_code ]
        assert_equal [ intent ], fake.released
        assert_empty fake.held

        # They can try again with a Singapore card.
        again = start(lesson)
        fake.approve(again)
        post pay_path(lesson), params: { intent_id: again }, as: :json
        assert_response :ok
        assert_equal %w[failed held], lesson.card_payments.pluck(:status).sort
      end
    end
  end

  test "a hold approved on the saved card stands when Airwallex doesn't say where the card is from" do
    give_card(sarah)
    lesson = sarahs_lesson
    with_payments do |fake|
      at_sample_time do
        sign_in_sarah
        intent = start(lesson)
        # A card typed into the form, of unknown country: not the saved card, so not taken.
        fake.approve(intent, issuer_country: nil)
        post pay_path(lesson), params: { intent_id: intent }, as: :json
        assert_response :unprocessable_entity
        assert_equal "card_not_singapore", lesson.card_payments.sole.failure_code
      end

      # The hold HiCoach asked the saved card for, which the bank then approved.
      fake.needs_action = true
      waiting = at("2026-12-12 08:50") { Payments::PlaceHold.new(lesson, now: Time.current).call }
      assert_equal "needs_action", waiting.status
      fake.intent_becomes(waiting.intent_id, "REQUIRES_CAPTURE")
      at("2026-12-12 08:51") { Payments::Sync.new(waiting, now: Time.current).call }
      assert_equal "held", waiting.reload.status
    end
  end

  test "nothing is believed until Airwallex says the amount is held" do
    give_card(sarah)
    lesson = sarahs_lesson
    with_payments do |fake|
      at_sample_time do
        sign_in_sarah
        intent = start(lesson)
        post pay_path(lesson), params: { intent_id: intent }, as: :json
        assert_response :unprocessable_entity
        assert_equal Copy.refusal("payment_not_approved"), response.parsed_body["error"]
        post pay_path(lesson), params: { intent_id: "int_someone_elses" }, as: :json
        assert_response :unprocessable_entity
        assert_equal "needs_action", lesson.card_payments.sole.status

        fake.down = true
        post pay_path(lesson), params: { intent_id: intent }, as: :json
        assert_response :service_unavailable
        post "#{pay_path(lesson)}/setup", as: :json
        assert_response :service_unavailable
      end
      assert_empty fake.held
    end
  end

  test "without a saved card the page can't start, and says to add one" do
    lesson = sarahs_lesson
    sarah.update!(airwallex_customer_id: "cus_sarah")
    with_payments do
      at_sample_time do
        sign_in_sarah
        post "#{pay_path(lesson)}/setup", as: :json
        assert_response :unprocessable_entity
        assert_equal Copy.refusal("card_needed"), response.parsed_body["error"]
      end
    end
    assert_equal 0, CardPayment.count
  end

  test "a lesson that is still unpaid is paid by approving it, and the coach's earning is recorded" do
    give_card(sarah)
    lesson = sarahs_lesson(status: "completed", starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    owed = UnpaidCharge.create!(lesson: lesson, payer: sarah, amount_cents: 8000, reason: "needs_approval")
    with_payments do |fake|
      at_sample_time do
        sign_in_sarah
        get "/account/card"
        assert_includes response.body, "your bank wanted you to approve the payment"
        assert_includes response.body, "Approve it with your bank"
        assert_includes response.body, "#{pay_path(lesson)}?return_to="

        # Pay now, and the bank wants to approve it again: on to the approval page.
        fake.needs_action = true
        post "/account/card/pay"
        assert_redirected_to "#{pay_path(lesson)}?return_to=%2Faccount%2Fcard"
        follow_redirect!
        assert_includes response.body, "This lesson isn&#39;t paid for yet."
        assert_includes response.body, "is taken from your card."
        start(lesson)
      end

      # The holds check leaves a payment the student is in the middle of approving.
      at("2026-12-12 08:50") { CardHoldsJob.perform_now }
      assert_equal "needs_action", lesson.card_payments.open.sole.status

      at("2026-12-12 08:51") do
        intent = lesson.card_payments.open.sole.intent_id
        fake.approve(intent)
        post pay_path(lesson), params: { intent_id: intent }, as: :json
        assert_response :ok
      end
      at("2026-12-12 08:52") do
        get "/account/card"
        assert_select ".web-notice[role=status]", "S$80 paid. Thank you."
      end
      assert_equal t("2026-12-12 08:51"), owed.reload.paid_at
      assert_equal [ 8000 ], fake.captured.map(&:last)
      assert_equal 7612, daniel.coach_earnings.find_by!(lesson: lesson).amount_cents
      assert_equal "charged", lesson.card_payments.find_by!(status: "charged").status
    end
  end

  test "Airwallex still out of reach 12 hours before: the lesson says nothing is wrong with the card, with nothing to fix" do
    lesson = sarahs_lesson
    payment = CardPayment.create!(lesson: lesson, payer: sarah, payment_card: give_card(sarah), amount_cents: 8000, status: "starting")
    with_payments do
      at("2026-12-14 22:00") do
        Payments::AskCoach.new(lesson, payment).call
        sign_in_sarah
        get "/home/lessons/#{lesson.id}"
        assert_includes CGI.unescapeHTML(response.body), "Nothing is wrong with your card, and HiCoach keeps trying. Until it's held, Daniel can call the lesson off."
        assert_not_includes response.body, "Fix the payment"
      end
    end
  end

  test "a hold lost close to the lesson: Sarah pays with the form, and the lesson has its hold again" do
    card = give_card(sarah)
    lesson = sarahs_lesson
    lost = CardPayment.create!(lesson: lesson, payer: sarah, payment_card: card, amount_cents: 8000, status: "released",
                               held_at: t("2026-12-12 08:45"), settled_at: t("2026-12-14 15:00"))
    with_payments do |fake|
      at("2026-12-14 15:10") do
        Payments::AskCoach.new(lesson, lost).call
        sign_in_sarah
        get "/home/lessons/#{lesson.id}"
        assert_includes CGI.unescapeHTML(response.body), "Fix it now: until it's held, Daniel can call the lesson off."
        get pay_path(lesson)
        [ "Fix your payment", "S$80", "Enter card details" ].each { assert_includes response.body, _1 }
        assert_not_includes response.body, "or the lesson is"

        intent = start(lesson)
        fake.approve(intent)
        post pay_path(lesson), params: { intent_id: intent }, as: :json
        assert_response :ok
        get "/home/lessons/#{lesson.id}"
        assert_not_includes response.body, "Fix the payment"
        assert_empty LostHold.answerable
      end
    end
  end

  # Starts the form, the bank approves, and HiCoach is told; returns where the page goes next.
  def approve_on(fake, lesson)
    intent = start(lesson)
    fake.approve(intent)
    post pay_path(lesson), params: { intent_id: intent }, as: :json
    assert_response :ok
    response.parsed_body["next"]
  end

  test "two lessons asked for together: the first approval goes on to the second, and each says what is held" do
    give_card(sarah)
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    with_payments do |fake|
      fake.needs_action = true
      at_sample_time do
        sign_in_sarah
        post "/daniel-reyes/book", params: { times: %w[2026-12-16T17:00:00+08:00 2026-12-13T09:00:00+08:00] }
        first, second = Lesson.where(payer: sarah).order(:starts_at).to_a
        assert_redirected_to "#{pay_path(first)}?return_to=#{CGI.escape("/home/lessons/#{first.id}")}"

        # Home names both, each with its own way there, until they are approved.
        get "/home"
        assert_select "#home-approve", "2 payments to approve"
        first.update!(learner: learners(:chloe))
        get "/home"
        assert_select ".web-ask p", text: /\AYour bank wants you to approve the payment for Chloe's lesson on Sun 13 Dec, 9:00 am\./
        first.update!(learner: second.learner)
        get "/home"
        assert_select ".web-ask p", text: "Your bank wants you to approve the payment for your lesson on Sun 13 Dec, 9:00 am. " \
                                          "Approve it now, so the lesson can go ahead when Daniel accepts."
        assert_select ".web-ask a[href='#{pay_path(second)}?return_to=%2Fhome']", text: "Approve the payment for Wed 16 Dec, 5:00 pm"

        on = approve_on(fake, first)
        assert_equal "#{pay_path(second)}?return_to=#{CGI.escape("/home/lessons/#{second.id}")}", on
        get on
        assert_select ".web-notice[role=status]", "Payment for Sun 13 Dec, 9:00 am approved. S$80 is held on your card, not taken."

        assert_nil approve_on(fake, second), "nothing else waits, so the page goes where it was told"
        get "/home/lessons/#{second.id}"
        assert_select ".web-notice[role=status]", "Payment for Wed 16 Dec, 5:00 pm approved. S$80 is held on your card, not taken."
        get "/home"
        assert_select "#home-approve", count: 0
        assert_equal [ 8000, 8000 ], fake.held.map(&:last)
      end
    end
  end

  test "a first booking whose payment the bank approves on the way: the page after it still says it was sent, and offers the calendar" do
    give_card(sarah)
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    RecurringSeries.where(payer: sarah).destroy_all # the one she asked for in the fixtures
    with_google_calendar do
      with_payments do |fake|
        fake.needs_action = true
        at_sample_time do
          sign_in_sarah
          post "/daniel-reyes/book", params: { times: [ "2026-12-13T09:00:00+08:00" ] }
          follow_redirect!
          back = css_select("#pay-start").sole["data-return"]
          approve_on(fake, Lesson.find_by!(payer: sarah))
          get back
          assert_select "main", text: /S\$80 is held on your card, not taken/
          assert_select ".web-sent"
          assert_select "#calendar-offer", Student::CalendarPage::OFFER_TITLE
        end
      end
    end
  end

  test "Home says by when a booked lesson's payment, or a class place's, must be approved, to its payer only and with payments on" do
    give_card(sarah)
    lesson = sarahs_lesson
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    group_class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(
      starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang", capacity: 4, min_students: 2, title: "Drills",
      rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 }, { students: 4, hourly_rate_cents: 5000 } ]
    ), now: t("2026-12-12 08:45")).call
    place = group_class.places.create!(learner: learners(:sarah_koh), payer: sarah, status: "confirmed")
    with_payments do |fake|
      fake.needs_action = true
      at_sample_time do
        CardHoldsJob.perform_now
        ClassPaymentsJob.perform_now
        sign_in_sarah
        get "/home"
        assert_select "#home-approve", "2 payments to approve"
        assert_select ".web-ask p", text: "Your bank wants you to approve the payment for your lesson on Tue 15 Dec, 10:00 am. " \
                                          "Approve it by Mon 14 Dec, 10:00 am, or the lesson is cancelled."
        assert_select ".web-ask p", text: /payment for your class on Wed 16 Dec, 8:00 am\. Approve it by .*, or the place is given up\./
        assert_select ".web-ask a[href='/account/pay/class/#{place.id}?return_to=%2Fhome']"

        # Back on Home after the class's approval, it says what is held for the place: the most it can cost.
        post "/account/pay/class/#{place.id}/setup", as: :json
        intent = response.parsed_body["intent_id"]
        fake.approve(intent)
        post "/account/pay/class/#{place.id}", params: { intent_id: intent }, as: :json
        get "/home"
        assert_select "#home-approve", "1 payment to approve"
        assert_select ".web-notice[role=status]", "Payment for Wed 16 Dec, 8:00 am approved. S$60 is held on your card, not taken."
      end
    end
    at_sample_time { get "/home" }
    assert_select "#home-approve", count: 0
    with_payments do
      at_sample_time do
        post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "/home" }
        get "/home"
        assert_select "a[href*='#{lesson.id}']", count: 0
      end
    end
  end

  test "both card forms have what they say while they save, and when Airwallex's form never appears" do
    give_card(sarah)
    lesson = sarahs_lesson
    with_payments do
      at_sample_time do
        sign_in_sarah
        { "/account/card" => [ "card", "Saving your card" ], pay_path(lesson) => [ "pay", "Checking with your bank" ] }.each do |page, (id, done)|
          get page
          assert_select "##{id}-start[data-done=?]", done
          assert_select "##{id}-status[role=status]"
          assert_includes response.body, "This is taking too long to open. Check your connection, or turn off your ad blocker for this page, then try again."
          # No answer from HiCoach is said in HiCoach's words, and the finished form's check can be sent again.
          assert_select "script", text: /couldn\\'t be reached\. Check your connection, then try again/
          assert_select "script", text: /The form is finished, but HiCoach couldn\\'t be reached to check it/
          assert_select "script", text: /Check again/
        end
      end
    end
  end

  test "Airwallex's own message can arrive before the page's: the lesson's page still says it is approved" do
    give_card(sarah)
    lesson = sarahs_lesson
    with_payments do |fake|
      at_sample_time do
        sign_in_sarah
        intent = start(lesson)
        fake.approve(intent)
        Payments::Sync.new(lesson.card_payments.sole, now: Time.current).call
        post pay_path(lesson), params: { intent_id: intent }, as: :json
        get "/home/lessons/#{lesson.id}"
        assert_select ".web-notice[role=status]", "Payment for Tue 15 Dec, 10:00 am approved. S$80 is held on your card, not taken."
      end
    end
  end

  # The frame of a lesson link (the student pages' look, piece 6b).
  test "the band has the page's name, the way back, and Daniel with the lesson; the deadline is amber, then one button" do
    give_card(sarah)
    lesson = sarahs_lesson
    with_payments do |fake|
      fake.needs_action = true
      at_sample_time do
        CardHoldsJob.perform_now
        sign_in_sarah
        get pay_path(lesson), params: { return_to: "/home/lessons/#{lesson.id}" }
      end
    end
    assert_select ".web-head h1", text: "Approve your payment"
    assert_select ".web-head-back[href=?]", "/home/lessons/#{lesson.id}", text: "Back"
    assert_select ".web-head-about", text: /Daniel Reyes\s*Tennis lesson/
    assert_select ".web-detail > .web-alert[role=alert]:first-child", text: /Approve it by Mon 14 Dec, 10:00 am, or the lesson is cancelled\./
    assert_select ".web-facts .web-fact", text: /When\s*Tue 15 Dec, 10:00 am/
    assert_select ".web-facts .web-fact", text: /Amount\s*S\$80/
    assert_select ".web-box button#pay-start", text: "Approve with your bank", count: 1
    assert_select ".web-box a.web-keep", text: "Not now"
  end

  test "after the approval the page goes where the person came from, else to the lesson, or to Your card for one that is owed" do
    give_card(sarah)
    lesson = sarahs_lesson
    goes_to = lambda do |from|
      get pay_path(lesson), params: { return_to: from }.compact
      assert_select ".web-box a.web-keep[href=?]", css_select("#pay-start").sole["data-return"], text: "Not now"
      css_select("#pay-start").sole["data-return"]
    end
    with_payments do
      at_sample_time do
        sign_in_sarah
        assert_equal [ "/home", "/home/lessons/#{lesson.id}", "/home/lessons/#{lesson.id}" ], [ "/home", nil, "https://elsewhere.example/" ].map(&goes_to)
        lesson.update!(status: "completed", starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
        UnpaidCharge.create!(lesson: lesson, payer: sarah, amount_cents: 8000, reason: "needs_approval")
        assert_equal "/account/card", goes_to.call(nil)
      end
    end
  end

  test "signed out there is no way back and no coach, only the sign-in box" do
    give_card(sarah)
    lesson = sarahs_lesson
    with_payments { at_sample_time { get pay_path(lesson) } }
    assert_select ".web-head-back", count: 0
    assert_select ".web-head-person", count: 0
    assert_select ".web-sign-in-box h2", text: "Sign in"
  end
end
