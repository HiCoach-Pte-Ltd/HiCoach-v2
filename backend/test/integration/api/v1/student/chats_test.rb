require "test_helper"

# The student's chat in the app (piece A8, server part): hicoach.app/chat/daniel-reyes as JSON, through the same
# services, so the words and the rules match. Sat 12 Dec 2026, 8:45 am. Lisa books for her daughter Chloe with
# Daniel; Ben Ong has no lesson with him.
class StudentChatsApiTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

  CHATS = "/api/v1/student/chats".freeze
  CHAT = "/api/v1/student/chats/daniel-reyes".freeze

  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def body = response.parsed_body
  def chat_of(person, with: coach) = with.conversations.find_by(person: person)
  def error = body["error"].values_at("code", "message")

  setup { travel_to t("2026-12-12 08:45") }

  def auth(name)
    users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    super
  end

  # A chat that already holds messages: [who, text, when].
  def chat_with(*messages, person: lisa, with: coach)
    conversation = Conversation.create!(coach_profile: with, person: person)
    messages.each do |as, text, at|
      sender = { "coach" => with.user, "student" => person, "staff" => users(:nina) }.fetch(as)
      Chat::Post.new(conversation, sender: sender, as: as, text: text, now: t(at)).call
    end
    conversation
  end

  def lesson_params
    ActionController::Parameters.new(
      student: { learner_id: learners(:chloe).id, payer_id: lisa.id },
      starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: false,
      place_chosen_by: "coach", location_name: "Condo court, East Coast", court_booker: "student", title: "Chloe's serve"
    )
  end

  def send_text(text, path: CHAT, headers: auth(:lisa)) = post("#{path}/messages", params: { text: text }, headers: headers, as: :json)

  test "Lisa's Messages tab: her chats, the latest first, the last line from her side, and what she hasn't read" do
    chat_with([ "student", "Is Saturday still on if it rains?", "2026-12-11 18:05" ], [ "coach", "Bring water.", "2026-12-12 08:30" ],
              [ "staff", "Court 3 today.", "2026-12-12 08:40" ])
    chat_with([ "staff", "Mei is away this week.", "2026-12-10 11:00" ], [ "student", "Thanks.", "2026-12-10 12:00" ],
              with: coach_profiles(:mei))
    Conversation.create!(coach_profile: coach_profiles(:new_coach), person: lisa)

    get CHATS, headers: auth(:lisa)
    assert_response :ok
    assert_matches_example "student_chats.json", body
    assert_equal [ [ "daniel-reyes", "Daniel Reyes", "Daniel", 2 ], [ "mei-tan", "Mei Tan", "Mei", 0 ] ],
                 body["chats"].map { [ *_1["coach"].values_at("slug", "name", "first_name"), _1["unread"] ] }
    assert_equal [ [ "staff", "8:40 am", "HiCoach: Court 3 today." ], [ "student", "Thu", "You: Thanks." ] ],
                 body["chats"].map { _1["last_message"].values_at("sent_by", "when", "preview") }
    assert_equal 2, body["unread"], "a chat nobody has written in isn't listed"

    get "#{CHATS}/unread", headers: auth(:lisa)
    assert_equal({ "unread" => 2 }, body)
    get "/api/v1/student/home", headers: auth(:lisa)
    assert_equal 2, body["unread_messages"]
  end

  test "the chat screen: hicoach.app's words, by day, HiCoach by name, Seen; opening it reads it and tells Daniel" do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: coach, payer: lisa, learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    conversation = chat_with(
      [ "student", "Is Saturday still on if it rains?", "2026-12-11 18:05" ],
      [ "coach", "Yes. If the court is wet I'll message you by 10.", "2026-12-11 18:20" ],
      [ "staff", "Hi both, HiCoach here.", "2026-12-12 08:00" ],
      [ "student", "Great, see you at 11.", "2026-12-12 08:30" ]
    )
    Chat::Post.new(conversation, sender: users(:daniel), as: "coach", text: "Booking page", card: "booking_page", now: t("2026-12-12 08:35")).call
    message = Chat::LessonCard.new(conversation, lesson_params, sender: users(:daniel), now: t("2026-12-12 08:40")).call
    conversation.update!(coach_read_at: t("2026-12-12 08:42"))

    assert_broadcast_on(ChatChannel.broadcasting_for(conversation), { event: "read", by: "student" }) { get CHAT, headers: auth(:lisa) }
    assert_response :ok
    assert_matches_example "student_chat.json", body
    assert_equal [ "daniel-reyes", "Daniel" ], body["coach"].values_at("slug", "first_name")
    assert_equal [ conversation.id, nil, nil, nil, true, nil, "https://wa.me/6591230001", "https://hicoach.app/chat/daniel-reyes" ],
                 body.values_at("conversation_id", "reply_line", "earlier", "blocked", "can_write", "write_line", "whatsapp_url", "web_url")
    assert_equal [ [ "Yesterday", "6:05 pm", "student", true, nil, false ], [ "Yesterday", "6:20 pm", "coach", false, nil, false ],
                   [ "Today", "8:00 am", "staff", false, "HiCoach", false ], [ "Today", "8:30 am", "student", true, nil, true ] ],
                 body["messages"].first(4).map { _1.values_at("day", "time", "sent_by", "mine", "from", "seen") }
    refute_includes response.body, users(:nina).name, "which staff member wrote it stays on the server"

    booking, lesson = body["messages"].last(2).pluck("card")
    assert_equal [ "booking_page", "Book a lesson with Daniel", nil, "https://hicoach.app/daniel-reyes" ], booking.values_at("kind", "title", "code", "web_url")
    assert_equal [ "lesson", "Chloe's serve", [ "Wed 16 Dec, 8:00 am", "Condo court, East Coast", "S$80" ], "open", nil, nil ],
                 lesson.values_at("kind", "title", "lines", "status", "status_line", "lesson_id")
    assert_equal [ message.lesson_link.display_code, message.lesson_link.url ], lesson.values_at("code", "web_url")
    get "/api/v1/student/lesson_links/#{lesson['code']}", headers: auth(:lisa)
    assert_response :ok, "the card's code opens the lesson the coach sent"

    assert_equal t("2026-12-12 08:45"), conversation.reload.person_read_at
    assert_equal 0, Chat::Unread.total_for_person(lisa)
  end

  test "earlier messages come 30 at a time, and a page of them reads nothing" do
    conversation = Conversation.create!(coach_profile: coach, person: lisa)
    31.times { |i| Chat::Post.new(conversation, sender: users(:daniel), as: "coach", text: "Note #{i + 1}.", now: t("2026-12-10 09:00") + i.minutes).call }

    get CHAT, params: { before: conversation.messages.order(:created_at).second.id }, headers: auth(:lisa)
    assert_equal [ [ "Note 1." ], nil ], [ body["messages"].pluck("text"), body["earlier"] ]
    assert_nil conversation.reload.person_read_at

    get CHAT, headers: auth(:lisa)
    assert_equal 30, body["messages"].size
    assert_equal [ "Note 2.", "Note 31." ], [ body["messages"].first["text"], body["messages"].last["text"] ]
    assert_equal conversation.messages.order(:created_at).second.id, body["earlier"]
    assert_equal t("2026-12-12 08:45"), conversation.reload.person_read_at
  end

  test "before the first message there is no chat; the first message makes it, and Daniel hears of it" do
    headers = auth(:new_coach)
    get CHAT, headers: headers
    assert_response :ok
    assert_equal [ nil, [], "No messages yet. Ask Daniel a question, or message about a lesson.", true, nil ],
                 body.values_at("conversation_id", "messages", "empty_line", "can_write", "whatsapp_url"),
                 "Daniel's number is only for someone with a chat or a lesson with him"
    assert_nil chat_of(users(:new_coach)), "opening the screen makes no chat"

    send_text("  Hi Daniel, do you teach beginners?  ", headers: headers)
    assert_response :created
    conversation = chat_of(users(:new_coach))
    assert_equal [ conversation.id, nil, "https://wa.me/6591230001" ], body.values_at("conversation_id", "empty_line", "whatsapp_url")
    assert_equal [ [ "Hi Daniel, do you teach beginners?", true ] ], body["messages"].map { _1.values_at("text", "mine") }
    assert_equal [ "student", users(:new_coach).id ], conversation.messages.sole.then { [ _1.sent_by, _1.sender_id ] }
    assert_equal 1, Chat::Unread.total_for_coach(coach)

    assert_broadcast_on(ChatChannel.broadcasting_for(conversation), { event: "message", by: "student" }) { send_text("Hello?", headers: headers) }
  end

  test "an empty message or one too long is refused with the API's code and sentence, and makes no chat" do
    send_text("   ")
    assert_response :unprocessable_entity
    assert_equal [ "invalid_message", "Type a message." ], error
    send_text("a" * 2001)
    assert_response :unprocessable_entity
    assert_equal [ "invalid_message", "Keep a message to 2,000 characters." ], error
    assert_nil chat_of(lisa)
  end

  test "without a WhatsApp number Lisa reads the chat but can't write, report or block" do
    conversation = chat_with([ "coach", "Hi Lisa.", "2026-12-11 18:00" ])
    headers = auth(:lisa)
    lisa.update!(whatsapp_number: nil)

    get CHAT, headers: headers
    assert_equal [ [ "Hi Lisa." ], false, "Add your WhatsApp number to send messages.", nil, "https://hicoach.app/chat/daniel-reyes" ],
                 [ body["messages"].pluck("text"), *body.values_at("can_write", "write_line", "whatsapp_url", "web_url") ]

    [ -> { send_text("Hello", headers: headers) }, -> { post "#{CHAT}/report", params: { reason: "Rude." }, headers: headers, as: :json },
      -> { post "#{CHAT}/block", headers: headers }, -> { delete "#{CHAT}/block", headers: headers } ].each do |ask|
      ask.call
      assert_response :conflict
      assert_equal [ "number_needed", "Add your WhatsApp number to send messages.", "https://hicoach.app/chat/daniel-reyes" ],
                   body["error"].values_at("code", "message", "web_url")
    end
    assert_equal 1, conversation.messages.count
    assert_empty conversation.reports
    refute conversation.reload.blocked?
  end

  test "Report sends the chat to HiCoach with what happened, with hicoach.app's notice" do
    post "#{CHAT}/report", params: { reason: "Rude." }, headers: auth(:lisa), as: :json
    assert_response :not_found, "there is no chat to report yet"

    conversation = chat_with([ "coach", "Hi Lisa.", "2026-12-11 18:00" ])
    post "#{CHAT}/report", params: { reason: "  " }, headers: auth(:lisa), as: :json
    assert_response :unprocessable_entity
    assert_equal [ "invalid_report", "Say what happened, in up to 500 characters." ], error

    post "#{CHAT}/report", params: { reason: " He was rude about a late payment. " }, headers: auth(:lisa), as: :json
    assert_response :created
    assert_equal({ "notice" => "Sent to HiCoach. We'll look at this chat." }, body)
    report = conversation.reports.sole
    assert_equal [ "student", lisa.id, "He was rude about a late payment." ], [ report.reported_by, report.reporter_id, report.reason ]
    refute conversation.reload.blocked?, "reporting doesn't block"
  end

  test "the same words sent again are one report until HiCoach has dealt with it" do
    conversation = chat_with([ "coach", "Hi Lisa.", "2026-12-11 18:00" ])
    report = lambda do |reason|
      post "#{CHAT}/report", params: { reason: reason }, headers: auth(:lisa), as: :json
      assert_response :created
      assert_equal({ "notice" => "Sent to HiCoach. We'll look at this chat." }, body)
      conversation.reports.count
    end

    assert_equal 1, report.("He was rude.")
    assert_equal 1, report.("He was rude. "), "the answer to the first was lost"
    assert_equal 2, report.("He asked for cash."), "something else happened"

    Chat::Report.call(conversation, reporter: users(:daniel), side: "coach", reason: "He was rude.")
    assert_equal 3, conversation.reports.count, "Daniel's own"

    conversation.reports.find_by!(reporter: lisa, reason: "He was rude.").deal_with!(users(:daniel), now: Time.current)
    assert_equal 4, report.("He was rude."), "it happened again"
  end

  test "Block stops both sides until Lisa unblocks; a block by Daniel only he can lift" do
    conversation = chat_with([ "coach", "Hi Lisa.", "2026-12-11 18:00" ])
    assert_broadcast_on(ChatChannel.broadcasting_for(conversation), { event: "block", by: "student" }) do
      post "#{CHAT}/block", headers: auth(:lisa)
    end
    assert_response :ok
    assert_equal [ "by_you", "You blocked Daniel. Neither of you can send messages here.", false, nil ],
                 body.values_at("blocked", "blocked_line", "can_write", "whatsapp_url")

    send_text("Hello?")
    assert_response :conflict
    assert_equal [ "chat_blocked", "You blocked Daniel. Unblock to send a message." ], error
    assert_raises(Requests::Refused) { Chat::Post.new(conversation, sender: users(:daniel), as: "coach", text: "Hello?").call }

    delete "#{CHAT}/block", headers: auth(:lisa)
    assert_equal [ nil, nil, true ], body.values_at("blocked", "blocked_line", "can_write")

    Chat::Blocks.block(conversation, "coach")
    delete "#{CHAT}/block", headers: auth(:lisa)
    assert_equal [ "by_them", "You can't send messages in this chat.", false ], body.values_at("blocked", "blocked_line", "can_write")
    send_text("Hello?")
    assert_equal [ "chat_blocked", "You can't send messages in this chat." ], error
    assert_equal 1, conversation.messages.count
  end

  test "read marks the open chat read when a message arrives, and says the new total" do
    conversation = chat_with([ "coach", "Hi Lisa.", "2026-12-11 18:00" ])
    chat_with([ "coach", "Hi from Mei.", "2026-12-11 19:00" ], with: coach_profiles(:mei))
    assert_broadcast_on(ChatChannel.broadcasting_for(conversation), { event: "read", by: "student" }) do
      post "#{CHAT}/read", headers: auth(:lisa)
    end
    assert_equal({ "unread" => 1 }, body)
    assert_no_broadcasts(ChatChannel.broadcasting_for(conversation)) { post "#{CHAT}/read", headers: auth(:lisa) }
  end

  test "who may read: signed out is 401, each person sees only their own chat, a coach's own address and an unknown one are not found" do
    chat_with([ "coach", "Hi Lisa, see you Saturday.", "2026-12-11 18:00" ])
    paths = [ [ :get, CHATS ], [ :get, "#{CHATS}/unread" ], [ :get, CHAT ], [ :post, "#{CHAT}/read" ], [ :post, "#{CHAT}/messages" ],
              [ :post, "#{CHAT}/report" ], [ :post, "#{CHAT}/block" ], [ :delete, "#{CHAT}/block" ] ]
    paths.each do |verb, path|
      send(verb, path)
      assert_response :unauthorized, path
    end

    get CHAT, headers: auth(:marcus)
    assert_equal [ nil, [] ], body.values_at("conversation_id", "messages")
    get CHATS, headers: auth(:marcus)
    assert_equal({ "chats" => [], "unread" => 0 }, body)

    paths.drop(2).each do |verb, path|
      send(verb, path, headers: auth(:daniel), params: { text: "Hello me", reason: "Me" }, as: :json)
      assert_response :not_found, path
      assert_equal [ "not_found", "That chat isn't one of yours." ], error
    end
    get CHATS, headers: auth(:daniel)
    assert_equal [], body["chats"], "a coach's own chats are in the coach's API"

    get "#{CHATS}/nobody-here", headers: auth(:lisa)
    assert_response :not_found
    assert_equal 1, coach.conversations.count
  end

  test "an old address answers with the chat under Daniel's current one" do
    conversation = chat_with([ "coach", "Hi Lisa.", "2026-12-11 18:00" ])
    Coach::BookingPage.new(coach).change!("coach-daniel")
    get CHAT, headers: auth(:lisa)
    assert_response :ok
    assert_equal [ conversation.id, "coach-daniel", "https://hicoach.app/chat/coach-daniel" ],
                 [ body["conversation_id"], body.dig("coach", "slug"), body["web_url"] ]
    send_text("Hello", path: CHAT)
    assert_response :created
    assert_equal 2, conversation.messages.count
  end

  test "a coach whose account is switched off: their chat is not found and not listed, and its messages aren't counted" do
    chat_with([ "coach", "Hi Lisa.", "2026-12-11 18:00" ])
    chat_with([ "coach", "Hi from Mei.", "2026-12-11 19:00" ], with: coach_profiles(:mei))
    users(:daniel).update_columns(switched_off_at: Time.current)

    get CHATS, headers: auth(:lisa)
    assert_equal [ [ "mei-tan" ], 1 ], [ body["chats"].map { _1.dig("coach", "slug") }, body["unread"] ]
    get "/api/v1/student/home", headers: auth(:lisa)
    assert_equal 1, body["unread_messages"]
    get CHAT, headers: auth(:lisa)
    assert_response :not_found
    send_text("Are you there?")
    assert_response :not_found
    assert_equal 1, chat_of(lisa).messages.count
  end

  test "an empty chat nobody can write in asks for nothing" do
    Conversation.create!(coach_profile: coach, person: lisa, blocked_by_coach_at: Time.current)
    get CHAT, headers: auth(:lisa)
    assert_equal [ "No messages yet.", false ], body.values_at("empty_line", "can_write")
  end

  test "a lesson's page offers Message only while the chat with its coach can be opened" do
    message = lambda do
      get "/api/v1/student/lessons/#{lessons(:chloe_dec_19).id}", headers: auth(:lisa)
      body["buttons"].fetch("message")
    end
    assert_equal "Message", message.call
    users(:daniel).update_columns(closed_at: Time.current)
    assert_nil message.call, "closed, and they have no chat to read"
    chat_with([ "coach", "Hi Lisa.", "2026-12-11 18:00" ])
    assert_equal "Message", message.call
    assert_nil body["buttons"].fetch("coach_page"), "the coach's page isn't found while the account is shut"
    users(:daniel).update_columns(switched_off_at: Time.current)
    assert_nil message.call
  end

  test "a switched-off person's token opens nothing" do
    chat_with([ "coach", "Hi Lisa.", "2026-12-11 18:00" ])
    headers = auth(:lisa)
    lisa.update_columns(switched_off_at: Time.current)
    get CHATS, headers: headers
    assert_response :unauthorized
    assert_equal "account_switched_off", body.dig("error", "code")
    send_text("Hello", headers: headers)
    assert_response :unauthorized
    assert_equal 1, chat_of(lisa).messages.count
  end

  test "the live connection: Lisa's API ticket opens it and her chat's id subscribes" do
    conversation = chat_with([ "coach", "Hi Lisa.", "2026-12-11 18:00" ])
    headers = auth(:lisa)
    post "/api/v1/live_ticket", headers: headers
    assert_equal lisa, Chat::Live.user_for(body["ticket"])
    get CHAT, headers: headers
    assert Chat::Live.listener?(lisa, Conversation.find(body["conversation_id"]))
    refute Chat::Live.listener?(users(:marcus), conversation)
  end

  # Request limits count in the cache, and tests run with none: this gives the block a real one.
  test "the open chat may be asked again 120 times a minute, apart from the 30 of everything else" do
    chat_with([ "coach", "Hi Lisa.", "2026-12-11 18:00" ])
    headers = auth(:lisa)
    store = ActiveSupport::Cache::MemoryStore.new
    ActionController::Base.cache_store.stub(:increment, ->(*args, **options) { store.increment(*args, **options) }) do
      120.times { get CHAT, headers: headers }
      assert_response :ok
      get CHAT, headers: headers
      assert_response :too_many_requests
      assert_equal "slow_down", body.dig("error", "code")

      30.times { get CHATS, headers: headers }
      assert_response :ok
      get CHATS, headers: headers
      assert_response :too_many_requests
    end
  end
end
