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

  test "PATCH saves the number with its country code" do
    headers = auth(:daniel)
    patch "/api/v1/me", params: { whatsapp_number: "8765 4321" }, headers: headers, as: :json
    assert_response :success
    assert_equal "+6587654321", response.parsed_body.dig("user", "whatsapp_number")
    assert_equal "+6587654321", users(:daniel).reload.whatsapp_number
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

  test "PATCH needs a sign-in" do
    patch "/api/v1/me", params: { whatsapp_number: "91234567" }, as: :json
    assert_response :unauthorized
  end
end
