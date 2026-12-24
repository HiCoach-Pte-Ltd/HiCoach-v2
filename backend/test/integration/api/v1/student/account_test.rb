require "test_helper"

# The app's Account tab (piece A9, server part): what the tab shows, from the services behind hicoach.app's
# pages. Sat 12 Dec 2026, 8:45 am. Lisa Moh pays for her daughter Chloe, born in 2017; Lisa has connected her
# Google Calendar, lisa.moh@gmail.example. Marcus Tan has no child and no calendar.
class StudentAccountApiTest < ActionDispatch::IntegrationTest
  ACCOUNT = "/api/v1/student/account".freeze

  def lisa = users(:lisa)
  def body = response.parsed_body

  setup { travel_to t("2026-12-12 08:45") }

  def auth(name)
    users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    super
  end

  test "Lisa's tab: her name, her card, Chloe, holidays, Google Calendar and her WhatsApp number, in the drawing's order" do
    give_card(lisa)
    with_payments do
      with_google_calendar do
        get ACCOUNT, headers: auth(:lisa)
      end
    end
    assert_response :ok
    assert_matches_example "student_account.json", body
    assert_equal %w[name email_line card payments children holidays google_calendar whatsapp], body.keys
    assert_equal [ "Lisa Moh", "lisa.moh@example.sg" ], body.values_at("name", "email_line")
    assert_equal({ "label" => "Your card", "line" => "Visa ending 4242", "api_path" => "/api/v1/student/card",
                   "browser_line" => "The app can't open the card form in a browser. Add or change your card on hicoach.app.",
                   "web_url" => "https://hicoach.app/account/card" }, body["card"])
    assert_equal({ "label" => "Your children", "line" => "Chloe", "count" => 1,
                   "children" => [ { "id" => learners(:chloe).id, "name" => "Chloe", "age_line" => "9 this year" } ] }, body["children"])
    assert_equal({ "label" => "Holidays", "line" => "No holidays set", "api_path" => "/api/v1/student/holidays",
                   "web_url" => "https://hicoach.app/account/holidays" }, body["holidays"])
    assert_equal({ "label" => "Google Calendar", "state" => "connected", "line" => "Connected to lisa.moh@gmail.example",
                   "calendar_label" => "Google Calendar connected", "api_path" => "/api/v1/student/calendar", "web_url" => "https://hicoach.app/account/calendar" }, body["google_calendar"])
    assert_equal({ "label" => "WhatsApp number", "line" => "+65 9123 0006" }, body["whatsapp"])
  end

  test "an address Apple made to hide theirs isn't shown" do
    lisa.update!(email: "x7k2p9@privaterelay.appleid.com")
    get ACCOUNT, headers: auth(:lisa)
    assert_equal "Signed in with Apple", body["email_line"]
  end

  test "the next holiday's dates, as hicoach.app's holidays page writes them" do
    StudentHoliday.create!(learner: learners(:chloe), starts_on: Date.new(2027, 1, 20), ends_on: Date.new(2027, 1, 22), set_by: lisa)
    StudentHoliday.create!(learner: learners(:chloe), starts_on: Date.new(2026, 12, 19), ends_on: Date.new(2027, 1, 2), set_by: lisa)
    get ACCOUNT, headers: auth(:lisa)
    assert_equal "Sat 19 Dec – Sat 2 Jan", body.dig("holidays", "line")
  end

  test "Google Calendar's row: left out while it is switched off, and says when access was lost or nothing is connected" do
    get ACCOUNT, headers: auth(:lisa)
    assert_nil body["google_calendar"]

    with_google_calendar do
      calendar_connections(:lisa).update!(access_lost_at: Time.current)
      get ACCOUNT, headers: auth(:lisa)
      assert_equal [ "access_lost", "Access lost. Connect again" ], body["google_calendar"].values_at("state", "line")

      get ACCOUNT, headers: auth(:marcus)
      assert_equal [ "not_connected", "Not connected" ], body["google_calendar"].values_at("state", "line")
    end
  end

  test "the card's row: left out while payments are off, with no line before a card is saved, and each login's own" do
    give_card(lisa)
    get ACCOUNT, headers: auth(:lisa)
    assert_nil body["card"]

    with_payments do
      get ACCOUNT, headers: auth(:marcus)
      assert_equal [ "Your card", nil, "/api/v1/student/card" ], body["card"].values_at("label", "line", "api_path")
    end
  end

  test "someone with no child and no number: no names and no number" do
    users(:marcus).update!(whatsapp_number: nil)
    get ACCOUNT, headers: auth(:marcus)
    assert_response :ok
    assert_equal [ "Marcus Tan", nil, 0, [] ], [ body["name"], *body["children"].values_at("line", "count", "children") ]
    assert_nil body.dig("whatsapp", "line")
  end

  test "a coach with no student side gets an empty tab with their name, as the other student endpoints give them nothing" do
    get ACCOUNT, headers: auth(:daniel)
    assert_response :ok
    assert_equal [ "Daniel Reyes", 0, "No holidays set" ], [ body["name"], body.dig("children", "count"), body.dig("holidays", "line") ]
  end

  test "signed out is 401, and a switched-off account's token opens nothing" do
    get ACCOUNT
    assert_response :unauthorized

    headers = auth(:lisa)
    lisa.update_columns(switched_off_at: Time.current)
    get ACCOUNT, headers: headers
    assert_response :unauthorized
    assert_equal "account_switched_off", body.dig("error", "code")
  end
end
