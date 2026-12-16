require "test_helper"
require_relative "story_helper"

# Story 5: Lisa and Daniel chat, Lisa on hicoach.app and Daniel in the coach app. Daniel sends a lesson
# for Chloe from the chat (a lesson card), Lisa confirms it from the card's page, and the lesson then
# shows on Daniel's schedule and on Lisa's Lessons, on hicoach.app and in the app. Daniel is told she
# accepted; Lisa is told of each of his messages. Sat 12 Dec 2026, 8:45 am; card payments on
# (Payments::Fake for Airwallex), with Lisa's saved Visa ending 4242.
class LessonFromTheChatStoryTest < ActionDispatch::IntegrationTest
  include StoryHelper

  CHAT = "/chat/daniel-reyes".freeze

  setup do
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000)
    # Chloe is already Daniel's student, as in the sample world (db/seeds/sample_world.rb); the fixtures
    # have her lessons but not the pair.
    CoachStudent.create!(coach_profile: coach_profiles(:daniel), payer: users(:lisa), learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
  end

  test "Daniel and Lisa chat, Daniel sends a lesson from the chat, Lisa confirms it, and both see it" do
    give_card(users(:lisa))
    with_payments do |airwallex|
      with_push do |phones|
        travel_to(t("2026-12-12 08:45")) do
          give_phone(users(:daniel))
          give_phone(users(:lisa))

          # -- Lisa writes to Daniel on hicoach.app --
          get CHAT
          sees "Sign in to message Daniel"
          web_sign_in(:lisa, to: CHAT)
          get CHAT
          sees "Message Daniel"
          post "#{CHAT}/messages", params: { text: "Hi Daniel, could Chloe have a lesson on Wednesday morning?" }
          follow_redirect!
          sees "You: Hi Daniel, could Chloe have a lesson on Wednesday morning?"

          # -- Daniel is told, and reads it in the coach app a few minutes later --
          travel 5.minutes
          perform_enqueued_jobs
          assert_equal [ "Lisa Moh" ], pushed_to(:daniel, phones)
          get "/api/v1/coach/conversations/unread", headers: auth(:daniel)
          assert_equal({ "unread" => 1 }, response.parsed_body)
          get "/api/v1/coach/conversations", headers: auth(:daniel)
          chat = response.parsed_body["conversations"].find { _1["name"] == "Lisa Moh" }
          assert_equal [ "Parent of Chloe", "Hi Daniel, could Chloe have a lesson on Wednesday morning?" ], [ chat["line"], chat.dig("last_message", "text") ]
          get "/api/v1/coach/conversations/#{chat['id']}", headers: auth(:daniel)
          assert_equal [ [ "Hi Daniel, could Chloe have a lesson on Wednesday morning?", "student" ] ],
                       response.parsed_body["messages"].map { _1.values_at("text", "sent_by") }

          # -- He answers --
          travel 2.minutes
          post "/api/v1/coach/conversations/#{chat['id']}/messages", params: { text: "Yes, 8 am works. I'll send it now." },
                                                                     headers: auth(:daniel), as: :json
          assert_response :created

          # -- He picks Chloe in the student picker and sends the lesson as a card --
          travel 1.minute
          get "/api/v1/coach/students", params: { payer_id: users(:lisa).id }, headers: auth(:daniel)
          chloe = response.parsed_body["students"].find { _1["learner_name"] == "Chloe" }
          assert chloe, "Daniel's student picker doesn't list Chloe"
          post "/api/v1/coach/conversations/#{chat['id']}/lesson_card",
               params: { student: { learner_id: chloe["learner_id"], payer_id: chloe["payer_id"] }, starts_at: "2026-12-16T08:00:00+08:00",
                         duration_minutes: 60, repeats: false, place_chosen_by: "coach", location_name: "Condo court, East Coast",
                         court_booker: "student", title: "Chloe's serve" },
               headers: auth(:daniel), as: :json
          assert_response :created
          card = response.parsed_body.dig("message", "card")
          assert_equal [ "Chloe's serve", [ "Wed 16 Dec, 8:00 am", "Condo court, East Coast", "S$80" ], "Waiting for Lisa to confirm" ],
                       card.values_at("title", "lines", "status_line")
          lesson_id = card["lesson_id"]

          # -- Lisa is told of both his messages, and sees them in the chat --
          perform_enqueued_jobs
          assert_equal [ "Daniel Reyes", "Daniel Reyes" ], pushed_to(:lisa, phones)
          travel 10.minutes
          get CHAT
          sees "Daniel: Yes, 8 am works. I'll send it now. 8:52 am Daniel: Chloe's serve Wed 16 Dec, 8:00 am Condo court, East Coast S$80 Confirm 8:53 am"
          confirm = css_select(".web-msg-card a.web-button").find { _1.text == "Confirm" }
          assert confirm, "The lesson card has no Confirm button"

          # -- She opens the card's page and confirms; the price is held on her card --
          get URI(confirm["href"]).path
          assert_response :ok
          sees "Chloe's serve", "When Wed 16 Dec, 8:00 am", "For Chloe", "Price S$80", "Accept this lesson?",
               "S$80 is held on your card when you accept.", "Paying with Visa ending 4242"
          post "#{URI(confirm['href']).path}/confirm"
          follow_redirect!
          sees "Your lesson is booked"
          assert_equal [ 8000 ], airwallex.held.map(&:last)

          # -- The card in the chat now says it is confirmed, on both sides --
          get CHAT
          sees "Chloe's serve Wed 16 Dec, 8:00 am Condo court, East Coast S$80 Confirmed See the lesson"
          get "/api/v1/coach/conversations/#{chat['id']}", headers: auth(:daniel)
          assert_equal "Confirmed", response.parsed_body["messages"].last.dig("card", "status_line")

          # -- Daniel is told Lisa accepted --
          assert_includes notices_of(:daniel), { "title" => "Lesson link accepted", "body" => "Lisa accepted Chloe's lesson on Wed 16 Dec, 8:00 am.",
                                                 "address" => "/lessons/#{lesson_id}" }
          perform_enqueued_jobs
          assert_equal [ "Lisa Moh", "Lesson link accepted" ], pushed_to(:daniel, phones)

          # -- The lesson is on Daniel's schedule --
          get "/api/v1/coach/schedule", headers: auth(:daniel)
          lesson = response.parsed_body["lessons"].find { _1["id"] == lesson_id }
          assert_equal [ "confirmed", "Chloe", "Lisa Moh", "2026-12-16T08:00:00+08:00" ], lesson&.values_at("status", "learner_name", "payer_name", "starts_at")

          # -- And on Lisa's Lessons, on hicoach.app and in the app --
          get "/lessons"
          assert_equal "Wed 16 Dec 8:00 am 1 h Chloe's serve with Daniel Chloe Condo court, East Coast", row_text("/home/lessons/#{lesson_id}")
          get "/api/v1/student/lessons", headers: auth(:lisa)
          listed = response.parsed_body["lessons"].find { _1["id"] == lesson_id }
          assert_equal [ "booked", "Wed 16 Dec", "8:00 am", "Chloe's serve with Daniel", "Chloe" ], listed&.values_at("state", "day", "time", "title", "who")
        end
      end
    end
  end
end
