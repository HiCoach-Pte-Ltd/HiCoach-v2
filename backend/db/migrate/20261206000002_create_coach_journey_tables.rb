# Records the coach journeys keep: changes to a series (for a period, or for one week), the weeks a
# series change names, penalty points, and notifications (recorded here; sent by a later slice).
class CreateCoachJourneyTables < ActiveRecord::Migration[8.1]
  def change
    # A series' time shifted by offset_minutes for the usual dates from from_on to until_on
    # (no until_on: for good).
    create_table :series_periods, id: :uuid do |t|
      t.references :recurring_series, type: :uuid, null: false, foreign_key: true
      t.date :from_on, null: false                 # Singapore dates
      t.date :until_on
      t.integer :offset_minutes, null: false
      t.references :reschedule_request, type: :uuid, null: true, foreign_key: true
      t.timestamps
    end

    # One week of a series that is skipped, or moved to its own time. Keyed by the usual start.
    create_table :series_weeks, id: :uuid do |t|
      t.references :recurring_series, type: :uuid, null: false, foreign_key: true, index: false
      t.datetime :usual_starts_at, null: false
      t.string :status, null: false                # skipped | moved
      t.datetime :starts_at                        # moved only
      t.datetime :ends_at
      t.string :reason, null: false                # holiday | student_holiday | taken | coach_choice
      t.references :lesson, type: :uuid, null: true, foreign_key: true
      t.references :coach_holiday, type: :uuid, null: true, foreign_key: true
      t.timestamps
    end
    add_index :series_weeks, [ :recurring_series_id, :usual_starts_at ], unique: true

    # The weeks a series change names before it is sent: skip them, or move them to another time.
    create_table :reschedule_request_weeks, id: :uuid do |t|
      t.references :reschedule_request, type: :uuid, null: false, foreign_key: true, index: false
      t.datetime :usual_starts_at, null: false
      t.string :choice, null: false                # skip | move
      t.datetime :new_starts_at                    # move only
      t.datetime :new_ends_at
      t.timestamps
    end
    add_index :reschedule_request_weeks, [ :reschedule_request_id, :usual_starts_at ], unique: true,
                                                                                     name: "index_reschedule_request_weeks_on_request_and_week"

    create_table :penalty_points, id: :uuid do |t|
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true
      t.references :lesson, type: :uuid, null: false, foreign_key: true, index: { unique: true }
      t.string :reason, null: false                # cancelled_within_24_hours | holiday_within_24_hours
      t.datetime :given_at, null: false
      t.timestamps
    end

    create_table :notifications, id: :uuid do |t|
      t.references :user, type: :uuid, null: false, foreign_key: true
      t.string :kind, null: false
      t.references :lesson, type: :uuid, null: true, foreign_key: true
      t.references :recurring_series, type: :uuid, null: true, foreign_key: true
      t.references :coach_holiday, type: :uuid, null: true, foreign_key: true
      t.jsonb :data, null: false, default: {}
      t.string :channel, null: false, default: "in_app"
      t.datetime :sent_at
      t.datetime :read_at
      t.timestamps
    end
  end
end
