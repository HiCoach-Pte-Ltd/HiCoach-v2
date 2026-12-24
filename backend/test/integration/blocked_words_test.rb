require "test_helper"

# The offensive words nobody can write in a chat, a review or their profile (spec, "Offensive words", Joshua,
# 23 Dec 2026). The words here are harmless stand-ins: the real list is a setting on the server.
class BlockedWordsTest < ActionDispatch::IntegrationTest
  LIST = "banana, Rotten Egg\n坏话\nவாழை".freeze

  def daniel = coach_profiles(:daniel)
  def asks(word) = "Please change the word “#{word}”. HiCoach doesn't allow it."

  def with_list(list = LIST)
    was = ENV["BLOCKED_WORDS"]
    ENV["BLOCKED_WORDS"] = list
    yield
  ensure
    ENV["BLOCKED_WORDS"] = was
  end

  test "whole words are found in any language, and a name or place that holds one passes" do
    with_list do
      { "You BANANA!" => "BANANA", "what a rotten  egg." => "rotten  egg", "banana-split" => "banana", "ｂａｎａｎａ" => "banana",
        "你说坏话吗" => "坏话", "அது வாழை." => "வாழை" }.each { |text, word| assert_equal word, BlockedWords.found_in(text), text }
      [ "Mr Bananaro of Bananaville", "bananas", "rotten eggs", "Rotten. Egg", "வாழைப்பழம்", "你好", "", nil ].each { assert_nil BlockedWords.found_in(_1), _1 }
    end
  end

  test "without a list nothing is checked" do
    [ nil, "", " , \n " ].each { |list| with_list(list) { assert_nil BlockedWords.found_in("banana") } }
  end

  test "a chat message on hicoach.app and in the app: nothing is sent, and the person is told which word" do
    with_list do
      travel_to(t("2026-12-12 08:45"))
      post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "/home" }
      users(:lisa).update!(whatsapp_number: "+6591234567")
      assert_no_difference -> { Message.count } do
        post "/chat/daniel-reyes/messages", params: { text: "You banana, Daniel" }
        assert_response :unprocessable_entity
        assert_select "textarea", text: /You banana, Daniel/
        assert_includes response.body, ERB::Util.html_escape(asks("banana"))

        # Nor hidden in a link, where a browser reads %62 as "b".
        [ "https://example.com/banana", "https://example.com/?q=%62an%61na" ].each do |link|
          post "/api/v1/student/chats/daniel-reyes/messages", params: { text: "See #{link}" }, headers: auth(:lisa), as: :json
          assert_equal asks("banana"), response.parsed_body.dig("error", "message"), link
        end

        post "/api/v1/student/chats/daniel-reyes/messages", params: { text: "banana" }, headers: auth(:lisa), as: :json
        assert_response :unprocessable_entity
        assert_equal [ "invalid_message", asks("banana") ], response.parsed_body["error"].values_at("code", "message")
      end

      chat = Conversation.find_or_create_by!(coach_profile: daniel, person: users(:lisa))
      assert_raises(Requests::Refused) { Chat::Post.new(chat, sender: users(:daniel), as: "coach", text: "banana").call }
      # Staff may have to quote a word.
      assert Chat::Post.new(chat, sender: users(:nina), as: "staff", text: "Please don't write banana.").call
    end
  end

  # What each service says to a listed word: the refusal's code, with the sentence that names the word.
  def assert_asks(code)
    refused = assert_raises(Requests::Refused, code) { yield }
    assert_equal [ code, asks("banana") ], [ refused.code, refused.message ]
  end

  test "a class's words, a lesson's title and the notes the other side reads; not the coach's private note" do
    now = t("2026-12-12 08:45")
    travel_to now
    typed = ->(more) { ActionController::Parameters.new(more) }
    CoachSport.find_or_create_by!(coach_profile: daniel, sport: sports(:tennis)) { _1.hourly_rate_cents = 8000 }
    a_class = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2,
                title: "Beginners' clinic", rates: [ { students: 1, hourly_rate_cents: 6000 }, { students: 2, hourly_rate_cents: 5000 } ] }
    a_link = { starts_at: "2026-12-17T08:00:00+08:00", duration_minutes: 60, sport_id: sports(:tennis).id, location_name: "Condo court",
               court_booker: "student", student: { new: true } }
    lesson = lessons(:chloe_dec_19)

    with_list do
      %i[title description prerequisite].each do |words|
        assert_asks("class_text") { GroupClasses::Create.new(daniel, typed.(a_class.merge(words => "A banana")), now: now).call }
      end
      made = GroupClasses::Create.new(daniel, typed.(a_class), now: now).call
      assert_asks("class_text") { GroupClasses::EditWords.new(made, typed.(title: "A banana"), now: now).call }
      assert_equal "Beginners' clinic", made.reload.title

      %i[title note_for_student].each do |words|
        assert_asks("text_too_long") { LessonLinks::Create.new(daniel, typed.(a_link.merge(words => "A banana")), now: now).call }
        assert_asks("text_too_long") { Lessons::EditDetails.new(daniel, lesson, typed.(words => "A banana"), now: now).call }
        booked = { title: :title, note_for_student: :note }.fetch(words)
        assert_asks("text_too_long") { Requests::Book.new(users(:marcus), daniel, times: [ t("2026-12-13 09:00") ], now: now, booked => "A banana").call }
      end
      assert_asks("reason_needed") { Reschedules::Ask.new(users(:lisa), lesson, times: [ t("2026-12-13 09:00") ], note: "A banana", now: now).call }

      Lessons::EditDetails.new(daniel, lesson, typed.(private_note: "Bring a banana"), now: now).call
      assert_equal "Bring a banana", lesson.reload.coach_private_note
    end
  end

  test "the note with a cancellation, by the coach, the student and for a class: nothing is cancelled until it is changed" do
    now = t("2026-12-12 08:45")
    travel_to now
    lesson = lessons(:chloe_dec_19)
    CoachSport.find_or_create_by!(coach_profile: daniel, sport: sports(:tennis)) { _1.hourly_rate_cents = 8000 }
    made = GroupClasses::Create.new(daniel, ActionController::Parameters.new(
      starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2,
      title: "Beginners' clinic", rates: [ { students: 1, hourly_rate_cents: 6000 }, { students: 2, hourly_rate_cents: 5000 } ]
    ), now: now).call
    give_card(users(:marcus)) unless PaymentCard.exists?(user: users(:marcus))
    GroupClasses::Join.new(made, users(:marcus), now: now, myself: true).call

    with_list do
      by_coach = ->(note) { Lessons::CancelByCoach.new(daniel, lesson, reason: "other", scope: "this_lesson", note: note, now: now).call }
      a_class = ->(note) { GroupClasses::Cancel.new(daniel, made, scope: "this_class", reason: "other", note: note, now: now).call }
      assert_no_difference [ -> { Cancellation.count }, -> { Notification.count } ] do
        assert_asks("reason_needed") { by_coach.("You banana") }
        assert_asks("reason_needed") { a_class.("You banana") }

        # On hicoach.app: the same page again, with the word named and what was typed.
        post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "/home" }
        post "/home/lessons/#{lesson.id}/cancel", params: { scope: "this_lesson", note: "You banana" }
        follow_redirect!
        assert_select "textarea[name=note]", text: /You banana/
        assert_includes response.body, ERB::Util.html_escape(asks("banana"))
      end
      assert_equal %w[confirmed open], [ lesson.reload.status, made.reload.status ]

      Lessons::CancelByStudent.new(users(:lisa), lesson, scope: "this_lesson", note: "Chloe is ill", now: now).call
      a_class.("Court closed")
      assert_not_equal "confirmed", lesson.reload.status
      assert_equal "cancelled", made.reload.status
    end
  end

  test "a review, a name, a booking page address, a new sport and About you" do
    with_list do
      patch "/api/v1/coach/settings", params: { about: "I coach.\nNo banana." }, headers: auth(:daniel), as: :json
      assert_response :unprocessable_entity
      assert_equal [ "invalid_setting", asks("banana") ], response.parsed_body["error"].values_at("code", "message")
      assert_nil daniel.reload.bio

      Reviews::Allowed.stub(:call, true) do
        refused = assert_raises(Requests::Refused) do
          Reviews::Write.call(author: users(:lisa), coach: daniel, stars: 1, words: "A banana.", now: t("2026-12-12 08:45"))
        end
        assert_equal [ "review_words", asks("banana") ], [ refused.code, refused.message ]
      end

      patch "/api/v1/me", params: { name: "Banana Moh" }, headers: auth(:lisa), as: :json
      assert_response :unprocessable_entity
      assert_equal [ "invalid_name", asks("Banana") ], response.parsed_body["error"].values_at("code", "message")
      assert_not_equal "Banana Moh", users(:lisa).reload.name

      refused = assert_raises(Requests::Refused) { Coach::BookingPage.new(daniel).change!("top-banana") }
      assert_equal [ "address_format", asks("banana") ], [ refused.code, refused.message ]

      post "/api/v1/coach/sports", params: { name: "Banana ball" }, headers: auth(:daniel), as: :json
      assert_response :unprocessable_entity
      assert_equal [ "sport_name", asks("Banana") ], response.parsed_body["error"].values_at("code", "message")
      assert_not Sport.exists?(name: "Banana ball")
    end
  end
end
