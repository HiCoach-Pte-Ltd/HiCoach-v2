require "test_helper"
require "support/v1_database"

# Piece 3's bar (docs/superpowers/plans/2026-12-12-v1-import.md): a coach moved from the made-up v1 opens
# in v2 as any coach does, their Home, Schedule and booking page.
class V1ImportedCoachTest < ActionDispatch::IntegrationTest
  include V1Database::Connected

  test "a moved coach's Home, Schedule and booking page open" do
    travel_to Time.zone.parse("2027-01-03 09:00") do
      Import::V1::Run.call(write: true)
      daniel = moved(:daniel).coach_profile

      assert Coach::HomeSummary.new(daniel).call
      assert Coach::Schedule.new(daniel).call

      get "/#{daniel.slug}"
      assert_response :success
      assert_includes response.body, "Daniel Reyes"
    end
  end
end
