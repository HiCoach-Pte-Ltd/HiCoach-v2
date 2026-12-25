require "test_helper"
require_relative "../integration/admin/admin_test_helper"

# A date with a year the database can't hold is answered as a bad request (config/initializers/dates_out_of_range.rb).
class DatesOutOfRangeTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  FAR = %w[+99999999-01-01 -9999-01-01].freeze

  test "in the app's API, whatever reads the date, and nothing changes" do
    travel_to t("2026-12-12 08:45")
    headers = auth(:daniel)
    FAR.each do |day|
      assert_no_difference(-> { SingleDateHours.count }) { delete "/api/v1/coach/weekly_hours/other_dates/#{day}", headers: headers }
      assert_response :bad_request, day
    end
  end

  test "on a page" do
    sign_in_staff
    get admin_lessons_path(day: FAR.first)
    assert_response :bad_request
  end
end
