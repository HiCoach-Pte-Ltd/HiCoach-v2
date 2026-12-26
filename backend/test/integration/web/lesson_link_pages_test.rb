require "test_helper"

# The student's pages in a browser: a lesson link, signing in, confirming, and the booking page.
class WebLessonLinkPagesTest < ActionDispatch::IntegrationTest
  def coach = coach_profiles(:daniel)

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: coach, payer: users(:lisa), learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    params = ActionController::Parameters.new(
      student: { learner_id: learners(:chloe).id, payer_id: users(:lisa).id },
      starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: false,
      place_chosen_by: "coach", location_name: "Condo court, East Coast", court_booker: "student", title: "Chloe's serve"
    )
    @link = LessonLinks::Create.new(coach, params, now: t("2026-12-12 08:45")).call
  end

  def path = "/l/#{@link.display_code}"
  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)

  test "the link page shows the lesson and the sign-in, and is kept private" do
    at_sample_time { get path }
    assert_response :ok
    assert_select ".web-head-about", text: /Daniel Reyes\s*Chloe's serve/
    assert_includes response.body, "S$80"
    assert_includes response.body, "Sign in to accept"
    with_payments { at_sample_time { get path } }
    assert_select ".web-ask p.web-money", text: /\ALessons are paid with a card issued in Singapore, after any credit you have with Daniel. S\$80 is held on your card when you accept./
    assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]
    assert_equal "strict-origin", response.headers["Referrer-Policy"]
  end

  test "a booked link opened from another account says so, with a way to sign in as the one that booked it" do
    @link.first_lesson.update!(status: "confirmed")
    @link.update!(claimed_by: users(:lisa), claimed_at: t("2026-12-12 08:30"))
    at_sample_time do
      users(:alex).update!(password: "correct-horse")
      post "/auth/password", params: { email: users(:alex).email, password: "correct-horse", return_to: path }
      get path
      assert_select "h1", "This lesson is booked"
      assert_not_includes response.body, "Chloe"
      assert_select ".web-detail form[action='/auth'] button", "Sign out"

      delete "/auth", params: { return_to: path }
      follow_redirect!
      assert_select "form[action='/auth/password'] input[name=return_to][value=?]", path
    end
  end

  test "the coach's photo comes with their initial to show if it can't load; with no photo the initial shows" do
    at_sample_time { get path }
    assert_select "img.web-avatar[src=?][onerror]", coach.photo_url
    assert_select "span.web-avatar-initial[hidden]", text: "D"

    coach.update!(photo_url: nil)
    at_sample_time { get path }
    assert_select "img.web-avatar", count: 0
    assert_select "span.web-avatar-initial:not([hidden])", text: "D"
  end

  test "the code reads the same in lower case and without the hyphen" do
    at_sample_time { get "/l/#{@link.code.downcase}" }
    assert_response :ok
  end

  test "a wrong code says the link isn't right" do
    at_sample_time { get "/l/AAAAA-BBBBB" }
    assert_response :not_found
    assert_includes response.body, "This link isn"
    assert_includes response.body, %(<a class="web-button" href="/home">Go to your lessons</a>)
    assert_select "a.web-button-secondary[href='/explore']", "Find a coach"
  end

  test "Lisa signs in with her password and confirms" do
    at_sample_time do
      post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: path }
      assert_redirected_to path
      get path
      assert_includes response.body, ">Accept</button>"
      assert_includes response.body, "Payment comes in a later update"

      post "#{path}/confirm"
      assert_redirected_to path
      get path
      # Nothing is emailed and no phone takes her notices: the page says how to find it without the link.
      assert_select ".web-lines-lead p", "You can find this lesson later at hicoach.app, under Lessons."
      give_phone(users(:lisa))
      get path
      assert_not_includes response.body, "later at hicoach.app"
    end
    assert_includes response.body, "Your lesson is booked"
    assert_equal "confirmed", @link.lesson.reload.status
    assert_includes users(:lisa).reload.roles, "parent"
    assert_select "a.web-button[href='/home/lessons/#{@link.lesson.id}']", { text: "See the lesson", count: 1 }
    at_sample_time { get "/home/lessons/#{@link.lesson.id}" }
    assert_response :success
    delete "/auth"
    at_sample_time { get path }
    assert_select "a[href^='/home/lessons/']", 0
  end

  test "the coach sees what their student sees, and can't confirm their own link" do
    at_sample_time do
      post "/auth/password", params: { email: users(:daniel).email, password: "correct-horse", return_to: path }
      get path
      assert_includes response.body, "Your lesson link"
      assert_includes response.body, "This is what your student sees."
      assert_includes response.body, "S$80"
      assert_not_includes response.body, ">Accept</button>"

      post "#{path}/confirm"
      assert_redirected_to path
    end
    assert_equal "waiting_for_student", @link.lesson.reload.status
    assert_nil @link.reload.claimed_by
  end

  test "with payments on, Lisa needs a card before she can confirm" do
    with_payments do
      at_sample_time do
        post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: path }
        get path
        assert_includes response.body, "Add a card to accept"
        assert_includes response.body, %(href="/account/card?return_to=#{path}")
        assert_not_includes response.body, ">Accept</button>"

        post "#{path}/confirm"
        assert_redirected_to path
        get path
      end
      assert_includes response.body, "Add a card first."
      assert_equal "waiting_for_student", @link.lesson.reload.status
    end
  end

  test "with payments on and a saved card, Lisa confirms and the price is held on her card" do
    give_card(users(:lisa))
    with_payments do |fake|
      at_sample_time do
        post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: path }
        get path
        assert_includes response.body, "Paying with Visa ending 4242"
        assert_select ".web-pay-card a[href*='/account/card']", "Change"
        assert_includes response.body, "S$80 is held on your card when you accept."
        assert_includes response.body, "It is charged when the lesson ends. This test site only takes test cards."
        assert_not_includes response.body, "Add a card to accept"

        post "#{path}/confirm"
        get path
      end
      assert_includes response.body, "Your lesson is booked"
      assert_equal "confirmed", @link.lesson.reload.status
      payment = @link.lesson.card_payments.sole
      assert_equal [ "held", 8000, users(:lisa) ], [ payment.status, payment.amount_cents, payment.payer ]
      assert_equal [ [ payment.intent_id, 8000 ] ], fake.held
    end
  end

  test "the page sends back the price it showed; when it changed, nothing is held and the page says so with the new price" do
    credit = give_credit(users(:lisa), 60)
    give_card(users(:lisa))
    with_payments do |fake|
      at_sample_time do
        post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: path }
        get path
        assert_select "#link-confirm input[type=hidden][name=shown_cents][value='0']"
        credit.update!(expires_on: Date.new(2026, 12, 11))
        post "#{path}/confirm", params: { shown_cents: "0" }
        follow_redirect!
        assert_select ".web-error", text: "What your card pays for this lesson changed. Check it and try again."
        assert_includes response.body, "S$80 is held on your card when you accept."
        assert_equal [ [], "waiting_for_student" ], [ fake.held, @link.lesson.reload.status ]

        assert_select "#link-confirm input[name=shown_cents][value='8000']"
        post "#{path}/confirm", params: { shown_cents: "8000" }
      end
      assert_equal [ [ 8000 ], "confirmed" ], [ fake.held.map(&:last), @link.lesson.reload.status ]
    end
  end

  test "the place changed since the page was opened: nothing is booked, and the page says so with the new place" do
    at_sample_time do
      post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: path }
      get path
      shown = -> { css_select("#link-confirm input[name=shown]").first["value"] }
      old = shown.call
      @link.lesson.update!(location_name: "Bishan Sports Hall")
      post "#{path}/confirm", params: { shown: old }
      follow_redirect!
      assert_select ".web-error", text: "The place or who books the court has changed, so this lesson isn't booked yet. Check it and press again."
      assert_includes response.body, "Bishan Sports Hall"
      assert_equal "waiting_for_student", @link.lesson.reload.status
      post "#{path}/confirm", params: { shown: shown.call }
      assert_equal "confirmed", @link.lesson.reload.status
    end
  end

  test "someone with a lesson that isn't paid for can't confirm until it is paid" do
    give_card(users(:lisa))
    old = create_confirmed(learner: :chloe, payer: users(:lisa), status: "completed",
                           starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    owed = UnpaidCharge.create!(lesson: old, payer: users(:lisa), amount_cents: 8000, reason: "issuer_declined")
    with_payments do |fake|
      at_sample_time do
        post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: path }
        get path
        assert_includes response.body, "You still have something to pay."
        assert_select "a.web-button", text: "See what's owed"
        assert_includes response.body, "/account/card?return_to=#{path}"

        post "#{path}/confirm"
        assert_redirected_to path
      end
      assert_equal Copy.refusal("payment_owed"), flash[:confirm_error]
      assert_equal "waiting_for_student", @link.lesson.reload.status
      assert_empty fake.held

      owed.update!(paid_at: t("2026-12-12 08:40"))
      at_sample_time { post "#{path}/confirm" }
      assert_equal "confirmed", @link.lesson.reload.status
    end
  end

  test "a declined card confirms nothing, and says so" do
    give_card(users(:lisa))
    with_payments do |fake|
      fake.decline_with = "issuer_declined"
      at_sample_time do
        post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: path }
        post "#{path}/confirm"
        assert_redirected_to path
        get path
      end
      assert_includes response.body, "Your card was declined, so the lesson isn&#39;t booked."
      assert_equal "waiting_for_student", @link.lesson.reload.status
      declined = @link.lesson.card_payments.sole
      assert_equal "failed", declined.status
      assert_empty fake.held

      # A card that works confirms it afterwards.
      fake.decline_with = nil
      at_sample_time { post "#{path}/confirm" }
      assert_equal "confirmed", @link.lesson.reload.status
      assert_equal "failed", declined.reload.status
      assert_equal "held", @link.lesson.card_payments.where.not(id: declined.id).sole.status
    end
  end

  test "a bank that wants the student's approval: they approve the payment on its page, then confirm" do
    give_card(users(:lisa))
    pay_path = "/account/pay/#{@link.lesson.id}"
    with_payments do |fake|
      fake.needs_action = true
      at_sample_time do
        post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: path }
        post "#{path}/confirm"
        # Nothing is confirmed and that try is let go; the approval page comes next.
        assert_redirected_to "#{pay_path}?return_to=#{CGI.escape(path)}"
        assert_equal "waiting_for_student", @link.lesson.reload.status
        assert_equal "released", @link.lesson.card_payments.sole.status
        assert_equal 1, fake.released.size

        follow_redirect!
        assert_includes response.body, "Your bank wants you to approve this payment."
        assert_includes response.body, "held on your card, not taken"
        assert_includes response.body, %(data-return="#{path}")

        post "#{pay_path}/setup", as: :json
        intent = response.parsed_body.fetch("intent_id")
        fake.approve(intent)
        post pay_path, params: { intent_id: intent }, as: :json
        assert_response :ok

        # Back on the link: the bank has approved, and the lesson still has to be accepted.
        get path
        assert_select ".web-notice[role=status]", /\APayment for .+ approved\. S\$\d+ is held on your card, not taken\. Nothing is booked until you accept\.\z/
        assert_select "form[action='#{path}/confirm'] button", "Accept"
        assert_equal "waiting_for_student", @link.lesson.reload.status

        post "#{path}/confirm"
        get path
      end
      assert_select ".web-notice", 0
      assert_includes response.body, "Your lesson is booked"
      assert_equal "confirmed", @link.lesson.reload.status
      assert_equal %w[held released], @link.lesson.card_payments.pluck(:status).sort
      assert_equal 1, fake.held.size
    end
  end

  test "what was typed on the link is still there once the bank has approved the payment" do
    give_card(users(:lisa))
    params = ActionController::Parameters.new(
      student: { new: true, for_child: true }, starts_at: "2026-12-16T10:00:00+08:00", duration_minutes: 60, repeats: false,
      place_chosen_by: "student", location_name: "", court_booker: "student"
    )
    @link = LessonLinks::Create.new(coach, params, now: t("2026-12-12 08:45")).call
    typed = { learner_name: "Benjamin Moh", birth_year: "2016", location_name: "Condo court, East Coast", location_detail: "Court 3" }
    with_payments do |fake|
      fake.needs_action = true
      at_sample_time do
        sign_in_lisa
        post "#{path}/confirm", params: typed
        follow_redirect!
        assert_includes response.body, "Your bank wants you to approve this payment."
        pay_path = "/account/pay/#{@link.first_lesson.id}"
        post "#{pay_path}/setup", as: :json
        intent = response.parsed_body.fetch("intent_id")
        fake.approve(intent)
        post pay_path, params: { intent_id: intent }, as: :json
        get path
      end
    end
    assert_select "form[action='#{path}/confirm'] button", "Accept"
    boxes = typed.keys.to_h { |name| [ name, css_select("#link-confirm [name=#{name}]").sole.then { _1.name == "select" ? _1.at_css("option[selected]")&.[]("value").to_s : _1["value"].to_s } ] }
    assert_equal typed, boxes
  end

  test "when Airwallex can't be reached nothing is confirmed" do
    give_card(users(:lisa))
    with_payments do |fake|
      at_sample_time do
        post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: path }
        fake.down = true
        post "#{path}/confirm"
        get path
      end
      assert_includes response.body, "Your card couldn&#39;t be checked right now."
      assert_equal "waiting_for_student", @link.lesson.reload.status
    end
  end

  test "a lesson more than 6 days away confirms with no hold yet" do
    give_card(users(:lisa))
    with_payments do |fake|
      travel_to(t("2026-12-09 08:00")) do
        post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: path }
        get path
        assert_includes response.body, "S$80 is held on your card 6 days before the lesson."
        post "#{path}/confirm"
      end
      assert_equal "confirmed", @link.lesson.reload.status
      assert_empty @link.lesson.card_payments
      assert_empty fake.held
    end
  end

  test "an expired card counts as no card" do
    give_card(users(:lisa), expiry_month: 11, expiry_year: 2026)
    with_payments do
      at_sample_time do
        post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: path }
        get path
        assert_includes response.body, "Add a card to accept"
        post "#{path}/confirm"
      end
      assert_equal "waiting_for_student", @link.lesson.reload.status
    end
  end

  # A link that leaves the place to Lisa, from a coach who charges S$30 for a place 5 km or more away.
  test "while HiCoach is closed nothing is accepted, and the page comes back with why" do
    at_sample_time do
      sign_in_lisa
      pause = Pause.create!(reason: "A fault", started_at: Time.current)
      post "#{path}/confirm"
      assert_redirected_to path
      follow_redirect!
      assert_equal Paused::LINE, css_select("[role=alert]").sole.text.strip
      assert_equal "waiting_for_student", @link.lesson.reload.status

      pause.update!(ended_at: Time.current)
      post "#{path}/confirm"
      assert_equal "confirmed", @link.lesson.reload.status

      # Pressed twice, the second time as HiCoach closed.
      Pause.create!(reason: "A fault", started_at: Time.current)
      post "#{path}/confirm"
      follow_redirect!
      assert_empty css_select("[role=alert]")
    end
  end

  def link_for_her_place
    home = Place.create!(google_place_id: "ChIJhome00", address: "1 Home Rd, Singapore")
    coach.update!(surcharge_tiers: [ { "km" => 5, "cents" => 3000 } ], trips_start_from: "1 Home Rd", trips_start_place: home)
    params = ActionController::Parameters.new(
      student: { learner_id: learners(:chloe).id, payer_id: users(:lisa).id },
      starts_at: "2026-12-17T08:00:00+08:00", duration_minutes: 60, repeats: false,
      place_chosen_by: "student", location_name: "", court_booker: "student"
    )
    @link = LessonLinks::Create.new(coach, params, now: t("2026-12-12 08:45")).call
  end

  def sign_in_lisa = post("/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: path })

  test "Lisa searches for the place, picks it, sees the price with the distance charge and confirms" do
    link_for_her_place
    with_places do |google|
      with_trips do
        at_sample_time do
          sign_in_lisa
          get path
          assert_includes response.body, "Search for a court, condo or address"
          assert_includes response.body, "Daniel adds a distance charge for a place 5 km or more away."
          assert_not_includes response.body, %(name="location_name")

          post "/account/places", params: { q: "kallang tennis", session: "typing-1" }, as: :json
          assert_response :ok
          found = response.parsed_body
          assert_equal [ [ "Kallang Tennis Centre", "52 Stadium Rd, Singapore" ] ], found["suggestions"].map { [ _1["name"], _1["address"] ] }
          assert_equal "Google Maps", found["credit"]
          assert_includes google.searches, [ "kallang tennis", "typing-1" ]

          post "#{path}/confirm", params: { location_name: "Kallang Tennis Centre" }
          follow_redirect!
          assert_includes response.body, "Pick the place from the suggestions."

          post "#{path}/place", params: { ticket: found["suggestions"][0]["ticket"], session: "typing-1", location_detail: "Court 3" }
          assert_redirected_to path
          get path
          assert_includes response.body, "Kallang Tennis Centre, 52 Stadium Rd, Singapore"
          assert_includes response.body, "S$110"
          assert_includes response.body, "a S$30 distance charge"
          assert_includes response.body, %(value="Court 3")
          assert_includes response.body, ">Change</button>"

          post "#{path}/confirm", params: { location_detail: "Court 3" }
          follow_redirect!
        end
      end
    end
    assert_includes response.body, "Your lesson is booked"
    assert_equal [ "confirmed", "Kallang Tennis Centre", "Court 3", 3000 ],
                 @link.lesson.reload.then { [ _1.status, _1.location_name, _1.location_detail, _1.surcharge_cents ] }
  end

  test "a place that can't be taken says why on the page" do
    link_for_her_place
    with_places do
      at_sample_time do
        sign_in_lisa
        post "#{path}/place", params: { ticket: "made-up", learner_name: "Lisa" }
        follow_redirect!
      end
    end
    assert_includes response.body, "Pick the place from the suggestions."
    assert_nil @link.lesson.reload.place_id
  end

  test "place search is for someone signed in, and says so when it is off or Google doesn't answer" do
    post "/account/places", params: { q: "kallang" }, as: :json
    assert_response :unauthorized
    assert_equal "places_sign_in", response.parsed_body.dig("error", "code")

    at_sample_time { sign_in_lisa }
    post "/account/places", params: { q: "kallang" }, as: :json
    assert_response :service_unavailable
    assert_equal "Place search isn't working right now. Type the place instead.", response.parsed_body.dig("error", "message")

    with_places do |google|
      post "/account/places", params: { q: "ka" }, as: :json
      assert_equal [], response.parsed_body["suggestions"], "under 3 letters asks Google nothing"
      google.down = true
      post "/account/places", params: { q: "kallang" }, as: :json
      assert_response :service_unavailable
    end
  end

  test "while place search is off, the place is typed as before" do
    link_for_her_place
    at_sample_time do
      sign_in_lisa
      get path
      assert_includes response.body, %(name="location_name")
      assert_not_includes response.body, "Search for a court, condo or address"
      post "#{path}/confirm", params: { location_name: "Bishan ActiveSG courts" }
    end
    assert_equal [ "confirmed", "Bishan ActiveSG courts", 0 ], @link.lesson.reload.then { [ _1.status, _1.location_name, _1.surcharge_cents ] }
  end

  test "a wrong password says so on the page" do
    at_sample_time do
      post "/auth/password", params: { email: users(:lisa).email, password: "wrong", return_to: path }
      follow_redirect!
    end
    assert_includes response.body, "Email or password is not right."
  end

  test "someone else signed in is told the link is for another account, and can't confirm" do
    at_sample_time do
      post "/auth/password", params: { email: users(:daniel_two).email, password: "correct-horse", return_to: path }
      get path
      assert_includes response.body, "This link is for another account"
      post "#{path}/confirm"
    end
    assert_equal "waiting_for_student", @link.lesson.reload.status
  end

  test "signed in to another account, nobody reads whose lesson it is or where; signed out and as Lisa they do" do
    @link.first_lesson.update!(surcharge_cents: 3000, surcharge_km: 5, coach_note_for_student: "Wear the knee brace")
    private_words = /Chloe|East Coast|maps|trips start|knee brace/
    at_sample_time do
      get path
      assert_match(/Chloe&#39;s serve.*Condo court, East Coast/m, response.body)

      # Lisa again, with a new account made by signing in another way: what she needs to find the right one.
      users(:alex).update!(password: "correct-horse")
      post "/auth/password", params: { email: users(:alex).email, password: "correct-horse", return_to: path }
      get path
      assert_no_match private_words, response.body
      assert_select "h1", "This link is for another account"
      [ "Daniel Reyes", "Tennis lesson", "Wed 16 Dec, 8:00 am", "S$110", "then sign in with the account it was sent to.", "Sign out", "Message Daniel" ].each do |words|
        assert_includes response.body, words
      end

      delete "/auth", params: { return_to: path }
      post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: path }
      get path
      assert_select ".web-fact", text: /For\s*Chloe/
      assert_select ".web-fact", text: /Condo court, East Coast/
      assert_includes response.body, "Wear the knee brace"
      post "#{path}/confirm"
      assert_equal "confirmed", @link.first_lesson.reload.status
    end
  end

  test "Chloe's other parent reads whose lesson it is, though the link is Lisa's to answer; once removed he doesn't" do
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse", whatsapp_number: "+6591239999")
    at_sample_time do
      ParentLinks.accept(ParentLinks.create(users(:lisa), learners(:chloe), now: Time.current), tom, now: Time.current)
      post "/auth/password", params: { email: tom.email, password: "correct-horse", return_to: path }
      get path
      assert_select "h1", "Waiting for Lisa"
      assert_select ".web-fact", text: /For\s*Chloe/
      assert_select ".web-fact", text: /Condo court, East Coast/

      ParentLinks.remove(users(:lisa), learners(:chloe), tom.id)
      get path
      assert_select "h1", "This link is for another account"
      assert_no_match(/Chloe|East Coast/, response.body)
    end
  end

  test "a new student's link, which is for whoever takes it first, shows its place to anyone signed in" do
    params = ActionController::Parameters.new(student: { new: true, for_child: true }, starts_at: "2026-12-17T08:00:00+08:00", duration_minutes: 60,
                                              repeats: false, place_chosen_by: "coach", location_name: "Kallang Tennis Centre", court_booker: "coach")
    at_sample_time do
      @link = LessonLinks::Create.new(coach, params, now: Time.current).call
      users(:alex).update!(password: "correct-horse")
      post "/auth/password", params: { email: users(:alex).email, password: "correct-horse", return_to: path }
      get path
      assert_select ".web-fact", text: /Kallang Tennis Centre/
    end
  end

  # A home's block and unit number: whoever the link was passed on to can open the page.
  test "the unit or court number shows only to who the link is for, once signed in" do
    @link.lesson.update!(location_name: "Riverside Condo", location_detail: "Blk 12 #04-05")
    at_sample_time do
      get path
      assert_includes response.body, "Riverside Condo"
      assert_not_includes response.body, "#04-05"

      post "/auth/password", params: { email: users(:daniel_two).email, password: "correct-horse", return_to: path }
      get path
      assert_includes response.body, "This link is for another account"
      assert_not_includes response.body, "#04-05"

      sign_in_lisa
      get path
      assert_includes response.body, "Blk 12 #04-05"
    end
  end

  test "a return address on another site is ignored" do
    at_sample_time { post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "//evil.example" } }
    assert_redirected_to "/home"
  end

  test "Google sign-in with a token that can't be verified is refused" do
    at_sample_time { post "/auth/google", params: { credential: "not-a-token" }, as: :json }
    assert_response :unprocessable_entity
    assert_equal "That sign-in didn't work. Try again.", response.parsed_body["error"]
  end

  test "the booking page shows the coach; an old address forwards to the new one" do
    get "/daniel-reyes"
    assert_response :ok
    assert_includes response.body, "Tennis · S$80 an hour"

    Coach::BookingPage.new(coach).change!("coach-daniel")
    get "/daniel-reyes"
    assert_redirected_to "/coach-daniel"
    assert_response :moved_permanently
    # A link checker that asks with HEAD is forwarded the same.
    head "/daniel-reyes"
    assert_redirected_to "/coach-daniel"

    get "/nobody-here"
    assert_response :not_found
  end

  test "a login HiCoach stopped from booking can't confirm a lesson link" do
    BookingStop.create!(user: users(:lisa), stopped_by: users(:lisa), reason: "Card disputes", stopped_at: t("2026-12-11 10:00"))
    at_sample_time do
      sign_in_lisa
      get path
      assert_includes response.body, "Your account can&#39;t book right now. Message HiCoach on WhatsApp at +65 9737 5966."
      assert_select %(a.web-button[href="https://wa.me/6597375966"]), text: "Message HiCoach"

      post "#{path}/confirm"
      assert_redirected_to path
    end
    assert_equal Copy.refusal("account_stopped"), flash[:confirm_error]
    at_sample_time { follow_redirect! }
    assert_equal 1, css_select("[role=alert]").size, "said once, beside Message HiCoach"
    assert_equal "waiting_for_student", @link.lesson.reload.status
  end

  test "the open link says others can still book the time, with Accept and a quieter Decline" do
    at_sample_time do
      sign_in_lisa
      get path
    end
    assert_includes response.body, "Others can still book this time until you accept."
    assert_select "#link-confirm button.web-button:not(.web-button-secondary)", text: "Accept"
    assert_select "a.web-button.web-button-secondary[href=?]", "#{path}/decline", text: "Decline"
  end

  test "the open link says when Chloe is away then, and only to who may accept it" do
    at = @link.lesson.starts_at
    GuardianLink.create!(parent: users(:lisa), learner: learners(:chloe))
    StudentHoliday.create!(learner: learners(:chloe), set_by: users(:lisa), starts_on: at.in_time_zone.to_date, ends_on: at.in_time_zone.to_date)
    away = "Chloe is away on #{at.in_time_zone.strftime('%-d %b')}."
    at_sample_time do
      get path
      assert_not_includes response.body, away
      sign_in_lisa
      get path
      assert_select "#link-ask ~ p", text: away
      assert_select "button.web-button", text: "Accept"
    end
  end

  test "a refused Accept comes back with the child's name, the birth year, the place and the court as they were typed" do
    params = ActionController::Parameters.new(
      student: { new: true, for_child: true }, starts_at: "2026-12-17T08:00:00+08:00", duration_minutes: 60, repeats: false,
      place_chosen_by: "student", location_name: "", court_booker: "student"
    )
    @link = LessonLinks::Create.new(coach, params, now: t("2026-12-12 08:45")).call
    typed = { learner_name: "Benjamin Moh", birth_year: "2016", location_name: "Condo court, East Coast", location_detail: "Court 3" }
    boxes = -> { typed.keys.to_h { |name| [ name, css_select("#link-confirm [name=#{name}]").sole.then { _1.name == "select" ? _1.at_css("option[selected]")&.[]("value").to_s : _1["value"].to_s } ] } }
    at_sample_time do
      sign_in_lisa
      [ [ :birth_year, Copy.child_birth_year("Benjamin Moh") ], [ :location_name, nil ] ].each do |missing, why|
        post "#{path}/confirm", params: typed.merge(missing => "")
        follow_redirect!
        why ? assert_select(".web-error[role=alert]", why) : assert_select(".web-error[role=alert]")
        assert_equal typed.merge(missing => ""), boxes.call
      end
      post "#{path}/confirm", params: typed
    end
    assert_equal [ "confirmed", "Benjamin Moh", "Condo court, East Coast", "Court 3" ],
                 @link.first_lesson.reload.then { [ _1.status, _1.learner.name, _1.location_name, _1.location_detail ] }
  end

  test "what follows from declining changed since the question was read: it is asked again with why, and Decline after Accept says that the link has closed" do
    at_sample_time do
      sign_in_lisa
      post "#{path}/decline", params: { shown: "8000" }
      assert_redirected_to "#{path}/decline"
      follow_redirect!
      assert_select ".web-error[role=alert]", Copy.refusal("decline_money_changed")
      assert_equal "waiting_for_student", @link.lesson.reload.status

      post "#{path}/confirm"
      post "#{path}/decline", params: { shown: "0" }
      follow_redirect!
    end
    assert_select ".web-error[role=alert]", Copy.refusal("link_closed")
    assert_select "h1", text: "Your lesson is booked"
    assert_equal "confirmed", @link.lesson.reload.status
  end

  test "Decline asks once, then the page reads as declined with Message Daniel, and Daniel is told" do
    at_sample_time do
      sign_in_lisa
      get "#{path}/decline"
      assert_response :ok
      assert_select "h1", text: "Decline this lesson?"
      assert_includes response.body, "Chloe&#39;s serve with Daniel Reyes, Wed 16 Dec, 8:00 am."
      assert_includes response.body, "You can&#39;t undo this. Nothing is charged, and Daniel is told."
      assert_select "form[action=?] button.web-button-danger", "#{path}/decline", text: "Decline"
      assert_select "a.web-keep[href=?]", path, text: "Keep it"
      assert_equal "waiting_for_student", @link.lesson.reload.status, "asking changes nothing"

      post "#{path}/decline"
      assert_redirected_to path
      get path
    end
    assert_select "h1", text: "You declined this lesson"
    assert_includes response.body, "Nothing is charged."
    assert_select "a.web-button[href=?]", "/chat/daniel-reyes", text: "Message Daniel"
    assert_select "a[href=?]", "#{path}/decline", count: 0
    assert_equal "cancelled", @link.lesson.reload.status
    assert Notification.exists?(user: users(:daniel), kind: "link_declined")
  end

  test "signed out, Decline asks them to sign in first, then comes back to the question" do
    at_sample_time do
      get path
      assert_select "a[href=?]", "#{path}/decline", text: "Decline"
      get "#{path}/decline"
      assert_response :ok
      assert_select "h1", text: "Decline this lesson?"
      assert_includes response.body, "Sign in to decline"
      assert_select "form[action=?]", "#{path}/decline", count: 0

      post "#{path}/decline"
      assert_redirected_to path
      post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "#{path}/decline" }
      assert_redirected_to "#{path}/decline"
    end
    assert_equal "waiting_for_student", @link.lesson.reload.status
  end

  test "a link that isn't open any more doesn't ask: its page says why" do
    at_sample_time do
      sign_in_lisa
      post "#{path}/decline"
      get "#{path}/decline"
      assert_redirected_to path
      # A second tap by the one who declined it: the page as the first time, with no red box.
      post "#{path}/decline"
      assert_nil flash[:confirm_error]
      # Accepting it after all is refused, with the reason.
      post "#{path}/confirm"
    end
    assert_equal Copy.refusal("link_closed"), flash[:confirm_error]
    assert_equal 1, Notification.where(kind: "link_declined").count
  end

  test "tapping Accept twice: booked once, and the second page has no red box" do
    at_sample_time do
      sign_in_lisa
      2.times { post "#{path}/confirm" }
      assert_nil flash[:confirm_error]
      get path
    end
    assert_select "h1", text: "Your lesson is booked"
    assert_equal 1, Notification.where(kind: "link_confirmed", lesson: @link.lesson).count
  end

  test "a lesson the parent cancelled doesn't say the coach did, and a stranger only learns that the link has closed" do
    at_sample_time do
      sign_in_lisa
      post "#{path}/confirm"
      post "/home/lessons/#{@link.lesson.id}/cancel", params: { scope: "this_lesson" }
      get path
      assert_select "h1", text: "This lesson is cancelled"
      assert_not_includes response.body, "Daniel cancelled this lesson"
      assert_includes response.body, "You cancelled this lesson"

      delete "/auth"
      get path
      assert_select "h1", text: "This link has closed"
    end
  end

  test "a lesson the coach cancelled still says so" do
    at_sample_time do
      sign_in_lisa
      post "#{path}/confirm"
      Lessons::CancelByCoach.new(coach, @link.lesson.reload, reason: "other", scope: "this_lesson", note: "Away", now: Time.current).call
      get path
    end
    assert_select "h1", text: "Daniel cancelled this lesson"
    assert_select "a.web-button[href='/home/lessons/#{@link.lesson.id}']", "See the lesson"
    delete "/auth"
    get path
    assert_select "h1", text: "Daniel cancelled this lesson"
    assert_select "a[href^='/home/lessons/']", 0
  end

  test "a weekly link names the week with no lesson before and after accepting, and links to pick another time" do
    create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-30 08:00"), ends_at: t("2026-12-30 09:00"))
    weekly_link
    at_sample_time do
      sign_in_lisa
      get path
      assert_includes response.body, "No lesson on Wed 30 Dec: Daniel isn&#39;t free then."

      post "#{path}/confirm"
      get path
    end
    assert_select "h1", text: "Your weekly lesson is booked"
    assert_select ".web-lines-lead p", "You can find these lessons later at hicoach.app, under Lessons."
    assert_includes response.body, "Your lessons are on Wednesdays at 8:00 am, from Wed 16 Dec."
    assert_not_includes response.body, "every Wednesdays"
    assert_includes response.body, "No lesson on Wed 30 Dec:"
    assert_select ".web-lines-lead a[href^=?]", "/home/weeks/", text: "Pick another time"

    first, second = @link.recurring_series.lessons.order(:starts_at).first(2)
    assert_select "a.web-button[href='/home/lessons/#{first.id}']", "See the lesson"
    travel_to t("2026-12-16 09:30")
    get path
    assert_select "a.web-button[href='/home/lessons/#{second.id}']", "See the lesson"
  end

  test "a weekly link whose time a weekly class of Daniel's has later says until when it runs and why, before and after accepting" do
    params = { starts_at: "2027-03-10T08:00:00+08:00", duration_minutes: 90, repeats: true, location_name: "Kallang Tennis Centre", capacity: 2,
               min_students: 2, title: "Beginners' clinic", rates: [ { students: 2, hourly_rate_cents: 6000 } ] }
    GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: t("2026-12-12 08:45")).call
    weekly_link
    why = "It stops there because Daniel's weekly class Beginners' clinic has this time from Wed 10 Mar."
    at_sample_time do
      sign_in_lisa
      get path
      assert_select ".web-facts", text: /from Wed 16 Dec to Wed 3 Mar, 12 lessons/
      assert_select "main p", text: why, count: 1

      post "#{path}/confirm"
      get path
      assert_select "h1", text: "Your weekly lesson is booked"
      assert_select "main p", text: why, count: 1
    end
  end

  test "accepting makes the account a parent's for a child's lesson, and a student's for somebody's own" do
    own = ActionController::Parameters.new(student: { new: true }, starts_at: "2026-12-17T08:00:00+08:00", duration_minutes: 60, repeats: false,
                                           place_chosen_by: "coach", location_name: "Condo court, East Coast", court_booker: "student")
    links = [ @link, LessonLinks::Create.new(coach, own, now: t("2026-12-12 08:45")).call ]
    at_sample_time do
      sign_in_lisa
      roles = links.map do |link|
        users(:lisa).update!(roles: [])
        post "/l/#{link.display_code}/confirm", params: { learner_name: "Lisa Moh" }
        assert_equal "confirmed", link.first_lesson.reload.status
        users(:lisa).reload.roles
      end
      assert_equal [ [ "parent" ], [ "student" ] ], roles
    end
  end

  test "a weekly link says nothing of a skipped week of another weekly lesson" do
    weekly_link
    at_sample_time do
      sign_in_lisa
      post "#{path}/confirm"
      # Sat 26 Dec, which Daniel's holiday took.
      assert_includes SkippedWeeks.for_user(users(:lisa), now: Time.current).map(&:series), recurring_series(:chloe_saturdays)
      get path
    end
    assert_select "h1", text: "Your weekly lesson is booked"
    assert_not_includes response.body, "No lesson on"
  end

  test "a weekly link after the weekly lesson has ended says what is still booked" do
    weekly_link
    at_sample_time do
      sign_in_lisa
      get path
      assert_not_includes response.body, "Times are Singapore time." # Said beside "When".
      post "#{path}/confirm"
      second = @link.recurring_series.lessons.order(:starts_at).second
      post "/home/lessons/#{second.id}/cancel", params: { scope: "all_later" }
      get path
      assert_select "h1", text: "This weekly lesson has ended"
      assert_includes response.body, "Still booked: Wed 16 Dec, 8:00 am."
      assert_select "p[hidden]", text: "Times are Singapore time.", count: 1
      assert_not_includes response.body, "Daniel cancelled this lesson"
      assert_select "a.web-button[href=?]", "/lessons"

      post "/home/lessons/#{@link.first_lesson.id}/cancel", params: { scope: "this_lesson" }
      get path
      assert_includes response.body, "No more of its lessons are booked."
    end
  end

  test "the taken page's button opens the booking page with times near the lost one" do
    at_sample_time do
      sign_in_lisa
      create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-16 08:00"), ends_at: t("2026-12-16 09:00"))
      # Pressed twice, as when the first page never came: no red box over the sentence.
      2.times { post "#{path}/confirm" }
      follow_redirect!
      assert_select "h1", text: "This time has been taken"
      assert_select "p.web-error", count: 0
      href = css_select("a.web-button[href*='daniel-reyes?']").first["href"]
      get URI(href).request_uri
      assert_select "legend", text: "Suggested"
    end
  end

  # Another link, for the same time every week.
  def weekly_link
    params = ActionController::Parameters.new(
      student: { learner_id: learners(:chloe).id, payer_id: users(:lisa).id },
      starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: true,
      place_chosen_by: "coach", location_name: "Condo court, East Coast", court_booker: "student"
    )
    @link = LessonLinks::Create.new(coach, params, now: t("2026-12-12 08:45")).call
  end

  test "a coach whose account is switched off has no Message here: their chat is not found" do
    users(:daniel).update_columns(switched_off_at: Time.current)
    at_sample_time { get path }
    assert_response :ok
    assert_select "a[href^='/chat/']", count: 0
  end

  # The look of the app's link screen (piece 6a): the Ink band, the facts, the answer box.
  test "while it waits, the band shows the time with Daniel and the lesson, and signed out there is no way back" do
    at_sample_time { get path }
    assert_select ".web-head h1", text: "Wed 16 Dec, 8:00 am"
    assert_select ".web-head-about", text: "Daniel ReyesChloe's serve"
    assert_select ".web-head-back", count: 0
    assert_select ".web-chip", count: 0
    assert_select ".web-facts", text: /Condo court, East Coast/
    assert_select ".web-ask h2", text: "Accept this lesson?"
    assert_select ".web-ask a.web-button[href='#sign-in']", text: "Sign in to accept"
    # The button opens the sign-in as a pop-up over the page.
    assert_select "#sign-in[popover][role=dialog] h2", text: "Sign in to accept"
    assert_select ".web-actions a.web-action[href=?]", "/chat/daniel-reyes", text: "Message Daniel"

    at_sample_time do
      sign_in_lisa
      get path
    end
    assert_select ".web-head-back[href='/lessons']", text: "Lessons"
    assert_select "#sign-in", count: 0
  end

  test "a declined card is said at the top of the page, where it opens again" do
    give_card(users(:lisa))
    with_payments do |fake|
      fake.decline_with = "issuer_declined"
      at_sample_time do
        sign_in_lisa
        post "#{path}/confirm"
        get path
      end
    end
    assert_select ".web-detail > p.web-error[role=alert]:first-child", text: /Your card was declined/
  end

  test "once booked, the band says so with the Booked chip" do
    at_sample_time do
      sign_in_lisa
      post "#{path}/confirm"
      get path
    end
    assert_select ".web-head h1", text: "Your lesson is booked"
    assert_select ".web-head .web-chip-booked", text: "Booked"
    assert_select ".web-actions a.web-action", text: "Message Daniel"
  end

  test "once declined, Message Daniel is the page's one button and there is no tile as well" do
    at_sample_time do
      sign_in_lisa
      post "#{path}/decline"
      get path
    end
    assert_select "a.web-button", text: "Message Daniel", count: 1
    assert_select ".web-actions", count: 0
  end

  test "the decline question has its way back only for someone signed in" do
    at_sample_time { get "#{path}/decline" }
    assert_select ".web-head-back", count: 0
    assert_select "a.web-keep[href=?]", path, text: "Keep it"

    at_sample_time do
      sign_in_lisa
      get "#{path}/decline"
    end
    assert_select ".web-head-back[href=?]", path, text: "Back to the lesson"
  end

  # Links that open the app (spec, "Deep links"): the page offers the app at its foot. An install doesn't
  # remember a lesson on either phone, so Google Play's link names nobody. Android always opens a lesson link in the
  # browser, so only iPhones are told to tap it again.
  test "the page offers the app, and tells iPhones to tap the link again once it is installed" do
    at_sample_time { get path, headers: { "User-Agent" => "Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) Mobile" } }
    assert_select "section.web-app-offer" do
      assert_select "a[href=?]", "https://apps.apple.com/sg/app/hicoach/id6743620828", text: "App Store"
      assert_select "a[href=?]", "https://play.google.com/store/apps/details?id=com.app.hiCoach", text: "Google Play"
      assert_select "p", text: "On an iPhone, tap the link again once the app is installed, and this lesson opens in it."
    end
  end

  test "Daniel's own link doesn't offer him the app" do
    at_sample_time do
      post "/auth/password", params: { email: users(:daniel).email, password: "correct-horse", return_to: path }
      get path
    end
    assert_response :ok
    assert_select "section.web-app-offer", count: 0
  end

  test "a closed link of a switched-off coach says so, and never to ask them for a new one" do
    coach.user.update_columns(switched_off_at: Time.current)
    @link.first_lesson.update!(status: "cancelled")
    at_sample_time { get path }
    assert_select "h1", "This link has closed"
    assert_includes css_select("main").text, Copy.refusal("coach_off")
    assert_not_includes css_select("main").text, "Ask Daniel"

    travel_to(t("2026-12-20 08:00")) do
      @link.first_lesson.update!(status: "waiting_for_student")
      get path
      assert_includes css_select("main").text, "It wasn't accepted before the lesson's end. #{Copy.refusal("coach_off")}"
    end
  end

  test "a taken time of a switched-off coach has no button to a booking page that isn't there" do
    @link.first_lesson.update!(status: "cancelled")
    @link.update!(closed_reason: "taken")
    coach.user.update_columns(switched_off_at: Time.current)
    at_sample_time { get path }
    assert_select "h1", "This time has been taken"
    assert_includes css_select("main").text, "This time was taken before it was accepted. #{Copy.refusal("coach_off")}"
    assert_select "main a[href*='daniel-reyes']", 0
  end
  test "months later the one who booked it reads that the lesson has ended, not to see Daniel then" do
    at_sample_time do
      @link.first_lesson.update!(status: "confirmed")
      @link.update!(claimed_by: users(:lisa), claimed_at: Time.current)
    end
    travel_to(t("2027-02-21 09:00")) do
      sign_in_lisa
      get path
      assert_select "h1", "This lesson has ended"
      assert_includes response.body, "It was on Wed 16 Dec"
      assert_no_match(/See you on|>Booked</, response.body)
      assert_select "a.web-button[href='/home/lessons/#{@link.first_lesson.id}']", "See the lesson"
    end
  end

  test "Daniel, opening a link he sent, is never told to sign in as his student or to ask himself for a new one" do
    lesson = @link.first_lesson
    closed = {
      -> { lesson.update!(status: "confirmed") } => [ "This lesson is booked", "Your student accepted it. The lesson is in your coach app." ],
      -> { lesson.update!(status: "cancelled"); @link.update!(closed_reason: "taken") } =>
        [ "This time has been taken", "This time was taken before it was accepted. You can send a new lesson for another time." ],
      -> { @link.update!(closed_reason: nil); Cancellation.create!(lesson: lesson, cancelled_by: coach.user, reason: "coach", inside_window: false, cancelled_at: Time.current) } =>
        [ "You cancelled this lesson", "You can send a new lesson for another time." ]
    }
    at_sample_time do
      users(:daniel).update!(password: "correct-horse", whatsapp_number: "+6591234567")
      post "/auth/password", params: { email: users(:daniel).email, password: "correct-horse", return_to: path }
      closed.each do |change, (title, line)|
        change.call
        get path
        assert_select "h1", title
        assert_includes css_select("main").text, line
        assert_select ".web-detail .web-button", count: 0
      end
    end
  end

  test "a new student's link taken back before anyone accepted it reads the same signed in and signed out" do
    lesson = @link.first_lesson
    lesson.update!(status: "cancelled", payer: nil)
    @link.update!(claimed_by: nil)
    Cancellation.create!(lesson: lesson, cancelled_by: nil, reason: "account_switched_off", inside_window: false, cancelled_at: t("2026-12-12 08:00"))
    at_sample_time do
      get path
      assert_select "h1", "This link has closed"
      sign_in_lisa
      get path
      assert_select "h1", "This link has closed"
    end
  end
end
