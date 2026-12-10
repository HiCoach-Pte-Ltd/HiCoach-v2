require "test_helper"

# Lisa disagrees about Chloe's lesson, today 11:00 am to 12:00 pm, in a browser,
# hicoach.app/home/lessons/<id>/disagree, or answers Daniel (spec, "Weather reports, coach no-show
# and contests", Joshua, 11 Dec 2026).
class WebDisagreementPagesTest < ActionDispatch::IntegrationTest
  def lesson = lessons(:chloe_today)
  def lesson_path = "/home/lessons/#{lesson.id}"
  def link = %(href="#{lesson_path}/disagree">)

  def as_lisa(at, &)
    travel_to(t(at)) do
      post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "/home" }
      yield
    end
  end

  def page_text = CGI.unescapeHTML(response.body)

  test "before the lesson ends, and after the 48 hours, there is no button" do
    [ "2026-12-12 11:59", "2026-12-14 12:00" ].each do |at|
      as_lisa(at) do
        get lesson_path
        assert_not_includes response.body, link
        get "#{lesson_path}/disagree"
        assert_redirected_to lesson_path
      end
    end
  end

  test "Lisa says why, and the lesson's page then shows it" do
    as_lisa("2026-12-12 12:30") do
      get lesson_path
      assert_includes response.body, "#{link}Disagree"
      get "#{lesson_path}/disagree"
      assert_response :ok
      assert_includes page_text, "Daniel sees what you write and can answer. HiCoach then decides, and you're both told."

      post "#{lesson_path}/disagree", params: { text: "Daniel left at 11:30.\n<b>Really</b>" }
      assert_redirected_to lesson_path
      follow_redirect!
      assert_includes page_text, "Sent. Daniel is told, and HiCoach looks into it."
      assert_includes page_text, "Daniel is told and can send their side. Then HiCoach decides."
      assert_includes response.body, "Daniel left at 11:30.\n&lt;b&gt;Really&lt;/b&gt;"
      assert_not_includes response.body, link
    end
  end

  test "nothing typed keeps the form open and says so" do
    as_lisa("2026-12-12 12:30") { post "#{lesson_path}/disagree", params: { text: " " } }
    assert_response :unprocessable_entity
    assert_includes response.body, "Say what happened, in up to 1,000 characters."
  end

  test "when Daniel disagrees her home asks for her side, and she sends it" do
    Disagreements::Write.new(lesson, user: users(:daniel), side: "coach", text: "We played until 12:30.", now: t("2026-12-12 12:30")).call
    as_lisa("2026-12-13 09:00") do
      get "/home"
      assert_includes page_text, "Daniel disagrees about this lesson. Send your side."
      assert_includes response.body, %(href="#{lesson_path}")
      get lesson_path
      assert_includes response.body, "#{link}Send your side"
      get "#{lesson_path}/disagree"
      assert_includes page_text, "Daniel wrote"
      assert_includes page_text, "We played until 12:30."

      post "#{lesson_path}/disagree", params: { text: "We stopped at 12." }
      get "/home"
      assert_not_includes page_text, "Daniel disagrees about this lesson."
    end
    assert_equal "We stopped at 12.", lesson.disagreement.reload.reply
  end

  test "someone else's lesson is not found" do
    other = Lesson.where.not(payer: users(:lisa)).where.not(learner: learners(:chloe)).first
    as_lisa("2026-12-12 12:30") do
      post "/home/lessons/#{other.id}/disagree", params: { text: "Hello." }
      assert_response :not_found
    end
  end
end
