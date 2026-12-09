# NEA's 2-hour and 24-hour forecasts in words are no longer read (Joshua, 9 Dec 2026: the lesson
# card shows only the chance of rain and the rain check), so their weather_feeds rows go. The rain
# readings row stays.
class DropNeaForecastFeeds < ActiveRecord::Migration[8.1]
  def up
    execute "DELETE FROM weather_feeds WHERE name IN ('nea_two_hour', 'nea_day')"
  end

  def down
    # Nothing to put back: the next run would have read them again, and none runs now.
  end
end
