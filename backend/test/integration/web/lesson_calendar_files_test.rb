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

  test "a wrong link, or a lesson no longer confirmed, is not found" do
    get "/calendar/lesson?t=nonsense"
    assert_response :not_found
    url = link(lessons(:marcus_today))
    lessons(:marcus_today).update!(status: "cancelled")
    get url
    assert_response :not_found
  end
end
