require "test_helper"

class WebLessonCalendarFilesTest < ActionDispatch::IntegrationTest
  def link(lesson) = URI(LessonCalendarFile.url(lesson)).then { "#{_1.path}?#{_1.query}" }

  test "the link gives the lesson's calendar file" do
    travel_to(t("2026-12-12 08:45")) { get link(lessons(:marcus_today)) }
    assert_response :ok
    assert_equal "text/calendar; charset=utf-8", response.media_type + "; charset=" + response.charset
    assert_includes response.body, "SUMMARY:[HiCoach] Tennis Lesson with Marcus"
    assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]
  end

  test "a wrong link, or a lesson no longer confirmed, is not found with words, not a blank page" do
    get "/calendar/lesson?t=nonsense"
    assert_response :not_found
    assert_includes response.body, "This link has ended"
    assert_includes response.body, "Open the lesson in HiCoach again, then tap Add to calendar."
    url = link(lessons(:marcus_today))
    lessons(:marcus_today).update!(status: "cancelled")
    get url
    assert_response :not_found
  end

  test "a link more than an hour old shows the words, not a blank 404 (P47)" do
    url = travel_to(t("2026-12-12 08:45")) { link(lessons(:marcus_today)) }
    travel_to(t("2026-12-12 09:46")) { get url }
    assert_response :not_found
    assert_includes response.body, "Open the lesson in HiCoach again, then tap Add to calendar."
  end

  test "a link to a class's file that has ended says to open the class" do
    get "/calendar/class?t=nonsense"
    assert_response :not_found
    assert_includes response.body, "Open the class in HiCoach again, then tap Add to calendar."
  end
end
