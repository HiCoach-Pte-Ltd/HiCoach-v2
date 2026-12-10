require "test_helper"

# Daniel disagrees about Chloe's lesson, today 11:00 am to 12:00 pm, or answers Lisa, in the coach app.
class CoachDisagreementsApiTest < ActionDispatch::IntegrationTest
  def lesson = lessons(:chloe_today)
  def path = "/api/v1/coach/lessons/#{lesson.id}"

  def details(at: "2026-12-12 12:30")
    travel_to(t(at)) { get path, headers: auth(:daniel) }
    response.parsed_body
  end

  def send_text(text, as: :daniel, at: "2026-12-12 12:40")
    travel_to(t(at)) { post "#{path}/disagreement", params: { text: text }, headers: auth(as), as: :json }
  end

  test "the form is offered from the lesson's end, and sending it shows what he wrote" do
    assert_nil details(at: "2026-12-12 11:30")["disagree"]
    body = details
    assert_nil body["disagreement"]
    assert_equal({ "label" => "Disagree", "title" => "Disagree about this lesson",
                   "lines" => [ "Say what's wrong with how this lesson was recorded or charged. Lisa sees what you write and can answer. " \
                                "HiCoach then decides, and you're both told.", "You can send this once, until Mon 14 Dec, 12:00 pm." ],
                   "field" => "What happened?", "max_length" => 1000 }, body["disagree"])

    send_text("We played until 12:30.")
    assert_response :ok
    body = response.parsed_body
    assert_nil body["disagree"]
    assert_equal({ "title" => "Disagreement", "line" => "Lisa is told and can send their side. Then HiCoach decides.",
                   "messages" => [ { "label" => "You wrote", "text" => "We played until 12:30." } ] }, body["disagreement"])

    send_text("Again.")
    assert_response :conflict
    assert_equal "cant_disagree", response.parsed_body.dig("error", "code")
  end

  test "he answers Lisa with the same call" do
    Disagreements::Write.new(lesson, user: users(:lisa), side: "student", text: "Daniel left at 11:30.", now: t("2026-12-12 12:30")).call
    assert_equal [ "Send your side", "Your side" ], details["disagree"].values_at("label", "title")
    send_text("We finished at 12.")
    assert_response :ok
    assert_equal [ "Lisa wrote", "You wrote" ], response.parsed_body.dig("disagreement", "messages").pluck("label")
  end

  test "nothing typed is refused, and another coach can't write" do
    send_text(" ")
    assert_response :unprocessable_content
    assert_equal "disagree_text", response.parsed_body.dig("error", "code")
    send_text("Hello.", as: :other_coach)
    assert_response :not_found
    assert_equal 0, Disagreement.count
  end
end
