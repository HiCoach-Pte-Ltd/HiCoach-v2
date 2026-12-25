require "test_helper"

# Lisa cancelled Chloe's lesson late, and its charge never came (Student::ChargeGivenUpTest has the cases): what she reads
# on hicoach.app and in the app.
class WebChargeGivenUpTest < ActionDispatch::IntegrationTest
  teardown { Payments.gateway = nil }

  test "the lesson's page and History, on the website and in the app, don't say that it was charged" do
    lisa, lesson = users(:lisa), lessons(:chloe_dec_19)
    Payments.gateway = Payments::Fake.new
    lesson.update_columns(reserved_credit_minutes: 0)
    travel_to t("2026-12-19 08:00")
    Lessons::CancelByStudent.new(lisa, lesson, scope: "this_lesson", now: Time.current).call
    travel_to t("2027-01-20 09:00")
    said = "You cancelled this lesson on Sat 19 Dec. It was a late cancellation, but nothing was charged to your card."

    post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: "/home" }
    get "/home/lessons/#{lesson.id}"
    assert_includes CGI.unescapeHTML(response.body), said
    get "/home/history"
    assert_equal "Cancelled", css_select("a[href='/home/lessons/#{lesson.id}']").sole.text[/Cancelled.*/]

    get "/api/v1/student/lessons/#{lesson.id}", headers: auth(:lisa)
    assert_includes response.body, said
    get "/api/v1/student/lessons/history", headers: auth(:lisa)
    assert_equal "Cancelled", response.parsed_body["months"].flat_map { _1["lessons"] }.find { _1["id"] == lesson.id }["cost"]
  end
end
