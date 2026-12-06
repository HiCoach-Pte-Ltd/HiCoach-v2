class CreateCoachSetupTables < ActiveRecord::Migration[8.1]
  def change
    create_table :coach_profiles, id: :uuid do |t|
      t.references :user, type: :uuid, null: false, foreign_key: true, index: { unique: true }
      t.string :slug, null: false
      t.string :photo_url
      t.text :bio
      t.timestamps
    end
    add_index :coach_profiles, :slug, unique: true

    create_table :sports, id: :uuid do |t|
      t.string :name, null: false
      t.timestamps
    end
    add_index :sports, "lower(name)", unique: true, name: "index_sports_on_lower_name"

    create_table :coach_sports, id: :uuid do |t|
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true
      t.references :sport, type: :uuid, null: false, foreign_key: true
      t.integer :hourly_rate_cents, null: false # SGD cents
      t.timestamps
    end
    add_index :coach_sports, [ :coach_profile_id, :sport_id ], unique: true

    create_table :coach_students, id: :uuid do |t|
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true
      t.references :payer, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.references :learner, type: :uuid, null: false, foreign_key: true
      t.boolean :invited_by_coach, null: false, default: false
      t.date :joined_on, null: false
      t.timestamps
    end
    add_index :coach_students, [ :coach_profile_id, :payer_id, :learner_id ], unique: true,
              name: "index_coach_students_on_coach_payer_learner"

    create_table :weekly_availabilities, id: :uuid do |t|
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true
      t.integer :weekday, null: false      # 1 = Monday .. 7 = Sunday
      t.integer :start_minute, null: false # minutes from midnight, Singapore time
      t.integer :end_minute, null: false
      t.timestamps
    end

    create_table :coach_holidays, id: :uuid do |t|
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true
      t.date :starts_on, null: false
      t.date :ends_on, null: false
      t.datetime :set_at, null: false
      t.timestamps
    end

    create_table :calendar_connections, id: :uuid do |t|
      t.references :user, type: :uuid, null: false, foreign_key: true
      t.string :google_account, null: false
      t.text :access_token   # encrypted by Active Record
      t.text :refresh_token  # encrypted by Active Record
      t.datetime :token_expires_at
      t.timestamps
    end
    add_index :calendar_connections, [ :user_id, :google_account ], unique: true

    create_table :calendar_busy_blocks, id: :uuid do |t|
      t.references :user, type: :uuid, null: false, foreign_key: true
      t.datetime :starts_at, null: false
      t.datetime :ends_at, null: false
      t.timestamps
    end
    add_index :calendar_busy_blocks, [ :user_id, :starts_at ]
  end
end
