require "test_helper"
require_relative "story_helper"

# Story 2: Lisa books Chloe a lesson from Daniel's booking page on hicoach.app, Daniel sees the request
# in the coach app and accepts it, and Lisa's lesson then reads booked on hicoach.app and in the app.
# Daniel is told of the request and Lisa of the acceptance. Sat 12 Dec 2026, 8:45 am; card payments on
# (Payments::Fake for Airwallex), with Lisa's saved Visa ending 4242.
class BookingFromThePageStoryTest < ActionDispatch::IntegrationTest
  include StoryHelper

  PAGE = "/daniel-reyes".freeze

  setup { CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000) }

  test "Lisa books Chloe a lesson from Daniel's page, Daniel accepts, and both are told" do
    give_card(users(:lisa))
    with_payments do |airwallex|
      with_push do |phones|
        travel_to(t("2026-12-12 08:45")) do
          give_phone(users(:daniel))
          give_phone(users(:lisa))

          # -- Lisa opens Daniel's booking page and signs in --
          get PAGE
          assert_response :ok
          sees "Book Daniel Reyes", "Tennis · S$80 an hour", "Sign in to book"
          web_sign_in(:lisa, to: PAGE)

          # -- She picks 1 h 30 min, Monday at 7:00 am, and Chloe --
          get "#{PAGE}?length=90"
          assert_response :ok
          sees "1 h 30 min, S$120", "Mon 14 Dec", "Who is it for?", "Chloe"
          assert_includes response.body, %(name="times[]" value="2026-12-14T07:00:00+08:00")
          assert_includes response.body, %(name="learner_id" value="#{learners(:chloe).id}")

          post "#{PAGE}/book", params: { length: "90", times: [ "2026-12-14T07:00:00+08:00" ], learner_id: learners(:chloe).id,
                                         location_name: "Condo court, East Coast", court_booker: "student" }
          follow_redirect!
          assert_response :ok
          sees "Daniel has your request. You'll be told when Daniel answers."
          lesson_page = path
          lesson_id = lesson_page.delete_prefix("/home/lessons/")
          get "/lessons"
          assert_equal "Mon 14 Dec 7:00 am 1 h 30 min Tennis with Daniel Chloe Condo court, East Coast Waiting for Daniel", row_text(lesson_page)

          # -- The price is held on her card at once, as the lesson is less than 6 days away --
          assert_equal [ 12_000 ], airwallex.held.map(&:last)

          # -- Daniel is told of the request, on his phone and in his notices --
          assert_includes notices_of(:daniel), { "title" => "Booking request", "body" => "Chloe asked for a lesson on Mon 14 Dec, 7:00 am.",
                                                 "address" => "/schedule?show=requests" }
          perform_enqueued_jobs
          assert_equal [ "Booking request" ], pushed_to(:daniel, phones)

          # -- Daniel sees it in Requests in the coach app --
          get "/api/v1/coach/requests", headers: auth(:daniel)
          request = response.parsed_body["requests"].find { _1["id"] == lesson_id }
          assert request, "Daniel's Requests don't list Lisa's booking"
          assert_equal [ "Chloe", "Lisa Moh", "2026-12-14T07:00:00+08:00", "2026-12-14T08:30:00+08:00", "waiting_for_coach" ],
                       request["lesson"].values_at("learner_name", "payer_name", "starts_at", "ends_at", "status")

          # -- He accepts it --
          post "/api/v1/coach/bookings/#{lesson_id}/accept", headers: auth(:daniel)
          assert_response :ok
          get "/api/v1/coach/requests", headers: auth(:daniel)
          assert_not_includes response.parsed_body["requests"].pluck("id"), lesson_id
          get "/api/v1/coach/schedule", headers: auth(:daniel)
          assert_equal "confirmed", response.parsed_body["lessons"].find { _1["id"] == lesson_id }&.fetch("status")

          # -- Lisa is told he accepted, on her phone and in her notices --
          assert_includes notices_of(:lisa), { "title" => "Chloe's lesson is booked", "body" => "Daniel accepted Chloe's lesson on Mon 14 Dec, 7:00 am.",
                                               "address" => "/my/lessons/#{lesson_id}" }
          perform_enqueued_jobs
          assert_equal [ "Chloe's lesson is booked" ], pushed_to(:lisa, phones)

          # -- On hicoach.app the lesson reads booked --
          get lesson_page
          assert_response :ok
          sees "Booked Mon 14 Dec, 7:00 am", "Tennis with Daniel", "Chloe, 1 h 30 min", "Move lesson", "Cancel lesson", "Price S$120"
          doesnt_see "Daniel hasn't confirmed yet."
          get "/lessons"
          assert_equal "Mon 14 Dec 7:00 am 1 h 30 min Tennis with Daniel Chloe Condo court, East Coast", row_text(lesson_page)

          # -- And in the app --
          get "/api/v1/student/lessons/#{lesson_id}", headers: auth(:lisa)
          assert_response :ok
          assert_equal [ "Booked", true ], response.parsed_body.values_at("status", "booked")
          get "/api/v1/student/lessons", headers: auth(:lisa)
          listed = response.parsed_body["lessons"].find { _1["id"] == lesson_id }
          assert_equal [ "booked", "Mon 14 Dec", "7:00 am", "1 h 30 min", "Chloe" ], listed&.values_at("state", "day", "time", "length", "who")
        end
      end
    end
  end
end
