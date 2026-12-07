# The coach's settings (spec, "Coach set-up, 7 Dec 2026"), and the ones each lesson and series keeps
# from the day it was booked (rule 11 of the plan review: the cancellation window and weather step).
# A coach sport can wait for its rate: the set-up path picks the sport first and the rate a step later.
class AddCoachSettings < ActiveRecord::Migration[8.1]
  def change
    change_table :coach_profiles, bulk: true do |t|
      t.integer :cancellation_window_hours, null: false, default: 24
      # Minutes after midnight on the day before the lesson (1200 = 8 pm); set, it replaces the hours.
      t.integer :cancellation_night_before_minute
      t.integer :minimum_notice_hours, null: false, default: 0
      t.integer :travel_minutes, null: false, default: 0
      t.integer :weather_step_minutes, null: false, default: 15
      # How many times one reschedule request can offer: nil is no limit, 0 is no reschedule requests.
      t.integer :reschedule_times_limit
      t.string :trips_start_from
      # [{"km" => 5, "cents" => 3000}, ...], nearest first.
      t.jsonb :surcharge_tiers, null: false, default: []
      t.boolean :surcharge_when_no_trip, null: false, default: false
      t.string :tags, array: true, null: false, default: []
      t.datetime :invite_step_done_at
    end

    change_table :lessons, bulk: true do |t|
      t.integer :cancellation_night_before_minute
      t.integer :weather_step_minutes, null: false, default: 15
    end

    change_table :recurring_series, bulk: true do |t|
      t.integer :cancellation_night_before_minute
      t.integer :weather_step_minutes, null: false, default: 15
    end

    change_column_null :coach_sports, :hourly_rate_cents, true
  end
end
