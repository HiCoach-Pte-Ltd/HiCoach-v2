require "test_helper"

# A student picks another time for a skipped week in a browser (spec, "Picking another time for a
# skipped week", 9 Dec 2026). Sat 12 Dec 2026, 8:45 am: Lisa pays for her daughter Chloe's Saturday
# 11:00 am lessons with Daniel; Daniel's holiday, Thu 24 to Sun 27 Dec, skips Sat 26 Dec.
class WebSkippedWeekPagesTest < ActionDispatch::IntegrationTest
  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)
  def lisa = users(:lisa)
  def week = SkippedWeeks.for_user(lisa, now: t("2026-12-12 08:45")).find { _1.starts_at == t("2026-12-26 11:00") }
  def path = "/home/weeks/#{week.id}"

  def sign_in(user)
    post "/auth/password", params: { email: user.email, password: "correct-horse", return_to: "/home" }
    assert_redirected_to "/home"
  end

  test "the home lists the skipped week, and its page offers Daniel's free times" do
    page_path = path
    at_sample_time do
      sign_in(lisa)
      get "/home"
      assert_includes response.body, "Skipped weeks"
      assert_includes response.body, "Sat 26 Dec"
      assert_includes response.body, "11:00 am"
      assert_includes response.body, "No lesson: Daniel is away. Pick another time by Sat 23 Jan."
      assert_includes response.body, %(href="#{page_path}")

      get page_path
    end
    assert_response :ok
    assert_includes response.body, "Pick another time for Sat 26 Dec"
    assert_includes response.body, "Chloe&#39;s weekly lesson with Daniel has no lesson on Sat 26 Dec at 11:00 am: Daniel is away."
    assert_includes response.body, "Pick one or more times that suit you. Daniel accepts one of them, or declines."
    assert_includes response.body, "The lesson costs S$80, as the weekly lesson does. You can pick until Sat 23 Jan."
    # Daniel is away that day, and isn't free at 11:00 on any other day: nothing to suggest.
    assert_not_includes response.body, "Suggested"
    assert_includes response.body, %(type="checkbox" name="times[]")
    assert_includes response.body, "Ask Daniel"
  end

  test "asking sends the times to Daniel, and the lesson's page lists them" do
    page_path = path
    times = Student::SkippedWeekPage.new(week, lisa, now: t("2026-12-12 08:45")).days.flat_map(&:slots).first(2).map(&:value)
    at_sample_time do
      sign_in(lisa)
      post page_path, params: { times: times + [ times.first ], note: "Mornings are best" }
      lesson = Lesson.find_by!(created_via: "skipped_week")
      assert_redirected_to "/home/lessons/#{lesson.id}"
      follow_redirect!
      assert_includes response.body, "Daniel has your request. You&#39;ll be told when Daniel answers."
      assert_includes response.body, "Times offered"
      assert_includes response.body, "Instead of Chloe&#39;s weekly lesson on Sat 26 Dec, which was skipped."
      assert_includes response.body, "Daniel picks one of the times offered, or declines."
      assert_equal 2, lesson.booking_times.count

      get "/home"
      assert_includes response.body, "Instead of Sat 26 Dec. Daniel hasn&#39;t confirmed yet."
      assert_includes response.body, "or 1 other time"
      assert_not_includes response.body, "Skipped weeks"

      get page_path
      assert_response :not_found
    end
  end

  test "a time that isn't free goes back to the page with the reason" do
    page_path = path
    at_sample_time do
      sign_in(lisa)
      post page_path, params: { times: [ "2026-12-15T03:00:00+08:00" ] }
      assert_redirected_to page_path
      follow_redirect!
      assert_includes response.body, ERB::Util.html_escape(Copy.refusal("slot_not_offered"))
    end
    assert_equal 0, Lesson.where(created_via: "skipped_week").count
  end

  test "someone else's week is not found, and signed out goes to the home" do
    page_path = path
    get page_path
    assert_redirected_to "/home"
    alex = users(:alex)
    alex.update!(password: "correct-horse")
    at_sample_time do
      sign_in(alex)
      get page_path
      assert_response :not_found
      post page_path, params: { times: [ "2026-12-28T07:00:00+08:00" ] }
      assert_response :not_found
    end
    assert_equal 0, Lesson.where(created_via: "skipped_week").count
  end
end
