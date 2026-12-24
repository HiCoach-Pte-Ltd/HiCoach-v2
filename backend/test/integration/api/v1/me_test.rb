require "test_helper"

# The signed-in person's own details: the WhatsApp number asked for at sign-up.
class MeTest < ActionDispatch::IntegrationTest
  test "a new login has no number yet" do
    users(:priya).update!(whatsapp_number: nil, password: "correct-horse")
    get "/api/v1/me", headers: auth(:priya)
    assert_response :success
    assert_nil response.parsed_body.dig("user", "whatsapp_number")
    assert response.parsed_body["user"].key?("whatsapp_number")
  end

  test "using the app records when the person was last seen, for the admin panel" do
    headers = auth(:daniel)
    users(:daniel).update_column(:last_seen_at, nil)
    travel_to(t("2026-12-12 10:00")) { get "/api/v1/me", headers: headers }
    assert_equal t("2026-12-12 10:00"), users(:daniel).reload.last_seen_at
  end

  test "PATCH saves the number with its country code" do
    headers = auth(:daniel)
    patch "/api/v1/me", params: { whatsapp_number: "8765 4321" }, headers: headers, as: :json
    assert_response :success
    assert_equal "+6587654321", response.parsed_body.dig("user", "whatsapp_number")
    assert_equal "+6587654321", users(:daniel).reload.whatsapp_number
  end

  # Spec, "WhatsApp numbers": told of a number in place of another, not of a first one or the same one saved again.
  test "a changed number is told to its person once; a first one and the same one aren't" do
    told = -> { Notification.where(user: users(:daniel), kind: "whatsapp_number_changed") }
    headers = auth(:daniel)
    save = ->(number) { patch "/api/v1/me", params: { whatsapp_number: number }, headers: headers, as: :json }
    save.("9123 0001")
    assert_empty told.call
    2.times { save.("8765 4321") }
    assert_equal({ "to_coach" => true }, told.call.sole.data)

    users(:daniel).update!(whatsapp_number: nil)
    save.("8765 4321")
    assert_equal 1, told.call.count
  end

  test "a number that doesn't look like one is refused, and the old one stays" do
    headers = auth(:daniel)
    [ "12345", "", nil, "not a number" ].each do |typed|
      patch "/api/v1/me", params: { whatsapp_number: typed }, headers: headers, as: :json
      assert_response :unprocessable_entity
      assert_equal "invalid_number", response.parsed_body.dig("error", "code")
    end
    assert_equal "+6591230001", users(:daniel).reload.whatsapp_number
  end

  test "a login moved from the old app without a name says so, and PATCH with a name settles it" do
    users(:daniel).update!(name: "daniel", name_needed: true)
    headers = auth(:daniel)
    get "/api/v1/me", headers: headers
    assert response.parsed_body.dig("user", "name_needed")

    patch "/api/v1/me", params: { name: "  Daniel   Reyes " }, headers: headers, as: :json
    assert_response :success
    assert_equal [ "Daniel Reyes", false ], response.parsed_body["user"].values_at("name", "name_needed")
    assert_equal "+6591230001", users(:daniel).reload.whatsapp_number, "the number is left as it was"
  end

  test "an empty or too long name is refused, and the old one stays" do
    users(:daniel).update!(name: "daniel", name_needed: true)
    headers = auth(:daniel)
    [ "", "   ", nil, "x" * (User::NAME_MAX + 1) ].each do |typed|
      patch "/api/v1/me", params: { name: typed }, headers: headers, as: :json
      assert_response :unprocessable_entity
      assert_equal [ "invalid_name", User::NAME_ASK ], response.parsed_body["error"].values_at("code", "message")
    end
    assert_equal [ "daniel", true ], users(:daniel).reload.slice(:name, :name_needed).values
  end

  test "PATCH needs a sign-in" do
    patch "/api/v1/me", params: { whatsapp_number: "91234567" }, as: :json
    assert_response :unauthorized
  end
end
