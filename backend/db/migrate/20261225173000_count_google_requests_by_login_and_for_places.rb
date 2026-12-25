# What Google Maps is asked in a month: each login's own trips, and the place suggestions and look-ups of everybody
# together (RouteRequestCount, PlaceRequestCount).
class CountGoogleRequestsByLoginAndForPlaces < ActiveRecord::Migration[8.1]
  def change
    add_column :route_request_counts, :beyond_shares, :integer, null: false, default: 0

    create_table :route_request_shares, id: :uuid do |t|
      t.references :user, type: :uuid, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.date :month, null: false
      t.integer :requests, null: false, default: 0
      t.index %i[user_id month], unique: true
    end

    create_table :place_request_counts, id: :uuid do |t|
      t.date :month, null: false
      t.string :kind, null: false
      t.integer :requests, null: false, default: 0
      t.index %i[month kind], unique: true
    end
  end
end
