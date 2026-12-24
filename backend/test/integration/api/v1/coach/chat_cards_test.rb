require "test_helper"

# Cards, Report and Block in the coach's chats (spec, "Chat, 8 Dec 2026").
class CoachChatCardsApiTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

  NOW = "2026-12-12 08:45"

  def coach = coach_profiles(:daniel)
  def error = response.parsed_body["error"]

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: coach, payer: users(:lisa), learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    @chat = Conversation.create!(coach_profile: coach, person: users(:lisa))
    @headers = auth(:daniel)
  end

  def path(rest = "") = "/api/v1/coach/conversations/#{@chat.id}#{rest}"

  def post_at(rest, at: NOW, **params)
    travel_to(t(at)) { post path(rest), params: params, headers: @headers, as: :json }
    response.parsed_body
  end

  def chat_at(at = NOW)
    travel_to(t(at)) { get path, headers: @headers }
    response.parsed_body
  end

  def lesson_form(**overrides)
    { student: { learner_id: learners(:chloe).id, payer_id: users(:lisa).id },
      starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: false,
      place_chosen_by: "coach", location_name: "Condo court, East Coast", court_booker: "student",
      title: "Chloe's serve" }.merge(overrides)
  end

  test "the booking page card opens the coach's booking page" do
    body = post_at("/messages", card: "booking_page")
    assert_response :created
    assert_equal [ "Booking page", "coach", true ], body["message"].values_at("text", "sent_by", "mine")
    assert_equal({ "kind" => "booking_page", "title" => "Book a lesson with Daniel",
                   "lines" => [ WebAddress.shown(coach.booking_page_url) ], "status" => nil, "status_line" => nil,
                   "lesson_id" => nil, "url" => coach.booking_page_url }, body.dig("message", "card"))
    travel_to(t(NOW)) { get "/api/v1/coach/conversations", headers: @headers }
    assert_equal [ "Booking page", "coach" ], response.parsed_body.dig("conversations", 0, "last_message").values_at("text", "sent_by")
  end

  test "a card the server doesn't know is refused" do
    post_at("/messages", card: "gift")
    assert_response :unprocessable_entity
    assert_equal "invalid_message", error["code"]
    assert_equal 0, @chat.messages.count
  end

  test "a lesson card is a lesson link for the person in the chat, waiting for them to confirm" do
    body = nil
    assert_broadcast_on(ChatChannel.broadcasting_for(@chat), { event: "message", by: "coach" }) do
      body = post_at("/lesson_card", **lesson_form)
    end
    assert_response :created
    link = LessonLink.sole
    lesson = link.first_lesson
    assert_equal [ users(:lisa), "waiting_for_student" ], [ lesson.payer, lesson.status ]
    assert_equal [ "Lesson: Wed 16 Dec, 8:00 am", "coach" ], body["message"].values_at("text", "sent_by")
    assert_equal({ "kind" => "lesson", "title" => "Chloe's serve",
                   "lines" => [ "Wed 16 Dec, 8:00 am", "Condo court, East Coast", "S$80" ], "status" => "open",
                   "status_line" => "Waiting for Lisa to confirm", "lesson_id" => lesson.id, "url" => link.url },
                 body.dig("message", "card"))
    assert_equal link, @chat.messages.sole.lesson_link
    # The chat message is pushed at once, so the lesson isn't told a second time.
    assert_not Notification.exists?(kind: "lesson_link_sent")
  end

  test "the card follows the lesson: confirmed, then cancelled" do
    post_at("/lesson_card", **lesson_form)
    lesson = LessonLink.sole.first_lesson
    lesson.update!(status: "confirmed")
    assert_equal %w[confirmed Confirmed], chat_at.dig("messages", 0, "card").values_at("status", "status_line")

    lesson.update_columns(status: "cancelled")
    assert_equal %w[closed Cancelled], chat_at.dig("messages", 0, "card").values_at("status", "status_line")
  end

  test "a card whose lesson was confirmed and then cancelled says so to both sides, on an open chat at once" do
    cancel_it = {
      "2026-12-16T08:00:00+08:00" => ->(lesson) { Lessons::CancelByCoach.new(coach, lesson, reason: "other", note: nil, scope: "this_lesson", now: t(NOW)).call },
      "2026-12-17T08:00:00+08:00" => ->(lesson) { Lessons::CancelByStudent.new(users(:lisa), lesson, scope: "this_lesson", now: t(NOW)).call }
    }
    cancel_it.each do |starts_at, cancel|
      id = post_at("/lesson_card", **lesson_form(starts_at: starts_at)).dig("message", "card", "lesson_id")
      travel_to(t(NOW)) { LessonLinks::Confirm.new(LessonLink.find_by!(lesson_id: id), users(:lisa), now: t(NOW)).call }
      assert_broadcast_on(ChatChannel.broadcasting_for(@chat), { event: "card" }) { travel_to(t(NOW)) { cancel.call(Lesson.find(id)) } }
      message = @chat.messages.find_by!(lesson_link: LessonLink.find_by!(lesson_id: id))
      %w[coach student].each do |viewer|
        card = Chat::Cards.json(message, @chat, viewer: viewer, now: t(NOW))
        assert_equal %w[closed Cancelled], card.values_at(:status, :status_line), viewer
        assert_no_match(/S\$|credit/, card[:lines].join(" "), viewer)
      end
    end
  end

  # Withdrawn, expired or taken by another booking: the card only says it is closed.
  test "a link closed before anyone confirmed it is only no longer open" do
    %w[link_withdrawn no_answer_from_student another_booking_accepted].each_with_index do |kind, i|
      id = post_at("/lesson_card", **lesson_form(starts_at: "2026-12-#{16 + i}T08:00:00+08:00")).dig("message", "card", "lesson_id")
      LessonLinks::Close.call(Lesson.find(id), kind: kind, now: t(NOW))
      message = @chat.messages.find_by!(lesson_link: LessonLink.find_by!(lesson_id: id))
      assert_equal [ "closed", "No longer open" ], Chat::Cards.json(message, @chat, viewer: "coach", now: t(NOW)).values_at(:status, :status_line), kind
    end
  end

  test "a weekly lesson's card says Cancelled only once none of its lessons is booked" do
    post_at("/lesson_card", **lesson_form(repeats: true))
    link = LessonLink.sole
    travel_to(t(NOW)) { LessonLinks::Confirm.new(link, users(:lisa), now: t(NOW)).call }
    series = link.recurring_series
    first, *later = series.lessons.order(:starts_at).to_a
    travel_to(t(NOW)) { Lessons::CancelByCoach.new(coach, later.first, reason: "other", note: nil, scope: "all_later", now: t(NOW)).call }
    said = -> { chat_at.dig("messages", 0, "card", "status_line") }
    assert_equal "confirmed", first.reload.status
    assert_not_equal "Cancelled", said.call
    travel_to(t(NOW)) { Lessons::CancelByCoach.new(coach, first, reason: "other", note: nil, scope: "this_lesson", now: t(NOW)).call }
    assert_equal "Cancelled", said.call
  end

  test "a card the student declined says so to both sides" do
    post_at("/lesson_card", **lesson_form)
    LessonLinks::Decline.new(LessonLink.sole, users(:lisa), now: t(NOW)).call
    assert_equal [ "closed", "Declined" ], chat_at.dig("messages", 0, "card").values_at("status", "status_line")
  end

  test "an open chat is told when its card is confirmed, declined or withdrawn, so the card changes on both sides" do
    stream = ChatChannel.broadcasting_for(@chat)
    post_at("/lesson_card", **lesson_form)
    assert_broadcast_on(stream, { event: "card" }) do
      LessonLinks::Confirm.new(LessonLink.sole, users(:lisa), now: t(NOW)).call
    end

    [ "2026-12-17T08:00:00+08:00", "2026-12-18T08:00:00+08:00" ].zip(%w[link_declined link_withdrawn]).each do |starts_at, kind|
      id = post_at("/lesson_card", **lesson_form(starts_at: starts_at)).dig("message", "card", "lesson_id")
      assert_broadcast_on(stream, { event: "card" }) { LessonLinks::Close.call(Lesson.find(id), kind: kind, now: t(NOW)) }
    end
  end

  test "a card whose lesson was deleted stays, closed" do
    post_at("/lesson_card", **lesson_form)
    @chat.messages.sole.update_columns(lesson_link_id: nil)
    assert_equal({ "kind" => "lesson", "title" => "Lesson", "lines" => [], "status" => "closed", "status_line" => "No longer open",
                   "lesson_id" => nil, "url" => nil }, chat_at.dig("messages", 0, "card"))
  end

  test "a lesson card for someone new is the chat person's to confirm, and they may choose the place" do
    body = post_at("/lesson_card", **lesson_form(student: { new: true, for_child: true }, place_chosen_by: "student",
                                                 location_name: nil, title: nil))
    assert_response :created
    link = LessonLink.sole
    assert_equal [ users(:lisa), t(NOW), true ], [ link.claimed_by, link.claimed_at, link.for_child ]
    assert_nil link.first_lesson.payer
    assert_equal [ "Tennis lesson", [ "For a child", "Wed 16 Dec, 8:00 am", "Lisa chooses the place", "S$80" ], "open" ],
                 body.dig("message", "card").values_at("title", "lines", "status")
  end

  test "a lesson for a child says whose it is, to both, and the person's own lesson doesn't" do
    post_at("/lesson_card", **lesson_form(title: nil))
    assert_equal [ "For Chloe", "Wed 16 Dec, 8:00 am" ], chat_at.dig("messages", 0, "card", "lines").first(2)
    assert_equal "For Chloe", Chat::Cards.json(@chat.messages.sole, @chat, viewer: "student", now: t(NOW))[:lines].first

    LessonLink.sole.first_lesson.update!(learner: Learner.create!(name: "Lisa Moh", user: users(:lisa)))
    assert_equal "Wed 16 Dec, 8:00 am", chat_at.dig("messages", 0, "card", "lines").first
  end

  test "a weekly lesson is sent as one card" do
    body = post_at("/lesson_card", **lesson_form(repeats: true))
    assert_response :created
    assert_equal [ "Wednesdays at 8:00 am, from Wed 16 Dec", "Condo court, East Coast", "S$80 a lesson" ], body.dig("message", "card", "lines")
    assert_equal "Lesson: Wednesdays at 8:00 am, from Wed 16 Dec", body.dig("message", "text")
  end

  test "a lesson card for a student someone else books for is refused, and nothing is made" do
    CoachStudent.create!(coach_profile: coach, payer: users(:priya), learner: learners(:priya), joined_on: Date.new(2026, 9, 1))
    assert_no_difference [ "LessonLink.count", "Lesson.count", "Message.count" ] do
      post_at("/lesson_card", **lesson_form(student: { learner_id: learners(:priya).id, payer_id: users(:priya).id }))
    end
    assert_response :unprocessable_entity
    assert_equal({ "code" => "link_student", "message" => "Pick a student this person books for." }, error)
  end

  test "a lesson card is refused as a lesson link is" do
    assert_no_difference [ "LessonLink.count", "Message.count" ] do
      post_at("/lesson_card", **lesson_form(duration_minutes: 45))
    end
    assert_response :unprocessable_entity
    assert_equal "link_length", error["code"]
  end

  test "the chat screen with cards matches docs/api/examples/coach_conversation_cards.json" do
    Chat::Post.new(@chat, sender: users(:lisa), as: "student", text: "Can Chloe do Wednesday morning instead?", now: t("2026-12-12 08:30")).call
    post_at("/lesson_card", at: "2026-12-12 08:40", **lesson_form)
    post_at("/messages", at: "2026-12-12 08:41", card: "booking_page")
    body = chat_at
    assert_matches_example "coach_conversation_cards.json", body
    assert_equal [ nil, "lesson", "booking_page" ], body["messages"].map { _1.dig("card", "kind") }
    example = JSON.parse(Rails.root.join("..", "docs", "api", "examples", "coach_conversation_cards.json").read)
    assert_equal example["messages"].map { _1.except("id") }.map { |m| m.merge("card" => m["card"]&.except("lesson_id", "url")) },
                 body["messages"].map { _1.except("id") }.map { |m| m.merge("card" => m["card"]&.except("lesson_id", "url")) }
  end

  test "blocking stops both from sending until the coach unblocks; HiCoach still can" do
    assert_broadcast_on(ChatChannel.broadcasting_for(@chat), { event: "block", by: "coach" }) do
      assert_equal "by_you", post_at("/block").dig("conversation", "blocked")
    end
    assert_response :ok
    assert_equal t(NOW), @chat.reload.blocked_by_coach_at

    post_at("/messages", text: "Hello")
    assert_response :conflict
    assert_equal({ "code" => "chat_blocked", "message" => "You blocked Lisa. Unblock to send a message." }, error)
    post_at("/messages", card: "booking_page")
    assert_response :conflict
    assert_no_difference "LessonLink.count" do
      post_at("/lesson_card", **lesson_form)
    end
    assert_response :conflict

    refused = assert_raises(Requests::Refused) { Chat::Post.new(@chat, sender: users(:lisa), as: "student", text: "Hello?").call }
    assert_equal [ "chat_blocked", "You can't send messages in this chat." ], [ refused.code, refused.message ]
    Chat::Post.new(@chat, sender: users(:priya), as: "staff", text: "HiCoach here.").call
    assert_equal 1, @chat.messages.count

    travel_to(t(NOW)) { delete path("/block"), headers: @headers }
    assert_response :ok
    assert_nil response.parsed_body.dig("conversation", "blocked")
    post_at("/messages", text: "Hello")
    assert_response :created
  end

  test "blocked by the other person, the coach can't send and can't lift it" do
    @chat.update!(blocked_by_person_at: t("2026-12-12 08:00"))
    assert_equal "by_them", chat_at.dig("conversation", "blocked")
    post_at("/messages", text: "Hello")
    assert_response :conflict
    assert_equal "You can't send messages in this chat.", error["message"]
    travel_to(t(NOW)) { delete path("/block"), headers: @headers }
    assert_equal "by_them", response.parsed_body.dig("conversation", "blocked")
  end

  test "Report sends the chat to HiCoach with what the coach wrote" do
    body = post_at("/report", reason: "  Rude messages after I cancelled.  ")
    assert_response :created
    assert_equal({ "reported" => true }, body)
    report = ChatReport.sole
    assert_equal [ @chat, users(:daniel), "coach", "Rude messages after I cancelled." ],
                 [ report.conversation, report.reporter, report.reported_by, report.reason ]
    # Reporting doesn't block.
    assert_nil @chat.reload.blocked_for("coach")
  end

  test "a report needs a reason of up to 500 characters" do
    [ "", "   ", "a" * 501 ].each do |reason|
      post_at("/report", reason: reason)
      assert_response :unprocessable_entity
      assert_equal({ "code" => "invalid_report", "message" => "Say what happened, in up to 500 characters." }, error)
    end
    post_at("/report", reason: "a" * 500)
    assert_response :created
    assert_equal 1, ChatReport.count
  end

  test "another coach's chat can't be reported, blocked or sent a card" do
    theirs = Conversation.create!(coach_profile: coach_profiles(:mei), person: users(:nina))
    %w[report block lesson_card].each do |action|
      travel_to(t(NOW)) { post "/api/v1/coach/conversations/#{theirs.id}/#{action}", params: { reason: "x" }, headers: @headers, as: :json }
      assert_response :not_found
    end
    assert_nil theirs.reload.blocked_by_coach_at
  end
end
