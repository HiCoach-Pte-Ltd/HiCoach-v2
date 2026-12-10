# Travel in "Earnings" asks Google Maps once a month for each coach (TravelLook), and stops before
# Google's free requests run out (RouteRequestCount).
class CreateTravelLooksAndRouteRequestCounts < ActiveRecord::Migration[8.1]
  def change
    create_table :travel_looks, id: :uuid do |t|
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true, index: false
      t.date :month, null: false
      t.string :period, null: false
      t.datetime :looked_at, null: false
      t.index %i[coach_profile_id month], unique: true
    end

    create_table :route_request_counts, id: :uuid do |t|
      t.date :month, null: false, index: { unique: true }
      t.integer :requests, null: false, default: 0
    end
  end
end
