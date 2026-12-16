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
    GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: now).call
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
    assert_includes response.body, "Lisa Moh and Chloe are in Beginners&#39; clinic on Wed 16 Dec, 8:00 am."
    assert_includes response.body, "2 of 4 taken"
    assert_includes response.body, "Add to the class"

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
    assert_includes response.body, "booking page"
    assert_equal [ "taken", 0 ], [ @class.reload.status, @class.places.count ]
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

  # A class for 2 with Marcus and Priya in it, so it is full.
  def full_small_class
    make_class(capacity: 2).tap do |small|
      %i[marcus priya].each { |user| travel_to(now) { GroupClasses::Join.new(small, users(user), now: now, myself: true).call } }
    end
  end

  def shown = CGI.unescapeHTML(response.body)

  test "a full class's waiting list: the two ways to wait, joining it, where you stand, changing the way, and leaving it" do
    small = full_small_class
    small_path = "/g/#{small.display_code}"
    travel_to(now) { GroupClasses::JoinWaitingList.new(small, users(:nina), now: now, myself: true).call }
    nina = Learner.find_by!(user: users(:nina))

    travel_to(now + 5.minutes) do
      post "#{small_path}/wait", params: { myself: "1", way: "tell_me" }
      assert_redirected_to small_path
      assert_equal 1, GroupClassWait.count, "not without signing in"

      sign_in_on_the_page(:lisa)
      get small_path
      [ "This class is full", "1 person is on the waiting list.", "How the waiting list works", "How do you want to wait?",
        "When a place opens and you're first in line, you're in the class straight away. We'll tell you when it happens.",
        "You aren't in the class until you take the place. Everyone who chose this is told at once, and the first to take it gets it.",
        "Joining automatically stops 3 hours before the class. After that everyone on the list is told when a place opens, and the first to take it gets it.",
        "You can change how you wait, or leave the list, at any time.", "Join the waiting list" ].each { assert_includes shown, _1 }
      # The spec's two names, and neither is picked for her.
      assert_equal [ "Join automatically", "Tell me when there's a place" ],
                   css_select(".web-choices .web-check > span").map { _1.children.first.text.strip }
      assert_select "input[type=radio][name=way][required]", 2
      assert_select "input[name=way][checked]", 0

      post "#{small_path}/wait", params: { myself: "1" }
      follow_redirect!
      assert_includes shown, "Choose how you want to wait: join automatically, or be told when there's a place."
      assert_equal 1, GroupClassWait.count, "not without picking a way"

      post "#{small_path}/wait", params: { myself: "1", way: "automatic" }
      follow_redirect!
      [ "You're on the waiting list", "You join automatically when a place opens. 1 person is ahead of you.",
        "Tell me when there's a place instead", "Leave the waiting list", "Add someone else to the waiting list" ].each { assert_includes shown, _1 }

      get "/home"
      [ "Waiting lists", "Full. You get a place when one opens and you're next." ].each { assert_includes shown, _1 }

      # She would rather be told: the same request sent twice says the same, and she keeps her place in line.
      me = Learner.find_by!(user: users(:lisa))
      2.times do
        post "#{small_path}/waiting_way", params: { learner_id: me.id, way: "tell_me" }
        follow_redirect!
        [ "You're now told when there's a place.", "We'll tell you when there's a place. The first to take it gets it.",
          "Join automatically instead" ].each { assert_includes shown, _1 }
      end
      assert_equal [ [ "tell_me", 1 ] ], GroupClassWait.where(learner: me).pluck(:way, Arel.sql("count(*) over ()"))
      get "/home"
      assert_includes shown, "Full. You're told when a place opens."

      # Not for someone else's place in line, and not a way that doesn't exist.
      post "#{small_path}/waiting_way", params: { learner_id: nina.id, way: "tell_me" }
      follow_redirect!
      assert_includes shown, "That place in line isn't there any more."
      assert_equal "automatic", GroupClassWait.find_by!(learner: nina).way
      post "#{small_path}/waiting_way", params: { learner_id: me.id, way: "soon" }
      follow_redirect!
      assert_includes shown, "Choose how you want to wait"
      post "#{small_path}/take", params: { learner_id: me.id }
      follow_redirect!
      assert_includes shown, "Someone else took the place first. You're still on the waiting list."

      post "#{small_path}/stop_waiting", params: { learner_id: nina.id }
      follow_redirect!
      assert_includes shown, "That place in line isn't there any more."
      post "#{small_path}/stop_waiting", params: { learner_id: me.id }
      follow_redirect!
      assert_includes response.body, "The place in line is given up."
      assert_equal [ users(:nina).id ], GroupClassWait.waiting.pluck(:payer_id)
    end
  end

  test "a place opens for someone who asked to be told: one notice for the family, taking it on the page, and sent twice" do
    small = full_small_class
    small_path = "/g/#{small.display_code}"

    travel_to(now + 5.minutes) do
      sign_in_on_the_page(:lisa)
      post "#{small_path}/wait", params: { myself: "1", child_names: [ "Chloe" ], way: "tell_me" }
      me = Learner.find_by!(user: users(:lisa))
      GroupClasses::Leave.new(small, users(:marcus), learner_id: learners(:marcus).id, scope: "this_class", now: Time.current).call
      GiveClassPlacesJob.perform_now(small.id)

      note = Notification.where(user: users(:lisa), kind: "class_place_open").sole
      assert_equal [ users(:lisa).name, "Chloe" ].sort, note.data["learner_names"].sort
      assert_empty GroupClassPlace.where(learner: [ me, learners(:chloe) ]), "nobody is in the class until the place is taken"

      get small_path
      [ "There's a place for you now. The first to take it gets it.", "There's a place for Chloe now. The first to take it gets it." ]
        .each { assert_includes shown, _1 }
      assert_equal [ "Take the place", "Take the place for Chloe" ], css_select("form[action='#{small_path}/take'] button").map(&:text)
      assert_select "form[action='#{small_path}/waiting_way']", 2

      # Chloe takes it; the same request sent twice says the same and takes no second place.
      2.times do
        post "#{small_path}/take", params: { learner_id: learners(:chloe).id }
        follow_redirect!
        [ "Chloe has the place.", "Daniel has been told. Chloe is in Beginners' clinic on Wed 16 Dec, 8:00 am." ].each { assert_includes shown, _1 }
      end
      assert_equal [ learners(:chloe).id ], GroupClassPlace.confirmed.where(group_class: small, payer: users(:lisa)).pluck(:learner_id)
      assert_equal 2, small.reload.joined
      assert_equal 1, Notification.where(user: users(:daniel), kind: "class_joined", created_at: Time.current..).count

      # The class is full again, so Lisa's own try is too late, and she is still in line.
      post "#{small_path}/take", params: { learner_id: me.id }
      follow_redirect!
      [ "Someone else took the place first. You're still on the waiting list.",
        "We'll tell you when there's a place. The first to take it gets it." ].each { assert_includes shown, _1 }
      assert_equal "waiting", GroupClassWait.find_by!(learner: me).status
    end
  end

  test "changing to join automatically while a place is open gives the place at once" do
    small = full_small_class
    small_path = "/g/#{small.display_code}"

    travel_to(now + 5.minutes) do
      sign_in_on_the_page(:lisa)
      post "#{small_path}/wait", params: { myself: "1", way: "tell_me" }
      me = Learner.find_by!(user: users(:lisa))
      GroupClasses::Leave.new(small, users(:marcus), learner_id: learners(:marcus).id, scope: "this_class", now: Time.current).call

      2.times do
        post "#{small_path}/waiting_way", params: { learner_id: me.id, way: "automatic" }
        follow_redirect!
        [ "You have the place.", "Your place is booked" ].each { assert_includes shown, _1 }
      end
      assert_equal 1, GroupClassPlace.confirmed.where(group_class: small, learner: me).count
      assert_equal 1, Notification.where(user: users(:lisa), kind: "class_place_given").count
    end
  end

  test "inside the last 3 hours the list only tells: no way to pick, and no changing the way" do
    small = full_small_class
    small_path = "/g/#{small.display_code}"
    travel_to(now) { GroupClasses::JoinWaitingList.new(small, users(:nina), now: now, myself: true).call }

    travel_to(t("2026-12-16 05:01")) do
      sign_in_on_the_page(:lisa)
      get small_path
      assert_includes shown, "Joining automatically has stopped, 3 hours before the class. Now everyone on the list is told when a place opens, " \
                             "and the first to take it gets it."
      assert_select "input[type=radio][name=way]", 0
      assert_select "form[action='#{small_path}/wait'] input[type=hidden][name=way][value=tell_me]", 1

      post "#{small_path}/wait", params: { myself: "1", way: "tell_me" }
      follow_redirect!
      assert_includes shown, "We'll tell you when there's a place. The first to take it gets it."
      assert_select "form[action='#{small_path}/waiting_way']", 0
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
      [ -> { get path }, -> { post "#{path}/join", params: { myself: "1" } }, -> { post "#{path}/wait", params: { myself: "1", way: "tell_me" } },
        -> { post "#{path}/waiting_way", params: { learner_id: learners(:chloe).id, way: "tell_me" } },
        -> { post "#{path}/take", params: { learner_id: learners(:chloe).id } } ].each do |ask|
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

  test "one week's place in a weekly class has its own page, where it can be cancelled" do
    first = make_class(repeats: true, capacity: 2)
    series = first.group_class_series
    weekly_path = "/g/#{series.display_code}"
    %i[marcus priya].each { |user| travel_to(now) { GroupClasses::Join.new(first, users(user), now: now, myself: true).call } }
    third = series.group_classes.order(:starts_at).third
    travel_to(now + 5.minutes) do
      # Lisa was on that week's own list (a weekly class has a list for each week) when Priya gave the week up.
      GroupClasses::JoinWaitingList.new(third, users(:lisa), now: Time.current, myself: true).call
      GroupClasses::Leave.new(third, users(:priya), learner_id: learners(:priya).id, scope: "this_class", now: Time.current).call
      GiveClassPlacesJob.perform_now(third.id)
      sign_in_on_the_page(:lisa)

      # The class's link shows the next class, whose list is its own: she joins that one too.
      get weekly_path
      [ "This list is for the class on Wed 16 Dec only. Each week has a list of its own.", "You have a place on Wed 30 Dec." ]
        .each { assert_includes shown, _1 }
      post "#{weekly_path}/wait", params: { myself: "1", way: "automatic" }
      follow_redirect!
      [ "You join automatically when a place opens. You're next in line.", "You have a place on Wed 30 Dec." ].each { assert_includes shown, _1 }
      assert_equal [ first.id ], GroupClassWait.waiting.pluck(:group_class_id)

      week_path = "#{weekly_path}?week=2026-12-30"
      get week_path
      [ "has a place in Beginners' clinic on Wed 30 Dec, 8:00 am, for that week only.", "Cancel your place on Wed 30 Dec?" ].each { assert_includes shown, _1 }
      assert_not_includes shown, "The entire series"

      post "#{weekly_path}/leave", params: { learner_id: Learner.find_by!(user: users(:lisa)).id, scope: "this_class", week: "2026-12-30" }
      assert_equal 1, third.joined
      get "#{weekly_path}?week=nonsense"
      assert_response :ok
    end
  end

  test "joining with nobody named is refused, and so is joining once the class has started" do
    at_sample_time do
      sign_in_on_the_page(:lisa)
      post "#{path}/join", params: { child_names: [ " " ] }
      follow_redirect!
    end
    assert_includes response.body, "Tick yourself, or type a child&#39;s name."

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
        "Just this class is Wed 16 Dec. The entire series is every Wednesday from then on.", "Just this class", "The entire series",
        "Keep the place", "You aren&#39;t charged for cancelling. Daniel is told." ].each { assert_includes response.body, _1 }

      post "#{weekly_path}/leave", params: { learner_id: chloe.id, scope: "this_class" }
      assert_redirected_to weekly_path
      get weekly_path
      [ "The place is cancelled. Daniel has been told.", "Chloe has cancelled Wed 16 Dec and keeps the weeks after it.",
        "Cancel the entire series?", "Yes, cancel the entire series" ].each { assert_includes response.body, _1 }
      assert_equal 3, GroupClassPlace.confirmed.where(learner: chloe, group_class: series.group_classes).count

      post "#{weekly_path}/leave", params: { learner_id: chloe.id, scope: "every_week" }
      get weekly_path
      assert_includes response.body, "The entire series is cancelled. Daniel has been told."
      assert_includes response.body, "Join the class"
    end
    assert_equal 0, GroupClassPlace.confirmed.where(learner: chloe).count
    assert_equal [ "cancelled" ], series.members.pluck(:status)
    assert_equal 2, Notification.where(user: users(:daniel), kind: "class_left").count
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
              "Centre. 3 places are left. See the details and join here: #{shown}"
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
                                   "8:00 am at Kallang Tennis Centre. 3 places are left."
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
  end

  test "signed in, joining is one Paper box: Me as a switch, children in a part that opens, and one button" do
    at_sample_time do
      sign_in_on_the_page(:lisa)
      get path
    end
    assert_select ".web-head-back[href='/lessons']", text: "Lessons"
    assert_select "form.web-box label.web-toggle input[type=checkbox][name=myself][checked]"
    assert_select "form.web-box details.web-who-children:not([open]) summary", text: "Add a child"
    assert_select "form.web-box button[type=submit]", text: "Join the class", count: 1
  end

  test "a refused join says why first on the page, with the children's fields open" do
    at_sample_time do
      sign_in_on_the_page(:lisa)
      post "#{path}/join", params: { child_names: [ " " ] }
      follow_redirect!
    end
    assert_select ".web-detail > p.web-error[role=alert]:first-child", text: "Tick yourself, or type a child's name."
    assert_select "details.web-who-children[open]"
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
    assert_select "#leave-#{chloe.id}[popover] h2.web-popover-title", text: "Cancel Chloe's place in this class?"
    assert_select "#leave-#{chloe.id} button.web-button-danger[name=scope][value=this_class]"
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
end
