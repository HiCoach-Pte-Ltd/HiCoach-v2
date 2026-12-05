class CreateLessonTables < ActiveRecord::Migration[8.1]
  def change
    create_table :recurring_series, id: :uuid do |t|
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true
      t.references :sport, type: :uuid, null: false, foreign_key: true
      t.references :learner, type: :uuid, null: false, foreign_key: true
      t.references :payer, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.integer :weekday, null: false         # 1 = Monday .. 7 = Sunday
      t.integer :start_minute, null: false    # minutes from midnight, Singapore time
      t.integer :duration_minutes, null: false
      t.string :repeats, null: false, default: "weekly"
      t.string :status, null: false, default: "waiting_for_coach"
      t.timestamps
    end

    create_table :lessons, id: :uuid do |t|
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true
      t.references :sport, type: :uuid, null: false, foreign_key: true
      t.references :learner, type: :uuid, null: false, foreign_key: true
      t.references :payer, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.references :recurring_series, type: :uuid, null: true, foreign_key: true
      t.datetime :starts_at, null: false      # stored UTC
      t.datetime :ends_at, null: false
      t.string :location_name
      t.string :court_booker                  # student | coach
      t.string :title
      t.text :coach_private_note
      t.text :coach_note_for_student
      t.text :student_note_for_coach
      t.string :status, null: false
      t.string :created_via, null: false
      t.datetime :original_starts_at
      t.integer :times_rescheduled, null: false, default: 0
      t.integer :rate_cents, null: false      # SGD cents
      t.integer :cancellation_window_hours, null: false
      t.timestamps
    end
    add_index :lessons, [ :coach_profile_id, :starts_at ]
    add_index :lessons, :status

    create_table :reschedule_requests, id: :uuid do |t|
      t.references :lesson, type: :uuid, null: false, foreign_key: true
      t.references :requested_by, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.datetime :new_starts_at, null: false
      t.datetime :new_ends_at, null: false
      t.string :scope, null: false
      t.string :status, null: false, default: "waiting"
      t.timestamps
    end

    create_table :student_holidays, id: :uuid do |t|
      t.references :learner, type: :uuid, null: false, foreign_key: true
      t.date :starts_on, null: false
      t.date :ends_on, null: false
      t.references :set_by, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.references :coach_profile, type: :uuid, null: true, foreign_key: true # present when a coach set it
      t.timestamps
    end

    create_table :cancellations, id: :uuid do |t|
      t.references :lesson, type: :uuid, null: false, foreign_key: true, index: { unique: true }
      t.references :cancelled_by, type: :uuid, null: true, foreign_key: { to_table: :users }
      t.string :reason, null: false
      t.boolean :inside_window, null: false   # true = cancelled inside the cancellation window (late)
      t.references :coach_holiday, type: :uuid, null: true, foreign_key: true
      t.references :student_holiday, type: :uuid, null: true, foreign_key: true
      t.datetime :waived_at
      t.references :waived_by, type: :uuid, null: true, foreign_key: { to_table: :users }
      t.datetime :cancelled_at, null: false
      t.timestamps
    end
  end
end
