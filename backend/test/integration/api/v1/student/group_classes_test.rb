require "test_helper"

# A group class in the app (piece A7, server part): hicoach.app's /g/CODE as JSON, giving up a place and leaving the
# waiting list. Sat 12 Dec 2026, 8:45 am. Daniel's Beginners' clinic is on Wed 16 Dec at 8:00 am, 1 hour, for up to 4
# and needing 2; Lisa has a place in it for her daughter Chloe.
class StudentGroupClassesApiTest < ActionDispatch::IntegrationTest
  include ExampleMatching

  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def chloe = learners(:chloe)

  setup do
    travel_to t("2026-12-12 08:45")
    coach.update!(cancellation_window_hours: 24, cancellation_night_before_minute: nil)
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: coach, payer: lisa, learner: chloe, joined_on: Date.new(2026, 9, 1))
  end

  def make_class(**overrides)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 4,
               min_students: 2, title: "Beginners' clinic", description: "Grips, rallying and serving.", prerequisite: "Bring a racket.",
               rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 },
                        { students: 4, hourly_rate_cents: 5500 } ] }.merge(overrides)
    GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: Time.current).call
  end

  def join(group_class, user = :lisa, **who)
    who = { child_names: [ "Chloe" ] } if who.empty?
    GroupClasses::Join.new(group_class, users(user), now: Time.current, **who).call
  end

  def auth(name)
    users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    super
  end

  def tom_headers
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse")
    ParentLinks.accept(ParentLinks.create(lisa, chloe, now: Time.current), tom, now: Time.current)
    post "/api/v1/sessions", params: { email: tom.email, password: "correct-horse" }, as: :json
    bearer(response.parsed_body.fetch("token"))
  end

  def path(group_class, action = nil) = [ "/api/v1/student/group_classes/#{group_class.id}", action ].compact.join("/")
  def leave(group_class, scope: "this_class", learner: chloe, headers: auth(:lisa))
    post path(group_class, "leave"), params: { learner_id: learner.id, scope: scope }, headers: headers, as: :json
  end
  def body = response.parsed_body
  def class_left = Notification.where(user: users(:daniel), kind: "class_left")

  # The page closes when the family has no place left, so the answer itself has to say it.
  test "money taken early for a place given up: said once, in the answer when the page closes, else on the page" do
    with_payments do |airwallex|
      give_card(lisa)
      { "2026-12-16" => [ chloe ], "2026-12-17" => [ chloe, Learner.find_or_create_by!(user: lisa) { _1.name = lisa.name } ] }.each do |day, learners|
        group_class = make_class(starts_at: "#{day}T08:00:00+08:00")
        place = learners.map { group_class.places.create!(learner: _1, payer: lisa, status: "confirmed") }.first
        intent = Payments::ClassApproval.new(place, lisa, now: Time.current).start.fetch(:intent_id)
        airwallex.intent_becomes(intent, "SUCCEEDED")
        Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: Time.current).call

        money = "The S$60 already taken from your card goes back to it."
        2.times do
          leave(group_class)
          assert_response :ok
          if learners.one?
            assert_nil body.fetch("group_class")
            assert_equal "The place is cancelled. Daniel has been told. #{money}", body["notice"]
          else
            assert_equal "The place is cancelled.", body["notice"]
            assert_equal [ 1, 1 ], [ money, "Daniel has been told." ].map { body.dig("group_class", "lines").join(" ").scan(_1).size }
          end
        end
      end
    end
  end

  test "Lisa reads Chloe's class with hicoach.app's words: the rows, the prices and the question Cancel asks" do
    group_class = make_class
    join(group_class)
    get path(group_class), headers: auth(:lisa)
    assert_response :ok
    assert_matches_example "student_group_class.json", body
    assert_equal [ group_class.id, "joined", false, "Your place is booked", "Wed 16 Dec, 8:00 am" ], body.values_at("id", "state", "weekly", "title", "when")
    assert_equal "daniel-reyes", body.dig("coach", "slug")
    assert_equal [ "Daniel has been told. Chloe is in Beginners' clinic on Wed 16 Dec, 8:00 am." ], body["lines"]
    assert_equal [ [ "When", "Wed 16 Dec, 8:00 am" ], [ "Length", "1 h" ], [ "Place", "Kallang Tennis Centre" ], [ "Places", "1 of 4 taken" ],
                   [ "Price", "S$50 to S$60 each" ] ], body["rows"].map { _1.values_at("label", "value") }
    assert_equal "Grips, rallying and serving.", body["description"]
    assert_equal [ "What each student pays", "Before you join" ], body["notes"].pluck("label")
    assert_includes body.dig("notes", 0, "lines"), "2 students: S$60 each"
    assert_includes body.dig("notes", 0, "lines"), "You pay the price for the number of students in the class when it starts."
    assert_equal [ "Bring a racket." ], body.dig("notes", 1, "lines")
    assert_equal [ { "id" => chloe.id, "name" => "Chloe", "button" => "Cancel Chloe's place", "question" => "Cancel Chloe's place in this class?",
                     "note" => nil, "cost" => nil, "choices" => [ { "scope" => "this_class", "label" => "Yes, cancel the place", "shown_cost" => "0" } ],
                     "keep" => "Keep the place", "line" => "You aren't charged for cancelling. Daniel is told." } ], body["learners"]
    assert_equal({ "join" => "Add to the class", "wait" => nil, "message" => "Message Daniel", "coach_page" => "Daniel's page", "booking_page" => nil }, body["buttons"])
    shown = group_class.url.delete_prefix("https://")
    assert_equal [ "Bring a friend", "3 places are left. Send your friends the link and they can join the class themselves.", "Invite a friend" ],
                 body["invite"].values_at("title", "line", "button")
    assert_equal({ "url" => group_class.url, "shown" => shown, "code" => group_class.display_code, "heading" => "Beginners' clinic with Daniel Reyes",
                   "message" => "I've booked a place in Daniel's group class, Beginners' clinic: Wed 16 Dec, 8:00 am at Kallang Tennis Centre. " \
                                "3 places are left. See the details and join here: #{shown}" }, body.dig("invite", "share"))
    assert_equal [ group_class.url, "https://hicoach.app/chat/daniel-reyes" ], body.values_at("web_url", "chat_url")
  end

  test "the id on the Home and Lessons card opens the class" do
    group_class = make_class
    join(group_class)
    get "/api/v1/student/lessons", headers: auth(:lisa)
    card = body["lessons"].find { _1["kind"] == "group_class" }
    assert_equal [ group_class.id, "booked" ], card.values_at("id", "state")
    get path(group_class), headers: auth(:lisa)
    assert_response :ok
  end

  test "signed out is refused; a stranger, the coach and an id that is no class are not found, on all three" do
    group_class = make_class
    join(group_class)
    get path(group_class)
    assert_response :unauthorized
    [ :marcus, :daniel ].each do |who|
      get path(group_class), headers: auth(who)
      assert_response :not_found
      leave(group_class, headers: auth(who))
      assert_response :not_found
      post path(group_class, "stop_waiting"), params: { learner_id: chloe.id }, headers: auth(who), as: :json
      assert_response :not_found
      post path(group_class, "wait_way"), params: { learner_id: chloe.id, way: "tell" }, headers: auth(who), as: :json
      assert_response :not_found
    end
    get "/api/v1/student/group_classes/nonsense", headers: auth(:lisa)
    assert_response :not_found
    assert_equal "That class isn't one of yours.", response.parsed_body.dig("error", "message")
    assert_equal 1, group_class.joined
  end

  test "a class Daniel hid from Chloe is not found by Lisa, who was in its line, on all three" do
    group_class = make_class(capacity: 2)
    %i[marcus priya].each { join(group_class, _1, myself: true) }
    GroupClasses::JoinWaitingList.new(group_class, lisa, way: "automatic", now: Time.current, child_names: [ "Chloe" ]).call
    GroupClasses::Hiding.new(group_class, now: Time.current).save([ chloe.id ])
    get path(group_class), headers: auth(:lisa)
    assert_response :not_found
    leave(group_class)
    assert_response :not_found
    post path(group_class, "stop_waiting"), params: { learner_id: chloe.id }, headers: auth(:lisa), as: :json
    assert_response :not_found
  end

  test "Tom, Chloe's other parent, reads and gives up the place Lisa booked; then nothing is left for him to read" do
    group_class = make_class
    join(group_class)
    headers = tom_headers
    get path(group_class), headers: headers
    assert_equal [ "joined", "Cancel Chloe's place" ], [ body["state"], body.dig("learners", 0, "button") ]
    leave(group_class, headers: headers)
    assert_response :ok
    assert_equal({ "notice" => "The place is cancelled. Daniel has been told.", "group_class" => nil }, body)
    assert_equal 0, group_class.joined
    get path(group_class), headers: headers
    assert_response :not_found
  end

  test "a place whose hold waits for Lisa's bank: her class has the line and the page to approve it, and Tom's has neither" do
    group_class = make_class
    join(group_class)
    place = group_class.places.sole
    CardPayment.create!(group_class_place: place, payer: lisa, payment_card: give_card(lisa), amount_cents: 6000, status: "needs_action",
                        intent_id: "int_waiting")
    tom = tom_headers
    with_payments do
      get path(group_class), headers: auth(:lisa)
      assert_equal [ { "line" => "Your bank wants you to approve the payment for Chloe's place. Approve it by Tue 15 Dec, 8:00 am, or the " \
                                 "place is given up.",
                       "button" => "Approve the payment", "web_url" => "https://hicoach.app/account/pay/class/#{place.id}" } ], body["approvals"]

      # Chloe's father sees her place, but the payment is Lisa's: nothing for him to approve.
      get path(group_class), headers: tom
      assert_equal [ "joined", [] ], body.values_at("state", "approvals")
    end
  end

  test "leaving in time lets the hold go; sent twice, it answers the same and tells Daniel once" do
    give_card(lisa)
    group_class = make_class
    with_payments do |fake|
      join(group_class)
      assert_equal [ 6000 ], fake.held.map(&:last)
      2.times do
        leave(group_class)
        assert_response :ok
        assert_equal({ "notice" => "The place is cancelled. Daniel has been told.", "group_class" => nil }, body)
      end
      travel_to(t("2026-12-12 08:50"))
      ClassPaymentsJob.perform_now
      assert_empty fake.held
      assert_equal 1, fake.released.size
    end
    assert_equal [ "cancelled", nil ], group_class.places.sole.values_at(:status, :late_charge_cents)
    assert_equal 1, class_left.count
  end

  test "leaving late: the pop-up says what it costs, the place is still paid for, and the page then says so" do
    give_card(lisa)
    give_card(users(:marcus))
    group_class = make_class
    with_payments do |fake|
      join(group_class)
      join(group_class, :marcus, myself: true)
      travel_to(t("2026-12-16 07:00"))
      get path(group_class), headers: auth(:lisa)
      assert_equal "It's less than 24 hours before the class, so you pay S$60 for the place.", body.dig("learners", 0, "cost")
      assert_equal "Daniel is told.", body.dig("learners", 0, "line")

      2.times do
        leave(group_class)
        assert_response :ok
        assert_equal "The place is cancelled. Daniel has been told.", body["notice"]
        screen = body["group_class"]
        assert_equal [ "open", [] ], screen.values_at("state", "learners")
        assert_includes screen["lines"], "Chloe cancelled after free cancellation ended, so you pay S$60 for the place. If the class still fills up, you pay nothing."
      end
      assert_equal 6000, group_class.places.find_by!(learner: chloe).late_charge_cents
      assert_equal 1, Notification.where(user: lisa, kind: "class_late_charge").count
      assert_equal 1, class_left.count
      get path(group_class), headers: auth(:lisa)
      assert_response :ok, "the family still pays, so it keeps the page"

      travel_to(t("2026-12-16 09:00"))
      ClassPaymentsJob.perform_now
      assert_equal [ 6000, 6000 ], fake.captured.map(&:last).sort
    end
  end

  test "a weekly class: just this class keeps the other weeks, the entire series gives them all up, each once" do
    first = make_class(repeats: true)
    series = first.group_class_series
    join(first)
    leave(first)
    # The screen under the notice says it.
    assert_equal "The place on Wed 16 Dec is cancelled.", body["notice"]
    screen = body["group_class"]
    assert_equal "joined", screen["state"]
    assert_includes screen["lines"].first, "Daniel has been told."
    assert_includes screen["lines"].first, "Chloe has cancelled Wed 16 Dec and keeps the other weeks."
    assert_equal [ "Cancel the entire series?", [ { "scope" => "every_week", "label" => "Yes, cancel the entire series", "shown_cost" => "0" } ] ],
                 screen["learners"].first.values_at("question", "choices")
    assert_equal 3, GroupClassPlace.confirmed.where(learner: chloe, group_class: series.group_classes).count

    later = series.group_classes.order(:starts_at).second
    get path(later), headers: auth(:lisa)
    assert_equal [ [ "This class", "Wed 23 Dec" ], "#{series.url}?week=2026-12-23" ],
                 [ body["rows"].second.values_at("label", "value"), body["web_url"] ]
    assert_equal [ "Do you want to cancel just this class, or the entire series?", %w[this_class every_week] ],
                 [ body.dig("learners", 0, "question"), body.dig("learners", 0, "choices").pluck("scope") ]

    # The link's code opens whichever week is next, so nothing is given up by it.
    [ [ "leave", { scope: "this_class" } ], [ "stop_waiting", {} ], [ "wait_way", { way: "tell" } ] ].each do |action, sent|
      post "/api/v1/student/group_classes/#{series.display_code}/#{action}", params: { learner_id: chloe.id, week: "2026-12-16", **sent },
                                                                         headers: auth(:lisa), as: :json
      assert_response :conflict
      assert_equal "class_page_old", body.dig("error", "code")
    end
    assert_equal 3, GroupClassPlace.confirmed.where(learner: chloe, group_class: series.group_classes).count

    2.times do
      leave(first, scope: "every_week")
      assert_response :ok
      assert_equal({ "notice" => "The entire series is cancelled. Daniel has been told.", "group_class" => nil }, body)
    end
    assert_equal 0, GroupClassPlace.confirmed.where(learner: chloe).count
    get path(later), headers: auth(:lisa)
    assert_response :not_found
    assert_equal "You don't have a place in this class any more.", body.dig("error", "message"), "a notice about a week given up since"
    get path(later), headers: auth(:marcus)
    assert_equal "That class isn't one of yours.", body.dig("error", "message")
    assert_equal [ "cancelled" ], series.members.pluck(:status)
    assert_equal 2, class_left.count
  end

  test "opening the page of a place from the waiting list starts the hour to give it up free" do
    group_class = make_class
    join(group_class)
    place = group_class.places.sole.tap { _1.update!(free_from_notice: true) }
    get path(group_class), headers: auth(:lisa)
    assert_equal [ false, Time.current + 1.hour ], [ place.reload.free_from_notice, place.free_until ]
  end

  test "the waiting list: where Chloe stands, leaving it once, and the one ahead stays in line" do
    group_class = make_class(capacity: 2)
    %i[marcus priya].each { join(group_class, _1, myself: true) }
    GroupClasses::JoinWaitingList.new(group_class, users(:nina), way: "automatic", now: Time.current, myself: true).call
    travel_to(t("2026-12-12 08:50"))
    GroupClasses::JoinWaitingList.new(group_class, lisa, way: "automatic", now: Time.current, child_names: [ "Chloe" ]).call

    get "/api/v1/student/lessons", headers: auth(:lisa)
    card = body["lessons"].find { _1["kind"] == "group_class" }
    assert_equal [ group_class.id, "waiting_list" ], card.values_at("id", "state")
    get path(group_class), headers: auth(:lisa)
    assert_equal [ "waiting", "Chloe is on the waiting list" ], body.values_at("state", "title")
    assert_equal [ { "learner_id" => chloe.id, "line" => "1 person is ahead of Chloe.", "button" => "Take Chloe off the waiting list",
                     "other_way" => { "way" => "tell", "button" => %(Change to "Tell me when there's a place" for Chloe),
                                      "api_path" => "#{path(group_class)}/wait_way", "shown" => body.dig("wait", "shown") } } ], body["waits"]
    assert_equal [ nil, "Add someone else to the waiting list" ], body["buttons"].values_at("join", "wait")

    post path(group_class, "stop_waiting"), params: { learner_id: learners(:marcus).id }, headers: auth(:lisa), as: :json
    assert_response :conflict
    assert_equal [ "class_not_in_line", "That place in line isn't there any more." ], body["error"].values_at("code", "message")

    2.times do
      post path(group_class, "stop_waiting"), params: { learner_id: chloe.id }, headers: auth(:lisa), as: :json
      assert_response :ok
      assert_equal({ "notice" => "The place in line is given up.", "group_class" => nil }, body)
    end
    assert_equal [ users(:nina).id ], GroupClassWait.waiting.pluck(:payer_id)
  end

  test "the student who started the class cancels it for everyone, and sent twice it answers the same" do
    group_class = make_class
    join(group_class, :lisa, myself: true)
    group_class.update!(started_by: Learner.find_by!(user: lisa))
    2.times do
      leave(group_class, learner: group_class.started_by)
      assert_response :ok
      assert_equal({ "notice" => "The class on Wed 16 Dec is cancelled for everyone. Daniel has been told.", "group_class" => nil }, body)
    end
    assert_equal [ "cancelled", "starter" ], [ group_class.reload.status, group_class.cancelled_reason ]
    assert_equal 1, class_left.count
  end

  test "a class Daniel cancelled still reads, says why, and is seen; its place can't be given up" do
    group_class = make_class
    join(group_class)
    travel_to(t("2026-12-12 09:00"))
    GroupClasses::Cancel.new(coach, group_class, scope: "this_class", reason: "other", now: Time.current).call
    get path(group_class), headers: auth(:lisa)
    assert_equal [ "cancelled", "Daniel cancelled this class", [] ], body.values_at("state", "title", "rows")
    assert_equal "Beginners' clinic with Daniel Reyes.", body["lines"].first
    assert_includes body["lines"].second, "Nobody is charged."
    assert LessonEvent.for(group_class).exists?(kind: "seen", user: lisa)
    leave(group_class)
    assert_response :conflict
    assert_equal "class_started", body.dig("error", "code")
  end

  # Request limits count in the cache, and tests run with none: this gives the block a real one.
  test "a login may ask 30 times a minute, as on hicoach.app" do
    group_class = make_class
    join(group_class)
    headers = auth(:lisa)
    store = ActiveSupport::Cache::MemoryStore.new
    ActionController::Base.cache_store.stub(:increment, ->(*args, **options) { store.increment(*args, **options) }) do
      30.times { get path(group_class), headers: headers }
      assert_response :ok
      get path(group_class), headers: headers
      assert_response :too_many_requests
    end
  end
end
