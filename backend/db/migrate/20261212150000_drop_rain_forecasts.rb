# OpenWeather's chance of rain is no longer read or shown (Joshua, 12 Dec 2026: "let's just use
# NEA's forecast"), so the table that kept it for each lesson place goes. NEA's forecasts live in
# weather_feeds.
class DropRainForecasts < ActiveRecord::Migration[8.1]
  def change
    drop_table :rain_forecasts, id: :uuid do |t|
      t.references :place, type: :uuid, null: false, foreign_key: true, index: { unique: true }
      t.jsonb :blocks, null: false, default: []
      t.datetime :fetched_at, null: false
      t.timestamps
    end
  end
end
