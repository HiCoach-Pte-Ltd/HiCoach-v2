require "test_helper"

class CoachIncomeStatementApiTest < ActionDispatch::IntegrationTest
  PATH = "/api/v1/coach/income_statement".freeze

  def fetch(path) = travel_to(t("2026-12-12 08:45")) { get path, headers: auth(:daniel) }

  test "GET /api/v1/coach/income_statement has the shape of docs/api/examples/coach_income_statement.json" do
    fetch PATH
    assert_response :ok
    assert_matches_example "coach_income_statement.json", response.parsed_body
    assert_equal "2026", response.parsed_body["year"]
  end

  test "the files are downloads" do
    fetch "#{PATH}/file?year=2026&kind=pdf"
    assert_response :ok
    assert_equal "application/pdf", response.media_type
    assert_includes response.headers["Content-Disposition"], 'filename="HiCoach income statement 2026.pdf"'
    assert response.body.b.start_with?("%PDF")

    fetch "#{PATH}/file?year=2026&kind=csv"
    assert_equal "text/csv", response.media_type
    assert_includes response.headers["Content-Disposition"], "2026.csv"
    assert_includes response.body, "Students paid"
  end

  test "it is for coaches only" do
    [ PATH, "#{PATH}/file" ].each do |path|
      get path
      assert_response :unauthorized
      get path, headers: auth(:lisa)
      assert_response :forbidden
    end
  end
end
