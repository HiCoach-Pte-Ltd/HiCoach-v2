require "test_helper"

# A group class's link page in a browser: reading the class, signing in and joining.
class WebGroupClassPagesTest < ActionDispatch::IntegrationTest
  def coach = coach_profiles(:daniel)
  def now = t("2026-12-12 08:45")
  def at_sample_time(&) = travel_to(now, &)
  def path = "/g/#{@class.display_code}"

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: coach, payer: users(:lisa), learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    @class = make_class
  end

  # A 90-minute class on Wed 16 Dec for up to 4, needing 2.
  def make_class(**overrides)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 90, location_name: "Kallang Tennis Centre",
               capacity: 4, min_students: 2, title: "Beginners' clinic", description: "Grips, rallying and serving.",
               prerequisite: "Bring a racket.",
               rates: [ { students: 1, hourly_rate_cents: 10_000 }, { students: 2, hourly_rate_cents: 6000 },
                        { students: 3, hourly_rate_cents: 5000 }, { students: 4, hourly_rate_cents: 5500 } ] }.merge(overrides)
    travel_to(now) { GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: now).call }
  end

  def sign_in_on_the_page(user)
    post "/auth/password", params: { email: users(user).email, password: "correct-horse", return_to: path }
  end

  test "the class page shows the class, each size's price and the sign-in, and is kept private" do
    at_sample_time { get path }
    assert_response :ok
    [ "Beginners&#39; clinic with Daniel Reyes", "Grips, rallying and serving.", "Wed 16 Dec, 8:00 am", "1 h 30 min",
      "Kallang Tennis Centre", "0 of 4 taken", "S$75 to S$90 each", "2 students: S$90 each (S$60 an hour)",
      "4 students: S$82.50 each (S$55 an hour)", "This class needs at least 2 students. If fewer have joined by 8 pm the night",
      "Bring a racket.", "Sign in to join" ].each { assert_includes response.body, _1 }
    assert_not_includes response.body, "1 student:"
    assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]
    assert_equal "strict-origin", response.headers["Referrer-Policy"]
  end

  test "opening the page of a place from the waiting list starts the hour to give it up free" do
    place = @class.places.create!(learner: learners(:chloe), payer: users(:lisa), status: "confirmed", free_from_notice: true)
    at_sample_time { get path }
    assert place.reload.free_from_notice, "nobody signed in"
    at_sample_time { sign_in_on_the_page(:lisa) }
    at_sample_time { get path }
    assert_equal [ false, now + 1.hour ], [ place.reload.free_from_notice, place.free_until ]
  end

  test "someone with lesson credit is told that it can't be used for the class" do
    said = "Your lesson credit with Daniel can&#39;t be used for classes."
    give_card(users(:lisa))
    with_payments do
      at_sample_time do
        sign_in_on_the_page(:lisa)
        get path
        assert_includes response.body, "on your card for each student now"
        assert_not_includes response.body, said
        give_credit(users(:lisa), 60)
        get path
        assert_includes response.body, said
      end
    end
  end

  test "a weekly class's link shows when it runs each week, and joining gives a place in every week" do
    series = make_class(repeats: true).group_class_series
    weekly_path = "/g/#{series.display_code}"
    at_sample_time do
      get weekly_path
      assert_response :ok
      [ "Beginners&#39; clinic with Daniel Reyes", "Every Wednesday, 8:00 am", "Next class", "Wed 16 Dec", "0 of 4 taken",
        "Each week you pay the price for the number of students in that week&#39;s class.",
        "This class needs at least 2 students each week. A week with fewer by 8 pm the night before is cancelled" ]
        .each { assert_includes response.body, _1 }

      post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: weekly_path }
      get weekly_path
      assert_includes response.body, "Joining gives you a place in the class every week."
      post "#{weekly_path}/join", params: { child_names: [ "Chloe" ] }
      assert_redirected_to weekly_path
      get weekly_path
    end
    assert_includes response.body, "Your place is booked"
    assert_includes response.body, "Chloe is in Beginners&#39; clinic every Wednesday, 8:00 am. The next class is on Wed 16 Dec."
    assert_includes response.body, "1 of 4 taken"

    assert_equal [ [ learners(:chloe).id, users(:lisa).id ] ], series.members.confirmed.pluck(:learner_id, :payer_id)
    assert_equal 4, GroupClassPlace.confirmed.where(learner: learners(:chloe), group_class: series.group_classes).count
    assert_equal 1, Notification.where(user: users(:daniel), kind: "class_joined").count

    travel_to(t("2026-12-17 09:00")) { get weekly_path }
    assert_response :ok
    assert_includes response.body, "Wed 23 Dec"
    assert_not_includes response.body, "This class has started"
  end

  test "a weekly class never closes as taken: its time was held from the day it was made" do
    series = make_class(repeats: true).group_class_series
    weekly_path = "/g/#{series.display_code}"
    at_sample_time do
      get "/api/v1/coach/lesson_links/check", params: { starts_at: "2026-12-23T09:00:00+08:00", duration_minutes: 60 }, headers: auth(:daniel)
      assert_equal "time_taken", response.parsed_body.dig("refusal", "code")

      post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: weekly_path }
      post "#{weekly_path}/join", params: { myself: "1" }
      get weekly_path
    end
    assert_includes response.body, "Your place is booked"
    assert_equal %w[open], series.group_classes.pluck(:status).uniq
  end

  test "a wrong code says the link isn't right, and the code reads in lower case without the hyphen" do
    at_sample_time { get "/g/AAAAA-BBBBB" }
    assert_response :not_found
    at_sample_time { get "/g/#{@class.code.downcase}" }
    assert_response :ok
  end

  test "Lisa signs in and joins for herself and her daughter: two places, and Daniel is told" do
    at_sample_time do
      sign_in_on_the_page(:lisa)
      get path
      assert_includes response.body, "Who is joining?"
      assert_includes response.body, "on this test site you join without paying"

      post "#{path}/join", params: { myself: "1", child_names: [ "chloe", "" ] }
      assert_redirected_to path
      get path
    end
    assert_includes response.body, "Your places are booked"
    assert_includes response.body, "You and Chloe are in Beginners&#39; clinic on Wed 16 Dec, 8:00 am."
    assert_includes response.body, "2 of 4 taken"
    assert_includes response.body, "Add to the class"
    # She has a place, so only someone else can be added.
    assert_select "form.web-box .web-toggle", text: /Me, Lisa Moh\s+Has a place/
    assert_select "input[name=myself]", false

    places = @class.places.confirmed.includes(:learner)
    assert_equal [ users(:lisa).id ], places.map(&:payer_id).uniq
    assert_equal [ learners(:chloe), Learner.find_by!(user: users(:lisa)) ].sort_by(&:id), places.map(&:learner).sort_by(&:id)
    assert GuardianLink.exists?(parent: users(:lisa), learner: learners(:chloe))
    assert CoachStudent.exists?(coach_profile: coach, payer: users(:lisa), learner: Learner.find_by!(user: users(:lisa)))
    note = Notification.find_by!(user: users(:daniel), kind: "class_joined")
    assert_equal [ @class.id, "Beginners' clinic", [ "Lisa Moh", "Chloe" ], "Lisa Moh", 2, 4 ],
                 note.data.values_at("group_class_id", "title", "learner_names", "payer_name", "joined", "capacity")
  end

  test "joining again adds nobody twice, and a new child gets a place" do
    at_sample_time do
      sign_in_on_the_page(:lisa)
      post "#{path}/join", params: { child_names: [ "Chloe" ] }
      post "#{path}/join", params: { child_names: [ "Chloe", "Ethan" ], child_birth_years: [ "", "2019" ] }
    end
    assert_equal %w[Chloe Ethan], @class.places.confirmed.includes(:learner).map { _1.learner.name }.sort
    assert_equal 2, Notification.where(kind: "class_joined").count
    assert_equal 2019, Learner.find_by!(name: "Ethan").birth_year
    assert_equal 2017, learners(:chloe).reload.birth_year
  end

  test "a new child needs a birth year; a child the account already has doesn't" do
    at_sample_time do
      sign_in_on_the_page(:lisa)
      get path
      assert_includes response.body, %(<select name="child_birth_years[]">)
      assert_includes response.body, "Needed for a child you haven't added before."

      assert_no_difference([ "Learner.count", "GroupClassPlace.count" ]) do
        post "#{path}/join", params: { child_names: [ "Chloe", "Ethan" ], child_birth_years: [ "", "" ] }
      end
      follow_redirect!
      assert_includes response.body, "Choose Ethan&#39;s birth year."

      post "#{path}/join", params: { child_names: [ "Chloe" ], child_birth_years: [ "" ] }
    end
    assert_equal [ "Chloe" ], @class.places.confirmed.includes(:learner).map { _1.learner.name }
  end

  test "the class holds Daniel's time only once someone has joined" do
    lesson_check = lambda do
      get "/api/v1/coach/lesson_links/check", params: { starts_at: "2026-12-16T09:00:00+08:00", duration_minutes: 60 }, headers: auth(:daniel)
      response.parsed_body.dig("refusal", "code")
    end
    at_sample_time { assert_nil lesson_check.call }
    waiting = create_request(learner: :marcus, starts_at: t("2026-12-16 08:00"), ends_at: t("2026-12-16 09:00"))

    at_sample_time do
      sign_in_on_the_page(:lisa)
      post "#{path}/join", params: { myself: "1" }
      assert_equal "time_taken", lesson_check.call
    end
    assert_equal "declined", waiting.reload.status
    assert Requests::TimeCheck.class_at?(coach, t("2026-12-16 09:00"), t("2026-12-16 10:00"))
    assert_not Requests::TimeCheck.class_at?(coach, t("2026-12-16 09:30"), t("2026-12-16 10:30"))
  end

  test "if the time was booked before anyone joined, the class closes as taken and Daniel is told" do
    create_confirmed(learner: :marcus, starts_at: t("2026-12-16 09:00"), ends_at: t("2026-12-16 10:00"))
    at_sample_time do
      sign_in_on_the_page(:lisa)
      post "#{path}/join", params: { myself: "1" }
      get path
    end
    assert_includes response.body, "This time has been taken"
    assert_select "a.web-button[href=?]", coach.booking_page_url, "Go to Daniel's booking page"
    assert_equal [ "taken", 0 ], [ @class.reload.status, @class.places.count ]
    assert_equal @class.id, Notification.find_by!(user: users(:daniel), kind: "class_taken").data["group_class_id"]
  end

  test "Daniel accepts a lesson at the time of a class nobody has joined: the class closes at once and he is told" do
    request = create_request(learner: :marcus, starts_at: t("2026-12-16 09:00"), ends_at: t("2026-12-16 10:00"))
    at_sample_time do
      Requests::AcceptBooking.new(coach, request, now: Time.current).call
      get path
    end
    assert_includes response.body, "This time has been taken"
    assert_equal @class.id, Notification.find_by!(user: users(:daniel), kind: "class_taken").data["group_class_id"]
  end

  test "more people than places are refused whole; a full class says so to everyone else" do
    small = make_class(capacity: 2, min_students: 1, starts_at: "2026-12-17T08:00:00+08:00")
    small_path = "/g/#{small.display_code}"
    at_sample_time do
      sign_in_on_the_page(:lisa)
      assert_no_difference([ "Learner.count", "GroupClassPlace.count" ]) do
        post "#{small_path}/join", params: { myself: "1", child_names: %w[Chloe Ethan], child_birth_years: [ "", "2019" ] }
      end
      follow_redirect!
      assert_includes response.body, "There aren&#39;t enough places left for everyone you added."

      post "#{small_path}/join", params: { child_names: %w[Chloe Ethan], child_birth_years: [ "", "2019" ] }
      delete "/auth", params: { return_to: small_path }
      get small_path
    end
    assert_includes response.body, "This class is full"
    assert_not_includes response.body, "Join the class"
    assert_includes response.body, "Sign in to join the waiting list"
    assert_includes response.body, "Nobody is on the waiting list yet."
  end

  test "the waiting list with no card saved: the form still shows, and only joining automatically asks for one" do
    small = make_class(capacity: 2)
    small_path = "/g/#{small.display_code}"
    %i[marcus priya].each { |user| travel_to(now) { GroupClasses::Join.new(small, users(user), now: now, myself: true).call } }

    travel_to(now + 5.minutes) do
      with_payments do
        sign_in_on_the_page(:lisa)
        get small_path
        assert_select "form[action='#{small_path}/wait']", 1
        assert_select "form .web-pay-card a", text: "Add a card"
        assert_includes CGI.unescapeHTML(response.body), "like any class. You need a saved card."

        post "#{small_path}/wait", params: { myself: "1", way: "automatic" }
        follow_redirect!
        assert_includes CGI.unescapeHTML(response.body), %(Add a card to join automatically, or pick "Tell me when there's a place".)
        assert_equal 0, GroupClassWait.count

        post "#{small_path}/wait", params: { myself: "1", way: "tell" }
        assert_equal [ "tell" ], GroupClassWait.where(payer: users(:lisa)).pluck(:way)
      end
    end
  end

  test "a refused try at the waiting list comes back with the way that was picked" do
    small = make_class(capacity: 2)
    small_path = "/g/#{small.display_code}"
    %i[marcus priya].each { |user| travel_to(now) { GroupClasses::Join.new(small, users(user), now: now, myself: true).call } }
    travel_to(now + 5.minutes) do
      sign_in_on_the_page(:lisa)
      post "#{small_path}/wait", params: { way: "tell", child_names: [ "Mira" ], child_birth_years: [ "" ] }
      follow_redirect!
      assert_select "p.web-error", text: "Choose Mira's birth year."
      assert_select "input[name='child_names[]'][value=Mira]"
      assert_equal [ "tell" ], css_select("input[name=way][checked]").map { _1["value"] }
    end
  end

  test "a full class's waiting list: how it works, joining it, where you stand, and leaving it" do
    small = make_class(capacity: 2)
    small_path = "/g/#{small.display_code}"
    %i[marcus priya].each { |user| travel_to(now) { GroupClasses::Join.new(small, users(user), now: now, myself: true).call } }
    travel_to(now) { GroupClasses::JoinWaitingList.new(small, users(:nina), way: "automatic", now: now, myself: true).call }

    travel_to(now + 5.minutes) do
      post "#{small_path}/wait", params: { myself: "1", way: "automatic" }
      assert_redirected_to small_path
      assert_equal 1, GroupClassWait.count, "not without signing in"

      sign_in_on_the_page(:lisa)
      get small_path
      [ "This class is full", "1 person is on the waiting list.", "How the waiting list works",
        "Choose what happens when a place opens. You can change your choice or leave the list at any time.",
        "Automatic joining stops 3 hours before the class. After that, everyone on the list is told when a place opens.",
        "When a place opens", "Join automatically", "You're in the class as soon as a place opens and you're first in line.",
        "Tell me when there's a place", "We tell you and everyone else who asked. The first to join the class gets the place.",
        "Join the waiting list" ].each { assert_includes CGI.unescapeHTML(response.body), _1 }
      # Neither way is picked for the person, and the form can't be sent without one.
      assert_select "input[type=radio][name=way][required]", 2
      assert_select "input[type=radio][name=way][checked]", 0

      post "#{small_path}/wait", params: { myself: "1" }
      follow_redirect!
      assert_includes CGI.unescapeHTML(response.body), %(Choose "Join automatically" or "Tell me when there's a place".)
      assert_equal 1, GroupClassWait.count, "in line without choosing a way"

      2.times { post "#{small_path}/wait", params: { myself: "1", way: "automatic" } }
      assert_equal [ "automatic" ], GroupClassWait.where(payer: users(:lisa)).pluck(:way), "sent twice, Lisa is in line once"
      follow_redirect!
      shown = CGI.unescapeHTML(response.body)
      [ "You're on the waiting list", "1 person is ahead of you.", "Leave the waiting list", "Add someone else to the waiting list" ].each { assert_includes shown, _1 }

      get "/home"
      assert_includes response.body, "Waiting lists"

      # Changing to the other way and back, each sent twice: the page says which she is on and offers the other.
      me = Learner.find_by!(user: users(:lisa))
      get small_path
      assert_select "form[action='#{small_path}/wait_way'] button", text: %(Change to "Tell me when there's a place")
      2.times { post "#{small_path}/wait_way", params: { learner_id: me.id, way: "tell" } }
      follow_redirect!
      shown = CGI.unescapeHTML(response.body)
      [ "We'll tell you when there's a place. You won't join automatically.", "We'll tell you when there's a place.",
        %(Change to "Join automatically") ].each { assert_includes shown, _1 }
      assert_not_includes shown, "ahead of you"
      post "#{small_path}/wait_way", params: { learner_id: me.id, way: "nonsense" }
      follow_redirect!
      assert_includes CGI.unescapeHTML(response.body), %(Choose "Join automatically" or "Tell me when there's a place".)
      assert_equal "tell", GroupClassWait.find_by!(payer: users(:lisa)).way
      post "#{small_path}/wait_way", params: { learner_id: me.id, way: "automatic" }
      follow_redirect!
      assert_includes CGI.unescapeHTML(response.body), "1 person is ahead of you."

      post "#{small_path}/stop_waiting", params: { learner_id: Learner.find_by!(user: users(:nina)).id }
      follow_redirect!
      assert_includes CGI.unescapeHTML(response.body), "That place in line isn't there any more."
      post "#{small_path}/stop_waiting", params: { learner_id: me.id }
      follow_redirect!
      assert_includes response.body, "The place in line is given up."
      assert_equal [ users(:nina).id ], GroupClassWait.waiting.pluck(:payer_id)
    end
  end

  test "someone who sends the waiting list form as a place opens has the place at once, and is told of it if they asked for that" do
    { "automatic" => "Your place is booked", "tell" => "There's a place now. Join the class to take it." }.each_with_index do |(way, said), i|
      small = make_class(capacity: 2, starts_at: "2026-12-#{17 + i}T08:00:00+08:00")
      small_path = "/g/#{small.display_code}"
      %i[marcus priya].each { |user| travel_to(now) { GroupClasses::Join.new(small, users(user), now: now, myself: true).call } }
      travel_to(now + 5.minutes) do
        sign_in_on_the_page(:lisa)
        get small_path
        assert_select "form[action='#{small_path}/wait']"
        GroupClasses::Leave.new(small, users(:marcus), learner_id: learners(:marcus).id, scope: "this_class", now: Time.current).call
        post "#{small_path}/wait", params: { myself: "1", way: way }
        follow_redirect!
        assert_includes CGI.unescapeHTML(response.body), said
        assert_equal [ way == "automatic" ? 1 : 0, 1 ],
                     [ small.places.confirmed.where(payer: users(:lisa)).count, Notification.where(user: users(:lisa)).where("data->>'group_class_id' = ?", small.id).count ]
      end
    end
  end

  test "someone in line who adds another and is refused finds that form open, with why" do
    small = make_class(capacity: 2)
    small_path = "/g/#{small.display_code}"
    %i[marcus priya].each { |user| travel_to(now) { GroupClasses::Join.new(small, users(user), now: now, myself: true).call } }
    travel_to(now + 5.minutes) do
      sign_in_on_the_page(:lisa)
      post "#{small_path}/wait", params: { myself: "1", way: "tell" }
      follow_redirect!
      assert_select "details.web-class-more:not([open]) form[action='#{small_path}/wait']"
      post "#{small_path}/wait", params: { child_names: [ "Ethan" ], child_birth_years: [ "" ], way: "tell" }
      follow_redirect!
      assert_select "[role=alert]", Copy.child_birth_year("Ethan")
      assert_select "details.web-class-more[open] input[name='child_names[]'][value=Ethan]"
    end
  end

  test "the waiting list of someone who owes for a lesson asks for that first; else it says which card pays, with a way to change it" do
    small = make_class(capacity: 2)
    small_path = "/g/#{small.display_code}"
    %i[marcus priya].each { |user| travel_to(now) { GroupClasses::Join.new(small, users(user), now: now, myself: true).call } }
    give_card(users(:lisa))
    with_payments do
      travel_to(now + 5.minutes) do
        sign_in_on_the_page(:lisa)
        get small_path
        assert_select "form[action='#{small_path}/wait'] .web-pay-card a[href*='/account/card']", "Change"

        UnpaidCharge.create!(lesson: lessons(:chloe_today), payer: users(:lisa), amount_cents: 8000, reason: "issuer_declined")
        get small_path
        assert_select "[role=alert]", GroupClasses::Page::OWES_LINE
        assert_select "a.web-button[href*='/account/card']", Student::CardPage::OWED_BUTTON
        assert_select "form[action='#{small_path}/wait']", 0
      end
    end
  end

  test "the page says the distance charge of the class's place, and asks for no more children than there are places" do
    @class.update!(surcharge_cents: 2000)
    small = make_class(capacity: 2, starts_at: "2026-12-17T08:00:00+08:00")
    at_sample_time do
      sign_in_on_the_page(:lisa)
      get path
      assert_includes response.body, "Daniel adds a S$20 distance charge for this place, split among the students."
      assert_select "input[name='child_names[]']", 3
      get "/g/#{small.display_code}"
      assert_not_includes response.body, "distance charge"
      assert_select "input[name='child_names[]']", 2
    end
  end

  test "tell me on the page: Lisa is told when a place opens with nothing held, sees it, and takes it by joining like anyone else" do
    with_payments do |fake|
      small = make_class(capacity: 2)
      small_path = "/g/#{small.display_code}"
      %i[marcus priya lisa].each { give_card(users(_1)) }
      %i[marcus priya].each { |user| travel_to(now) { GroupClasses::Join.new(small, users(user), now: now, myself: true).call } }
      held = fake.held.size

      travel_to(now + 5.minutes) do
        sign_in_on_the_page(:lisa)
        2.times { post "#{small_path}/wait", params: { myself: "1", way: "tell" } }
        assert_equal [ "tell" ], GroupClassWait.where(payer: users(:lisa)).pluck(:way)
        follow_redirect!
        follow_redirect! if response.redirect?
        assert_includes CGI.unescapeHTML(response.body), "We'll tell you when there's a place."
        get "/home"
        assert_includes CGI.unescapeHTML(response.body), "Full. You're on the waiting list."

        perform_enqueued_jobs(only: GiveClassPlacesJob) do
          GroupClasses::Leave.new(small, users(:marcus), learner_id: learners(:marcus).id, scope: "this_class", now: Time.current).call
        end
        assert_equal 1, Notification.where(user: users(:lisa), kind: "class_place_open").count
        assert_equal held, fake.held.size, "telling Lisa held her card"
        assert_empty small.places.where(payer: users(:lisa))

        get small_path
        shown = CGI.unescapeHTML(response.body)
        [ "There's a place now. Join the class to take it.", "Join the class" ].each { assert_includes shown, _1 }
        post "#{small_path}/join", params: { myself: "1" }
        assert_equal [ "confirmed" ], small.places.where(payer: users(:lisa)).pluck(:status)
        assert_equal [ held + 1, "given" ], [ fake.held.size, GroupClassWait.find_by!(payer: users(:lisa)).status ]
      end
    end
  end

  test "with a place in a class, Lisa's home and Lessons open and lead to the class" do
    at_sample_time do
      sign_in_on_the_page(:lisa)
      post "#{path}/join", params: { child_names: [ "Chloe" ] }
      assert_redirected_to path

      [ "/home", "/lessons" ].each do |page|
        get page
        assert_response :ok, page
        assert_includes response.body, %(href="#{path}"), page
      end
    end
  end

  test "a class hidden from Lisa takes her to the booking page, which says only that it is gone" do
    GroupClasses::Hiding.new(@class, now: now).save([ learners(:chloe).id ])
    at_sample_time do
      get path
      assert_includes response.body, "Sign in to join"

      sign_in_on_the_page(:lisa)
      [ -> { get path }, -> { post "#{path}/join", params: { myself: "1" } }, -> { post "#{path}/wait", params: { myself: "1", way: "tell" } } ].each do |ask|
        ask.call
        assert_redirected_to "/daniel-reyes"
        follow_redirect!
        assert_includes response.body, "This class is no longer available."
        assert_not_includes response.body, "hidden from"
      end
      get "/daniel-reyes"
      assert_not_includes response.body, "This class is no longer available."
    end
    assert_empty @class.places
  end

  test "a weekly class stopped for good says so, and an old week's link doesn't point to a week that is off too" do
    first = make_class(repeats: true)
    travel_to(now) { GroupClasses::Join.new(first, users(:lisa), now: now, child_names: [ "Chloe" ]).call }
    at_sample_time do
      sign_in_on_the_page(:lisa)
      GroupClasses::Cancel.new(first.coach_profile, first, scope: "all_later", reason: "other", now: Time.current).call
      get "/g/#{first.shared_code}?week=2026-12-23"
      assert_select "h1", text: "Daniel cancelled this class"
      assert_not_includes CGI.unescapeHTML(response.body), "so this page shows"
      assert_includes CGI.unescapeHTML(response.body), "The weeks after it are cancelled too. Ask Daniel if another class is coming up."
      assert_equal "Chloe's class, Beginners' clinic, is cancelled from Wed 16 Dec on. Nobody is charged. Ask Daniel if another class is coming up.",
                   Push::Words.for(Notification.where(user: users(:lisa), kind: "class_cancelled").sole).body
    end
  end

  test "a week's card on Home and Lessons opens that week, where it can be cancelled, and a cancelled week says so" do
    first = make_class(repeats: true)
    travel_to(now) { GroupClasses::Join.new(first, users(:lisa), now: now, child_names: [ "Chloe" ]).call }
    weekly_path = "/g/#{first.shared_code}"
    at_sample_time do
      sign_in_on_the_page(:lisa)
      %w[/home /lessons].each do |list|
        get list
        assert_select "a[href=?]", "#{weekly_path}?week=2026-12-23"
      end

      get "#{weekly_path}?week=2026-12-23"
      assert_includes CGI.unescapeHTML(response.body), "Just this class is Wed 23 Dec, 8:00 am. The entire series is every Wednesday from Wed 16 Dec."
      post "#{weekly_path}/leave", params: { learner_id: learners(:chloe).id, scope: "this_class",
                                             class_id: first.group_class_series.group_classes.order(:starts_at).second.id }
      assert_equal [ 1, 0, 1, 1 ], first.group_class_series.group_classes.order(:starts_at).map(&:joined)

      get "#{weekly_path}?week=2026-12-16"
      assert_includes CGI.unescapeHTML(response.body), "Bring a friend", "the next class's page is the link's own"

      week = first.group_class_series.group_classes.order(:starts_at).third
      GroupClasses::Cancel.new(week.coach_profile, week, scope: "this_class", reason: "other", now: Time.current).call
      get "#{weekly_path}?week=2026-12-30"
      assert_includes CGI.unescapeHTML(response.body), "The class on Wed 30 Dec is cancelled, so this page shows the class on Wed 16 Dec."
      assert_not_includes response.body, "Daniel has been told.", "of joining, which was long ago"
    end
  end

  test "an email's link to one week of a weekly class, opened signed out, is still about that week once signed in" do
    first = make_class(repeats: true)
    travel_to(now) { GroupClasses::Join.new(first, users(:lisa), now: now, child_names: [ "Chloe" ]).call }
    week = first.group_class_series.group_classes.order(:starts_at).third
    at_sample_time do
      get GroupClasses::Page.week_path(week)
      back = css_select(".web-sign-in-box input[name=return_to]").first["value"]
      post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: back }
      follow_redirect!
      assert_select ".web-facts", text: /Wed 30 Dec/
    end
  end

  test "a class's link with marks of where it was shared comes back to the class once signed in" do
    at_sample_time do
      get "#{path}?ref=a:b&t=~x"
      post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse",
                                       return_to: css_select(".web-sign-in-box input[name=return_to]").first["value"] }
      assert_redirected_to path
    end
  end

  test "a place in this week's class isn't said to overlap with the class" do
    first = make_class(repeats: true)
    GroupClasses::TakePlaces.call([ learners(:chloe) ], payer: users(:lisa), classes: [ first ], now: now)
    at_sample_time do
      sign_in_on_the_page(:lisa)
      get "/g/#{first.group_class_series.display_code}"
      assert_includes response.body, "Joining gives you a place in the class every week."
      assert_not_includes response.body, "This class overlaps with"
    end
  end

  test "one week's place in a weekly class has its own page, where it can be cancelled" do
    first = make_class(repeats: true, capacity: 2)
    series = first.group_class_series
    weekly_path = "/g/#{series.display_code}"
    %i[marcus priya].each { |user| travel_to(now) { GroupClasses::Join.new(first, users(user), now: now, myself: true).call } }
    third = series.group_classes.order(:starts_at).third
    travel_to(now + 5.minutes) do
      GroupClasses::Leave.new(third, users(:priya), learner_id: learners(:priya).id, scope: "this_class", now: Time.current).call
      # Lisa has that one week (a place she got from that week's waiting list while it was the next class).
      lisa = Learner.find_or_create_by!(user: users(:lisa)) { _1.name = users(:lisa).name }
      GroupClasses::TakePlaces.call([ lisa ], payer: users(:lisa), classes: [ third ], now: Time.current)
      sign_in_on_the_page(:lisa)
      get weekly_path
      assert_includes CGI.unescapeHTML(response.body), "You have a place on Wed 30 Dec."

      week_path = "#{weekly_path}?week=2026-12-30"
      get week_path
      shown = CGI.unescapeHTML(response.body)
      [ "You have a place in Beginners' clinic on Wed 30 Dec, 8:00 am, for that week only.", "Cancel your place on Wed 30 Dec, 8:00 am?" ].each { assert_includes shown, _1 }
      assert_not_includes shown, "The entire series"

      post "#{weekly_path}/leave", params: { learner_id: learners(:marcus).id, scope: "this_class", class_id: third.id }
      assert_redirected_to week_path, "a refusal is said on the page of the same week"

      post "#{weekly_path}/leave", params: { learner_id: Learner.find_by!(user: users(:lisa)).id, scope: "this_class", class_id: third.id }
      assert_equal 1, third.joined
      gone = "You don't have a place on Wed 30 Dec, so this page shows the class on Wed 16 Dec."
      follow_redirect!
      assert_select ".web-notice", text: gone, count: 0
      # The link in the email about that week, opened later.
      get week_path
      assert_select ".web-notice", text: gone
      [ "nonsense", "9" * 200 ].each do |week|
        get weekly_path, params: { week: week }
        assert_response :ok
        assert_select ".web-notice", count: 0
      end
    end
  end

  test "what the coach wrote over several lines keeps its lines" do
    @class.update!(description: "Grips\nServing", prerequisite: "A racket\nWater")
    at_sample_time do
      get path
    end
    assert_equal [ "Grips\nServing", "A racket\nWater" ], css_select("p.web-notes-text").map(&:text)
  end

  test "joining with nobody named is refused, and so is joining once the class has started" do
    at_sample_time do
      sign_in_on_the_page(:lisa)
      post "#{path}/join", params: { child_names: [ " " ] }
      follow_redirect!
    end
    assert_includes response.body, "Choose who is joining, or type a child&#39;s name."

    travel_to(t("2026-12-16 08:00")) do
      post "#{path}/join", params: { myself: "1" }
      follow_redirect!
    end
    assert_includes response.body, "This class has started"
    assert_equal 0, @class.places.count
  end

  test "cancelling a place asks first in a pop-up: just this class or the entire series for a weekly class" do
    series = make_class(repeats: true).group_class_series
    weekly_path = "/g/#{series.display_code}"
    chloe = learners(:chloe)
    at_sample_time do
      post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: weekly_path }
      post "#{weekly_path}/join", params: { child_names: [ "Chloe" ] }
      get weekly_path
      [ "Cancel Chloe&#39;s place", "popovertarget=\"leave-#{chloe.id}\"", "Do you want to cancel just this class, or the entire series?",
        "Just this class is Wed 16 Dec, 8:00 am. The entire series is every Wednesday from then on.", "Just this class", "The entire series",
        "Keep the place", "You aren&#39;t charged for cancelling. Daniel is told." ].each { assert_includes response.body, _1 }

      post "#{weekly_path}/leave", params: { learner_id: chloe.id, scope: "this_class", class_id: series.group_classes.order(:starts_at).first.id }
      assert_redirected_to weekly_path
      get weekly_path
      assert_select ".web-head h1", text: "No place on Wed 16 Dec"
      assert_select ".web-head", text: /Booked/, count: 0
      [ "The place on Wed 16 Dec is cancelled.", "Chloe has cancelled Wed 16 Dec and keeps the other weeks.",
        "Cancel the entire series?", "Yes, cancel the entire series" ].each { assert_includes response.body, _1 }
      assert_equal 1, response.body.scan("Daniel has been told.").size
      assert_equal 3, GroupClassPlace.confirmed.where(learner: chloe, group_class: series.group_classes).count

      post "#{weekly_path}/leave", params: { learner_id: chloe.id, scope: "every_week", class_id: series.group_classes.order(:starts_at).first.id }
      get weekly_path
      assert_includes response.body, "The entire series is cancelled. Daniel has been told."
      assert_includes response.body, "Join the class"
    end
    assert_equal 0, GroupClassPlace.confirmed.where(learner: chloe).count
    assert_equal [ "cancelled" ], series.members.pluck(:status)
    assert_equal 2, Notification.where(user: users(:daniel), kind: "class_left").count
  end

  # Lisa's two children in one class: each has their own "Cancel" button, and both start with "Tan".
  def two_named_tan
    ling = Learner.create!(name: "Tan Wei Ling")
    GuardianLink.create!(parent: users(:lisa), learner: ling)
    learners(:chloe).update!(name: "Tan Wei Ming")
    { "Tan Wei Ming" => learners(:chloe), "Tan Wei Ling" => ling }
  end

  test "with two children called Tan in a class, each button and question says which one it cancels" do
    children = two_named_tan
    at_sample_time do
      sign_in_on_the_page(:lisa)
      post "#{path}/join", params: { child_names: children.keys }
      get path
      children.each do |name, child|
        assert_select "button[popovertarget=?]", "leave-#{child.id}", text: "Cancel #{name}'s place"
        assert_select "#leave-#{child.id} h2", text: "Cancel #{name}'s place in this class?"
      end
    end
  end

  test "a weekly class with two children called Tan asks which one's place it cancels" do
    children = two_named_tan
    weekly_path = "/g/#{make_class(repeats: true).group_class_series.display_code}"
    at_sample_time do
      post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: weekly_path }
      post "#{weekly_path}/join", params: { child_names: children.keys }
      get weekly_path
      children.each do |name, child|
        assert_select "button[popovertarget=?]", "leave-#{child.id}", text: "Cancel #{name}'s place"
        assert_select "#leave-#{child.id} h2", text: "Do you want to cancel just this class for #{name}, or the entire series?"
      end
    end
  end

  test "a one-off class asks once; cancelling without signing in, or a place that isn't yours, changes nothing" do
    post "#{path}/leave", params: { learner_id: learners(:chloe).id, scope: "this_class" }
    assert_redirected_to path

    at_sample_time do
      sign_in_on_the_page(:lisa)
      post "#{path}/join", params: { myself: "1" }
      get path
      assert_includes response.body, "Cancel your place in this class?"
      assert_includes response.body, "Yes, cancel the place"

      post "#{path}/leave", params: { learner_id: learners(:marcus).id, scope: "this_class" }
      follow_redirect!
      assert_includes response.body, "You don&#39;t have a place in this class."
      assert_equal 1, @class.joined

      post "#{path}/leave", params: { learner_id: Learner.find_by!(user: users(:lisa)).id, scope: "this_class" }
      follow_redirect!
      assert_includes response.body, "The place is cancelled. Daniel has been told."
    end
    assert_equal 0, @class.joined
  end

  test "giving up one of two places says once that the coach has been told" do
    at_sample_time do
      sign_in_on_the_page(:lisa)
      post "#{path}/join", params: { myself: "1", child_names: [ "Chloe" ] }
      get path
      assert_includes response.body, "Your places are booked"

      post "#{path}/leave", params: { learner_id: learners(:chloe).id, scope: "this_class" }
      follow_redirect!
      assert_select "p.web-notice", text: "The place is cancelled."
      assert_includes response.body, "Your place is booked"
      assert_equal 1, response.body.scan("Daniel has been told.").size
    end
  end

  test "joining without signing in changes nothing" do
    at_sample_time { post "#{path}/join", params: { myself: "1" } }
    assert_redirected_to path
    assert_equal 0, @class.places.count
  end

  test "a login HiCoach stopped from booking can't join a class" do
    BookingStop.create!(user: users(:lisa), stopped_by: users(:lisa), reason: "Card disputes", stopped_at: t("2026-12-11 10:00"))
    at_sample_time do
      sign_in_on_the_page(:lisa)
      post "#{path}/join", params: { myself: "1", child_names: [ "chloe", "" ] }
      assert_redirected_to path
    end
    assert_equal Copy.refusal("account_stopped"), flash[:join_error]
    assert_empty @class.places.confirmed
  end

  test "a student with a place can invite a friend by WhatsApp or the link, while there is space" do
    at_sample_time do
      get path
      assert_not_includes response.body, "Invite a friend"

      sign_in_on_the_page(:lisa)
      post "#{path}/join", params: { child_names: [ "Chloe" ] }
      get path
    end
    shown = WebAddress.shown(@class.url)
    message = "I've booked a place in Daniel's group class, Beginners' clinic: Wed 16 Dec, 8:00 am at Kallang Tennis " \
              "Centre. See the details and join here: #{shown}"
    [ "Bring a friend", "3 places are left. Send your friends the link and they can join the class themselves.",
      "Invite a friend", "Wed 16 Dec, 8:00 am · Kallang Tennis Centre", ERB::Util.html_escape(message),
      "https://wa.me/?text=#{ERB::Util.url_encode(message)}", "Copy link", "More ways to send", ">#{shown}</a>" ]
      .each { assert_includes response.body, _1 }
  end

  test "a weekly class's invite says when it runs each week" do
    series = make_class(repeats: true, title: "").group_class_series
    weekly_path = "/g/#{series.display_code}"
    at_sample_time do
      post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: weekly_path }
      post "#{weekly_path}/join", params: { child_names: [ "Chloe" ] }
      get weekly_path
    end
    assert_includes response.body, "I&#39;ve booked a place in Daniel&#39;s weekly tennis group class: every Wednesday, " \
                                   "8:00 am at Kallang Tennis Centre. See the details and join here: "
    assert_includes response.body, "Every Wednesday, 8:00 am · Kallang Tennis Centre"
  end

  test "no invite once the class is full: a friend couldn't join" do
    small = make_class(capacity: 2, min_students: 1, starts_at: "2026-12-17T08:00:00+08:00")
    small_path = "/g/#{small.display_code}"
    at_sample_time do
      sign_in_on_the_page(:lisa)
      post "#{small_path}/join", params: { child_names: [ "Chloe" ] }
      get small_path
      assert_includes response.body, "1 place is left. Send your friends the link"

      post "#{small_path}/join", params: { child_names: %w[Chloe Ethan], child_birth_years: [ "", "2019" ] }
      get small_path
    end
    assert_includes response.body, "Your places are booked"
    assert_not_includes response.body, "Invite a friend"
  end

  test "a coach whose account is switched off has no Message here: their chat is not found" do
    users(:daniel).update_columns(switched_off_at: Time.current)
    at_sample_time { get path }
    assert_response :ok
    assert_select "a[href^='/chat/']", count: 0
  end

  # The look of a lesson link's page (the student pages' look, piece 6b).
  test "signed out, the band heads the page with the class and Daniel, with no way back, and the sign-in box asks to join" do
    at_sample_time { get path }
    assert_select ".web-head h1", text: "Beginners' clinic"
    assert_select ".web-head-about", text: "Daniel Reyes"
    assert_select ".web-head-back", count: 0
    assert_select ".web-facts .web-fact dt svg.web-icon", minimum: 4
    assert_select ".web-facts", text: /0 of 4 taken/
    assert_select ".web-notes .web-notes-label", text: "What each student pays"
    assert_select ".web-sign-in-box h2", text: "Sign in to join"
    assert_select ".web-actions a.web-action[href=?]", "/chat/daniel-reyes", text: "Message Daniel"
    assert_select ".web-actions a.web-action[href=?]", "/daniel-reyes", text: "Daniel's page"
  end

  test "signed in, joining is one Paper box: Me as a switch, children in a part that opens, and one button" do
    at_sample_time do
      sign_in_on_the_page(:lisa)
      get path
    end
    assert_select ".web-head-back[href='/lessons']", text: "Lessons"
    assert_select "form.web-box label.web-toggle input[type=checkbox][name=myself]:not([checked])"
    assert_select "form.web-box details.web-who-children:not([open]) summary", text: "Add a child"
    assert_select "form.web-box button[type=submit]", text: "Join the class", count: 1
  end

  # Seen in a browser, 24 Dec 2026: a mother ticked her two children and booked three places.
  test "Me starts ticked for someone with no children on their login, and nobody does for a parent" do
    ticked = -> { css_select("form.web-box input[type=checkbox][checked]").map { _1["name"] } }
    users(:marcus).update!(password: "correct-horse")
    at_sample_time do
      sign_in_on_the_page(:marcus)
      get path
      assert_equal %w[myself], ticked.call

      Children.add(users(:marcus), name: "Mei", birth_year: 2018, now: now)
      get path
      assert_empty ticked.call
    end
  end

  test "a refused join says why first on the page, with the children's fields open" do
    at_sample_time do
      sign_in_on_the_page(:lisa)
      post "#{path}/join", params: { child_names: [ " " ] }
      follow_redirect!
    end
    assert_select ".web-detail > p.web-error[role=alert]:first-child", text: "Choose who is joining, or type a child's name."
    assert_select "details.web-who-children[open]"
  end

  test "a card that was declined doesn't open the children's fields of someone joining alone" do
    with_payments do |fake|
      at_sample_time do
        give_card(users(:lisa))
        fake.decline_with = "card_declined"
        sign_in_on_the_page(:lisa)
        post "#{path}/join", params: { myself: "1", child_names: [ "", "" ], child_birth_years: [ "", "" ] }
        follow_redirect!
      end
    end
    assert_select "p.web-error", text: /Your card was declined/
    assert_select "input[name=myself][checked]"
    assert_select "details.web-who-children:not([open])"
  end

  test "a refused join for people who were ticked leaves the fields for another child closed" do
    BookingStop.create!(user: users(:lisa), stopped_by: users(:lisa), reason: "Card disputes", stopped_at: t("2026-12-11 10:00"))
    at_sample_time do
      sign_in_on_the_page(:lisa)
      [ { myself: "1", children: [ "Chloe" ] }, { children: [ "Chloe" ] } ].each do |who|
        post "#{path}/join", params: { child_names: [ "" ], child_birth_years: [ "" ], **who }
        follow_redirect!
        assert_select "p.web-error", text: Copy.refusal("account_stopped")
        assert_select "details.web-who-children:not([open])"
      end
    end
  end

  test "a refused join comes back as it was sent, so a parent who joins only for a child isn't ticked again" do
    at_sample_time do
      sign_in_on_the_page(:lisa)
      post "#{path}/join", params: { child_names: [ "Mira", "Noah", "" ], child_birth_years: [ "", "2017", "" ] }
      follow_redirect!
      assert_select "p.web-error", text: "Choose Mira's birth year."
      assert_select "input[name=myself]:not([checked])"
      assert_equal [ "Mira", "Noah", nil ], css_select("input[name='child_names[]']").map { _1["value"].presence }
      assert_equal [ "2017" ], css_select("select[name='child_birth_years[]'] option[selected]").map { _1["value"] }

      get path
      assert_empty css_select("input[name='child_names[]']").filter_map { _1["value"].presence }
    end
  end

  test "the form says who in the family has something at the same time, and they can still join" do
    other = make_class(starts_at: "2026-12-17T08:00:00+08:00", title: "Serve clinic")
    said = lambda do
      get path
      css_select("form[action$='/join'] p.web-money").map(&:text).join(" ").scan(/This class overlaps with [^.]*\./)
    end
    at_sample_time do
      sign_in_on_the_page(:lisa)
      assert_empty said.call
      lesson = Lesson.where(payer: users(:lisa), learner: learners(:chloe), status: "confirmed").order(:starts_at).last
      { "2026-12-16 07:00" => [], "2026-12-16 07:30" => [ "This class overlaps with Chloe's lesson with Daniel on Wed 16 Dec, 7:30 to 8:30 am." ], "2026-12-16 10:00" => [] }.each do |at, lines|
        lesson.update_columns(starts_at: t(at), ends_at: t(at) + 1.hour)
        assert_equal lines, said.call, at
      end

      GroupClasses::Join.new(other, users(:lisa), now: Time.current, myself: true).call
      assert_empty said.call
      # With another coach, as nobody can teach two at once.
      other.update_columns(coach_profile_id: coach_profiles(:mei).id, starts_at: @class.starts_at, ends_at: @class.ends_at)
      assert_equal [ "This class overlaps with your place in Serve clinic with #{Copy.first_name(coach_profiles(:mei).user.name)} on Wed 16 Dec, 8:00 to 9:30 am." ], said.call
      post "#{path}/join", params: { myself: "1" }
      assert_equal %w[Lisa], @class.places.confirmed.map { Copy.first_name(_1.learner.name) }
    end
  end

  test "once a child has a place the form ticks the one other child who hasn't, and nobody when several are left" do
    ticked = -> { css_select("form[action$='/join'] input[type=checkbox][checked]").map { _1["value"] } }
    at_sample_time do
      sign_in_on_the_page(:lisa)
      Children.add(users(:lisa), name: "Ethan", birth_year: 2019, now: now)
      get path
      assert_empty ticked.call, "nobody has a place yet"

      post "#{path}/join", params: { children: [ "Chloe" ] }
      get path
      assert_equal %w[Ethan], ticked.call, "only Ethan is left"

      Children.add(users(:lisa), name: "Adam", birth_year: 2018, now: now)
      get path
      assert_empty ticked.call, "Ethan or Adam"
    end
  end

  test "a parent ticks the children they have, one who is in the class has a place, and a refused form keeps the ticks" do
    at_sample_time do
      sign_in_on_the_page(:lisa)
      ethan = Children.add(users(:lisa), name: "Ethan", birth_year: 2019, now: now)
      get path
      assert_equal %w[Chloe Ethan], css_select("input[type=checkbox][name='children[]']:not([checked])").map { _1["value"] }

      post "#{path}/join", params: { children: [ "Ethan" ], child_names: [ "Mira" ], child_birth_years: [ "" ] }
      follow_redirect!
      assert_select "p.web-error", text: "Choose Mira's birth year."
      assert_equal %w[Ethan], css_select("input[name='children[]'][checked]").map { _1["value"] }

      post "#{path}/join", params: { children: [ "Ethan" ], child_names: [ "", "Noah" ], child_birth_years: [ "", "2017" ] }
      assert_equal [ [ "Ethan", 2019 ], [ "Noah", 2017 ] ], @class.places.confirmed.map { [ _1.learner.name, _1.learner.birth_year ] }.sort
      assert_includes @class.places.confirmed.map(&:learner), ethan

      get path
      assert_equal %w[Chloe], css_select("form[action$='/join'] input[name='children[]']").map { _1["value"] }
      assert_select "form[action$='/join'] div.web-toggle", text: /Ethan\s*Has a place/
    end
  end

  test "a parent ticks a child on the waiting list form too" do
    small = make_class(starts_at: "2026-12-17T08:00:00+08:00", capacity: 2)
    %i[marcus priya].each { |who| travel_to(now) { GroupClasses::Join.new(small, users(who), now: now, myself: true).call } }
    at_sample_time do
      sign_in_on_the_page(:lisa)
      get "/g/#{small.display_code}"
      assert_select "form[action$='/wait'] input[name=myself]"
      assert_select "form[action$='/wait'] input[type=checkbox][checked]", 0
      post "/g/#{small.display_code}/wait", params: { way: "tell", children: [ "Chloe" ] }
      assert_equal [ learners(:chloe) ], GroupClassWait.where(group_class: small).map(&:learner)
    end
  end

  test "with a place, the band says Booked, and cancelling it is a Danger tile whose pop-up asks first" do
    at_sample_time do
      sign_in_on_the_page(:lisa)
      post "#{path}/join", params: { child_names: [ "Chloe" ] }
      get path
    end
    chloe = learners(:chloe)
    assert_select ".web-head h1", text: "Your place is booked"
    assert_select ".web-head .web-chip-booked", text: "Booked"
    assert_select ".web-head-about", text: /Daniel Reyes\s*Beginners' clinic/
    assert_select ".web-actions button.web-action-danger[popovertarget=?]", "leave-#{chloe.id}", text: "Cancel Chloe's place"
    assert_select "#leave-#{chloe.id}[popover][role=dialog] h2.web-popover-title", text: "Cancel Chloe's place in this class?"
    assert_select "#leave-#{chloe.id} button.web-button-danger[name=scope][value=this_class]"
  end

  test "Daniel opening his own class's link reads that students join it here, with no form, open or full" do
    small = make_class(capacity: 2, starts_at: "2026-12-17T08:00:00+08:00")
    at_sample_time do
      sign_in_on_the_page(:daniel)
      %i[marcus priya].each { GroupClasses::Join.new(small, users(_1), now: now, myself: true).call }
      [ path, "/g/#{small.display_code}" ].each do |page|
        get page
        assert_select ".web-lines p", text: "This is your own class. Students join here."
        assert_select "form[action$='/join'], form[action$='/wait']", count: 0
      end
    end
  end

  test "a place going to the next in line isn't said to be taken" do
    small = make_class(capacity: 2)
    at_sample_time do
      %i[marcus priya].each { GroupClasses::Join.new(small, users(_1), now: now, myself: true).call }
      GroupClasses::JoinWaitingList.new(small, users(:nina), way: "automatic", now: now, myself: true).call
      small.places.confirmed.first.update!(status: "cancelled", cancelled_at: now)
      get "/g/#{small.display_code}"
      assert_select ".web-lines p", text: "A place has opened, and it goes to the next in line. 1 person is on the waiting list."
    end
  end

  test "someone in line who is away that day reads that they are passed over, not that they are next" do
    small = make_class(capacity: 2)
    at_sample_time do
      %i[nina marcus].each { GroupClasses::Join.new(small, users(_1), now: now, myself: true).call }
      GroupClasses::JoinWaitingList.new(small, users(:lisa), way: "automatic", now: now, myself: true).call
      StudentHoliday.create!(learner: GroupClassWait.sole.learner, set_by: users(:lisa), starts_on: Date.new(2026, 12, 15), ends_on: Date.new(2026, 12, 17))
      sign_in_on_the_page(:lisa)
      get "/g/#{small.display_code}"
      assert_select ".web-box-lead", text: "You're away on Wed 16 Dec, so a place that opens goes to someone else. You keep your place in line in case the holiday changes."
      assert_select "p", text: /next in line|as soon as a place opens and it's your turn/, count: 0
    end
  end

  test "a class Daniel cancelled says so in the band, with no form to join" do
    at_sample_time do
      GroupClasses::Cancel.new(coach, @class, scope: "this_class", now: now, reason: "other", note: "My knee needs a rest.").call
      get path
    end
    assert_select ".web-head h1", text: "Daniel cancelled this class"
    assert_select ".web-head .web-chip-cancelled", text: "Cancelled"
    assert_select "form[action$='/join']", count: 0
  end

  test "a class of an earlier year says its year on its page, in the app and on the page of one its starter cancelled" do
    at_sample_time { GroupClasses::Join.new(@class, users(:priya), now: now, myself: true).call }
    screen = -> { Student::App::ClassScreen.new(@class.reload, users(:priya), now: Time.current).call }
    users(:priya).update!(password: "correct-horse", whatsapp_number: "+6591234567")
    travel_to(t("2026-12-31 20:00")) do
      assert_equal "Wed 16 Dec, 8:00 am", screen.call[:when]
    end
    travel_to(t("2027-01-02 09:00")) do
      sign_in_on_the_page(:priya)
      get path
      assert_select "h1", "This class has ended"
      assert_select "dd", "Wed 16 Dec 2026, 8:00 am"
      assert_equal "Wed 16 Dec 2026, 8:00 am", screen.call[:when]
      @class.update!(started_by: learners(:priya), status: "cancelled", cancelled_reason: "starter", cancelled_at: t("2026-12-14 09:00"))
      get path
      assert_includes css_select("main").text, "You cancelled this class on Mon 14 Dec 2026. Nobody is charged."
    end
  end

  test "Daniel's own class page says students join here, with no form he could only be refused by" do
    users(:daniel).update!(password: "correct-horse", whatsapp_number: "+6591234567")
    at_sample_time do
      sign_in_on_the_page(:daniel)
      get path
      assert_includes css_select("main").text, "This is your own class. Students join here."
      assert_select "form[action$='/join']", count: 0
    end
    travel_to(@class.ends_at + 1.day) do
      get path
      assert_select "h1", "This class has ended"
      assert_no_match(/Ask Daniel/, response.body)
    end
  end
end
