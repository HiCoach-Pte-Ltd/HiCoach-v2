require "test_helper"

# Joining a group class and its waiting list in the app (piece A7, server part): the same services as hicoach.app's
# /g/CODE join and wait. Sat 12 Dec 2026, 8:45 am. Daniel's Beginners' clinic is on Wed 16 Dec at 8:00 am, 1 hour,
# for up to 4 and needing 2; Lisa has a place in it for her daughter Chloe, and adds herself or others.
class StudentGroupClassJoinTest < ActionDispatch::IntegrationTest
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
               min_students: 2, title: "Beginners' clinic",
               rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 },
                        { students: 4, hourly_rate_cents: 5500 } ] }.merge(overrides)
    GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: Time.current).call
  end

  def join_chloe(group_class) = GroupClasses::Join.new(group_class, lisa, now: Time.current, child_names: [ "Chloe" ]).call

  def auth(name)
    users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    super
  end

  def tom
    @tom ||= User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse").tap do |user|
      ParentLinks.accept(ParentLinks.create(lisa, chloe, now: Time.current), user, now: Time.current)
    end
  end

  def tom_headers
    post "/api/v1/sessions", params: { email: tom.email, password: "correct-horse" }, as: :json
    bearer(response.parsed_body.fetch("token"))
  end

  def path(group_class, action = nil) = [ "/api/v1/student/group_classes/#{group_class.id}", action ].compact.join("/")
  def send_join(group_class, who = { myself: true }, headers: auth(:lisa)) = post(path(group_class, "join"), params: who, headers: headers, as: :json)
  def send_wait(group_class, who = { myself: true }, way: "automatic", headers: auth(:lisa))
    post(path(group_class, "wait"), params: who.merge(way: way).compact, headers: headers, as: :json)
  end

  def send_way(group_class, learner, way, headers: auth(:lisa))
    post(path(group_class, "wait_way"), params: { learner_id: learner.id, way: way }.compact, headers: headers, as: :json)
  end

  def place_open = Notification.where(kind: "class_place_open")

  def body = response.parsed_body
  def error = body["error"]
  def class_joined = Notification.where(user: users(:daniel), kind: "class_joined")

  test "the screen says what joining asks, in hicoach.app's words" do
    group_class = make_class
    join_chloe(group_class)
    get path(group_class), headers: auth(:lisa)
    step = body["join"]
    assert_equal [ "#{path(group_class)}/join", "Add to the class", nil ], step.values_at("api_path", "button", "blocked")
    assert_equal [ true, nil ], [ step.key?("ways"), step["ways"] ]
    assert_equal [ "Who is joining?", { "label" => "Me, Lisa Moh", "ticked" => false, "in" => false } ], step["who"].values_at("label", "myself")
    assert_equal [ { "name" => "Chloe", "in" => true } ], step.dig("who", "children")
    assert_equal [ "Add a child", "A child's name", "That child's birth year", 80, 3 ],
                 [ *step.dig("who", "new_child").values_at("button", "name_label", "birth_year_label", "max_length"), step.dig("who", "most_children") ]
    assert_equal [ "Payment comes in a later update: on this test site you join without paying." ], step["lines"]
    assert_nil body["wait"]
  end

  test "the sheet says who has a place already: Chloe for Lisa and for Tom, not a child with none, nor one in line" do
    group_class = make_class(capacity: 2)
    Children.find_or_add(lisa, name: "Ethan", birth_year: 2016, now: Time.current)
    join_chloe(group_class)
    # Tom is Chloe's other parent, not Ethan's.
    { auth(:lisa) => { "Chloe" => true, "Ethan" => false }, tom_headers => { "Chloe" => true } }.each do |headers, expected|
      get path(group_class), headers: headers
      assert_equal expected, body.dig("join", "who", "children").to_h { [ _1["name"], _1["in"] ] }
    end
    get path(group_class), headers: auth(:lisa)
    assert_equal false, body.dig("join", "who", "myself", "in")

    # Full now. Ethan in line is not "in"; Chloe still is.
    GroupClasses::Join.new(group_class, users(:marcus), now: Time.current, myself: true).call
    send_wait(group_class, { child_names: [ "Ethan" ] })
    assert_response :ok
    get path(group_class), headers: auth(:lisa)
    assert_equal({ "Chloe" => true, "Ethan" => false }, body.dig("wait", "who", "children").to_h { [ _1["name"], _1["in"] ] })
  end

  # Chloe comes every week; Ethan has this week's place only, as the waiting list gives one.
  test "a weekly class: one with this week's place only can still join every week, but is in for the waiting list" do
    group_class = make_class(repeats: true, capacity: 3)
    join_chloe(group_class)
    ethan = Children.find_or_add(lisa, name: "Ethan", birth_year: 2016, now: Time.current)
    CoachLock.with(coach) { GroupClasses::TakePlaces.call([ ethan ], payer: lisa, classes: [ group_class ], now: Time.current) }
    get path(group_class), headers: auth(:lisa)
    assert_equal({ "Chloe" => true, "Ethan" => false }, body.dig("join", "who", "children").to_h { [ _1["name"], _1["in"] ] })

    # Marcus takes the last place this week: only the waiting list is offered.
    GroupClasses::Join.new(group_class, users(:marcus), now: Time.current, myself: true).call
    get path(group_class), headers: auth(:lisa)
    assert_nil body["join"]
    assert_equal({ "Chloe" => true, "Ethan" => true }, body.dig("wait", "who", "children").to_h { [ _1["name"], _1["in"] ] })
  end

  test "Lisa adds herself: the place is booked and Daniel is told; sent twice, it answers the same and tells him once" do
    group_class = make_class
    join_chloe(group_class)
    answers = Array.new(2) do
      send_join(group_class)
      assert_response :ok
      body
    end
    assert_equal answers.first, answers.last
    assert_equal [ nil, "joined", "Your places are booked" ], [ body["notice"], *body["group_class"].values_at("state", "title") ]
    assert_equal 2, group_class.reload.joined
    assert_equal 2, class_joined.count
    assert_equal({ "label" => "Me, Lisa Moh", "ticked" => false, "in" => true }, body.dig("group_class", "join", "who", "myself"))
  end

  test "with a card, joining holds it once, even sent twice" do
    group_class = make_class
    give_card(lisa)
    with_payments do |fake|
      join_chloe(group_class)
      get path(group_class), headers: auth(:lisa)
      assert_equal [ "We hold S$60 on your card for each student now. When the class ends you pay the price for the number " \
                     "of students in it, and the rest goes back to your card.", "Paying with Visa ending 4242." ], body.dig("join", "lines")
      2.times do
        send_join(group_class)
        assert_response :ok
      end
      assert_equal [ 6000, 6000 ], fake.held.map(&:last)
    end
    assert_equal 2, group_class.reload.joined
    assert_equal 1, CardPayment.where(group_class_place: group_class.places.where(learner: Learner.find_by!(user: lisa))).count
  end

  test "with no card, the screen and joining both send Lisa to hicoach.app's card page, which comes back to the class" do
    group_class = make_class
    join_chloe(group_class)
    with_payments do
      get path(group_class), headers: auth(:lisa)
      assert_equal [ "To add someone else to the class, add a card first. Nothing is taken when you add it.", "Add a card",
                     "https://hicoach.app/account/card?return_to=/g/#{group_class.display_code}" ],
                   body.dig("join", "blocked").values_at("line", "button", "web_url")
      send_join(group_class)
      assert_response :conflict
      assert_equal [ "card_needed", "Add a card before you join.", "https://hicoach.app/account/card?return_to=%2Fg%2F#{group_class.display_code}" ],
                   error.values_at("code", "message", "web_url")
    end
    assert_equal 1, group_class.reload.joined
  end

  test "a declined card carries the card page too, and nobody has joined" do
    group_class = make_class
    join_chloe(group_class)
    give_card(lisa)
    with_payments do |fake|
      fake.decline_with = "insufficient_funds"
      send_join(group_class)
      assert_response :conflict
      assert_equal [ "card_declined", "Your card was declined, so nobody has joined. Change your card, then join again.",
                     "https://hicoach.app/account/card?return_to=%2Fg%2F#{group_class.display_code}" ], error.values_at("code", "message", "web_url")
    end
    assert_equal 1, group_class.reload.joined
  end

  test "money owed for a lesson is paid on hicoach.app first" do
    group_class = make_class
    join_chloe(group_class)
    give_card(lisa)
    UnpaidCharge.create!(lesson: lessons(:marcus_today), payer: lisa, amount_cents: 8000, reason: "issuer_declined")
    with_payments do
      get path(group_class), headers: auth(:lisa)
      assert_equal [ "You still have something to pay. Pay it before you join.", "See what's owed" ],
                   body.dig("join", "blocked").values_at("line", "button")
      send_join(group_class)
      assert_response :conflict
      assert_equal [ "payment_owed", "You still have something to pay. Pay it on Your card, then join." ], error.values_at("code", "message")
      assert_includes error["web_url"], "https://hicoach.app/account/card?return_to="
    end
  end

  test "the bank wants to approve the hold: hicoach.app's page for the place, and the same again when sent twice" do
    group_class = make_class
    join_chloe(group_class)
    give_card(lisa)
    with_payments do |fake|
      fake.needs_action = true
      2.times do
        send_join(group_class)
        assert_response :conflict
        place = group_class.places.paying.sole
        assert_equal [ "card_needs_approval", "Your bank wants you to approve this payment.",
                       "https://hicoach.app/account/pay/class/#{place.id}?return_to=%2Fg%2F#{group_class.display_code}" ],
                     error.values_at("code", "message", "web_url")
      end
      assert_equal 1, CardPayment.where(group_class_place: group_class.places).count
    end
    assert_equal 1, group_class.reload.joined
  end

  test "joining with two places whose holds the bank approves: approving the first names the next, and the second joins both" do
    group_class = make_class
    join_chloe(group_class)
    give_card(lisa)
    headers = auth(:lisa)
    with_payments do |fake|
      fake.needs_action = true
      send_join(group_class, { myself: true, child_names: [ "Ethan" ], child_birth_years: [ "2016" ] }, headers: headers)
      assert_response :conflict
      first, second = group_class.places.paying.order(:created_at, :id).map { "/api/v1/student/payments/class_places/#{_1.id}" }
      assert_equal "https://hicoach.app#{first.sub('/api/v1/student/payments/class_places', '/account/pay/class')}",
                   error["web_url"].split("?").first

      approve = lambda do |at|
        post "#{at}/setup", headers: headers
        intent = body.dig("session", "intent_id")
        fake.approve(intent)
        # Sent twice, it answers the same.
        2.times.map { post(at, params: { intent_id: intent }, headers: headers, as: :json) && [ response.status, body ] }.uniq.sole
      end
      # The first is held, and nobody has joined yet: the app goes on to the second's approval.
      status, answer = approve.call(first)
      assert_equal [ 200, true, { "api_path" => second } ], [ status, *answer.values_at("done", "next") ]
      assert_match(/\APayment for .* approved\. S\$60 is held on your card, not taken\.\z/, answer["notice"])
      assert_equal 1, group_class.reload.joined
      status, answer = approve.call(second)
      assert_equal [ 200, true, nil ], [ status, *answer.values_at("done", "next") ]
      assert_equal 3, group_class.reload.joined
      assert_equal [ 6000, 6000 ], fake.held.map(&:last)
    end
  end

  test "other refusals are the service's own sentence, and change nothing" do
    group_class = make_class(capacity: 2)
    join_chloe(group_class)
    send_join(group_class, {})
    assert_response :unprocessable_entity
    assert_equal [ "class_who", "Choose who is joining, or type a child's name." ], error.values_at("code", "message")
    send_join(group_class, { myself: true, child_names: [ "Mia" ], child_birth_years: [ "2018" ] })
    assert_response :conflict
    assert_equal [ "class_full", "There aren't enough places left for everyone you added." ], error.values_at("code", "message")
    send_join(group_class, { child_names: [ "Ethan" ] })
    assert_response :unprocessable_entity
    assert_equal "child_birth_year", error["code"]
    assert_equal 1, group_class.reload.joined
  end

  test "a new child is added by name and birth year" do
    group_class = make_class
    join_chloe(group_class)
    send_join(group_class, { child_names: [ "Ethan Moh" ], child_birth_years: [ "2017" ] })
    assert_response :ok
    ethan = Children.named(lisa, "Ethan Moh")
    assert_equal 2017, ethan.birth_year
    assert group_class.places.confirmed.exists?(learner: ethan)
  end

  test "a stranger and the coach are not found, on join, wait and changing the way; nothing is joined" do
    group_class = make_class
    join_chloe(group_class)
    [ :marcus, :daniel ].each do |who|
      send_join(group_class, headers: auth(who))
      assert_response :not_found
      %w[automatic tell].each do |way|
        send_wait(group_class, way: way, headers: auth(who))
        assert_response :not_found
        send_way(group_class, chloe, way, headers: auth(who))
        assert_response :not_found
      end
    end
    assert_equal 1, group_class.reload.joined
    assert_empty GroupClassWait.all
  end

  test "a switched-off account is signed out, on join, wait and changing the way; nothing is joined" do
    group_class = make_class
    join_chloe(group_class)
    headers = auth(:lisa)
    lisa.update_columns(switched_off_at: Time.current)
    [ "join", "wait", "wait_way" ].each do |action|
      post path(group_class, action), params: { myself: true, way: "tell", learner_id: chloe.id }, headers: headers, as: :json
      assert_response :unauthorized
      assert_equal "account_switched_off", error["code"]
    end
    assert_equal 1, group_class.reload.joined
    assert_empty GroupClassWait.all
  end

  test "a full class: Lisa puts herself on the waiting list; sent twice, it answers the same and she is in line once" do
    group_class = make_class(capacity: 2)
    join_chloe(group_class)
    GroupClasses::Join.new(group_class, users(:marcus), now: Time.current, myself: true).call
    get path(group_class), headers: auth(:lisa)
    assert_matches_example "student_group_class_full.json", body
    step = body["wait"]
    assert_equal [ "#{path(group_class)}/wait", "Join the waiting list", nil ], step.values_at("api_path", "button", "blocked")
    assert_equal "Who is joining the waiting list?", step.dig("who", "label")
    assert_includes step["lines"], "Automatic joining stops 3 hours before the class. After that, everyone on the list is told when a place opens."
    assert_equal({ "label" => "When a place opens",
                   "options" => [ { "way" => "automatic", "label" => "Join automatically",
                                    "line" => "You're in the class as soon as a place opens and you're first in line." },
                                  { "way" => "tell", "label" => "Tell me when there's a place",
                                    "line" => "We tell you and everyone else who asked. The first to join the class gets the place." } ] }, step["ways"])

    # No way picked, or one that isn't offered: refused in the service's words, and nobody is in line.
    [ nil, "first" ].each do |way|
      send_wait(group_class, way: way)
      assert_response :unprocessable_content
      assert_equal [ "class_way", %(Choose "Join automatically" or "Tell me when there's a place".) ], error.values_at("code", "message")
    end
    assert_empty GroupClassWait.all

    answers = Array.new(2) do
      send_wait(group_class)
      assert_response :ok
      body
    end
    assert_equal answers.first, answers.last
    assert_equal [ "joined", [ "You're next in line." ] ], [ body.dig("group_class", "state"), body.dig("group_class", "waits").pluck("line") ]
    assert_equal [ [ lisa.id, "automatic" ] ], GroupClassWait.waiting.pluck(:payer_id, :way)
    assert_equal({ "way" => "tell", "button" => %(Change to "Tell me when there's a place"), "api_path" => "#{path(group_class)}/wait_way" },
                 body.dig("group_class", "waits").sole["other_way"])

    send_wait(group_class, { child_names: [ "Chloe" ] })
    assert_response :conflict
    assert_equal [ "class_in_line", "Everyone you added is in the class or on its waiting list already." ], error.values_at("code", "message")
  end

  test "a place that opened is given at once and the card held once; sent twice, it answers the same" do
    group_class = make_class(capacity: 2)
    [ lisa, users(:marcus) ].each { give_card(_1) }
    with_payments do |fake|
      join_chloe(group_class)
      GroupClasses::Join.new(group_class, users(:marcus), now: Time.current, myself: true).call
      GroupClasses::Leave.new(group_class, users(:marcus), learner_id: Learner.find_by!(user: users(:marcus)).id, scope: "this_class",
                              now: Time.current).call
      answers = Array.new(2) do
        send_wait(group_class)
        assert_response :ok
        body
      end
      assert_equal answers.first, answers.last
      assert_equal [ "joined", "Your places are booked" ], body["group_class"].values_at("state", "title")
      lisa_holds = CardPayment.open.where(payer: lisa)
      assert_equal [ 2, 6000 ], [ lisa_holds.count, lisa_holds.where(group_class_place: group_class.places.where.not(learner: chloe)).sole.amount_cents ]
      assert_equal 1, Notification.where(user: lisa, kind: "class_place_given").count
    end
  end

  test "joining automatically with no card sends Lisa to hicoach.app's card page; asking to be told needs none" do
    group_class = make_class(capacity: 2)
    join_chloe(group_class)
    GroupClasses::Join.new(group_class, users(:marcus), now: Time.current, myself: true).call
    with_payments do
      send_wait(group_class, way: "automatic")
      assert_response :conflict
      assert_equal [ "card_needed", "Add a card to join automatically, or pick \"Tell me when there's a place\".",
                     "https://hicoach.app/account/card?return_to=%2Fg%2F#{group_class.display_code}" ], error.values_at("code", "message", "web_url")
      assert_empty GroupClassWait.all

      send_wait(group_class, way: "tell")
      assert_response :ok
    end
    assert_equal "tell", GroupClassWait.sole.way
  end

  test "tell me: sent twice Lisa is in line once; a place that opens is told with nothing held, and she joins like anyone else" do
    group_class = make_class(capacity: 2)
    [ lisa, users(:marcus) ].each { give_card(_1) }
    with_payments do |fake|
      join_chloe(group_class)
      GroupClasses::Join.new(group_class, users(:marcus), now: Time.current, myself: true).call
      held = fake.held.size
      answers = Array.new(2) do
        send_wait(group_class, way: "tell")
        assert_response :ok
        body
      end
      assert_equal answers.first, answers.last
      assert_equal [ [ lisa.id, "tell" ] ], GroupClassWait.waiting.pluck(:payer_id, :way)
      row = body.dig("group_class", "waits").sole
      assert_equal [ "We'll tell you when there's a place.", "automatic", %(Change to "Join automatically") ],
                   [ row["line"], *row["other_way"].values_at("way", "button") ]

      GroupClasses::Leave.new(group_class, users(:marcus), learner_id: Learner.find_by!(user: users(:marcus)).id, scope: "this_class",
                              now: Time.current).call
      2.times { GiveClassPlacesJob.perform_now(group_class.id) }
      assert_equal [ lisa.id ], place_open.pluck(:user_id), "Lisa is told once"
      assert_equal held, fake.held.size, "telling held a card"
      assert_empty group_class.places.where.not(learner: chloe).where.not(payer: users(:marcus)), "telling gave Lisa a place"
      get path(group_class), headers: auth(:lisa)
      assert_equal "There's a place now. Join the class to take it.", body["waits"].sole["line"]
      assert_equal "Add to the class", body.dig("buttons", "join")

      2.times { send_join(group_class) }
      assert_response :ok
      assert_equal [ held + 1, [] ], [ fake.held.size, body.dig("group_class", "waits") ]
      assert_equal "given", GroupClassWait.find_by!(payer: lisa).status
    end
  end

  test "changing the way: Tom changes Chloe's place in line that Lisa made; to automatic with a place open it is hers at once, held once" do
    group_class = make_class(capacity: 2)
    [ lisa, users(:marcus), users(:priya) ].each { give_card(_1) }
    with_payments do |fake|
      %i[marcus priya].each { GroupClasses::Join.new(group_class, users(_1), now: Time.current, myself: true).call }
      GroupClasses::JoinWaitingList.new(group_class, lisa, way: "automatic", now: Time.current, child_names: [ "Chloe" ]).call
      headers = tom_headers
      get path(group_class), headers: headers
      assert_equal [ "Beginners' clinic with Daniel Reyes.",
                     "Chloe is in the class as soon as a place opens and it's their turn, and it's charged to Lisa's card like any class." ], body["lines"]
      assert_includes body["notes"].first["lines"][-2], "After that Lisa pays for the place."
      assert_equal "If weather stops the class, Lisa pays for the time played, rounded up to the next 15 minutes.", body["notes"].first["lines"].last

      answers = Array.new(2) do
        send_way(group_class, chloe, "tell", headers: headers)
        assert_response :ok
        body
      end
      assert_equal [ "Beginners' clinic with Daniel Reyes." ], body.dig("group_class", "lines")
      assert_equal answers.first, answers.last
      assert_equal [ "We'll tell you when there's a place for Chloe. Chloe won't join automatically.", "We'll tell you when there's a place for Chloe." ],
                   [ body["notice"], body.dig("group_class", "waits").sole["line"] ]
      assert_equal "tell", GroupClassWait.sole.way

      [ nil, "first" ].each do |way|
        send_way(group_class, chloe, way, headers: headers)
        assert_response :unprocessable_content
        assert_equal "class_way", error["code"]
      end
      send_way(group_class, learners(:marcus), "tell", headers: headers)
      assert_response :conflict
      assert_equal "class_not_in_line", error["code"]

      # A place opens: Chloe is only told, and Lisa, who put her in line, hears of it. Tom changes her to
      # automatic, twice: the place is hers, on Tom's card, since he picked it, held once.
      give_card(tom)
      GroupClasses::Leave.new(group_class, users(:marcus), learner_id: learners(:marcus).id, scope: "this_class", now: Time.current).call
      GiveClassPlacesJob.perform_now(group_class.id)
      held = fake.held.size
      assert_equal [ "waiting", 1 ], [ GroupClassWait.sole.status, place_open.where(user: lisa).count ]
      answers = Array.new(2) do
        send_way(group_class, chloe, "automatic", headers: headers)
        assert_response :ok
        body
      end
      assert_equal answers.first, answers.last
      assert_equal [ nil, "joined", [] ], [ body["notice"], *body["group_class"].values_at("state", "waits") ]
      assert_equal [ held + 1, tom ], [ fake.held.size, CardPayment.open.find_by!(group_class_place: group_class.places.find_by!(learner: chloe)).payer ]
      assert_equal [ 1, 0 ], [ tom, lisa ].map { Notification.where(user: _1, kind: "class_place_given").count }
      assert_empty CardPayment.where(payer: lisa)
    end
  end

  test "changing to automatic with no card sends Lisa to hicoach.app's card page, and she stays as she was" do
    group_class = make_class(capacity: 2)
    join_chloe(group_class)
    GroupClasses::Join.new(group_class, users(:marcus), now: Time.current, myself: true).call
    send_wait(group_class, way: "tell")
    assert_response :ok
    with_payments do
      send_way(group_class, Learner.find_by!(user: lisa), "automatic")
      assert_response :conflict
      assert_equal [ "card_needed", "https://hicoach.app/account/card?return_to=%2Fg%2F#{group_class.display_code}" ], error.values_at("code", "web_url")
    end
    assert_equal "tell", GroupClassWait.sole.way
  end

  test "changing to automatic with a place open and a declined card says that, not that they join later" do
    group_class = make_class(capacity: 2)
    [ lisa, users(:marcus), users(:priya) ].each { give_card(_1) }
    with_payments do |fake|
      %i[marcus priya].each { GroupClasses::Join.new(group_class, users(_1), now: Time.current, myself: true).call }
      GroupClasses::JoinWaitingList.new(group_class, lisa, way: "tell", now: Time.current, child_names: [ "Chloe" ]).call
      GroupClasses::Leave.new(group_class, users(:marcus), learner_id: learners(:marcus).id, scope: "this_class", now: Time.current).call
      fake.decline_with = "insufficient_funds"
      send_way(group_class, chloe, "automatic")
      assert_response :ok
      assert_equal "A place was open, but the payment couldn't be held, so Chloe didn't get it. Check your card, then join again.", body["notice"]
      assert_equal [ "missed", 1 ], [ GroupClassWait.sole.status, group_class.reload.joined ]
    end
  end

  # Chloe comes every week to a weekly class Lisa pays for, and Lisa gave up this week's place. Tom, Chloe's
  # other parent, adds her back for this week. As on hicoach.app, the one who joins pays: Tom's card is held.
  test "Tom adds Chloe back to this week of her weekly class, paying with his own card as hicoach.app has him do" do
    group_class = make_class(repeats: true)
    give_card(lisa)
    with_payments do |fake|
      join_chloe(group_class)
      GroupClasses::Leave.new(group_class, lisa, learner_id: chloe.id, scope: "this_class", now: Time.current).call
      headers = tom_headers
      get path(group_class), headers: headers
      assert_equal [ "Join the class", [ { "name" => "Chloe", "in" => false } ] ], [ body.dig("join", "button"), body.dig("join", "who", "children") ]

      send_join(group_class, { child_names: [ "Chloe" ] }, headers: headers)
      assert_response :conflict
      assert_equal "card_needed", error["code"]

      give_card(tom)
      get path(group_class), headers: headers
      assert_includes body.dig("join", "lines").first,
                      "Adding Chloe back is for Wed 16 Dec only: you pay for that class, and Lisa still pays for the other weeks."
      send_join(group_class, { child_names: [ "Chloe" ] }, headers: headers)
      assert_response :ok
      series = group_class.group_class_series
      later = GroupClassPlace.confirmed.where(learner: chloe, group_class: series.group_classes.where.not(id: group_class.id))
      assert_equal [ lisa.id, [ lisa.id ], 3 ], [ series.members.confirmed.sole.payer_id, later.pluck(:payer_id).uniq, later.count ]
      ClassPaymentsJob.perform_now # lets Lisa's hold go
      place = group_class.places.confirmed.find_by!(learner: chloe)
      assert_equal [ tom.id, tom.id ], [ place.payer_id, place.card_payments.open.sole.payer_id ]
      assert_equal [ place.card_payments.open.sole.intent_id ], fake.held.map(&:first)
    end
  end

  # The page said "for Wed 16 Dec only"; Lisa ends the weekly class before Tom sends the form. The class isn't in
  # his schedule any more, so nothing happens; with Max, his other child, in it, he gets that one week.
  test "Tom's join says it is for one week, and he never gets more when Lisa ends the weekly class first" do
    group_class = make_class(repeats: true)
    with_payments do |fake|
      give_card(lisa)
      join_chloe(group_class)
      GroupClasses::Leave.new(group_class, lisa, learner_id: chloe.id, scope: "this_class", now: Time.current).call
      headers = tom_headers
      give_card(tom)
      get path(group_class), headers: headers
      assert_equal [ [ chloe.id ], group_class.id ], body["join"].values_at("one_week", "one_week_class")

      week = group_class.group_class_series.group_classes.order(:starts_at).second
      GroupClasses::Leave.new(week, lisa, learner_id: chloe.id, scope: "every_week", now: Time.current).call
      send_join(group_class, { child_names: [ "Chloe" ], one_week: [ chloe.id ], one_week_class: group_class.id }, headers: headers)
      assert_response :not_found
      assert_equal "That class isn't one of yours.", error["message"]
      assert_equal [ 0, [] ], [ GroupClassPlace.confirmed.count, fake.held.reject { |id, _| CardPayment.find_by(intent_id: id).payer == lisa } ]

      GroupClasses::Join.new(group_class, tom, now: Time.current, child_names: [ "Max" ], child_birth_years: [ 2018 ]).call
      send_join(group_class, { child_names: [ "Chloe" ], one_week: [ chloe.id ], one_week_class: group_class.id }, headers: headers)
      assert_response :ok
      assert_equal [ [ group_class.id, tom.id ] ], GroupClassPlace.confirmed.where(learner: chloe).pluck(:group_class_id, :payer_id)
      assert_equal %w[Max], group_class.group_class_series.members.confirmed.map { _1.learner.name }
    end
  end
end
