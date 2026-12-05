# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_05_000003) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"
  enable_extension "pgcrypto"

  create_table "allowlisted_jwts", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "jti", null: false
    t.string "aud"
    t.datetime "exp", null: false
    t.uuid "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["jti"], name: "index_allowlisted_jwts_on_jti", unique: true
    t.index ["user_id"], name: "index_allowlisted_jwts_on_user_id"
  end

  create_table "calendar_busy_blocks", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.datetime "starts_at", null: false
    t.datetime "ends_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "starts_at"], name: "index_calendar_busy_blocks_on_user_id_and_starts_at"
    t.index ["user_id"], name: "index_calendar_busy_blocks_on_user_id"
  end

  create_table "calendar_connections", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.string "google_account", null: false
    t.text "access_token"
    t.text "refresh_token"
    t.datetime "token_expires_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "google_account"], name: "index_calendar_connections_on_user_id_and_google_account", unique: true
    t.index ["user_id"], name: "index_calendar_connections_on_user_id"
  end

  create_table "coach_holidays", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "coach_profile_id", null: false
    t.date "starts_on", null: false
    t.date "ends_on", null: false
    t.datetime "set_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["coach_profile_id"], name: "index_coach_holidays_on_coach_profile_id"
  end

  create_table "coach_profiles", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.string "slug", null: false
    t.string "photo_url"
    t.text "bio"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["slug"], name: "index_coach_profiles_on_slug", unique: true
    t.index ["user_id"], name: "index_coach_profiles_on_user_id", unique: true
  end

  create_table "coach_sports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "coach_profile_id", null: false
    t.uuid "sport_id", null: false
    t.integer "hourly_rate_cents", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["coach_profile_id", "sport_id"], name: "index_coach_sports_on_coach_profile_id_and_sport_id", unique: true
    t.index ["coach_profile_id"], name: "index_coach_sports_on_coach_profile_id"
    t.index ["sport_id"], name: "index_coach_sports_on_sport_id"
  end

  create_table "coach_students", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "coach_profile_id", null: false
    t.uuid "payer_id", null: false
    t.uuid "learner_id", null: false
    t.boolean "invited_by_coach", default: false, null: false
    t.date "joined_on", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["coach_profile_id", "payer_id", "learner_id"], name: "index_coach_students_on_coach_payer_learner", unique: true
    t.index ["coach_profile_id"], name: "index_coach_students_on_coach_profile_id"
    t.index ["learner_id"], name: "index_coach_students_on_learner_id"
    t.index ["payer_id"], name: "index_coach_students_on_payer_id"
  end

  create_table "guardian_links", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "parent_id", null: false
    t.uuid "learner_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["learner_id"], name: "index_guardian_links_on_learner_id"
    t.index ["parent_id", "learner_id"], name: "index_guardian_links_on_parent_id_and_learner_id", unique: true
    t.index ["parent_id"], name: "index_guardian_links_on_parent_id"
  end

  create_table "learners", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.uuid "user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_learners_on_user_id"
  end

  create_table "sports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((name)::text)", name: "index_sports_on_lower_name", unique: true
  end

  create_table "users", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "email", null: false
    t.string "name", null: false
    t.string "encrypted_password"
    t.string "google_uid"
    t.string "apple_uid"
    t.text "roles", default: [], null: false, array: true
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["apple_uid"], name: "index_users_on_apple_uid", unique: true
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["google_uid"], name: "index_users_on_google_uid", unique: true
  end

  create_table "weekly_availabilities", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "coach_profile_id", null: false
    t.integer "weekday", null: false
    t.integer "start_minute", null: false
    t.integer "end_minute", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["coach_profile_id"], name: "index_weekly_availabilities_on_coach_profile_id"
  end

  add_foreign_key "allowlisted_jwts", "users", on_delete: :cascade
  add_foreign_key "calendar_busy_blocks", "users"
  add_foreign_key "calendar_connections", "users"
  add_foreign_key "coach_holidays", "coach_profiles"
  add_foreign_key "coach_profiles", "users"
  add_foreign_key "coach_sports", "coach_profiles"
  add_foreign_key "coach_sports", "sports"
  add_foreign_key "coach_students", "coach_profiles"
  add_foreign_key "coach_students", "learners"
  add_foreign_key "coach_students", "users", column: "payer_id"
  add_foreign_key "guardian_links", "learners"
  add_foreign_key "guardian_links", "users", column: "parent_id"
  add_foreign_key "learners", "users"
  add_foreign_key "weekly_availabilities", "coach_profiles"
end
