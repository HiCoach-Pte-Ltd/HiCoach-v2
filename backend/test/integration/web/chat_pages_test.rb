require "test_helper"

# The student's chat with a coach in a browser, hicoach.app/chat/daniel-reyes (spec, "Chat, 8 Dec 2026").
class WebChatPagesTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

  NOW = "2026-12-12 08:45"
  PATH = "/chat/daniel-reyes".freeze

  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def chat = coach.conversations.find_by(person: lisa)
  def at_sample_time(&) = travel_to(t(NOW), &)

  def sign_in_as(name)
    post "/auth/password", params: { email: users(name).email, password: "correct-horse", return_to: PATH }
  end

  # A chat that already holds messages: [who, text, when].
  def chat_with(*messages)
    conversation = Conversation.create!(coach_profile: coach, person: lisa)
    messages.each do |as, text, at|
      sender = { "coach" => users(:daniel), "student" => lisa, "staff" => users(:nina) }.fetch(as)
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

  test "a link in a message can be tapped: another site asks first and opens in a new tab, HiCoach's own page opens at once" do
    chat_with([ "coach", "Book <b>here</b>: https://hicoach.app/daniel-reyes or see https://example.com/court?a=1&b=2.", "2026-12-12 08:00" ],
              [ "student", "javascript:alert(1)", "2026-12-12 08:05" ])
    sign_in_as(:lisa)
    at_sample_time { get PATH }
    assert_select ".web-msg-text a", count: 2
    assert_select ".web-msg-text a[href='https://hicoach.app/daniel-reyes']:not([target]):not([data-asks])", text: "https://hicoach.app/daniel-reyes"
    assert_select ".web-msg-text a[href='https://example.com/court?a=1&b=2'][target=_blank][rel='noopener noreferrer nofollow'][data-asks]",
                  text: "https://example.com/court?a=1&b=2"
    assert_select ".web-msg-text b", count: 0
    assert_select ".web-msg-bubble", text: "Daniel: Book <b>here</b>: https://hicoach.app/daniel-reyes or see https://example.com/court?a=1&b=2."
  end

  test "signed out, the page asks to sign in and shows no messages; it is kept private" do
    chat_with([ "coach", "See you Saturday.", "2026-12-11 18:00" ])
    at_sample_time { get PATH }
    assert_response :ok
    assert_includes response.body, "Daniel Reyes"
    assert_includes response.body, "Sign in to message Daniel"
    refute_includes response.body, "See you Saturday."
    assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]
    assert_equal "strict-origin", response.headers["Referrer-Policy"]
  end

  test "an address nobody has is not found; one the coach used before forwards" do
    get "/chat/nobody-here"
    assert_response :not_found

    Coach::BookingPage.new(coach).change!("coach-daniel")
    get PATH
    assert_redirected_to "/chat/coach-daniel"
    assert_response :moved_permanently
  end

  # Joshua, 22 Dec 2026: a new chat message is a push only, with no email.
  test "with no phone to tell them, the page says a message sends no email; with one, it doesn't" do
    at_sample_time do
      sign_in_as(:lisa)
      get PATH
      assert_select ".web-chat-foot .web-hint", "HiCoach doesn't email you about new messages. Daniel's replies show here. " \
                                                "To be told at once, get the HiCoach app."
      assert_select ".web-chat-foot .web-hint a[href='https://hicoach.app/get']"

      give_phone(lisa)
      get PATH
      assert_select ".web-chat-foot .web-hint", false
    end
  end

  test "someone without a WhatsApp number is asked for it before the chat" do
    lisa.update!(whatsapp_number: nil)
    at_sample_time do
      sign_in_as(:lisa)
      get PATH
      assert_includes response.body, "Your WhatsApp number"
      refute_includes response.body, "Message Daniel"

      post "#{PATH}/messages", params: { text: "Hello" }
      assert_redirected_to PATH
      get "#{PATH}/messages"
      assert_redirected_to PATH
    end
    assert_nil chat
  end

  test "the first message starts the chat, and the coach hears of it" do
    at_sample_time do
      sign_in_as(:lisa)
      get PATH
      assert_response :ok
      assert_includes response.body, "No messages yet. Ask Daniel a question, or message about a lesson."
      assert_nil chat, "opening the page makes no chat"

      post "#{PATH}/messages", params: { text: "  Hi Daniel, do you teach beginners?  " }
      assert_redirected_to PATH
      follow_redirect!
    end
    assert_includes response.body, "Hi Daniel, do you teach beginners?"
    message = chat.messages.sole
    assert_equal [ "student", lisa.id, "Hi Daniel, do you teach beginners?" ], [ message.sent_by, message.sender_id, message.body ]
    assert_equal t(NOW), chat.waiting_since
    assert_equal 1, Chat::Unread.total_for_coach(coach)
  end

  test "a message tells the coach's open screen" do
    conversation = chat_with([ "coach", "Hi Lisa.", "2026-12-11 18:00" ])
    at_sample_time do
      sign_in_as(:lisa)
      assert_broadcast_on(ChatChannel.broadcasting_for(conversation), { event: "message", by: "student" }) do
        post "#{PATH}/messages", params: { text: "Hi!" }
      end
    end
  end

  test "an empty message, or one too long, comes back with the reason and makes no chat" do
    at_sample_time do
      sign_in_as(:lisa)
      post "#{PATH}/messages", params: { text: "   " }
      assert_response :unprocessable_entity
      assert_includes response.body, "Type a message."

      post "#{PATH}/messages", params: { text: "a" * 2001 }
      assert_response :unprocessable_entity
      assert_includes response.body, "Keep a message to 2,000 characters."
      assert_includes response.body, "a" * 2001, "what was typed is kept"
    end
    assert_nil chat
  end

  test "the chat shows both sides by day, HiCoach by name, and Seen once the coach has read" do
    conversation = chat_with(
      [ "student", "Is Saturday still on if it rains?", "2026-12-11 18:05" ],
      [ "coach", "Yes. If the court is wet I'll message you by 10.", "2026-12-11 18:20" ],
      [ "staff", "Hi both, HiCoach here.", "2026-12-12 08:00" ],
      [ "student", "Great, see you at 11.", "2026-12-12 08:30" ]
    )
    at_sample_time do
      sign_in_as(:lisa)
      get PATH
    end
    assert_response :ok
    [ "Yesterday", "Today", "Is Saturday still on if it rains?", "If the court is wet I&#39;ll message you by 10.",
      "HiCoach", "Hi both, HiCoach here.", "6:20 pm", "Great, see you at 11.", "8:30 am" ].each do |text|
      assert_includes response.body, text
    end
    refute_includes response.body, "Seen"
    refute_includes response.body, users(:nina).name, "which staff member wrote it stays on the server"

    conversation.update!(coach_read_at: t("2026-12-12 08:40"))
    at_sample_time { get PATH }
    assert_includes response.body, "8:30 am · Seen"
  end

  test "Daniel is at the top with the way back to Messages; days are headings and each message says who wrote it" do
    chat_with(
      [ "coach", "Court 2 on Saturday.", "2026-12-11 18:20" ],
      [ "staff", "Hi both, HiCoach here.", "2026-12-12 08:00" ],
      [ "student", "Great, see you at 11.", "2026-12-12 08:30" ]
    )
    at_sample_time do
      sign_in_as(:lisa)
      get PATH
    end
    assert_select "header.web-chat-head" do
      assert_select "a[href='/messages']", text: "Messages"
      assert_select "h1", text: "Daniel Reyes"
    end
    assert_select "a.web-tab[aria-current]", text: /Messages/
    assert_select "h2.web-chat-day", text: "Yesterday"
    assert_select "h2.web-chat-day", text: "Today"
    # The side and colour of a bubble say who wrote it to the eye; a screen reader hears it.
    assert_select ".web-msg:not(.web-msg-mine) .web-msg-bubble", text: "Daniel: Court 2 on Saturday."
    assert_select ".web-msg:not(.web-msg-mine) .web-msg-bubble", text: /\AHiCoach\s*Hi both, HiCoach here.\z/
    assert_select ".web-msg-mine .web-msg-bubble", text: "You: Great, see you at 11."
    # What arrives later is said in a line of its own; the page finds the new ones after the last it had.
    assert_select "#chat-arrived[role=status]:empty"
    assert_select "#chat-messages[data-last=?] .web-msg[data-id]:last-of-type", css_select(".web-msg").last["data-id"]
  end

  test "Book at the top opens the coach's booking page, before the first message too" do
    at_sample_time do
      sign_in_as(:lisa)
      get PATH
    end
    assert_nil chat
    assert_select "header.web-chat-head a[href='/daniel-reyes']", text: "Book a lesson with Daniel"
  end

  test "the box to write in has a label and the send button a name; a refused send points at the reason" do
    at_sample_time do
      sign_in_as(:lisa)
      get PATH
      assert_select "label[for=chat-text]", text: "Message Daniel"
      assert_select "textarea#chat-text[name=text]:not([aria-describedby])"
      assert_select "#chat-write button[type=submit]", text: "Send"

      post "#{PATH}/messages", params: { text: "a" * 2001 }
    end
    assert_select ".web-chat-foot #chat-error[role=alert]", text: "Keep a message to 2,000 characters."
    assert_select "textarea#chat-text[aria-invalid=true][aria-describedby=chat-error]", text: "a" * 2001
  end

  test "Report and Block sit in a menu at the top once there is a chat, and what a report came to shows above the box" do
    at_sample_time do
      sign_in_as(:lisa)
      get PATH
      assert_select "[popovertarget=chat-menu]", count: 0
      assert_select "#chat-menu", count: 0
    end

    chat_with([ "coach", "Hi Lisa.", "2026-12-11 18:00" ])
    at_sample_time do
      get PATH
      assert_select "header.web-chat-head button[popovertarget=chat-menu]", text: "Report or block"
      assert_select "#chat-menu[popover][role=dialog]" do
        assert_select "h2", text: "Report or block"
        assert_select "form[action='#{PATH}/report'] textarea[name=reason]"
        assert_select "form[action='#{PATH}/block'] button", text: "Block Daniel"
      end

      post "#{PATH}/report", params: { reason: "He was rude." }
      follow_redirect!
    end
    assert_select ".web-chat-foot .web-notice[role=status]", text: "Sent to HiCoach. We'll look at this chat."
  end

  # An empty chat has no live ticket to give (the live ticket test), so its page doesn't ask for one
  # until the chat has a message; it used to ask, fail and ask again for as long as it was open.
  test "an empty chat starts listening for the coach only once it has a message" do
    at_sample_time do
      sign_in_as(:lisa)
      get PATH
      assert_includes response.body, "var started = false;"

      chat_with([ "coach", "Hi Lisa.", "2026-12-11 18:00" ])
      get PATH
    end
    assert_includes response.body, "var started = true;"
  end

  test "opening the chat reads it, and the coach's screen is told once" do
    conversation = chat_with([ "coach", "See you Saturday.", "2026-12-11 18:00" ])
    at_sample_time do
      sign_in_as(:lisa)
      assert_broadcast_on(ChatChannel.broadcasting_for(conversation), { event: "read", by: "student" }) { get PATH }
      assert_equal t(NOW), conversation.reload.person_read_at
      # Nothing new: nothing to tell.
      assert_no_broadcasts(ChatChannel.broadcasting_for(conversation)) { get "#{PATH}/messages" }
    end
  end

  test "the open page fetches the messages alone" do
    chat_with([ "coach", "See you Saturday.", "2026-12-11 18:00" ])
    at_sample_time do
      sign_in_as(:lisa)
      get "#{PATH}/messages"
    end
    assert_response :ok
    assert_includes response.body, "See you Saturday."
    assert_includes response.body, 'id="chat-messages"'
    refute_includes response.body, "<html"

    # Signed out since: back to the page, which shows the sign-in.
    delete "/auth", params: { return_to: PATH }
    get "#{PATH}/messages"
    assert_redirected_to PATH
  end

  # Tried in a browser; the words here only keep it from being taken out.
  test "a new message doesn't pull someone who reads further up down to the end" do
    chat_with([ "coach", "Hi Lisa.", "2026-12-11 18:00" ])
    sign_in_as(:lisa)
    get PATH
    assert_select "script", text: /follow = grew && atEnd\(\);.*if \(follow\) toEnd\(\);/m, count: 1
  end

  test "earlier messages come a page at a time" do
    conversation = Conversation.create!(coach_profile: coach, person: lisa)
    start = t("2026-12-10 09:00")
    31.times { |i| Chat::Post.new(conversation, sender: users(:daniel), as: "coach", text: "Note number #{i + 1}.", now: start + i.minutes).call }
    at_sample_time do
      sign_in_as(:lisa)
      get PATH
      assert_includes response.body, "Earlier messages"
      assert_includes response.body, "Note number 31."
      refute_includes response.body, "Note number 1."

      second = conversation.messages.order(:created_at).second
      get PATH, params: { before: second.id }
    end
    assert_includes response.body, "Note number 1."
    refute_includes response.body, "Note number 2."
    assert_includes response.body, "Latest messages"
    refute_includes response.body, "Earlier messages"
  end

  test "a lesson card has Accept, which opens the lesson link; afterwards it says Accepted" do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: coach, payer: lisa, learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    conversation = Conversation.create!(coach_profile: coach, person: lisa)
    message = Chat::LessonCard.new(conversation, lesson_params, sender: users(:daniel), now: t(NOW)).call
    link_path = "/l/#{message.lesson_link.display_code}"

    at_sample_time do
      sign_in_as(:lisa)
      get PATH
      assert_includes response.body, "Chloe&#39;s serve"
      assert_includes response.body, "Wed 16 Dec, 8:00 am"
      assert_includes response.body, "Condo court, East Coast"
      assert_includes response.body, "S$80"
      assert_includes response.body, %(#{link_path}">Accept</a>)
      refute_includes response.body, "Waiting for Lisa to accept"

      post "#{link_path}/confirm"
      get PATH
    end
    assert_includes response.body, "Accepted"
    refute_includes response.body, ">Accept</a>"
    assert_includes response.body, "See the lesson"
  end

  test "a booking page card opens the coach's booking page" do
    conversation = Conversation.create!(coach_profile: coach, person: lisa)
    Chat::Post.new(conversation, sender: users(:daniel), as: "coach", text: "Booking page", card: "booking_page", now: t(NOW)).call
    at_sample_time do
      sign_in_as(:lisa)
      get PATH
    end
    assert_includes response.body, "Book a lesson with Daniel"
    assert_includes response.body, "hicoach.app/daniel-reyes"
    assert_includes response.body, "Open booking page"
  end

  test "the coach's WhatsApp chat is offered only to someone with a chat or a lesson with them" do
    at_sample_time do
      # Ben has no lesson with Daniel.
      sign_in_as(:new_coach)
      get PATH
      refute_includes response.body, "wa.me"

      post "#{PATH}/messages", params: { text: "Hello" }
      get PATH
    end
    assert_includes response.body, "Send a photo or video on WhatsApp"
    assert_includes response.body, "https://wa.me/6591230001"
  end

  test "Report sends the chat to HiCoach with what happened" do
    conversation = chat_with([ "coach", "Hi Lisa.", "2026-12-11 18:00" ])
    at_sample_time do
      sign_in_as(:lisa)
      post "#{PATH}/report", params: { reason: "  " }
      follow_redirect!
      assert_includes response.body, "Say what happened, in up to 500 characters."
      assert_empty conversation.reports

      post "#{PATH}/report", params: { reason: " He was rude about a late payment. " }
      follow_redirect!
    end
    assert_includes response.body, "Sent to HiCoach. We&#39;ll look at this chat."
    report = conversation.reports.sole
    assert_equal [ "student", lisa.id, "He was rude about a late payment." ], [ report.reported_by, report.reporter_id, report.reason ]
    refute conversation.reload.blocked?, "reporting doesn't block"
  end

  test "a page on its way after a form was sent doesn't reload itself for the signal its own block sends" do
    chat_with([ "coach", "Hi Lisa.", "2026-12-11 18:00" ])
    sign_in_as(:lisa)
    get PATH
    assert_select "script", text: /addEventListener\("submit", function \(\) \{ leaving = true.*if \(leaving\) return;/m, count: 1
  end

  # What this does in a browser was tried with a connection that goes silent without closing; the words here only
  # keep it from being taken out.
  test "the open page gives up on a live connection that has gone silent" do
    chat_with([ "coach", "Hi Lisa.", "2026-12-11 18:00" ])
    sign_in_as(:lisa)
    get PATH
    assert_select "script", text: /setTimeout\(lost, 10000\).*socket\.onclose = lost;/m, count: 1
  end

  test "Block stops both sides until the one who blocked unblocks" do
    conversation = chat_with([ "coach", "Hi Lisa.", "2026-12-11 18:00" ])
    at_sample_time do
      sign_in_as(:lisa)
      assert_broadcast_on(ChatChannel.broadcasting_for(conversation), { event: "block", by: "student" }) do
        post "#{PATH}/block"
      end
      follow_redirect!
      assert_includes response.body, "You blocked Daniel. Neither of you can send messages here."
      assert_includes response.body, "Unblock"
      refute_includes response.body, 'name="text"'
      assert conversation.reload.blocked_by_person_at

      # Neither side can send.
      post "#{PATH}/messages", params: { text: "Hello?" }
      assert_response :unprocessable_entity
      assert_includes response.body, "You blocked Daniel. Unblock to send a message."
      assert_raises(Requests::Refused) do
        Chat::Post.new(conversation, sender: users(:daniel), as: "coach", text: "Hello?").call
      end

      delete "#{PATH}/block"
      follow_redirect!
    end
    assert_includes response.body, 'name="text"'
    assert_nil conversation.reload.blocked_by_person_at
  end

  test "a chat the coach blocked says so, and only the coach can lift it" do
    conversation = chat_with([ "coach", "Hi Lisa.", "2026-12-11 18:00" ])
    Chat::Blocks.block(conversation, "coach")
    at_sample_time do
      sign_in_as(:lisa)
      get PATH
      assert_includes response.body, "You can&#39;t send messages in this chat."
      refute_includes response.body, 'name="text"'

      delete "#{PATH}/block"
    end
    assert conversation.reload.blocked_by_coach_at
  end

  test "signing out on hicoach.app closes the open chat's live connection at once" do
    at_sample_time do
      chat_with([ "coach", "Hi Lisa.", "2026-12-11 18:00" ])
      sign_in_as(:lisa)
      assert_broadcast_on("action_cable/#{lisa.to_gid_param}", type: "disconnect", reconnect: true) { delete "/auth" }
      post "#{PATH}/live_ticket"
      assert_response :forbidden
    end
  end

  test "what the open chat asks for in the background leaves the session cookie alone" do
    at_sample_time do
      chat_with([ "coach", "Hi Lisa.", "2026-12-11 18:00" ])
      sign_in_as(:lisa)
      get PATH
      get "#{PATH}/messages"
      assert_response :ok
      assert_not_includes response.headers["Set-Cookie"].to_s, "_hicoach_session"
      post "#{PATH}/live_ticket"
      assert_response :ok
      assert_not_includes response.headers["Set-Cookie"].to_s, "_hicoach_session"
    end
  end

  test "the live ticket opens the connection for the person in the chat only" do
    at_sample_time do
      post "#{PATH}/live_ticket"
      assert_response :forbidden

      sign_in_as(:lisa)
      post "#{PATH}/live_ticket"
      assert_response :not_found, "no chat yet"

      conversation = chat_with([ "coach", "Hi Lisa.", "2026-12-11 18:00" ])
      post "#{PATH}/live_ticket"
      assert_response :ok
      assert_equal conversation.id, response.parsed_body["id"]
      assert_equal lisa, Chat::Live.user_for(response.parsed_body["ticket"])
    end
  end

  # The person at the shared computer next has the ticket the page before asked for.
  { "signing out" => ->(browser) { browser.delete "/auth" },
    "someone signing in after them" => ->(browser) { browser.post "/auth/password", params: { email: "daniel@example.sg", password: "correct-horse", return_to: "/home" } },
    "a new password" => ->(browser) { browser.post "/account/password", params: { current_password: "correct-horse", password: "new-horse-battery" } },
    "staff switching the account off" => ->(browser) { Identity::Access.shut!(browser.users(:lisa), :switched_off_at, now: Time.current) }
  }.each do |what, ending|
    test "#{what} ends a live ticket got just before" do
      at_sample_time do
        chat_with([ "coach", "Hi Lisa.", "2026-12-11 18:00" ])
        sign_in_as(:lisa)
        post "#{PATH}/live_ticket"
        ticket = response.parsed_body["ticket"]
        assert_equal lisa, Chat::Live.user_for(ticket)

        ending.call(self)
        assert_nil Chat::Live.user_for(ticket)
      end
    end
  end

  test "signing out leaves the live ticket of another browser alone" do
    at_sample_time do
      chat_with([ "coach", "Hi Lisa.", "2026-12-11 18:00" ])
      other = open_session
      other.post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: "/home" }
      other.post "#{PATH}/live_ticket"
      ticket = other.response.parsed_body["ticket"]
      sign_in_as(:lisa)
      delete "/auth"
      assert_equal lisa, Chat::Live.user_for(ticket)
    end
  end

  test "the coach's own page tells them to answer in the app" do
    at_sample_time do
      sign_in_as(:daniel)
      get PATH
      assert_response :ok
      assert_includes response.body, "You read and answer in the HiCoach app"

      post "#{PATH}/messages", params: { text: "Hello me" }
      assert_redirected_to PATH
    end
    assert_empty coach.conversations
  end

  test "the booking page and a lesson link offer Message Daniel, with how fast Daniel replies" do
    get "/daniel-reyes"
    assert_includes response.body, %(href="/chat/daniel-reyes")
    assert_includes response.body, "Message Daniel"
    refute_includes response.body, "Usually replies"

    # Five replies, each 20 minutes after the student's message.
    conversation = Conversation.create!(coach_profile: coach, person: lisa)
    5.times do |i|
      asked = t("2026-12-11 12:00") + i.hours
      Chat::Post.new(conversation, sender: lisa, as: "student", text: "Question #{i}", now: asked).call
      Chat::Post.new(conversation, sender: users(:daniel), as: "coach", text: "Answer #{i}", now: asked + 20.minutes).call
    end
    at_sample_time do
      get "/daniel-reyes"
      assert_includes response.body, "Usually replies within 30 minutes"
      get PATH
      assert_includes response.body, "Usually replies within 30 minutes"
    end

    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: coach, payer: lisa, learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    link = LessonLinks::Create.new(coach, lesson_params, now: t(NOW)).call
    at_sample_time { get "/l/#{link.display_code}" }
    assert_includes response.body, %(href="/chat/daniel-reyes")
    assert_includes response.body, "Message Daniel"
  end

  # A browser counts a line break as one character against the box's 2,000 (maxlength) and sends it as two.
  test "a message of 2,000 characters with line breaks, as the box lets her type it, is sent" do
    typed = Array.new(20) { "x" * 99 }.join("\r\n")
    assert_operator typed.gsub("\r\n", "\n").length, :<=, 2_000
    travel_to(t("2026-12-12 08:45")) do
      post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "/home" }
      post "/chat/daniel-reyes/messages", params: { text: typed }
      assert_redirected_to "/chat/daniel-reyes", css_select("#chat-error").text
      post "/chat/daniel-reyes/report", params: { reason: Array.new(10) { "x" * 49 }.join("\r\n") }
      assert_equal Chat::Report::NOTICE, flash[:chat_notice], flash[:chat_error]
    end
  end

  test "a message that comes while someone reads earlier ones stays unread until the latest are open" do
    conversation = Conversation.create!(coach_profile: coach, person: lisa)
    31.times { |i| Chat::Post.new(conversation, sender: users(:daniel), as: "coach", text: "Note #{i + 1}.", now: t("2026-12-10 09:00") + i.minutes).call }
    unread = -> { Chat::Unread.total_for_person(lisa) }
    at_sample_time do
      sign_in_as(:lisa)
      assert_equal 31, unread.call
      get PATH, params: { before: conversation.messages.order(:created_at).second.id }
      assert_equal 31, unread.call
      # The open page asks for the messages alone: they are on the screen, so they are read.
      get "#{PATH}/messages"
      assert_equal 0, unread.call
    end
  end

  test "after she blocked Daniel the menu has no Block any more, and still has Report" do
    chat_with([ "coach", "Hi Lisa.", "2026-12-11 18:00" ])
    at_sample_time do
      sign_in_as(:lisa)
      post "#{PATH}/block"
      follow_redirect!
    end
    assert_select "#chat-menu form[action='#{PATH}/report']", 1
    assert_select "#chat-menu form[action='#{PATH}/block']", 0
  end

  test "someone with a lesson with Daniel has his WhatsApp before the first message" do
    at_sample_time do
      sign_in_as(:lisa)
      get PATH
    end
    assert_nil chat
    assert_select "a[href^='https://wa.me/6591230001']", "Send a photo or video on WhatsApp"
  end
end
