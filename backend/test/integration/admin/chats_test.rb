require "test_helper"
require_relative "admin_test_helper"

# Chats in the admin panel (spec, "Chat, 8 Dec 2026" and "Admin panel sign-in"): the "not answering"
# list, reported chats, every chat, reading one (each opening logged) and a message from HiCoach.
class AdminChatsTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  NOW = "2026-12-12 12:00"

  def coach = coach_profiles(:daniel)
  def at_sample_time(&) = travel_to(t(NOW), &)

  # A chat with Daniel holding messages: [who, text, when].
  def chat_with(person, *messages)
    conversation = Conversation.create!(coach_profile: coach, person: users(person))
    messages.each do |as, text, at|
      sender = as == "coach" ? users(:daniel) : users(person)
      Chat::Post.new(conversation, sender: sender, as: as, text: text, now: t(at)).call
    end
    conversation
  end

  setup { @sam = sign_in_staff }

  test "not answering lists chats whose student has waited 24 hours or more, longest wait first" do
    long = chat_with(:lisa, [ "student", "Can we move Saturday?", "2026-12-10 09:00" ])
    longer = chat_with(:priya, [ "student", "Hello?", "2026-12-09 09:00" ])
    chat_with(:marcus, [ "student", "Thanks!", "2026-12-12 08:00" ])
    chat_with(:alex, [ "student", "Hi", "2026-12-09 09:00" ], [ "coach", "Hi Alex", "2026-12-09 10:00" ])

    at_sample_time { get "/admin/chats" }
    assert_response :ok
    body = response.body
    assert_includes body, "/admin/chats/#{long.id}"
    assert_includes body, "/admin/chats/#{longer.id}"
    assert_operator body.index("/admin/chats/#{longer.id}"), :<, body.index("/admin/chats/#{long.id}")
    assert_not_includes body, users(:marcus).email
    assert_not_includes body, users(:alex).email
  end

  test "not answering lists the lesson requests a coach has left for 24 hours, a weekly lesson once" do
    Lesson.waiting_for_coach.update_all(status: "declined")
    series = RecurringSeries.create!(coach_profile: coach, learner: learners(:chloe), payer: users(:lisa), sport: sports(:tennis),
                                     weekday: 1, start_minute: 600, duration_minutes: 60, starts_on: Date.new(2026, 12, 14), rate_cents: 8000)
    ask = ->(asked, day, **more) do
      create_request(learner: :chloe, payer: users(:lisa), starts_at: t("#{day} 10:00"), ends_at: t("#{day} 11:00"), created_at: t(asked), **more)
    end
    ask.("2026-12-10 09:00", "2026-12-21", recurring_series: series, series_usual_starts_at: t("2026-12-21 10:00"))
    first_week = ask.("2026-12-10 09:00", "2026-12-14", recurring_series: series, series_usual_starts_at: t("2026-12-14 10:00"))
    one_off = ask.("2026-12-11 12:00", "2026-12-18")
    ask.("2026-12-11 12:01", "2026-12-19")
    ask.("2026-12-09 09:00", "2026-12-20").update!(status: "confirmed")

    at_sample_time { get "/admin/chats" }
    assert_response :ok
    links = css_select("section[aria-labelledby=requests-waiting] tbody a[href^='/admin/lessons/']").map { _1["href"] }
    assert_equal [ first_week, one_off ].map { "/admin/lessons/#{_1.id}" }, links, "longest wait first"
    assert_select ".admin-tabs a.is-current .admin-count", "2"

    Lesson.waiting_for_coach.update_all(status: "declined")
    at_sample_time { get "/admin/chats" }
    assert_select "section[aria-labelledby=requests-waiting] .admin-empty", "No coach has left a lesson request for 24 hours."
  end

  test "opening a chat logs who opened it and when, then shows every message with who sent it" do
    chat = chat_with(:lisa, [ "coach", "See you Saturday.", "2026-12-10 18:00" ], [ "student", "Great", "2026-12-10 18:05" ])

    at_sample_time { get "/admin/chats/#{chat.id}" }
    assert_response :ok
    opening = ChatOpening.sole
    assert_equal [ @sam, chat, t(NOW) ], [ opening.staff, opening.conversation, opening.opened_at ]
    assert_includes response.body, "See you Saturday."
    assert_includes response.body, "Great"
    assert_includes response.body, "Daniel Reyes"
    assert_includes response.body, users(:lisa).name
    assert_operator response.body.index("See you Saturday."), :<, response.body.index("Great"), "the oldest message first"

    at_sample_time { get "/admin/chats/#{chat.id}" }
    assert_equal 2, ChatOpening.count
  end

  test "a long chat opens with its newest messages, oldest first, and a link shows every one" do
    chat = chat_with(:lisa)
    shown = Admin::ChatsController::MESSAGES_SHOWN
    texts = (1..shown + 2).map { "Message #{_1}." }
    Message.insert_all!(texts.map.with_index do |text, i|
      { conversation_id: chat.id, sender_id: users(:lisa).id, sent_by: "student", body: text, created_at: t("2026-12-01 09:00") + (i / 2).minutes }
    end)
    every = chat.messages.order(:created_at, :id).pluck(:body)

    at_sample_time { get "/admin/chats/#{chat.id}" }
    assert_equal every.last(shown), css_select(".admin-message .admin-text").map(&:text)
    assert_select "a[href$='all=1']", "Show all #{shown + 2}"

    at_sample_time { get "/admin/chats/#{chat.id}?all=1" }
    assert_equal every, css_select(".admin-message .admin-text").map(&:text)
    assert_select "a[href$='all=1']", 0
    assert_equal 2, ChatOpening.count, "each opening is logged"
  end

  test "a message from HiCoach shows as HiCoach to both sides, keeps who wrote it, and isn't the coach's reply" do
    chat = chat_with(:lisa, [ "student", "Are you there?", "2026-12-10 09:00" ])

    at_sample_time { post "/admin/chats/#{chat.id}/messages", params: { text: "Hi Lisa, we've asked Daniel to reply." } }
    assert_redirected_to "/admin/chats/#{chat.id}#latest"
    message = chat.messages.order(:created_at).last
    assert_equal [ "staff", @sam ], [ message.sent_by, message.sender ]
    assert_equal t("2026-12-10 09:00"), chat.reload.waiting_since
    at_sample_time { assert_includes Conversation.not_answered(Time.current), chat }

    at_sample_time { get "/admin/chats/#{chat.id}" }
    assert_includes response.body, "HiCoach"
    assert_includes response.body, "written by Sam Staff"
  end

  test "staff can write in a blocked chat, and the page says who blocked whom" do
    chat = chat_with(:lisa, [ "student", "Hello", "2026-12-10 09:00" ])
    chat.update!(blocked_by_coach_at: t("2026-12-11 09:00"))

    at_sample_time { post "/admin/chats/#{chat.id}/messages", params: { text: "HiCoach here." } }
    assert_equal "Sent as HiCoach.", flash[:notice]
    at_sample_time { get "/admin/chats/#{chat.id}" }
    assert_includes response.body, "Daniel Reyes blocked #{users(:lisa).name}"
  end

  test "an empty message is refused" do
    chat = chat_with(:lisa, [ "student", "Hello", "2026-12-10 09:00" ])
    post "/admin/chats/#{chat.id}/messages", params: { text: "   " }
    assert flash[:alert].present?
    assert_equal 1, chat.messages.count
  end

  test "reported chats list each report with its reason" do
    chat = chat_with(:lisa, [ "student", "Hello", "2026-12-10 09:00" ])
    ChatReport.create!(conversation: chat, reporter: users(:lisa), reported_by: "student", reason: "Rude replies", created_at: t("2026-12-11 09:00"))

    at_sample_time { get "/admin/chats", params: { view: "reported" } }
    assert_response :ok
    assert_includes response.body, "Rude replies"
    assert_includes response.body, "/admin/chats/#{chat.id}"
  end

  test "the reports waiting longest come first, and are never the ones a full list leaves out" do
    chat = chat_with(:lisa, [ "student", "Hello", "2026-12-10 09:00" ])
    report = lambda do |reason, at, **more|
      ChatReport.create!(conversation: chat, reporter: users(:lisa), reported_by: "student", reason: reason, created_at: t(at), **more)
    end
    report.call("Second report", "2026-12-11 10:00")
    report.call("First report", "2026-12-11 09:00")

    at_sample_time { get "/admin/chats", params: { view: "reported" } }
    assert_operator response.body.index("First report"), :<, response.body.index("Second report")
    assert_not_includes response.body, "to see the rest"

    100.times { report.call("Later report", "2026-12-12 08:00") }
    at_sample_time { get "/admin/chats", params: { view: "reported" } }
    assert_select "tbody tr", 100
    assert_includes response.body, "First report"
    assert_includes response.body, "Showing the oldest 100. Deal with these to see the rest."

    ChatReport.update_all(dealt_with_at: t(NOW), dealt_with_by_id: @sam.id)
    at_sample_time { get "/admin/chats", params: { view: "dealt_with" } }
    assert_includes response.body, "The last 100 of 102 are shown. An older one is on its chat&#39;s page."
  end

  test "a report two staff mark at once keeps the first one's name and time" do
    chat = chat_with(:lisa, [ "student", "Hello", "2026-12-10 09:00" ])
    report = ChatReport.create!(conversation: chat, reporter: users(:lisa), reported_by: "student", reason: "Rude replies")
    read_before = ChatReport.find(report.id)

    assert report.deal_with!(@sam, now: t(NOW))
    assert_not read_before.deal_with!(users(:priya), now: t(NOW) + 1.second)
    assert_equal [ t(NOW), @sam ], report.reload.then { [ _1.dealt_with_at, _1.dealt_with_by ] }

    post "/admin/chat_reports/#{report.id}/dealt_with"
    assert_equal "Already dealt with.", flash[:notice]
    assert_equal t(NOW), report.reload.dealt_with_at
  end

  test "a report marked as dealt with records who and when, and moves to the Dealt with list" do
    chat = chat_with(:lisa, [ "student", "Hello", "2026-12-10 09:00" ])
    report = ChatReport.create!(conversation: chat, reporter: users(:lisa), reported_by: "student", reason: "Rude replies")

    # Pressed on the chat's own page, staff stay there; with no page to go back to they get the Reported list.
    at_sample_time { post "/admin/chat_reports/#{report.id}/dealt_with", headers: { "Referer" => "http://www.example.com/admin/chats/#{chat.id}" } }
    assert_redirected_to "/admin/chats/#{chat.id}"
    assert_equal "Marked as dealt with.", flash[:notice]
    at_sample_time { post "/admin/chat_reports/#{report.id}/dealt_with" }
    assert_redirected_to "/admin/chats?view=reported"
    report.reload
    assert_equal [ t(NOW), @sam ], [ report.dealt_with_at, report.dealt_with_by ]

    get "/admin/chats", params: { view: "reported" }
    assert_not_includes response.body, "Rude replies"
    get "/admin/chats", params: { view: "dealt_with" }
    assert_includes response.body, "Rude replies"
    assert_includes response.body, "Dealt with by Sam Staff"

    later = ChatReport.create!(conversation: chat, reporter: users(:daniel), reported_by: "coach", reason: "Never pays")
    travel_to(t("2026-12-13 12:00")) { post "/admin/chat_reports/#{later.id}/dealt_with" }
    get "/admin/chats", params: { view: "dealt_with" }
    assert_operator response.body.index("Never pays"), :<, response.body.index("Rude replies"), "the last one dealt with first"
  end

  test "all chats come with the newest message first, without the ones nobody has written in" do
    lisa = chat_with(:lisa, [ "student", "Hello", "2026-12-10 09:00" ])
    priya = chat_with(:priya, [ "student", "Hi", "2026-12-10 10:00" ])
    empty = chat_with(:marcus)

    get "/admin/chats", params: { view: "all" }
    assert_operator response.body.index("/admin/chats/#{priya.id}"), :<, response.body.index("/admin/chats/#{lisa.id}")
    assert_not_includes response.body, "/admin/chats/#{empty.id}"
  end

  test "all chats can be searched by a coach's or student's name, email or WhatsApp number" do
    users(:lisa).update_columns(whatsapp_number: "+6598765432")
    lisa = chat_with(:lisa, [ "student", "Hello", "2026-12-10 09:00" ])
    priya = chat_with(:priya, [ "student", "Hi", "2026-12-10 10:00" ])

    get "/admin/chats", params: { view: "all", q: "9876 5432" }
    assert_includes response.body, "/admin/chats/#{lisa.id}"
    assert_not_includes response.body, "/admin/chats/#{priya.id}"
    # Too few digits to be a number, and a sign the database reads as "anything".
    [ "98", "%" ].each do |words|
      get "/admin/chats", params: { view: "all", q: words }
      assert_not_includes response.body, "/admin/chats/#{lisa.id}", words
    end

    get "/admin/chats", params: { view: "all", q: users(:priya).email }
    assert_includes response.body, "/admin/chats/#{priya.id}"
    assert_not_includes response.body, "/admin/chats/#{lisa.id}"

    get "/admin/chats", params: { view: "all", q: "daniel" }
    assert_includes response.body, "/admin/chats/#{priya.id}"
    assert_includes response.body, "/admin/chats/#{lisa.id}"
  end

  test "the chat log lists every opening, and one chat's openings on their own" do
    lisa = chat_with(:lisa, [ "student", "Hello", "2026-12-10 09:00" ])
    priya = chat_with(:priya, [ "student", "Hi", "2026-12-10 10:00" ])
    travel_to(t("2026-12-11 09:00")) { get "/admin/chats/#{lisa.id}" }
    travel_to(t("2026-12-11 10:00")) { get "/admin/chats/#{priya.id}" }

    get "/admin/chat_openings"
    assert_response :ok
    assert_includes response.body, "/admin/chats/#{lisa.id}"
    assert_includes response.body, "/admin/chats/#{priya.id}"
    assert_includes response.body, "Sam Staff"
    assert_operator response.body.index("/admin/chats/#{priya.id}"), :<, response.body.index("/admin/chats/#{lisa.id}"), "the last one first"

    get "/admin/chat_openings", params: { chat_id: priya.id }
    assert_includes response.body, "/admin/chats/#{priya.id}"
    assert_not_includes response.body, "/admin/chats/#{lisa.id}\""
  end
end
