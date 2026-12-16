require "test_helper"
require_relative "story_helper"
require_relative "../integration/admin/admin_test_helper"

# Story 1: Daniel sends Lisa a lesson link for Chloe from the coach app. Lisa has no card saved yet: she
# opens the link on hicoach.app, is sent to add a card, comes back and accepts. The price is held on her
# card 6 days before the lesson, the lesson ends, and she is charged. She sees it paid on the lesson's
# page and in her lesson history; Daniel sees what he earned in his wallet, the price less HiCoach's
# fee; staff see the payment in the admin panel. Sat 12 Dec 2026, 8:45 am; card payments on
# (Payments::Fake for Airwallex).
class LessonLinkToPaymentStoryTest < ActionDispatch::IntegrationTest
  include StoryHelper
  include AdminTestHelper

  setup do
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000)
    # Chloe is already Daniel's student, as in the sample world (db/seeds/sample_world.rb).
    CoachStudent.create!(coach_profile: coach_profiles(:daniel), payer: users(:lisa), learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
  end

  test "Daniel sends a lesson link, Lisa adds a card and accepts, she is charged after the lesson, and the money shows for Daniel and staff" do
    assert_empty users(:lisa).payment_cards, "Lisa should start with no card, so adding one is part of the story"
    with_payments do |airwallex|
      travel_to(t("2026-12-12 08:45")) do
        # -- Daniel sends a lesson for Chloe a week on, Sat 19 Dec at 10:00 am --
        get "/api/v1/coach/students", params: { payer_id: users(:lisa).id }, headers: auth(:daniel)
        chloe = response.parsed_body["students"].find { _1["learner_name"] == "Chloe" }
        post "/api/v1/coach/lesson_links",
             params: { student: chloe.slice("learner_id", "payer_id"), starts_at: "2026-12-19T10:00:00+08:00", duration_minutes: 60,
                       repeats: false, place_chosen_by: "coach", location_name: "Condo court, East Coast", court_booker: "student" },
             headers: auth(:daniel), as: :json
        assert_response :created
        @lesson_id = response.parsed_body["lesson_id"]
        link = response.parsed_body["link"]
        assert_equal "Hi Lisa, here's Chloe's next lesson with me: Sat 19 Dec, 10:00 am at Condo court, East Coast. " \
                     "Check the details and confirm here: #{link['shown']}", link["message"]
        page = URI(link["url"]).path

        # -- Lisa opens the link on hicoach.app and signs in --
        get page
        assert_response :ok
        sees "Tennis lesson with Daniel Reyes", "S$80", "Sign in to accept"
        web_sign_in(:lisa, to: page)

        # -- She has no card, so the page sends her to add one --
        get page
        sees "Add a card to accept"
        doesnt_see "Paying with Visa"
        add_card = css_select("a[href^='/account/card']").first
        assert add_card, "The link page has no way to add a card"
        get add_card["href"]
        assert_response :ok
        sees "Back to your booking", "Add a card", "Nothing is taken when you add a card"
        assert_includes response.body, %(data-return="#{page}")

        # -- She adds her Visa in Airwallex's form (the page's script does these two calls) --
        post "/account/card/setup", as: :json
        assert_response :ok
        intent = response.parsed_body["intent_id"]
        airwallex.complete_setup(intent)
        post "/account/card", params: { intent_id: intent }, as: :json
        assert_response :ok
        assert_equal "Visa ending 4242", response.parsed_body["card"]

        # -- Back on the link, she accepts; the lesson is more than 6 days away, so nothing is held yet --
        get page
        sees "Accept this lesson?", "S$80 is held on your card 6 days before the lesson.", "Paying with Visa ending 4242"
        doesnt_see "Add a card to accept"
        post "#{page}/confirm"
        follow_redirect!
        sees "Your lesson is booked"
      end
      lesson_page = "/home/lessons/#{@lesson_id}"
      # What Airwallex was asked to hold and to take for this lesson (Lisa's other lessons are held and charged too).
      for_it = ->(asked) { asked.select { |intent, _| CardPayment.find_by(intent_id: intent)&.lesson_id == @lesson_id }.map(&:last) }
      held_for_it = -> { for_it.call(airwallex.held) }
      taken_for_it = -> { for_it.call(airwallex.captured) }
      assert_empty held_for_it.call

      # -- 6 days before the lesson, Sun 13 Dec at 10:00 am, the price is held on her card --
      travel_to(t("2026-12-13 09:55")) { CardHoldsJob.perform_now }
      assert_empty held_for_it.call
      travel_to(t("2026-12-13 10:00")) { CardHoldsJob.perform_now }
      assert_equal [ 8000 ], held_for_it.call

      # -- The lesson ends at 11:00 am on Sat 19 Dec and the charge job takes the money --
      travel_to(t("2026-12-19 10:59")) { CardChargesJob.perform_now }
      assert_empty taken_for_it.call
      travel_to(t("2026-12-19 11:00")) do
        CardChargesJob.perform_now
        assert_equal [ 8000 ], taken_for_it.call

        # -- Lisa sees it paid, on the lesson's page and in her lesson history --
        get lesson_page
        assert_response :ok
        sees "Completed", "Tennis with Daniel", "Chloe, 1 h", "Price S$80", "Payment S$80 charged to your card"
        get "/home/history"
        assert_equal "Sat 19 Dec, 10:00 am Tennis with Daniel Chloe S$80 charged to your card", row_text(lesson_page)

        # -- Daniel's wallet has the lesson, the price less HiCoach's fee, available in 2 days --
        get "/api/v1/coach/wallet", headers: auth(:daniel)
        assert_response :ok
        earned = response.parsed_body["earnings"].find { _1["title"] == "Lesson with Chloe" && _1["dated_on"] == "2026-12-19" }
        assert earned, "Daniel's wallet doesn't list Chloe's lesson"
        assert_equal 8000 - Fees.fee_cents(8000), earned["amount_cents"]
        assert_equal "2026-12-21", earned["available_on"]
        pending = response.parsed_body["pending"].find { _1["available_on"] == "2026-12-21" }
        assert_equal earned["amount_cents"], pending&.fetch("amount_cents")
        assert pending["line"].end_with?("available from Mon 21 Dec"), pending["line"]

        # -- Staff see the payment on Lisa's page in the admin panel --
        sign_in_staff
        get admin_student_path(users(:lisa))
        assert_response :ok
        sees "Spent: S$80.", "Visa ending 4242"
        assert_equal "Sat 19 Dec 2026, 10:00 am Chloe, tennis Daniel Reyes Condo court, East Coast Completed S$80 charged",
                     css_select("tr").find { _1.at_css("a[href='#{admin_lesson_path(@lesson_id)}']") }&.text&.squish
      end
    end
  end
end
