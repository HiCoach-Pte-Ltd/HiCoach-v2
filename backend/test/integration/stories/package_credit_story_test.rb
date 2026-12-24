require "test_helper"
require_relative "story_helper"

# Story 4: Daniel offers a package of 10 hours of tennis in the coach app and sends Lisa its link. Lisa
# buys it on hicoach.app with her saved card and sees her credit. She books Chloe a lesson from Daniel's
# page, paid from the credit, and Daniel accepts it. Once the lesson has ended, Daniel's view of Chloe in
# the Students tab shows the credit an hour lower, and Lisa's home on hicoach.app and in the app says the
# same. Sat 12 Dec 2026, 8:45 am; card payments on (Payments::Fake for Airwallex), with Lisa's saved Visa
# ending 4242.
class PackageCreditStoryTest < ActionDispatch::IntegrationTest
  include StoryHelper

  PAGE = "/daniel-reyes".freeze

  setup do
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: coach_profiles(:daniel), payer: users(:lisa), learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
  end

  test "Lisa buys Daniel's package, books a lesson with its credit, and both see the credit go down" do
    give_card(users(:lisa))
    with_payments do |airwallex|
      travel_to(t("2026-12-12 08:45")) do
        # -- Daniel offers 10 hours of tennis for S$750 and sends Lisa the link --
        post "/api/v1/coach/packages", params: { hours: 10, price_cents: 75_000 }, headers: auth(:daniel), as: :json
        assert_response :created
        offered = response.parsed_body["packages"].find { _1["title"] == "10 hours of tennis" }
        assert_equal [ "S$750 · S$75 an hour, S$5 less than your rate", "active" ], offered.values_at("price_line", "status")
        # What he is told he gets for each hour used, after HiCoach's fee: Chloe's page shows it again below.
        @per_hour = offered["receive_line"][/(S\$[\d.]+) for each hour a student uses\.\z/, 1]
        assert @per_hour, offered["receive_line"]
        post "/api/v1/coach/package_links", params: { package_id: offered["id"], student: { learner_id: learners(:chloe).id, payer_id: users(:lisa).id } },
                                            headers: auth(:daniel), as: :json
        assert_response :created
        share = response.parsed_body.dig("link", "share")
        assert_equal "Hi Lisa, here's my package of 10 hours of tennis. See the price and buy it here: #{share['shown']}", share["message"]
        link_page = URI(share["url"]).path

        # -- Lisa opens the link on hicoach.app, signs in and pays with her card --
        get link_page
        assert_response :ok
        sees "10 hours of tennis with Daniel Reyes", "S$750 · S$75 an hour", "Sign in to buy"
        web_sign_in(:lisa, to: link_page)
        get link_page
        sees "Paying with Visa ending 4242", "Pay S$750", "S$750 is taken from your card now for 10 hours of tennis with Daniel."
        post "#{link_page}/buy"
        follow_redirect!
        sees "Your package is bought", "Daniel has been told. You now have 10 h of tennis credit. It expires on 11 Dec 2027."
        assert_equal [ 75_000 ], airwallex.captured.map(&:last)

        # -- She sees the credit on her home, on hicoach.app and in the app, and so does Daniel --
        get "/home"
        sees "10 h of credit until 11 Dec 2027"
        assert_equal [ "10 h of credit until 11 Dec 2027" ], app_credit_lines
        assert_equal [ "Lisa has 10 h of tennis credit left, expires 11 Dec 2027" ], daniels_lines_for_chloe

        # -- She books Chloe 1 h on Daniel's page, Monday at 7:00 am; the credit pays, so nothing is held --
        get "#{PAGE}?length=60"
        sees "1 h, S$80", "Mon 14 Dec"
        get "#{PAGE}/money", params: { length: "60", times: [ "2026-12-14T07:00:00+08:00" ] }
        assert_equal "Daniel has to accept first. 1 h of your credit is used. Free to cancel until 24 hours before.", css_select("[data-book-money-line]").sole.text
        post "#{PAGE}/book", params: { length: "60", times: [ "2026-12-14T07:00:00+08:00" ], learner_id: learners(:chloe).id,
                                       location_name: "Condo court, East Coast", court_booker: "student" }
        follow_redirect!
        sees "Booking sent", "Daniel has to accept before the lesson is confirmed. Daniel's answer shows here and on Home. To be told at once, get the HiCoach app.", "Price 1 h of credit"
        @lesson_page = path
        assert_empty airwallex.held

        # -- The hour is reserved at once: both sides now see 9 h left --
        get "/home"
        sees "9 h of credit until 11 Dec 2027"
        assert_equal [ "Lisa has 9 h of tennis credit left, expires 11 Dec 2027" ], daniels_lines_for_chloe

        # -- Daniel accepts it --
        post "/api/v1/coach/bookings/#{@lesson_page.delete_prefix('/home/lessons/')}/accept", headers: auth(:daniel)
        assert_response :ok
      end

      # -- The lesson ends at 8:00 am on Mon 14 Dec and is paid from the credit --
      travel_to(t("2026-12-14 08:00")) do
        CardChargesJob.perform_now
        assert_equal [ 75_000 ], airwallex.captured.map(&:last), "Only the package was taken from Lisa's card"

        # -- Lisa's lesson says the credit paid it, and her home shows 9 h left, on hicoach.app and in the app --
        get @lesson_page
        sees "Completed", "Tennis with Daniel", "Chloe, 1 h", "Payment 1 credit used, 9 left"
        get "/home"
        sees "9 h of credit until 11 Dec 2027"
        doesnt_see "10 h of credit"
        assert_equal [ "9 h of credit until 11 Dec 2027" ], app_credit_lines

        # -- Daniel's Students tab shows the same 9 h, and Chloe's page the lesson with what he earned from the package --
        assert_equal [ "Lisa has 9 h of tennis credit left, expires 11 Dec 2027" ], daniels_lines_for_chloe
        get "/api/v1/coach/students/#{learners(:chloe).id}", headers: auth(:daniel)
        assert_response :ok
        taught = response.parsed_body.dig("history", "lessons").find { _1["id"] == @lesson_page.delete_prefix("/home/lessons/") }
        assert_equal "#{@per_hour} earned", taught&.fetch("outcome")
      end
    end
  end

  private

  # The credit lines under Daniel on Lisa's home in the app (GET /api/v1/student/home).
  def app_credit_lines
    get "/api/v1/student/home", headers: auth(:lisa)
    assert_response :ok
    response.parsed_body["coaches"].find { _1["name"] == "Daniel Reyes" }["credit_lines"]
  end

  # Chloe's credit lines on Daniel's Students tab (GET /api/v1/coach/students/overview).
  def daniels_lines_for_chloe
    get "/api/v1/coach/students/overview", headers: auth(:daniel)
    assert_response :ok
    response.parsed_body["students"].find { _1["name"] == "Chloe" }["credit"].pluck("line")
  end
end
