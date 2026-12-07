# Price changes (spec, "Recurring lessons" and "Coach set-up, 7 Dec 2026"): a coach's new hourly rate
# for one sport, and the recurring classes it reaches. A series told of a rise keeps its rate until
# the rise starts: next_rate_cents from next_rate_from, through the change that planned it.
class CreatePriceChanges < ActiveRecord::Migration[8.1]
  def change
    create_table :price_changes, id: :uuid do |t|
      t.references :coach_profile, null: false, foreign_key: true, type: :uuid
      t.references :sport, null: false, foreign_key: true, type: :uuid
      t.integer :rate_cents, null: false
      t.integer :previous_rate_cents
      # new_bookings, all_series or some_series.
      t.string :applies_to, null: false
      # When the rise reaches the series it raises; nil when it raises none.
      t.datetime :rises_from
      t.datetime :cancelled_at
      t.timestamps
    end

    change_table :recurring_series, bulk: true do |t|
      t.integer :next_rate_cents
      t.datetime :next_rate_from
      t.references :price_change, foreign_key: true, type: :uuid
    end
  end
end
