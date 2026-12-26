require "test_helper"

# Every day, week and month is Singapore's. Until 8:00 am it is still the day before in UTC, and nearly every other test is
# later in the day, so a day read in UTC shows in none of them (S757): here it is refused as it is written.
class SingaporeDaysTest < ActiveSupport::TestCase
  # A whole moment in UTC, as Airwallex, Google and a calendar file take it, is still the same moment.
  MOMENT = /\.(iso8601|strftime\(.*%SZ)/
  # The day as UTC, the machine's clock, or a day in no time zone.
  OTHER_DAY = /(?<!Time)\.(utc|getutc|gmtime)\b(?!#{MOMENT})|in_time_zone\(.UTC|\b(Date\.today|DateTime\.now|Time\.now)\b/
  # Google Cloud Storage signs with UTC's day; the old app kept its weekly times in UTC, and Postgres its columns.
  MEANT = %w[app/services/media_store/gcs.rb app/services/import/v1/cards.rb app/services/import/v1/weekly_lessons.rb].freeze

  test "no day is read in UTC" do
    files = Dir.glob("{app,lib}/**/*.{rb,erb,rake}", base: Rails.root) - MEANT
    found = files.flat_map do |file|
      Rails.root.join(file).readlines.each_with_index.filter_map { |line, i| "#{file}:#{i + 1} #{line.strip}" if line.sub(/^\s*#.*/, "").match?(OTHER_DAY) }
    end
    assert_empty found, "Say in_time_zone and not utc, Date.current and not Date.today"
  end

  test "a day without a time zone named is Singapore's" do
    travel_to(Time.utc(2026, 12, 31, 16, 30)) do
      assert_equal [ Date.new(2027, 1, 1) ] * 3, [ Date.current, Time.current.to_date, Date.new(2027, 1, 1).in_time_zone.in_time_zone.to_date ]
    end
    lesson = lessons(:chloe_today)
    lesson.update!(starts_at: Time.utc(2026, 12, 31, 16, 30), ends_at: Time.utc(2026, 12, 31, 17, 30))
    assert_equal Date.new(2027, 1, 1), lesson.reload.starts_at.to_date
  end
end
