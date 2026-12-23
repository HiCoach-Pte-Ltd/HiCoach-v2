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
