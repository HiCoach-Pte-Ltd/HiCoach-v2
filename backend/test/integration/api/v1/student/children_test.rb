require "test_helper"

# "Your children" in the app (piece A9, server part): hicoach.app/account/children as JSON, through the same
# services (Children, ParentLinks) and sentences. Sat 12 Dec 2026, 8:45 am. Lisa Moh pays for her daughter Chloe,
# born in 2017, who has lessons with Daniel. Tom Lee is Chloe's father; Marcus Tan is from another family.
class StudentChildrenApiTest < ActionDispatch::IntegrationTest
  CHILDREN = "/api/v1/student/children".freeze

  def lisa = users(:lisa)
  def chloe = learners(:chloe)
  def body = response.parsed_body
  def error = body["error"].values_at("code", "message")
  def screen_child(name, screen = body) = screen["children"].find { _1["name"] == name }

  setup { travel_to t("2026-12-12 08:45") }

  def auth(name)
    users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    super
  end

  def tom
    @tom ||= User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse", whatsapp_number: "+6591239876")
  end

  def tom_headers
    post "/api/v1/sessions", params: { email: tom.email, password: "correct-horse" }, as: :json
    bearer(response.parsed_body.fetch("token"))
  end

  # Tom joins as Chloe's parent through Lisa's link.
  def tom_joins = ParentLinks.accept(ParentLinks.create(lisa, chloe, now: Time.current), tom, now: Time.current)

  test "a change of the birth year alone leaves the name as it is now, and the other way round" do
    patch "#{CHILDREN}/#{chloe.id}", params: { birth_year: 2016 }, headers: auth(:lisa), as: :json
    assert_response :ok
    patch "#{CHILDREN}/#{chloe.id}", params: { name: "Chloe M" }, headers: auth(:lisa), as: :json
    assert_response :ok
    assert_equal [ "Chloe M", 2016 ], chloe.reload.values_at(:name, :birth_year)
  end

  test "a name or birth year the other parent changed since is not replaced unseen; an older app that says nothing saves as before" do
    chloe.update!(name: "Chloe Moh", birth_year: 2016)
    patch "#{CHILDREN}/#{chloe.id}", params: { name: "Chloe M", shown_name: "Chloe", birth_year: 2015, shown_birth_year: "2017" },
                                     headers: auth(:lisa), as: :json
    assert_response :conflict
    assert_equal [ "child_changed", "Nothing was done: somebody changed this, after you opened it. The name now: Chloe Moh. The birth year now: 2016." ],
                 response.parsed_body["error"].values_at("code", "message")
    assert_equal [ "Chloe Moh", 2016 ], chloe.reload.values_at(:name, :birth_year)

    patch "#{CHILDREN}/#{chloe.id}", params: { name: "Chloe M" }, headers: auth(:lisa), as: :json
    assert_equal "Chloe M", chloe.reload.name
  end

  test "a child's name sent as a list or an object adds nobody" do
    [ [ "a" ], { "x" => "a" } ].each do |name|
      assert_no_difference -> { Learner.count } do
        post CHILDREN, params: { name: name, birth_year: 2019 }, headers: auth(:lisa), as: :json
      end
      assert_response :unprocessable_entity
      assert_equal "child_name", body["error"]["code"]
    end
  end

  test "Lisa reads the screen with hicoach.app's words: Chloe, her age this year, why she stays, and Add another parent" do
    get CHILDREN, headers: auth(:lisa)
    assert_response :ok
    assert_equal [ "Your children", "Add each child you book lessons for. A coach sees the child's name and the age they reach this year.", nil ],
                 body.values_at("title", "intro", "none_line")
    assert_equal [ 2026, 2009 ], [ body["years"].first, body["years"].last ]
    assert_equal [ 80, "https://hicoach.app/account/children" ], body.values_at("name_max", "web_url")
    assert_equal({ "name" => "Name", "birth_year" => "Birth year", "year_prompt" => "Choose a year", "save" => "Save",
                   "add_title" => "Add a child", "new_name" => "Child's name", "add" => "Add child" }, body["words"])
    assert_equal({ "id" => chloe.id, "name" => "Chloe", "birth_year" => 2017, "age_line" => "9 this year", "years" => (2009..2026).to_a.reverse,
                   "editable" => true, "removable" => false, "remove_label" => nil, "remove_line" => nil,
                   "kept_line" => "Chloe has had a lesson or class booked, so Chloe stays on your list.", "parents_line" => nil, "parents" => [],
                   "add_parent" => { "label" => "Add another parent",
                                     "hint" => "Makes a link to send to the other parent. They sign in, and can then book for Chloe and see and " \
                                               "change Chloe's lessons." },
                   "full_line" => nil, "invite" => nil }, screen_child("Chloe"))
  end

  test "a parent from the old app reads why lessons to come are in their own name, until none is left" do
    intro = -> { get(CHILDREN, headers: auth(:lisa)) && body["intro"] }
    plain = "Add each child you book lessons for. A coach sees the child's name and the age they reach this year."
    moved = "#{plain} Lessons moved from the old HiCoach app stay in your name, also when they're for a child."
    came = ->(table, id) { V1Import.create!(v1_table: table, v1_id: SecureRandom.uuid, v2_table: table, v2_id: id) }
    own = Learner.create!(user: lisa, name: "Lisa Moh")
    lesson = lessons(:chloe_jan_2).tap { _1.update_columns(learner_id: own.id, recurring_series_id: nil, starts_at: 9.days.from_now, ends_at: 9.days.from_now + 1.hour) }
    assert_equal plain, intro.call, "booked here"

    came.("lessons", lesson.id)
    assert_equal moved, intro.call
    lesson.update_columns(learner_id: chloe.id)
    assert_equal plain, intro.call, "a child's own"
    lesson.update_columns(learner_id: own.id, starts_at: 2.hours.ago, ends_at: 1.hour.ago)
    assert_equal plain, intro.call, "over"

    # A week v2 made of a weekly lesson that came over.
    series = recurring_series(:chloe_saturdays)
    Lesson.where(id: lesson.id).update_all(recurring_series_id: series.id, starts_at: 20.days.from_now, ends_at: 20.days.from_now + 1.hour)
    V1Import.where(v2_id: lesson.id).delete_all
    came.("recurring_series", series.id)
    assert_equal moved, intro.call
  end

  test "the example: Tom joined as Chloe's parent, and Ethan has a link open" do
    tom_joins
    ethan = Children.add(lisa, name: "Ethan", birth_year: 2019, now: Time.current)
    ParentLinks.create(lisa, ethan, now: Time.current)
    get CHILDREN, headers: auth(:lisa)
    assert_matches_example "student_children.json", body
    assert_equal [ [ "Chloe", "Parents: you and Tom Lee.", nil ], [ "Ethan", nil, "Send this link to the other parent. It works once, until Sat 19 Dec." ] ],
                 body["children"].map { [ _1["name"], _1["parents_line"], _1.dig("invite", "line") ] }
  end

  test "with no child, the screen says so" do
    get CHILDREN, headers: auth(:marcus)
    assert_equal [ [], "You haven't added a child yet", "Add one below, and you can then book lessons for them." ],
                 body.values_at("children", "none_line", "none_hint")
  end

  test "Lisa adds, changes and removes a child; each answer has hicoach.app's notice and the screen again" do
    post CHILDREN, params: { name: "Ethan", birth_year: 2019 }, headers: auth(:lisa), as: :json
    assert_response :created
    ethan = Learner.find_by!(name: "Ethan")
    assert GuardianLink.exists?(parent: lisa, learner: ethan)
    assert_equal "Ethan is added.", body["notice"]
    assert_equal %w[Chloe Ethan], body.dig("screen", "children").pluck("name")
    assert_equal [ "7 this year", true, "Remove Ethan", nil ], screen_child("Ethan", body["screen"]).values_at("age_line", "removable", "remove_label", "kept_line")
    assert_same_when_sent_again

    # Another birth year is another child of that name, and one added long ago wasn't added just now.
    [ [ 2018, 0.days ], [ 2019, 2.days ] ].each do |year, later|
      travel_to(Time.current + later) do
        post CHILDREN, params: { name: "Ethan", birth_year: year }, headers: auth(:lisa), as: :json
        assert_equal [ "child_twice", "You already have a child called Ethan." ], error
      end
    end

    patch "#{CHILDREN}/#{ethan.id}", params: { name: "Ethan Moh", birth_year: "2018" }, headers: auth(:lisa), as: :json
    assert_response :ok
    assert_equal "Ethan Moh is saved.", body["notice"]
    assert_equal [ "Ethan Moh", 2018 ], [ ethan.reload.name, ethan.birth_year ]

    delete "#{CHILDREN}/#{ethan.id}", headers: auth(:lisa)
    assert_response :ok
    assert_equal "Ethan Moh is removed.", body["notice"]
    assert_equal %w[Chloe], body.dig("screen", "children").pluck("name")
    assert_not Learner.exists?(ethan.id)
  end

  test "refusals answer with the code and hicoach.app's sentence, and change nothing" do
    headers = auth(:lisa)
    [ [ { name: "", birth_year: 2019 }, 422, "child_name", "Type your child's name, up to 80 characters." ],
      [ { name: "Ethan" }, 422, "child_birth_year", "Choose Ethan's birth year." ],
      [ { name: "Ethan", birth_year: 2008 }, 422, "child_birth_year", "Choose Ethan's birth year." ],
      [ { name: "chloe", birth_year: 2018 }, 422, "child_twice", "You already have a child called Chloe." ] ].each do |params, status, *refusal|
      assert_no_difference("Learner.count") { post CHILDREN, params: params, headers: headers, as: :json }
      assert_response status
      assert_equal refusal, error
    end

    patch "#{CHILDREN}/#{chloe.id}", params: { name: "", birth_year: 2017 }, headers: headers, as: :json
    assert_equal [ 422, "child_name" ], [ response.status, body.dig("error", "code") ]
    delete "#{CHILDREN}/#{chloe.id}", headers: headers
    assert_response :conflict
    assert_equal [ "child_in_use", "Chloe has had a lesson or class booked, so Chloe can't be removed." ], error
    assert_equal "Chloe", chloe.reload.name
  end

  test "another family's child is not found, signed out is 401, and a coach with no student side has no children" do
    tom_joins
    paths = [ [ :patch, "#{CHILDREN}/#{chloe.id}" ], [ :delete, "#{CHILDREN}/#{chloe.id}" ], [ :post, "#{CHILDREN}/#{chloe.id}/parent_link" ],
              [ :delete, "#{CHILDREN}/#{chloe.id}/parents/#{tom.id}" ] ]
    [ [ :get, CHILDREN ], [ :post, CHILDREN ], *paths ].each do |verb, path|
      send(verb, path, params: { name: "Mine", birth_year: 2017 }, as: :json)
      assert_response :unauthorized, path
    end

    %i[marcus daniel].each do |who|
      headers = auth(who)
      get CHILDREN, headers: headers
      assert_equal [], body["children"], who
      paths.each do |verb, path|
        send(verb, path, params: { name: "Mine", birth_year: 2017 }, headers: headers, as: :json)
        assert_response :not_found, "#{who} #{path}"
        assert_equal [ "not_found", "That child isn't on your list." ], error
      end
    end
    patch "#{CHILDREN}/nonsense", params: { name: "Mine", birth_year: 2017 }, headers: auth(:lisa), as: :json
    assert_response :not_found
    assert_equal [ "Chloe", 2, 1 ], [ chloe.reload.name, chloe.guardian_links.count, ParentInvite.count ]
  end

  test "a switched-off account's token opens nothing" do
    headers = auth(:lisa)
    lisa.update_columns(switched_off_at: Time.current)
    get CHILDREN, headers: headers
    assert_response :unauthorized
    assert_equal "account_switched_off", body.dig("error", "code")
    assert_no_difference("Learner.count") { post CHILDREN, params: { name: "Ethan", birth_year: 2019 }, headers: headers, as: :json }
    assert_response :unauthorized
  end

  test "Add another parent makes the link to send, and gives the same one while it is open" do
    post "#{CHILDREN}/#{chloe.id}/parent_link", headers: auth(:lisa)
    assert_response :ok
    invite = ParentInvite.sole
    link = { "line" => "Send this link to the other parent. It works once, until Sat 19 Dec.", "url" => invite.url,
             "shown" => WebAddress.shown(invite.url), "expires_at" => "2026-12-19T08:45:00+08:00", "whatsapp_url" => screen_child("Chloe", body["screen"])
             .dig("invite", "whatsapp_url"), "send_label" => "Send on WhatsApp" }
    assert_equal link, body["link"]
    assert_match %r{\Ahttps://hicoach\.app/parent/}, invite.url
    assert_match %r{\Ahttps://wa\.me/\?text=Join%20me%20as%20Chloe}, link["whatsapp_url"]
    assert_equal [ link, nil ], screen_child("Chloe", body["screen"]).values_at("invite", "add_parent")

    post "#{CHILDREN}/#{chloe.id}/parent_link", headers: auth(:lisa)
    assert_equal [ link, 1 ], [ body["link"], ParentInvite.count ]
  end

  test "Tom, the second parent, has what hicoach.app gives him: he changes Chloe and takes her off his list, but can't remove Lisa" do
    tom_joins
    get CHILDREN, headers: tom_headers
    chloe_row = screen_child("Chloe")
    assert_equal [ "Parents: you and Lisa Moh.", [ { "id" => lisa.id, "name" => "Lisa Moh", "removable" => false, "remove_label" => nil, "remove_line" => nil } ] ],
                 chloe_row.values_at("parents_line", "parents")
    assert_equal [ true, "Remove Chloe", "Chloe comes off your list and stays on Lisa Moh's." ],
                 chloe_row.values_at("removable", "remove_label", "remove_line")

    delete "#{CHILDREN}/#{chloe.id}/parents/#{lisa.id}", headers: tom_headers
    assert_response :conflict
    assert_equal [ "parent_remove", "You can only remove a parent you added." ], error

    patch "#{CHILDREN}/#{chloe.id}", params: { name: "Chloe Lee", birth_year: 2017 }, headers: tom_headers, as: :json
    assert_equal "Chloe Lee is saved.", body["notice"]

    delete "#{CHILDREN}/#{chloe.id}", headers: tom_headers
    assert_equal [ "Chloe Lee is removed.", [] ], [ body["notice"], body.dig("screen", "children") ]
    assert_equal [ lisa ], ParentLinks.parents(chloe.reload)
  end

  test "a removed parent keeps the lesson he booked, and sees none of the others" do
    tom_joins
    his = lessons(:chloe_jan_2).tap { _1.update_columns(payer_id: tom.id) }
    assert_operator Family.lessons(tom).count, :>, 1
    delete "#{CHILDREN}/#{chloe.id}/parents/#{tom.id}", headers: auth(:lisa)
    assert_equal [ his ], Family.lessons(tom).to_a

    # Chloe stays on his list, with the reason and nothing to change that would be refused.
    get CHILDREN, headers: tom_headers
    row = screen_child("Chloe")
    assert_equal [ false, "You're no longer Chloe's parent on HiCoach. To book for Chloe or change anything of Chloe's, ask another of Chloe's parents for a link." ],
                 row.values_at("editable", "full_line")
    get CHILDREN, headers: auth(:lisa)
    assert screen_child("Chloe")["editable"]
  end

  test "Lisa removes Tom, who joined through her link; then Chloe is not found for him" do
    tom_joins
    get CHILDREN, headers: auth(:lisa)
    assert_equal [ { "id" => tom.id, "name" => "Tom Lee", "removable" => true, "remove_label" => "Remove Tom Lee as a parent",
                     "remove_line" => "Tom Lee can no longer book for Chloe or see the lessons and classes others book for Chloe. Lessons and class places Tom booked " \
                                      "stay with Tom, who still sees them and pays for them. Tom is told." } ],
                 screen_child("Chloe")["parents"]

    delete "#{CHILDREN}/#{chloe.id}/parents/#{tom.id}", headers: auth(:lisa)
    assert_response :ok
    assert_equal [ "Tom Lee is no longer a parent of Chloe.", [] ], [ body["notice"], screen_child("Chloe", body["screen"])["parents"] ]
    assert Notification.exists?(user: tom, kind: "parent_removed")
    assert_same_when_sent_again
    # Someone who never was a parent of Chloe's, or whom another parent added, isn't named.
    delete "#{CHILDREN}/#{chloe.id}/parents/#{users(:marcus).id}", headers: auth(:lisa)
    assert_equal [ "parent_remove", "You can only remove a parent you added." ], error

    patch "#{CHILDREN}/#{chloe.id}", params: { name: "Chloe Lee", birth_year: 2017 }, headers: tom_headers, as: :json
    assert_response :not_found
  end

  test "a child with 4 parents: no Add another parent, and asking for a link is refused with the limit" do
    3.times do |i|
      parent = User.create!(email: "parent#{i}@example.sg", name: "Parent #{i}", roles: [], password: "correct-horse")
      GuardianLink.create!(parent: parent, learner: chloe)
    end
    GuardianLink.create!(parent: lisa, learner: chloe)
    get CHILDREN, headers: auth(:lisa)
    assert_equal [ nil, "Chloe already has 4 parents, the most a child can have." ], screen_child("Chloe").values_at("add_parent", "full_line")

    post "#{CHILDREN}/#{chloe.id}/parent_link", headers: auth(:lisa)
    assert_response :conflict
    assert_equal [ "parent_limit", "Chloe already has 4 parents, the most a child can have." ], error
    assert_equal 0, ParentInvite.count
  end

  test "a child removed on another device as a link is asked for is not found" do
    ethan = Children.add(lisa, name: "Ethan", birth_year: "2019", now: Time.current)
    headers = auth(:lisa)
    links = ParentLinks.method(:create)
    removed_first = lambda do |user, child, now:|
      Children.remove(user, Learner.find(child.id))
      links.call(user, child, now: now)
    end
    ParentLinks.stub(:create, removed_first) { post "#{CHILDREN}/#{ethan.id}/parent_link", headers: headers }
    assert_response :not_found
    assert_equal [ "not_found", "That child isn't on your list." ], error
  end
end
