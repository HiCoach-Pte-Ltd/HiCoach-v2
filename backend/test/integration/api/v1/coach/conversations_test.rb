require "test_helper"

class CoachConversationsApiTest < ActionDispatch::IntegrationTest
  NOW = "2026-12-12 08:45"

  def daniel = coach_profiles(:daniel)

  def chat_with(user) = Conversation.create!(coach_profile: daniel, person: users(user))

  def say(conversation, as, at, text, sender: nil)
    sender ||= as == "coach" ? users(:daniel) : conversation.person
    Chat::Post.new(conversation, sender: sender, as: as, text: text, now: t(at)).call
  end

  # Lisa asked on Friday evening, Daniel answered, and Lisa wrote again this morning; Daniel wrote to
  # Priya on Wednesday; the chat with Alex is open but empty.
  def sample_chats
    @lisa = chat_with(:lisa)
    say(@lisa, "student", "2026-12-11 18:05", "Hi Daniel, is Saturday's lesson still on if it rains in the morning?")
    say(@lisa, "coach", "2026-12-11 18:20", "Hi Lisa, yes. If the court is wet I'll message you by 10.")
    say(@lisa, "student", "2026-12-12 08:30", "Great, see you at 11.")
    @priya = chat_with(:priya)
    say(@priya, "coach", "2026-12-09 17:00", "Hi Priya, bring the new racket on Monday and we'll try it.")
    @alex = chat_with(:alex)
  end

  def get_at(path, at: NOW, **params)
    travel_to(t(at)) { get path, params: params, headers: auth(:daniel) }
    response.parsed_body
  end

  def post_at(path, at: NOW, **params)
    travel_to(t(at)) { post path, params: params, headers: auth(:daniel), as: :json }
    response.parsed_body
  end

  test "the Messages tab lists the chats, the latest first, with the last message and the unread counts" do
    sample_chats
    body = get_at("/api/v1/coach/conversations")
    assert_response :ok
    assert_matches_example "coach_conversations.json", body
    assert_equal [ { "id" => @lisa.id, "name" => "Lisa Moh", "line" => "Parent of Chloe", "unread" => 1,
                     "last_message" => { "text" => "Great, see you at 11.", "sent_by" => "student", "when" => "8:30 am" } },
                   { "id" => @priya.id, "name" => "Priya Lim", "line" => nil, "unread" => 0,
                     "last_message" => { "text" => "Hi Priya, bring the new racket on Monday and we'll try it.", "sent_by" => "coach",
                                         "when" => "Wed" } } ], body["conversations"]
    assert_nil body["next_page"]
    assert_equal 1, body["unread"]
  end

  test "a parent another parent removed is no longer called the child's parent, nor found by the child's name" do
    sample_chats
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: %w[parent])
    lisas_link = GuardianLink.find_or_create_by!(parent: users(:lisa), learner: learners(:chloe))
    GuardianLink.create!(parent: tom, learner: learners(:chloe))
    line = -> { get_at("/api/v1/coach/conversations")["conversations"].find { _1["name"] == "Lisa Moh" }["line"] }
    assert_equal "Parent of Chloe", line.call

    lisas_link.destroy!
    assert_nil line.call
    assert_empty post_at("/api/v1/coach/conversations/people", query: "chloe")["people"]
    assert_equal [ "Lisa Moh" ], post_at("/api/v1/coach/conversations/people", query: "lisa")["people"].map { _1["name"] }
  end

  test "the list comes a page of 30 at a time" do
    people = 31.times.map { |i| User.create!(email: "student#{i}@example.sg", name: "Student #{i}", roles: %w[student]) }
    people.each_with_index do |person, i|
      chat = Conversation.create!(coach_profile: daniel, person: person)
      Chat::Post.new(chat, sender: person, as: "student", text: "Hello #{i}", now: t("2026-12-11 09:00") + i.minutes).call
    end
    first = get_at("/api/v1/coach/conversations")
    assert_equal [ 30, 2, 31 ], [ first["conversations"].size, first["next_page"], first["unread"] ]
    assert_equal "Student 30", first.dig("conversations", 0, "name")
    second = get_at("/api/v1/coach/conversations", page: 2)
    assert_equal [ [ "Student 0" ], nil ], [ second["conversations"].map { _1["name"] }, second["next_page"] ]
  end

  test "the chat screen: who it is with, the messages oldest first, and Seen under the coach's last one" do
    sample_chats
    say(@lisa, "staff", "2026-12-12 08:40", "Hi both, HiCoach here. Lisa's package was topped up.", sender: users(:other_coach))
    body = get_at("/api/v1/coach/conversations/#{@lisa.id}")
    assert_response :ok
    assert_matches_example "coach_conversation.json", body
    assert_equal({ "id" => @lisa.id, "person_id" => users(:lisa).id, "name" => "Lisa Moh", "line" => "Parent of Chloe",
                   "whatsapp_url" => "https://wa.me/6591230006", "blocked" => nil, "blocked_line" => nil, "can_block" => true,
                   "unread" => 2 }, body["conversation"])
    assert_equal [ nil ], body["messages"].map { _1["card"] }.uniq
    assert_equal [ [ "student", false, nil, "6:05 pm", "Yesterday", false ], [ "coach", true, nil, "6:20 pm", "Yesterday", true ],
                   [ "student", false, nil, "8:30 am", "Today", false ], [ "staff", false, "HiCoach", "8:40 am", "Today", false ] ],
                 body["messages"].map { _1.values_at("sent_by", "mine", "from", "time", "day", "seen") }
    assert_equal "2026-12-11T18:05:00+08:00", body.dig("messages", 0, "sent_at")
    assert_equal "Great, see you at 11.", body.dig("messages", 2, "text")
    assert_nil body["earlier"]
    # Which staff member wrote it stays on the server.
    assert_not_includes response.body, users(:other_coach).id
  end

  test "Seen shows only once the other person has read the coach's last message" do
    sample_chats
    say(@lisa, "coach", "2026-12-12 08:35", "See you there.")
    seen = -> { get_at("/api/v1/coach/conversations/#{@lisa.id}")["messages"].map { _1["seen"] } }
    assert_equal [ false, false, false, false ], seen.call
    @lisa.update!(person_read_at: t("2026-12-12 08:36"))
    assert_equal [ false, false, false, true ], seen.call
    # Someone without a WhatsApp number has no link for the WhatsApp button.
    users(:lisa).update!(whatsapp_number: nil)
    assert_nil get_at("/api/v1/coach/conversations/#{@lisa.id}").dig("conversation", "whatsapp_url")

    # While Lisa blocks the coach her number isn't given; the coach's own block takes nothing away.
    users(:lisa).update!(whatsapp_number: "+6591234567")
    shown = -> { get_at("/api/v1/coach/conversations/#{@lisa.id}")["conversation"].values_at("blocked", "whatsapp_url") }
    @lisa.update!(blocked_by_person_at: t("2026-12-12 08:00"))
    assert_equal [ "by_them", nil ], shown.call
    @lisa.update!(blocked_by_person_at: nil, blocked_by_coach_at: t("2026-12-12 08:00"))
    assert_equal [ "by_you", "https://wa.me/6591234567" ], shown.call
  end

  test "earlier messages come a page of 30 at a time" do
    chat = chat_with(:lisa)
    35.times { |i| say(chat, "student", "2026-12-11 09:00", "Message #{i + 1}") }
    Message.where(conversation: chat).find_each { |m| m.update!(created_at: t("2026-12-11 09:00") + m.body.split.last.to_i.minutes) }
    latest = get_at("/api/v1/coach/conversations/#{chat.id}")
    assert_equal [ "Message 6", "Message 35", 30 ], [ latest["messages"].first["text"], latest["messages"].last["text"], latest["messages"].size ]
    assert_equal latest["messages"].first["id"], latest["earlier"]
    before = get_at("/api/v1/coach/conversations/#{chat.id}", before: latest["earlier"])
    assert_equal [ (1..5).map { "Message #{_1}" }, nil ], [ before["messages"].map { _1["text"] }, before["earlier"] ]
  end

  test "opening a chat marks nothing read; the app says when the coach has read it" do
    sample_chats
    get_at("/api/v1/coach/conversations/#{@lisa.id}")
    assert_equal({ "unread" => 1 }, get_at("/api/v1/coach/conversations/unread"))
    assert_equal({ "unread" => 0 }, post_at("/api/v1/coach/conversations/#{@lisa.id}/read"))
    assert_response :ok
    assert_equal t(NOW), @lisa.reload.coach_read_at
    assert_equal 0, get_at("/api/v1/coach/conversations").dig("conversations", 0, "unread")
    # A message after that is unread again.
    say(@lisa, "student", "2026-12-12 08:50", "One more thing.")
    assert_equal({ "unread" => 1 }, get_at("/api/v1/coach/conversations/unread", at: "2026-12-12 08:51"))
  end

  test "the coach sends a message" do
    sample_chats
    body = post_at("/api/v1/coach/conversations/#{@lisa.id}/messages", text: "  On my way.\n")
    assert_response :created
    assert_equal [ "On my way.", "coach", true, nil, "2026-12-12T08:45:00+08:00", "8:45 am", "Today", false ],
                 body["message"].values_at("text", "sent_by", "mine", "from", "sent_at", "time", "day", "seen")
    message = Message.find(body.dig("message", "id"))
    # Lisa wrote at 8:30 am and Daniel answers at 8:45 am: both before 10 am, so no time is counted.
    assert_equal [ users(:daniel), 0 ], [ message.sender, message.reply_seconds ]
    @lisa.reload
    assert_equal [ t(NOW), t(NOW), nil ], [ @lisa.last_message_at, @lisa.coach_read_at, @lisa.waiting_since ]
    assert_equal 0, get_at("/api/v1/coach/conversations/unread")["unread"]
  end

  test "an empty message, one that is too long and a missing one are refused" do
    sample_chats
    post_at("/api/v1/coach/conversations/#{@lisa.id}/messages", text: "   ")
    assert_response :unprocessable_entity
    assert_equal({ "code" => "invalid_message", "message" => "Type a message." }, response.parsed_body["error"])
    post_at("/api/v1/coach/conversations/#{@lisa.id}/messages", text: "a" * 2001)
    assert_response :unprocessable_entity
    assert_equal "Keep a message to 2,000 characters.", response.parsed_body.dig("error", "message")
    post_at("/api/v1/coach/conversations/#{@lisa.id}/messages")
    assert_response :unprocessable_entity
    assert_equal 3, @lisa.messages.count
  end

  test "another coach's chat is not found" do
    theirs = Conversation.create!(coach_profile: coach_profiles(:mei), person: users(:nina))
    get_at("/api/v1/coach/conversations/#{theirs.id}")
    assert_response :not_found
    assert_equal({ "code" => "not_found", "message" => "That chat isn't one of yours." }, response.parsed_body["error"])
    post_at("/api/v1/coach/conversations/#{theirs.id}/messages", text: "Hello")
    assert_response :not_found
    post_at("/api/v1/coach/conversations/#{theirs.id}/read")
    assert_response :not_found
    get_at("/api/v1/coach/conversations/not-an-id")
    assert_response :not_found
    assert_equal 0, theirs.messages.count
  end

  test "a coach who booked a lesson for themself can't start a chat with themself" do
    own = Lesson.create!(coach_profile: daniel, sport: sports(:tennis), learner: Learner.create!(name: "Daniel Reyes", user: users(:daniel)),
                         payer: users(:daniel), starts_at: t(NOW) + 1.day, ends_at: t(NOW) + 1.day + 1.hour, status: "confirmed",
                         created_via: "student_booking", rate_cents: 8000, cancellation_window_hours: 24, reserved_credit_minutes: 0)
    [ { person_id: users(:daniel).id }, { lesson_id: own.id } ].each do |params|
      post_at("/api/v1/coach/conversations", **params)
      assert_response :unprocessable_entity
      assert_equal({ "code" => "chat_with_yourself", "message" => "You can't start a chat with yourself." }, response.parsed_body["error"])
    end
    assert_not Conversation.exists?(person: users(:daniel))
  end

  test "the coach starts a chat with someone who has a lesson with them, once" do
    body = post_at("/api/v1/coach/conversations", person_id: users(:lisa).id)
    assert_response :created
    chat = Conversation.find_by!(coach_profile: daniel, person: users(:lisa))
    assert_equal [ chat.id, "Lisa Moh", "Parent of Chloe", [], nil ],
                 [ *body["conversation"].values_at("id", "name", "line"), body["messages"], body["earlier"] ]
    again = post_at("/api/v1/coach/conversations", person_id: users(:lisa).id)
    assert_response :ok
    assert_equal chat.id, again.dig("conversation", "id")
    assert_equal 1, Conversation.count
    # An empty chat isn't on the Messages tab yet.
    assert_empty get_at("/api/v1/coach/conversations")["conversations"]
  end

  test "Message on a lesson opens the chat with the one who pays for it" do
    body = post_at("/api/v1/coach/conversations", lesson_id: lessons(:chloe_today).id)
    assert_response :created
    assert_equal "Lisa Moh", body.dig("conversation", "name")
    assert_equal users(:lisa), Conversation.sole.person
  end

  test "a chat can't be started with a stranger, another coach's lesson or nobody" do
    post_at("/api/v1/coach/conversations", person_id: users(:nina).id)
    assert_response :not_found
    post_at("/api/v1/coach/conversations", lesson_id: Lesson.find_by!(coach_profile: coach_profiles(:mei)).id)
    assert_response :not_found
    post_at("/api/v1/coach/conversations")
    assert_response :bad_request
    assert_equal 0, Conversation.count
  end

  test "who the coach can start a chat with: found by their name or their child's" do
    @lisa = chat_with(:lisa)
    body = get_at("/api/v1/coach/conversations/people")
    assert_response :ok
    names = body["people"].map { _1["name"] }
    assert_equal names.sort_by(&:downcase), names
    assert_includes names, "Priya Lim"
    assert_not_includes names, "Nina Park"
    assert_not_includes names, "Daniel Reyes"
    assert_equal [ { "id" => users(:lisa).id, "name" => "Lisa Moh", "line" => "Parent of Chloe", "conversation_id" => @lisa.id } ],
                 get_at("/api/v1/coach/conversations/people", query: " chl ")["people"]
    assert_equal [ "Priya Lim" ], get_at("/api/v1/coach/conversations/people", query: "PRIYA")["people"].map { _1["name"] }
    assert_nil get_at("/api/v1/coach/conversations/people", query: "priya").dig("people", 0, "conversation_id")
  end

  test "a name typed to find someone goes in the body; an app that still puts it in the address gets the same" do
    typed = post_at("/api/v1/coach/conversations/people", query: "PRIYA")
    assert_response :ok
    assert_equal [ "Priya Lim" ], typed["people"].map { _1["name"] }
    assert_equal typed, get_at("/api/v1/coach/conversations/people", query: "PRIYA")
  end

  test "someone whose account is closed or switched off can't be picked, and their chat stays in Messages" do
    say(chat_with(:lisa), "student", "2026-12-11 12:00", "Hello")
    find = -> { get_at("/api/v1/coach/conversations/people")["people"].map { _1["name"] } }
    assert_equal %w[Lisa Priya], find.call.map { _1.split.first } & %w[Lisa Priya]
    users(:lisa).update_columns(closed_at: t("2026-12-11 13:00"))
    users(:priya).update_columns(switched_off_at: t("2026-12-11 13:00"))
    assert_empty find.call.map { _1.split.first } & %w[Lisa Priya]
    assert_equal [ "Lisa Moh" ], get_at("/api/v1/coach/conversations")["conversations"].map { _1["name"] }
  end

  test "someone who bought a package and hasn't booked yet can be written to, and doesn't see the coach's number" do
    buyer = User.create!(email: "wei@example.sg", name: "Wei Ling", roles: %w[student])
    daniel.user.update!(whatsapp_number: "+6591234567")
    give_credit(buyer, 600)
    assert_equal [ "Wei Ling" ], get_at("/api/v1/coach/conversations/people", query: "wei")["people"].map { _1["name"] }
    assert_nil Chat::StudentView.new(daniel, buyer).whatsapp_url
    post_at("/api/v1/coach/conversations", person_id: buyer.id)
    assert_response :created
    assert_equal "https://wa.me/6591234567", Chat::StudentView.new(daniel, buyer).whatsapp_url
  end

  test "people with a lesson link or a class place with the coach can be written to as well" do
    stranger = User.create!(email: "wei@example.sg", name: "Wei Ling", roles: %w[student])
    assert_not Chat::People.new(daniel).include?(stranger)
    lesson = lessons(:chloe_today)
    LessonLink.create!(coach_profile: daniel, lesson: lesson, claimed_by: stranger, claimed_at: t(NOW))
    assert Chat::People.new(daniel).include?(stranger)
  end

  test "two people with the same name say when their last lesson was, on New message and where a student is picked" do
    first, second = 2.times.map { |i| User.create!(email: "wei#{i}@example.sg", name: i.zero? ? "Tan Wei Ming" : "tan wei ming", roles: %w[student]) }
    learners = [ first, second ].map do |person|
      Learner.create!(user: person, name: person.name).tap { daniel.coach_students.create!(payer: person, learner: _1, joined_on: "2026-12-01") }
    end
    lines = lambda do
      [ get_at("/api/v1/coach/conversations/people", query: "wei ming")["people"].to_h { [ _1["id"], _1["line"] ] },
        get_at("/api/v1/coach/students", query: "wei ming")["students"].to_h { [ _1["payer_id"], _1["line"] ] } ].uniq.sole
    end
    assert_equal({ first.id => "No lessons yet", second.id => "No lessons yet" }, lines.call)

    lessons(:chloe_today).dup.tap do |lesson|
      lesson.update!(recurring_series: nil, series_usual_starts_at: nil, payer: first, learner: learners.first, status: "completed", starts_at: t("2026-12-08 11:00"), ends_at: t("2026-12-08 12:00"))
    end
    assert_equal({ first.id => "Last lesson Tue 8 Dec", second.id => "No lessons yet" }, lines.call)

    second.update!(name: "Tan Wei Ling")
    learners.last.update!(name: "Tan Wei Ling")
    assert_equal({ first.id => nil }, lines.call)
  end

  test "two parents with the same name, and a child of the same first name, are told apart too" do
    2.times do |i|
      parent = User.create!(email: "mei#{i}@example.sg", name: "Lim Mei", roles: %w[parent])
      daniel.coach_students.create!(payer: parent, learner: Learner.create!(name: "Ella").tap { GuardianLink.create!(parent: parent, learner: _1) }, joined_on: "2026-12-01")
    end
    assert_equal [ "Parent of Ella · no lessons yet" ], get_at("/api/v1/coach/conversations/people", query: "lim mei")["people"].map { _1["line"] }.uniq
    assert_equal [ "Parent of Ella · no lessons yet" ], get_at("/api/v1/coach/students", query: "lim mei")["students"].map { _1["line"] }.uniq
  end

  test "a list of people cut short says that there are more" do
    asked = { "/api/v1/coach/conversations/people" => "people", "/api/v1/coach/students" => "students" }
    asked.each_key { assert_equal false, get_at(_1)["more"] }
    51.times do |i|
      person = User.create!(email: "many#{i}@example.sg", name: "Many #{i}", roles: %w[student])
      daniel.coach_students.create!(payer: person, learner: Learner.create!(user: person, name: person.name), joined_on: "2026-12-01")
    end
    asked.each do |path, list|
      body = get_at(path, query: "many")
      assert_equal [ 50, true ], [ body[list].size, body["more"] ]
      assert_equal [ 1, false ], get_at(path, query: "many 50").then { [ _1[list].size, _1["more"] ] }
    end
  end

  test "the chats need a coach" do
    get "/api/v1/coach/conversations"
    assert_response :unauthorized
    get "/api/v1/coach/conversations", headers: auth(:lisa)
    assert_response :forbidden
  end

  test "Settings carries the response time once there are 5 replies" do
    assert_nil get_at("/api/v1/coach/settings")["response_time"]
    chat = chat_with(:lisa)
    (1..5).each do |day|
      say(chat, "student", "2026-12-0#{day} 12:00", "Hello")
      say(chat, "coach", "2026-12-0#{day} 12:40", "Hi")
    end
    assert_equal "Usually replies within 1 hour", get_at("/api/v1/coach/settings")["response_time"]
  end
end
