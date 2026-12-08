# What the coach's lesson cards say about rain is read from here, never asked for while a card is
# built (spec, "Weather on the lesson card", 8 Dec 2026). RefreshRainJob fills both tables.
# rain_forecasts: OpenWeather's chance of rain for one lesson place, in 3-hour blocks.
# weather_feeds: NEA's island-wide feeds, one row each: the 2-hour forecast, the 24-hour forecast,
# and the rain that fell at its stations over the last hours.
class CreateRainForecastsAndWeatherFeeds < ActiveRecord::Migration[8.1]
  def change
    create_table :rain_forecasts, id: :uuid do |t|
      t.references :place, type: :uuid, null: false, foreign_key: true, index: { unique: true }
      t.jsonb :blocks, null: false, default: []
      t.datetime :fetched_at, null: false
      t.timestamps
    end

    create_table :weather_feeds, id: :uuid do |t|
      t.string :name, null: false
      t.jsonb :payload, null: false, default: {}
      t.datetime :fetched_at, null: false
      t.timestamps
    end
    add_index :weather_feeds, :name, unique: true
  end
end
