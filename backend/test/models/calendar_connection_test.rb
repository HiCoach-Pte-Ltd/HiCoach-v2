require "test_helper"

class CalendarConnectionTest < ActiveSupport::TestCase
  test "token columns are encrypted at rest" do
    conn = CalendarConnection.create!(user: users(:daniel), google_account: "daniel@example.sg",
                                      access_token: "access-secret", refresh_token: "refresh-secret")
    raw = CalendarConnection.connection.select_one(
      "SELECT access_token, refresh_token FROM calendar_connections WHERE id = '#{conn.id}'")
    assert_not_includes raw["access_token"], "access-secret"
    assert_not_includes raw["refresh_token"], "refresh-secret"
    assert_equal "access-secret", conn.reload.access_token
  end
end
