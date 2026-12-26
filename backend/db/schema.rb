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

ActiveRecord::Schema[8.1].define(version: 2026_12_27_000000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"
  enable_extension "pgcrypto"

  create_table "account_joins", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "first_id", null: false
    t.uuid "second_id", null: false
    t.uuid "started_by_id", null: false
    t.uuid "ended_by_id"
    t.datetime "code_ok_at"
    t.datetime "moved_at"
    t.datetime "stopped_at"
    t.datetime "created_at", null: false
    t.index ["ended_by_id"], name: "index_account_joins_on_ended_by_id"
    t.index ["first_id"], name: "index_account_joins_on_first_id"
    t.index ["second_id"], name: "index_account_joins_on_second_id"
    t.index ["started_by_id"], name: "index_account_joins_on_started_by_id"
  end

  create_table "account_switches", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.uuid "staff_id", null: false
    t.string "action", null: false
    t.text "note"
    t.datetime "created_at", null: false
    t.boolean "apple_calendar_was_on", default: false, null: false
    t.index ["staff_id"], name: "index_account_switches_on_staff_id"
    t.index ["user_id"], name: "index_account_switches_on_user_id"
  end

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

  create_table "app_notices", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "platform", null: false
    t.string "words", null: false
    t.string "to_version"
    t.uuid "written_by_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["platform"], name: "index_app_notices_on_platform", unique: true
    t.index ["written_by_id"], name: "index_app_notices_on_written_by_id"
    t.check_constraint "platform::text = ANY (ARRAY['ios'::character varying, 'android'::character varying]::text[])", name: "app_notices_platform"
  end

  create_table "apple_links", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.string "client_id", null: false
    t.text "refresh_token", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "client_id"], name: "index_apple_links_on_user_id_and_client_id", unique: true
  end

  create_table "banners", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "image_key", null: false
    t.string "alt_text", null: false
    t.string "link_path"
    t.date "starts_on", null: false
    t.date "ends_on", null: false
    t.uuid "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_banners_on_created_by_id"
    t.index ["starts_on", "ends_on"], name: "index_banners_on_starts_on_and_ends_on"
  end

  create_table "booking_page_views", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "coach_profile_id", null: false
    t.uuid "visitor", null: false
    t.datetime "viewed_at", null: false
    t.index ["coach_profile_id", "viewed_at"], name: "index_booking_page_views_on_coach_profile_id_and_viewed_at"
  end

  create_table "booking_stops", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.uuid "stopped_by_id", null: false
    t.text "reason", null: false
    t.datetime "stopped_at", null: false
    t.uuid "lifted_by_id"
    t.datetime "lifted_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["lifted_by_id"], name: "index_booking_stops_on_lifted_by_id"
    t.index ["stopped_by_id"], name: "index_booking_stops_on_stopped_by_id"
    t.index ["user_id"], name: "index_booking_stops_on_user_id"
    t.index ["user_id"], name: "index_booking_stops_one_standing", unique: true, where: "(lifted_at IS NULL)"
  end

  create_table "booking_times", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "lesson_id", null: false
    t.datetime "starts_at", null: false
    t.datetime "ends_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["lesson_id"], name: "index_booking_times_on_lesson_id"
  end

  create_table "calendar_busy_blocks", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.datetime "starts_at", null: false
    t.datetime "ends_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "calendar_connection_id", null: false
    t.index ["calendar_connection_id"], name: "index_calendar_busy_blocks_on_calendar_connection_id"
    t.index ["user_id", "starts_at"], name: "index_calendar_busy_blocks_on_user_id_and_starts_at"
    t.index ["user_id"], name: "index_calendar_busy_blocks_on_user_id"
  end

  create_table "calendar_connections", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.string "google_account"
    t.text "access_token"
    t.text "refresh_token"
    t.datetime "token_expires_at"
    t.jsonb "calendars", default: [], null: false
    t.jsonb "blocking_ids", default: [], null: false
    t.datetime "busy_read_at"
    t.datetime "access_lost_at"
    t.string "hicoach_calendar_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "provider", default: "google", null: false
    t.string "phone_id"
    t.uuid "allowlisted_jwt_id"
    t.index ["allowlisted_jwt_id"], name: "index_calendar_connections_on_allowlisted_jwt_id", unique: true
    t.index ["user_id", "google_account"], name: "index_calendar_connections_on_user_id_and_google_account", unique: true
    t.index ["user_id"], name: "index_calendar_connections_on_user_id"
    t.index ["user_id"], name: "index_calendar_connections_one_iphone", unique: true, where: "((provider)::text = 'iphone'::text)"
    t.check_constraint "provider::text <> 'google'::text OR google_account IS NOT NULL", name: "calendar_connections_google"
    t.check_constraint "provider::text <> 'iphone'::text OR phone_id IS NOT NULL AND allowlisted_jwt_id IS NOT NULL", name: "calendar_connections_iphone"
    t.check_constraint "provider::text = ANY (ARRAY['google'::character varying, 'iphone'::character varying]::text[])", name: "calendar_connections_provider"
  end

  create_table "calendar_events", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "calendar_connection_id", null: false
    t.string "record_type", null: false
    t.uuid "record_id", null: false
    t.string "google_event_id", null: false
    t.jsonb "written", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "unseen", default: false, null: false
    t.index ["calendar_connection_id", "record_type", "record_id"], name: "index_calendar_events_on_record", unique: true
    t.index ["calendar_connection_id"], name: "index_calendar_events_on_calendar_connection_id"
  end

  create_table "cancellations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "lesson_id", null: false
    t.uuid "cancelled_by_id"
    t.string "reason", null: false
    t.boolean "inside_window", null: false
    t.uuid "coach_holiday_id"
    t.uuid "student_holiday_id"
    t.datetime "waived_at"
    t.uuid "waived_by_id"
    t.datetime "cancelled_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "waived_minutes"
    t.text "note"
    t.string "detail"
    t.index ["cancelled_by_id"], name: "index_cancellations_on_cancelled_by_id"
    t.index ["coach_holiday_id"], name: "index_cancellations_on_coach_holiday_id"
    t.index ["lesson_id"], name: "index_cancellations_on_lesson_id", unique: true
    t.index ["student_holiday_id"], name: "index_cancellations_on_student_holiday_id"
    t.index ["waived_by_id"], name: "index_cancellations_on_waived_by_id"
  end

  create_table "card_disputes", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "card_payment_id"
    t.string "airwallex_id", null: false
    t.string "stage", null: false
    t.string "status", null: false
    t.integer "amount_cents", null: false
    t.string "reason"
    t.datetime "respond_by"
    t.datetime "opened_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "package_purchase_id"
    t.integer "credit_minutes", default: 0, null: false
    t.integer "credit_cents", default: 0, null: false
    t.uuid "class_month_id"
    t.integer "refunded_cents", default: 0, null: false
    t.string "recorded_refund_ids", default: [], null: false, array: true
    t.datetime "refund_recorded_at"
    t.uuid "refund_recorded_by_id"
    t.integer "stood_in_cents", default: 0, null: false
    t.boolean "enquiry_accepted", default: false, null: false
    t.integer "enquired_cents", default: 0, null: false
    t.string "taken_before_ids", default: [], null: false, array: true
    t.datetime "no_refund_at"
    t.uuid "no_refund_by_id"
    t.uuid "ended_by_id"
    t.datetime "ended_at"
    t.string "ended_note"
    t.string "ended_as"
    t.datetime "taken_at"
    t.jsonb "recorded_refunds", default: [], null: false
    t.index ["airwallex_id"], name: "index_card_disputes_on_airwallex_id", unique: true
    t.index ["card_payment_id"], name: "index_card_disputes_on_card_payment_id"
    t.index ["class_month_id"], name: "index_card_disputes_on_class_month_id"
    t.index ["ended_by_id"], name: "index_card_disputes_on_ended_by_id"
    t.index ["no_refund_by_id"], name: "index_card_disputes_on_no_refund_by_id"
    t.index ["package_purchase_id"], name: "index_card_disputes_on_package_purchase_id"
    t.index ["refund_recorded_by_id"], name: "index_card_disputes_on_refund_recorded_by_id"
    t.check_constraint "num_nonnulls(card_payment_id, package_purchase_id, class_month_id) = 1", name: "card_disputes_one_payment"
  end

  create_table "card_payments", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "lesson_id"
    t.uuid "payer_id", null: false
    t.uuid "payment_card_id", null: false
    t.string "intent_id"
    t.integer "amount_cents", null: false
    t.integer "charged_cents"
    t.string "status", default: "starting", null: false
    t.string "failure_code"
    t.datetime "held_at"
    t.datetime "settled_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "group_class_place_id"
    t.datetime "taken_early_at"
    t.integer "surcharge_cents"
    t.integer "agreed_surcharge_cents"
    t.integer "agreed_surcharge_km"
    t.datetime "approval_opened_at"
    t.index ["group_class_place_id"], name: "index_card_payments_on_group_class_place_id"
    t.index ["group_class_place_id"], name: "index_card_payments_on_open_class_place", unique: true, where: "((status)::text = ANY ((ARRAY['starting'::character varying, 'held'::character varying, 'needs_action'::character varying])::text[]))"
    t.index ["intent_id"], name: "index_card_payments_on_intent_id", unique: true
    t.index ["lesson_id"], name: "index_card_payments_on_lesson_id"
    t.index ["lesson_id"], name: "index_card_payments_on_open_lesson", unique: true, where: "((status)::text = ANY ((ARRAY['starting'::character varying, 'held'::character varying, 'needs_action'::character varying])::text[]))"
    t.index ["payer_id"], name: "index_card_payments_on_payer_id"
    t.index ["payment_card_id"], name: "index_card_payments_on_payment_card_id"
  end

  create_table "card_refunds", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "card_payment_id"
    t.integer "amount_cents", null: false
    t.string "status", default: "starting", null: false
    t.string "request_id", null: false
    t.string "airwallex_id"
    t.string "airwallex_status"
    t.string "failure_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "class_month_id"
    t.uuid "package_purchase_id"
    t.uuid "settled_by_id"
    t.datetime "settled_at"
    t.string "settled_note"
    t.integer "by_hand_cents", default: 0, null: false
    t.string "earlier_ids", default: [], null: false, array: true
    t.datetime "failed_at"
    t.uuid "disagreement_id"
    t.integer "hicoach_paid_cents"
    t.index ["airwallex_id"], name: "index_card_refunds_on_airwallex_id", unique: true
    t.index ["card_payment_id"], name: "index_card_refunds_on_card_payment_id"
    t.index ["class_month_id"], name: "index_card_refunds_on_class_month_id"
    t.index ["disagreement_id"], name: "index_card_refunds_on_disagreement_id"
    t.index ["package_purchase_id"], name: "index_card_refunds_on_package_purchase_id"
    t.index ["request_id"], name: "index_card_refunds_on_request_id", unique: true
    t.index ["settled_by_id"], name: "index_card_refunds_on_settled_by_id"
    t.index ["status"], name: "index_card_refunds_on_status"
  end

  create_table "chat_openings", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "staff_id", null: false
    t.uuid "conversation_id", null: false
    t.datetime "opened_at", null: false
    t.index ["conversation_id"], name: "index_chat_openings_on_conversation_id"
    t.index ["opened_at"], name: "index_chat_openings_on_opened_at"
    t.index ["staff_id"], name: "index_chat_openings_on_staff_id"
  end

  create_table "chat_reports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "conversation_id", null: false
    t.uuid "reporter_id", null: false
    t.string "reported_by", null: false
    t.text "reason", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "dealt_with_at"
    t.uuid "dealt_with_by_id"
    t.index ["conversation_id"], name: "index_chat_reports_on_conversation_id"
    t.index ["dealt_with_by_id"], name: "index_chat_reports_on_dealt_with_by_id"
    t.index ["reporter_id"], name: "index_chat_reports_on_reporter_id"
  end

  create_table "class_month_shares", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "class_month_id", null: false
    t.uuid "group_class_id", null: false
    t.uuid "group_class_place_id"
    t.uuid "taken_off_id"
    t.integer "cents", null: false
    t.integer "coach_cents", null: false
    t.string "status", default: "kept", null: false
    t.datetime "refunded_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["class_month_id"], name: "index_class_month_shares_on_class_month_id"
    t.index ["group_class_id"], name: "index_class_month_shares_on_group_class_id"
    t.index ["group_class_place_id"], name: "index_class_month_shares_on_group_class_place_id"
    t.index ["taken_off_id"], name: "index_class_month_shares_on_taken_off_id"
  end

  create_table "class_months", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "group_class_series_id", null: false
    t.uuid "learner_id", null: false
    t.uuid "payer_id", null: false
    t.date "month", null: false
    t.boolean "joining", default: false, null: false
    t.integer "value_cents", null: false
    t.integer "amount_cents", null: false
    t.string "status", default: "starting", null: false
    t.string "intent_id"
    t.string "failure_code"
    t.datetime "paid_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["group_class_series_id", "learner_id", "month"], name: "index_class_months_on_one_for_a_learner", unique: true, where: "((status)::text = ANY ((ARRAY['starting'::character varying, 'unpaid'::character varying, 'paid'::character varying])::text[]))"
    t.index ["group_class_series_id"], name: "index_class_months_on_group_class_series_id"
    t.index ["intent_id"], name: "index_class_months_on_intent_id", unique: true
    t.index ["learner_id"], name: "index_class_months_on_learner_id"
    t.index ["payer_id"], name: "index_class_months_on_payer_id"
  end

  create_table "coach_bank_accounts", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "coach_profile_id", null: false
    t.string "recipient_id", null: false
    t.string "bank", null: false
    t.string "last4", null: false
    t.datetime "replaced_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.date "pays_from"
    t.index ["coach_profile_id"], name: "index_coach_bank_accounts_on_coach_profile_id"
    t.index ["coach_profile_id"], name: "index_coach_bank_accounts_on_current", unique: true, where: "(replaced_at IS NULL)"
  end

  create_table "coach_day_hours", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "coach_profile_id", null: false
    t.date "on", null: false
    t.integer "lessons_seconds", null: false, array: true
    t.integer "travel_seconds", null: false, array: true
    t.integer "free_seconds", null: false, array: true
    t.integer "busy_seconds", null: false, array: true
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["coach_profile_id", "on"], name: "index_coach_day_hours_on_coach_profile_id_and_on", unique: true
  end

  create_table "coach_earnings", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "coach_profile_id", null: false
    t.uuid "lesson_id"
    t.uuid "withdrawal_id"
    t.integer "amount_cents", null: false
    t.string "source", null: false
    t.datetime "earned_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "card_dispute_id"
    t.uuid "package_purchase_id"
    t.uuid "group_class_place_id"
    t.index ["card_dispute_id"], name: "index_coach_earnings_on_card_dispute_id"
    t.index ["coach_profile_id", "earned_at"], name: "index_coach_earnings_on_coach_profile_id_and_earned_at"
    t.index ["coach_profile_id"], name: "index_coach_earnings_on_coach_profile_id"
    t.index ["group_class_place_id"], name: "index_coach_earnings_on_group_class_place_id"
    t.index ["lesson_id"], name: "index_coach_earnings_on_lesson_id"
    t.index ["lesson_id"], name: "index_coach_earnings_one_promo_code_per_lesson", unique: true, where: "(((source)::text = 'promo_code'::text) AND (package_purchase_id IS NULL))"
    t.index ["package_purchase_id"], name: "index_coach_earnings_on_package_purchase_id"
    t.index ["withdrawal_id"], name: "index_coach_earnings_on_withdrawal_id"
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

  create_table "coach_profile_old_slugs", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "coach_profile_id", null: false
    t.string "slug", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["coach_profile_id"], name: "index_coach_profile_old_slugs_on_coach_profile_id"
    t.index ["slug"], name: "index_coach_profile_old_slugs_on_slug", unique: true
  end

  create_table "coach_profiles", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.string "slug", null: false
    t.string "photo_url"
    t.text "bio"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "cancellation_window_hours", default: 24, null: false
    t.integer "cancellation_night_before_minute"
    t.integer "minimum_notice_hours", default: 0, null: false
    t.integer "travel_minutes", default: 0, null: false
    t.integer "weather_step_minutes", default: 15, null: false
    t.integer "reschedule_times_limit"
    t.string "trips_start_from"
    t.jsonb "surcharge_tiers", default: [], null: false
    t.boolean "surcharge_when_no_trip", default: false, null: false
    t.string "tags", default: [], null: false, array: true
    t.datetime "invite_step_done_at"
    t.string "photo_key"
    t.string "video_key"
    t.uuid "trips_start_place_id"
    t.datetime "verified_at"
    t.datetime "requests_snoozed_until"
    t.boolean "custom_times", default: true, null: false
    t.boolean "daily_briefing", default: true, null: false
    t.boolean "review_notices", default: true, null: false
    t.boolean "confirm_same_time_accept", default: true, null: false
    t.datetime "removed_at"
    t.datetime "id_checked_at"
    t.boolean "in_find_a_coach", default: true, null: false
    t.index ["slug"], name: "index_coach_profiles_on_slug", unique: true
    t.index ["trips_start_place_id"], name: "index_coach_profiles_on_trips_start_place_id"
    t.index ["user_id"], name: "index_coach_profiles_on_user_id", unique: true
  end

  create_table "coach_sports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "coach_profile_id", null: false
    t.uuid "sport_id", null: false
    t.integer "hourly_rate_cents"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "class_rates", default: {}, null: false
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
    t.boolean "bought_only", default: false, null: false
    t.index ["coach_profile_id", "payer_id", "learner_id"], name: "index_coach_students_on_coach_payer_learner", unique: true
    t.index ["coach_profile_id"], name: "index_coach_students_on_coach_profile_id"
    t.index ["learner_id"], name: "index_coach_students_on_learner_id"
    t.index ["payer_id"], name: "index_coach_students_on_payer_id"
  end

  create_table "coach_verifications", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "coach_profile_id", null: false
    t.uuid "staff_id", null: false
    t.string "action", null: false
    t.text "note", null: false
    t.datetime "created_at", null: false
    t.index ["coach_profile_id"], name: "index_coach_verifications_on_coach_profile_id"
    t.index ["staff_id"], name: "index_coach_verifications_on_staff_id"
  end

  create_table "conversations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "coach_profile_id", null: false
    t.uuid "person_id", null: false
    t.datetime "last_message_at"
    t.datetime "coach_read_at"
    t.datetime "person_read_at"
    t.datetime "waiting_since"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "blocked_by_coach_at"
    t.datetime "blocked_by_person_at"
    t.index ["coach_profile_id", "last_message_at"], name: "index_conversations_on_coach_profile_id_and_last_message_at"
    t.index ["coach_profile_id", "person_id"], name: "index_conversations_on_coach_profile_id_and_person_id", unique: true
    t.index ["person_id"], name: "index_conversations_on_person_id"
    t.index ["waiting_since"], name: "index_conversations_on_waiting_since"
  end

  create_table "credit_batches", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "payer_id", null: false
    t.uuid "coach_profile_id", null: false
    t.uuid "sport_id", null: false
    t.uuid "lesson_id"
    t.string "source", null: false
    t.integer "minutes", null: false
    t.datetime "added_at", null: false
    t.date "expires_on", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "package_purchase_id"
    t.integer "paid_back_minutes", default: 0, null: false
    t.uuid "kept_from_id"
    t.date "ends_soon_told_for"
    t.integer "money_back_minutes", default: 0, null: false
    t.datetime "given_up_at"
    t.index ["coach_profile_id"], name: "index_credit_batches_on_coach_profile_id"
    t.index ["kept_from_id"], name: "index_credit_batches_on_kept_from_id"
    t.index ["lesson_id", "kept_from_id"], name: "index_credit_batches_on_lesson_id_and_kept_from_id", unique: true, where: "(kept_from_id IS NOT NULL)"
    t.index ["lesson_id", "source"], name: "index_credit_batches_on_lesson_and_source", unique: true, where: "(kept_from_id IS NULL)"
    t.index ["lesson_id"], name: "index_credit_batches_on_lesson_id"
    t.index ["package_purchase_id"], name: "index_credit_batches_on_package_purchase_id"
    t.index ["payer_id"], name: "index_credit_batches_on_payer_id"
    t.index ["sport_id"], name: "index_credit_batches_on_sport_id"
  end

  create_table "credit_extensions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "credit_batch_id", null: false
    t.uuid "staff_id", null: false
    t.date "previous_expires_on", null: false
    t.date "expires_on", null: false
    t.text "reason", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["credit_batch_id"], name: "index_credit_extensions_on_credit_batch_id"
    t.index ["staff_id"], name: "index_credit_extensions_on_staff_id"
  end

  create_table "credit_refunds", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "lesson_id", null: false
    t.integer "waived_minutes"
    t.datetime "waived_at"
    t.uuid "waived_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["lesson_id"], name: "index_credit_refunds_on_lesson_id", unique: true
    t.index ["waived_by_id"], name: "index_credit_refunds_on_waived_by_id"
  end

  create_table "credit_uses", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "credit_batch_id", null: false
    t.uuid "lesson_id", null: false
    t.integer "minutes", null: false
    t.string "status", default: "reserved", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "paid_back_at"
    t.index ["credit_batch_id", "lesson_id"], name: "index_credit_uses_on_batch_and_lesson", unique: true
    t.index ["credit_batch_id"], name: "index_credit_uses_on_credit_batch_id"
    t.index ["lesson_id"], name: "index_credit_uses_on_lesson_id"
  end

  create_table "disagreement_files", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "lesson_id"
    t.uuid "disagreement_id"
    t.uuid "uploaded_by_id", null: false
    t.string "side", null: false
    t.string "key", null: false
    t.string "name", null: false
    t.string "content_type", null: false
    t.datetime "attached_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "group_class_place_id"
    t.index ["attached_at"], name: "index_disagreement_files_on_attached_at"
    t.index ["disagreement_id"], name: "index_disagreement_files_on_disagreement_id"
    t.index ["group_class_place_id"], name: "index_disagreement_files_on_group_class_place_id"
    t.index ["key"], name: "index_disagreement_files_on_key", unique: true
    t.index ["lesson_id"], name: "index_disagreement_files_on_lesson_id"
    t.index ["uploaded_by_id"], name: "index_disagreement_files_on_uploaded_by_id"
    t.check_constraint "num_nonnulls(lesson_id, group_class_place_id) = 1", name: "disagreement_files_one_subject"
  end

  create_table "disagreements", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "lesson_id"
    t.string "side", null: false
    t.uuid "opened_by_id", null: false
    t.datetime "opened_at", null: false
    t.text "reason", null: false
    t.uuid "replied_by_id"
    t.datetime "replied_at"
    t.text "reply"
    t.string "outcome"
    t.uuid "decided_by_id"
    t.datetime "decided_at"
    t.text "decision"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "refunded_minutes"
    t.integer "refunded_cents", default: 0, null: false
    t.integer "refunded_credit_minutes", default: 0, null: false
    t.integer "credit_taken_back_minutes", default: 0, null: false
    t.uuid "group_class_place_id"
    t.integer "charge_cents"
    t.integer "by_hand_cents", default: 0, null: false
    t.integer "by_hand_coach_cents"
    t.string "by_hand_refund_ids", default: [], null: false, array: true
    t.integer "made_up_cents", default: 0, null: false
    t.text "made_up_reason"
    t.datetime "made_up_at"
    t.uuid "made_up_by_id"
    t.index ["decided_at"], name: "index_disagreements_on_decided_at"
    t.index ["decided_by_id"], name: "index_disagreements_on_decided_by_id"
    t.index ["group_class_place_id"], name: "index_disagreements_on_group_class_place_id", unique: true
    t.index ["lesson_id"], name: "index_disagreements_on_lesson_id", unique: true
    t.index ["made_up_by_id"], name: "index_disagreements_on_made_up_by_id"
    t.index ["opened_by_id"], name: "index_disagreements_on_opened_by_id"
    t.index ["replied_by_id"], name: "index_disagreements_on_replied_by_id"
    t.check_constraint "num_nonnulls(lesson_id, group_class_place_id) = 1", name: "disagreements_one_subject"
  end

  create_table "disposals", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "kind", null: false
    t.integer "deleted", null: false
    t.datetime "created_at", null: false
    t.index ["created_at"], name: "index_disposals_on_created_at"
  end

  create_table "email_codes", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "purpose", null: false
    t.string "email", null: false
    t.string "code_digest", null: false
    t.datetime "expires_at", null: false
    t.integer "wrong_tries", default: 0, null: false
    t.index ["expires_at"], name: "index_email_codes_on_expires_at"
    t.index ["purpose", "email"], name: "index_email_codes_on_purpose_and_email", unique: true
  end

  create_table "ended_web_sign_ins", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.string "sign_in", null: false
    t.datetime "created_at", null: false
    t.index ["sign_in"], name: "index_ended_web_sign_ins_on_sign_in", unique: true
  end

  create_table "favourites", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.uuid "coach_profile_id", null: false
    t.datetime "created_at", null: false
    t.index ["coach_profile_id"], name: "index_favourites_on_coach_profile_id"
    t.index ["user_id", "coach_profile_id"], name: "index_favourites_on_user_id_and_coach_profile_id", unique: true
  end

  create_table "fees", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "percent_hundredths", null: false
    t.integer "flat_cents", null: false
    t.integer "package_flat_cents", null: false
    t.integer "package_hour_cents", null: false
    t.datetime "starts_at", null: false
    t.uuid "entered_by_id"
    t.datetime "cancelled_at"
    t.uuid "cancelled_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["starts_at"], name: "index_fees_on_starts_at_kept", unique: true, where: "(cancelled_at IS NULL)"
    t.check_constraint "percent_hundredths >= 0 AND flat_cents >= 0 AND package_flat_cents >= 0 AND package_hour_cents >= 0", name: "fees_not_negative"
  end

  create_table "group_class_hidings", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "group_class_id"
    t.uuid "group_class_series_id"
    t.uuid "learner_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["group_class_id", "learner_id"], name: "index_group_class_hidings_on_class_and_learner", unique: true
    t.index ["group_class_id"], name: "index_group_class_hidings_on_group_class_id"
    t.index ["group_class_series_id", "learner_id"], name: "index_group_class_hidings_on_series_and_learner", unique: true
    t.index ["group_class_series_id"], name: "index_group_class_hidings_on_group_class_series_id"
    t.index ["learner_id"], name: "index_group_class_hidings_on_learner_id"
  end

  create_table "group_class_members", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "group_class_series_id", null: false
    t.uuid "learner_id", null: false
    t.uuid "payer_id", null: false
    t.string "status", default: "confirmed", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "cancelled_at"
    t.boolean "pays_monthly", default: false, null: false
    t.date "leaves_on"
    t.index ["group_class_series_id", "learner_id"], name: "index_group_class_members_on_series_and_learner", unique: true
    t.index ["group_class_series_id"], name: "index_group_class_members_on_group_class_series_id"
    t.index ["learner_id"], name: "index_group_class_members_on_learner_id"
    t.index ["payer_id"], name: "index_group_class_members_on_payer_id"
  end

  create_table "group_class_places", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "group_class_id", null: false
    t.uuid "learner_id", null: false
    t.uuid "payer_id", null: false
    t.string "status", default: "confirmed", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "cancelled_at"
    t.string "cancelled_reason"
    t.integer "late_charge_cents"
    t.boolean "still_counts"
    t.datetime "free_until"
    t.boolean "monthly", default: false, null: false
    t.boolean "one_week", default: false, null: false
    t.boolean "free_from_notice", default: false, null: false
    t.index ["group_class_id", "learner_id"], name: "index_group_class_places_on_learner_in_class", unique: true, where: "((status)::text = 'confirmed'::text)"
    t.index ["group_class_id"], name: "index_group_class_places_on_group_class_id"
    t.index ["learner_id"], name: "index_group_class_places_on_learner_id"
    t.index ["payer_id"], name: "index_group_class_places_on_payer_id"
  end

  create_table "group_class_series", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "code", null: false
    t.uuid "coach_profile_id", null: false
    t.uuid "sport_id", null: false
    t.integer "weekday", null: false
    t.integer "start_minute", null: false
    t.integer "duration_minutes", null: false
    t.date "starts_on", null: false
    t.date "ends_on"
    t.string "location_name", null: false
    t.integer "capacity", null: false
    t.integer "min_students", default: 1, null: false
    t.jsonb "rates", default: {}, null: false
    t.string "title"
    t.text "description"
    t.string "prerequisite"
    t.string "status", default: "active", null: false
    t.date "weeks_created_until"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "cancellation_window_hours", default: 24, null: false
    t.integer "cancellation_night_before_minute"
    t.uuid "place_id"
    t.string "location_detail"
    t.integer "weather_step_minutes", default: 15, null: false
    t.boolean "listed", default: false, null: false
    t.integer "monthly_price_cents"
    t.uuid "started_by_id"
    t.integer "surcharge_cents", default: 0, null: false
    t.integer "surcharge_km"
    t.boolean "surcharge_when_no_trip", default: false, null: false
    t.date "next_on"
    t.jsonb "next_rates"
    t.string "next_location_name"
    t.uuid "next_place_id"
    t.string "next_location_detail"
    t.index ["coach_profile_id"], name: "index_group_class_series_on_coach_profile_id"
    t.index ["code"], name: "index_group_class_series_on_code", unique: true
    t.index ["sport_id"], name: "index_group_class_series_on_sport_id"
    t.index ["place_id"], name: "index_group_class_series_on_place_id"
    t.index ["started_by_id"], name: "index_group_class_series_on_started_by_id"
  end

  create_table "group_class_waits", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "group_class_id", null: false
    t.uuid "learner_id", null: false
    t.uuid "payer_id", null: false
    t.string "status", default: "waiting", null: false
    t.datetime "ended_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "way", default: "automatic", null: false
    t.datetime "told_at"
    t.index ["group_class_id", "learner_id"], name: "index_group_class_waits_on_class_and_learner", unique: true, where: "((status)::text = 'waiting'::text)"
    t.index ["group_class_id"], name: "index_group_class_waits_on_group_class_id"
    t.index ["learner_id"], name: "index_group_class_waits_on_learner_id"
    t.index ["payer_id"], name: "index_group_class_waits_on_payer_id"
  end

  create_table "group_classes", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "code", null: false
    t.uuid "coach_profile_id", null: false
    t.uuid "sport_id", null: false
    t.datetime "starts_at", null: false
    t.datetime "ends_at", null: false
    t.string "location_name", null: false
    t.integer "capacity", null: false
    t.integer "min_students", default: 1, null: false
    t.jsonb "rates", default: {}, null: false
    t.string "title"
    t.text "description"
    t.string "prerequisite"
    t.string "status", default: "open", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "group_class_series_id"
    t.string "cancelled_reason"
    t.string "cancelled_note"
    t.datetime "cancelled_at"
    t.integer "cancellation_window_hours", default: 24, null: false
    t.integer "cancellation_night_before_minute"
    t.datetime "window_checked_at"
    t.uuid "place_id"
    t.string "location_detail"
    t.datetime "night_checked_at"
    t.string "cancelled_detail"
    t.datetime "settled_at"
    t.integer "weather_step_minutes", default: 15, null: false
    t.datetime "weather_stopped_at"
    t.integer "weather_played_minutes"
    t.boolean "listed", default: false, null: false
    t.uuid "started_by_id"
    t.integer "surcharge_cents", default: 0, null: false
    t.integer "surcharge_km"
    t.boolean "surcharge_when_no_trip", default: false, null: false
    t.uuid "fee_id", null: false
    t.boolean "said_held"
    t.datetime "said_held_at"
    t.uuid "said_held_by_id"
    t.index ["coach_profile_id", "starts_at"], name: "index_group_classes_on_coach_profile_id_and_starts_at"
    t.index ["coach_profile_id"], name: "index_group_classes_on_coach_profile_id"
    t.index ["code"], name: "index_group_classes_on_code", unique: true
    t.index ["group_class_series_id"], name: "index_group_classes_on_group_class_series_id"
    t.index ["said_held_by_id"], name: "index_group_classes_on_said_held_by_id"
    t.index ["sport_id"], name: "index_group_classes_on_sport_id"
    t.index ["place_id"], name: "index_group_classes_on_place_id"
    t.index ["started_by_id"], name: "index_group_classes_on_started_by_id"
    t.index ["starts_at"], name: "index_group_classes_on_starts_at_open", where: "((status)::text = 'open'::text)"
  end

  create_table "guardian_links", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "parent_id", null: false
    t.uuid "learner_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "invited_by_id"
    t.index ["invited_by_id"], name: "index_guardian_links_on_invited_by_id"
    t.index ["learner_id"], name: "index_guardian_links_on_learner_id"
    t.index ["parent_id", "learner_id"], name: "index_guardian_links_on_parent_id_and_learner_id", unique: true
    t.index ["parent_id"], name: "index_guardian_links_on_parent_id"
  end

  create_table "id_pictures", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "coach_profile_id", null: false
    t.string "side", null: false
    t.string "key", null: false
    t.string "content_type", null: false
    t.datetime "sent_at"
    t.datetime "delete_at"
    t.datetime "created_at", null: false
    t.index ["coach_profile_id"], name: "index_id_pictures_on_coach_profile_id"
  end

  create_table "invited_students", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "coach_profile_id", null: false
    t.string "name", null: false
    t.string "mobile", null: false
    t.datetime "sent_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["coach_profile_id"], name: "index_invited_students_on_coach_profile_id"
    t.index ["created_at"], name: "index_invited_students_on_created_at"
  end

  create_table "job_runs", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.datetime "finished_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "details", default: {}, null: false
    t.index ["name"], name: "index_job_runs_on_name", unique: true
  end

  create_table "learners", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.uuid "user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "photo_url"
    t.integer "birth_year"
    t.index ["user_id"], name: "index_learners_on_user_id"
  end

  create_table "left_over_payments", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "card_payment_id", null: false
    t.integer "amount_cents", null: false
    t.string "why", null: false
    t.datetime "settled_at"
    t.uuid "settled_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "card_refund_id"
    t.datetime "taken_at"
    t.integer "by_hand_cents", default: 0, null: false
    t.datetime "by_hand_at"
    t.index ["card_payment_id"], name: "index_left_over_payments_on_card_payment_id", unique: true
    t.index ["card_refund_id"], name: "index_left_over_payments_on_card_refund_id", unique: true
    t.index ["settled_by_id"], name: "index_left_over_payments_on_settled_by_id"
  end

  create_table "lesson_changes", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "lesson_id", null: false
    t.uuid "staff_id", null: false
    t.string "scope", null: false
    t.text "reason", null: false
    t.jsonb "was", default: {}, null: false
    t.jsonb "became", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["lesson_id"], name: "index_lesson_changes_on_lesson_id"
    t.index ["staff_id"], name: "index_lesson_changes_on_staff_id"
  end

  create_table "lesson_links", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "code", null: false
    t.uuid "coach_profile_id", null: false
    t.uuid "lesson_id"
    t.uuid "recurring_series_id"
    t.boolean "for_child", default: false, null: false
    t.string "place_chosen_by", default: "coach", null: false
    t.uuid "claimed_by_id"
    t.datetime "claimed_at"
    t.string "closed_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["claimed_by_id"], name: "index_lesson_links_on_claimed_by_id"
    t.index ["coach_profile_id"], name: "index_lesson_links_on_coach_profile_id"
    t.index ["code"], name: "index_lesson_links_on_code", unique: true
    t.index ["lesson_id"], name: "index_lesson_links_on_lesson_id"
    t.index ["recurring_series_id"], name: "index_lesson_links_on_recurring_series_id"
  end

  create_table "lesson_events", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "lesson_id"
    t.uuid "group_class_id"
    t.uuid "user_id"
    t.string "kind", null: false
    t.datetime "at", null: false
    t.jsonb "data", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["group_class_id"], name: "index_lesson_events_on_group_class_id"
    t.index ["kind", "at"], name: "index_lesson_events_on_kind_and_at"
    t.index ["lesson_id"], name: "index_lesson_events_on_lesson_id"
    t.index ["user_id"], name: "index_lesson_events_on_user_id"
  end

  create_table "lessons", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "coach_profile_id", null: false
    t.uuid "sport_id", null: false
    t.uuid "learner_id", null: false
    t.uuid "payer_id"
    t.uuid "recurring_series_id"
    t.datetime "starts_at", null: false
    t.datetime "ends_at", null: false
    t.string "location_name"
    t.string "court_booker"
    t.string "title"
    t.text "coach_private_note"
    t.text "coach_note_for_student"
    t.text "student_note_for_coach"
    t.string "status", null: false
    t.string "created_via", null: false
    t.datetime "original_starts_at"
    t.integer "times_rescheduled", default: 0, null: false
    t.integer "rate_cents", null: false
    t.integer "cancellation_window_hours", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "reserved_credit_minutes", default: 0, null: false
    t.datetime "series_usual_starts_at"
    t.integer "cancellation_night_before_minute"
    t.integer "weather_step_minutes", default: 15, null: false
    t.uuid "place_id"
    t.string "location_detail"
    t.integer "surcharge_cents", default: 0, null: false
    t.integer "surcharge_km"
    t.jsonb "surcharge_tiers", default: [], null: false
    t.boolean "surcharge_when_no_trip", default: false, null: false
    t.uuid "make_up_series_id"
    t.datetime "make_up_usual_starts_at"
    t.jsonb "class_rates", default: {}, null: false
    t.uuid "group_class_id"
    t.datetime "free_cancel_until"
    t.boolean "paid_in_old_app"
    t.uuid "promo_code_id"
    t.uuid "fee_id", null: false
    t.datetime "student_no_show_at"
    t.integer "promo_most_cents"
    t.integer "credit_left_minutes"
    t.integer "let_go_cents", default: 0, null: false
    t.index ["coach_profile_id", "starts_at"], name: "index_lessons_on_coach_profile_id_and_starts_at"
    t.index ["coach_profile_id"], name: "index_lessons_on_coach_profile_id"
    t.index ["learner_id"], name: "index_lessons_on_learner_id"
    t.index ["make_up_series_id"], name: "index_lessons_on_make_up_series_id"
    t.index ["payer_id"], name: "index_lessons_on_payer_id"
    t.index ["recurring_series_id", "series_usual_starts_at"], name: "index_lessons_on_series_week", unique: true, where: "(series_usual_starts_at IS NOT NULL)"
    t.index ["recurring_series_id"], name: "index_lessons_on_recurring_series_id"
    t.index ["sport_id"], name: "index_lessons_on_sport_id"
    t.index ["status"], name: "index_lessons_on_status"
    t.index ["place_id"], name: "index_lessons_on_place_id"
    t.index ["promo_code_id"], name: "index_lessons_on_promo_code_id", where: "(promo_code_id IS NOT NULL)"
    t.index ["group_class_id"], name: "index_lessons_on_group_class_id"
    t.index ["starts_at"], name: "index_lessons_on_starts_at_confirmed", where: "((status)::text = 'confirmed'::text)"
  end

  create_table "lost_holds", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "lesson_id", null: false
    t.uuid "card_payment_id", null: false
    t.string "status", default: "waiting", null: false
    t.datetime "answered_at"
    t.uuid "answered_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["answered_by_id"], name: "index_lost_holds_on_answered_by_id"
    t.index ["card_payment_id"], name: "index_lost_holds_on_card_payment_id"
    t.index ["lesson_id"], name: "index_lost_holds_on_lesson_id", unique: true
  end

  create_table "messages", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "conversation_id", null: false
    t.string "sent_by", null: false
    t.uuid "sender_id", null: false
    t.text "body", null: false
    t.integer "reply_seconds"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "card"
    t.uuid "lesson_link_id"
    t.index ["conversation_id", "created_at"], name: "index_messages_on_conversation_id_and_created_at"
    t.index ["lesson_link_id"], name: "index_messages_on_lesson_link_id"
    t.index ["sender_id"], name: "index_messages_on_sender_id"
  end

  create_table "no_show_reports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "lesson_id"
    t.uuid "reported_by_id", null: false
    t.datetime "reported_at", null: false
    t.string "status", default: "waiting", null: false
    t.datetime "answered_at"
    t.uuid "answered_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "group_class_place_id"
    t.index ["answered_by_id"], name: "index_no_show_reports_on_answered_by_id"
    t.index ["group_class_place_id"], name: "index_no_show_reports_on_group_class_place_id", unique: true
    t.index ["lesson_id"], name: "index_no_show_reports_on_lesson_id", unique: true
    t.index ["reported_by_id"], name: "index_no_show_reports_on_reported_by_id"
    t.index ["status"], name: "index_no_show_reports_on_status"
    t.check_constraint "num_nonnulls(lesson_id, group_class_place_id) = 1", name: "no_show_reports_one_subject"
  end

  create_table "notifications", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.string "kind", null: false
    t.uuid "lesson_id"
    t.uuid "recurring_series_id"
    t.uuid "coach_holiday_id"
    t.jsonb "data", default: {}, null: false
    t.string "channel", default: "in_app", null: false
    t.datetime "sent_at"
    t.datetime "read_at"
    t.datetime "emailed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "email_skipped_at"
    t.string "side"
    t.string "title"
    t.text "body"
    t.index ["coach_holiday_id"], name: "index_notifications_on_coach_holiday_id"
    t.index ["created_at"], name: "index_notifications_on_created_at"
    t.index ["lesson_id"], name: "index_notifications_on_lesson_id"
    t.index ["recurring_series_id"], name: "index_notifications_on_recurring_series_id"
    t.index ["user_id", "created_at"], name: "index_notifications_on_user_id_and_created_at"
    t.index ["user_id"], name: "index_notifications_on_user_id"
  end

  create_table "old_app_refunds", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "lesson_id", null: false
    t.integer "amount_cents", null: false
    t.datetime "given_back_at", null: false
    t.uuid "given_back_by_id", null: false
    t.datetime "undone_at"
    t.uuid "undone_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["given_back_by_id"], name: "index_old_app_refunds_on_given_back_by_id"
    t.index ["lesson_id"], name: "index_old_app_refunds_on_lesson_id"
    t.index ["lesson_id"], name: "index_old_app_refunds_one_standing", unique: true, where: "(undone_at IS NULL)"
    t.index ["undone_by_id"], name: "index_old_app_refunds_on_undone_by_id"
  end

  create_table "oldest_app_versions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "platform", null: false
    t.string "version", null: false
    t.uuid "changed_by_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["changed_by_id"], name: "index_oldest_app_versions_on_changed_by_id"
    t.index ["platform"], name: "index_oldest_app_versions_on_platform", unique: true
    t.check_constraint "platform::text = ANY (ARRAY['ios'::character varying, 'android'::character varying]::text[])", name: "oldest_app_versions_platform"
  end

  create_table "package_fee_changes", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "package_purchase_id", null: false
    t.integer "amount_cents", null: false
    t.datetime "changed_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["package_purchase_id"], name: "index_package_fee_changes_on_package_purchase_id"
  end

  create_table "package_links", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "code", null: false
    t.uuid "coach_profile_id", null: false
    t.uuid "package_id", null: false
    t.uuid "payer_id"
    t.uuid "learner_id"
    t.uuid "claimed_by_id"
    t.datetime "claimed_at"
    t.datetime "cancelled_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "from_booking_page", default: false, null: false
    t.index ["claimed_by_id"], name: "index_package_links_on_claimed_by_id"
    t.index ["coach_profile_id"], name: "index_package_links_on_coach_profile_id"
    t.index ["code"], name: "index_package_links_on_code", unique: true
    t.index ["learner_id"], name: "index_package_links_on_learner_id"
    t.index ["package_id"], name: "index_package_links_on_package_id"
    t.index ["payer_id"], name: "index_package_links_on_payer_id"
  end

  create_table "package_purchases", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "package_id"
    t.uuid "package_link_id"
    t.uuid "coach_profile_id", null: false
    t.uuid "sport_id", null: false
    t.uuid "payer_id", null: false
    t.integer "hours"
    t.integer "price_cents", null: false
    t.integer "expiry_weeks", null: false
    t.string "payout", null: false
    t.string "status", default: "starting", null: false
    t.string "intent_id"
    t.string "failure_code"
    t.datetime "paid_at"
    t.integer "charged_cents", default: 0, null: false
    t.integer "paid_out_cents", default: 0, null: false
    t.integer "earned_minutes", default: 0, null: false
    t.integer "expired_minutes", default: 0, null: false
    t.datetime "settled_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "auto_renew", default: false, null: false
    t.datetime "renew_notice_at"
    t.datetime "renewed_at"
    t.uuid "renewed_from_id"
    t.integer "paid_back_cents", default: 0, null: false
    t.uuid "promo_code_id"
    t.integer "promo_off_cents", default: 0, null: false
    t.uuid "fee_id", null: false
    t.boolean "paynow", default: false, null: false
    t.uuid "card_payment_id"
    t.datetime "told_at"
    t.integer "hicoach_adds_cents", default: 0, null: false
    t.index ["card_payment_id"], name: "index_package_purchases_on_card_payment_id", unique: true
    t.index ["coach_profile_id"], name: "index_package_purchases_on_coach_profile_id"
    t.index ["intent_id"], name: "index_package_purchases_on_intent_id", unique: true
    t.index ["package_id"], name: "index_package_purchases_on_package_id"
    t.index ["package_link_id"], name: "index_package_purchases_on_link_paid_once", unique: true, where: "((status)::text = 'paid'::text)"
    t.index ["package_link_id"], name: "index_package_purchases_on_package_link_id"
    t.index ["payer_id"], name: "index_package_purchases_on_payer_id"
    t.index ["promo_code_id"], name: "index_package_purchases_on_promo_code_id", where: "(promo_code_id IS NOT NULL)"
    t.index ["renewed_from_id"], name: "index_package_purchases_on_renewed_from_paid_once", unique: true, where: "((status)::text = 'paid'::text)"
    t.index ["sport_id"], name: "index_package_purchases_on_sport_id"
    t.check_constraint "card_payment_id IS NOT NULL OR package_id IS NOT NULL AND hours IS NOT NULL", name: "package_purchases_of_a_package_or_a_payment"
    t.check_constraint "promo_off_cents >= 0 AND promo_off_cents <= price_cents AND (promo_off_cents = 0 OR promo_code_id IS NOT NULL)", name: "package_purchases_promo_off"
  end

  create_table "packages", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "coach_profile_id", null: false
    t.uuid "sport_id", null: false
    t.integer "hours", null: false
    t.integer "price_cents", null: false
    t.integer "expiry_weeks", default: 52, null: false
    t.string "payout", default: "per_lesson", null: false
    t.string "status", default: "active", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "discount_percent"
    t.index ["coach_profile_id"], name: "index_packages_on_coach_profile_id"
    t.index ["sport_id"], name: "index_packages_on_sport_id"
  end

  create_table "parent_invites", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "code", null: false
    t.uuid "learner_id", null: false
    t.uuid "invited_by_id", null: false
    t.uuid "used_by_id"
    t.datetime "expires_at", null: false
    t.datetime "used_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["code"], name: "index_parent_invites_on_code", unique: true
    t.index ["invited_by_id"], name: "index_parent_invites_on_invited_by_id"
    t.index ["learner_id"], name: "index_parent_invites_on_learner_id"
    t.index ["used_by_id"], name: "index_parent_invites_on_used_by_id"
  end

  create_table "parent_removals", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "learner_id", null: false
    t.uuid "parent_id", null: false
    t.uuid "staff_id", null: false
    t.text "note", null: false
    t.datetime "created_at", null: false
    t.index ["learner_id"], name: "index_parent_removals_on_learner_id"
    t.index ["parent_id"], name: "index_parent_removals_on_parent_id"
    t.index ["staff_id"], name: "index_parent_removals_on_staff_id"
  end

  create_table "pauses", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "reason", null: false
    t.boolean "sign_in_shut", default: false, null: false
    t.boolean "cards_stopped", default: false, null: false
    t.string "let_in_emails", default: [], null: false, array: true
    t.uuid "started_by_id"
    t.uuid "ended_by_id"
    t.datetime "started_at", null: false
    t.datetime "ended_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "((ended_at IS NULL))", name: "index_pauses_one_standing", unique: true, where: "(ended_at IS NULL)"
    t.index ["ended_by_id"], name: "index_pauses_on_ended_by_id"
    t.index ["started_by_id"], name: "index_pauses_on_started_by_id"
  end

  create_table "payment_cards", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.string "consent_id", null: false
    t.string "payment_method_id"
    t.string "brand"
    t.string "last4", null: false
    t.integer "expiry_month", null: false
    t.integer "expiry_year", null: false
    t.string "status", default: "active", null: false
    t.datetime "replaced_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "issuer_country"
    t.string "wallet"
    t.index ["consent_id"], name: "index_payment_cards_on_consent_id", unique: true
    t.index ["user_id"], name: "index_payment_cards_on_active_user", unique: true, where: "((status)::text = 'active'::text)"
    t.index ["user_id"], name: "index_payment_cards_on_user_id"
  end

  create_table "payouts", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "withdrawal_id", null: false
    t.uuid "staff_id", null: false
    t.integer "amount_cents", null: false
    t.string "recipient_id", null: false
    t.string "bank", null: false
    t.string "last4", null: false
    t.string "request_id", null: false
    t.string "airwallex_id"
    t.string "status", default: "starting", null: false
    t.string "airwallex_status"
    t.string "failure_reason"
    t.datetime "paid_at"
    t.datetime "failed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "sending_since"
    t.index ["airwallex_id"], name: "index_payouts_on_airwallex_id", unique: true
    t.index ["request_id"], name: "index_payouts_on_request_id", unique: true
    t.index ["staff_id"], name: "index_payouts_on_staff_id"
    t.index ["withdrawal_id"], name: "index_payouts_on_withdrawal_id"
  end

  create_table "penalty_points", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "coach_profile_id", null: false
    t.uuid "lesson_id"
    t.string "reason", null: false
    t.datetime "given_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "group_class_id"
    t.uuid "added_by_id"
    t.text "note"
    t.datetime "removed_at"
    t.uuid "removed_by_id"
    t.text "removed_note"
    t.index ["added_by_id"], name: "index_penalty_points_on_added_by_id"
    t.index ["coach_profile_id"], name: "index_penalty_points_on_coach_profile_id"
    t.index ["group_class_id"], name: "index_penalty_points_on_group_class_id", unique: true
    t.index ["lesson_id"], name: "index_penalty_points_on_lesson_id", unique: true
    t.index ["removed_by_id"], name: "index_penalty_points_on_removed_by_id"
  end

  create_table "place_request_counts", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.date "month", null: false
    t.string "kind", null: false
    t.integer "requests", default: 0, null: false
    t.index ["month", "kind"], name: "index_place_request_counts_on_month_and_kind", unique: true
  end

  create_table "places", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "google_place_id", null: false
    t.string "address"
    t.decimal "latitude", precision: 9, scale: 6
    t.decimal "longitude", precision: 9, scale: 6
    t.datetime "position_fetched_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["google_place_id"], name: "index_places_on_google_place_id", unique: true
    t.index ["position_fetched_at"], name: "index_places_on_position_fetched_at"
  end

  create_table "price_changes", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "coach_profile_id", null: false
    t.uuid "sport_id", null: false
    t.integer "rate_cents", null: false
    t.integer "previous_rate_cents"
    t.string "applies_to", null: false
    t.datetime "rises_from"
    t.datetime "cancelled_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["coach_profile_id"], name: "index_price_changes_on_coach_profile_id"
    t.index ["sport_id"], name: "index_price_changes_on_sport_id"
  end

  create_table "profile_reports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "coach_profile_id", null: false
    t.uuid "reporter_id", null: false
    t.text "reason", null: false
    t.datetime "dealt_with_at"
    t.uuid "dealt_with_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["coach_profile_id", "reporter_id"], name: "index_profile_reports_open", unique: true, where: "(dealt_with_at IS NULL)"
    t.index ["coach_profile_id"], name: "index_profile_reports_on_coach_profile_id"
    t.index ["dealt_with_by_id"], name: "index_profile_reports_on_dealt_with_by_id"
    t.index ["reporter_id"], name: "index_profile_reports_on_reporter_id"
    t.check_constraint "char_length(reason) <= 500", name: "profile_reports_reason"
  end

  create_table "promo_code_uses", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "promo_code_id", null: false
    t.uuid "user_id", null: false
    t.datetime "given_back_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "lesson_id"
    t.uuid "recurring_series_id"
    t.uuid "package_purchase_id"
    t.index ["lesson_id"], name: "index_promo_code_uses_on_lesson_id", unique: true, where: "(lesson_id IS NOT NULL)"
    t.index ["package_purchase_id"], name: "index_promo_code_uses_on_package_purchase_id", unique: true, where: "(package_purchase_id IS NOT NULL)"
    t.index ["promo_code_id", "user_id"], name: "index_promo_code_uses_once_a_login", unique: true, where: "(given_back_at IS NULL)"
    t.index ["promo_code_id"], name: "index_promo_code_uses_on_promo_code_id"
    t.index ["recurring_series_id"], name: "index_promo_code_uses_on_recurring_series_id", unique: true, where: "(recurring_series_id IS NOT NULL)"
    t.index ["user_id"], name: "index_promo_code_uses_on_user_id"
  end

  create_table "promo_codes", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "code", null: false
    t.uuid "coach_profile_id"
    t.integer "percent_off"
    t.integer "amount_off_cents"
    t.boolean "packages", default: false, null: false
    t.integer "weekly_weeks"
    t.uuid "only_coach_ids", default: [], null: false, array: true
    t.uuid "only_sport_ids", default: [], null: false, array: true
    t.date "lessons_from"
    t.date "lessons_to"
    t.integer "from_minute"
    t.integer "to_minute"
    t.integer "max_uses"
    t.date "ends_on"
    t.datetime "stopped_at"
    t.uuid "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "new_students_only", default: false, null: false
    t.index ["coach_profile_id", "code"], name: "index_promo_codes_on_coach_profile_id_and_code", unique: true, where: "(coach_profile_id IS NOT NULL)"
    t.index ["code"], name: "index_promo_codes_on_hicoach_code", unique: true, where: "(coach_profile_id IS NULL)"
    t.index ["created_by_id"], name: "index_promo_codes_on_created_by_id"
    t.check_constraint "(percent_off IS NULL) <> (amount_off_cents IS NULL)", name: "promo_codes_one_discount"
    t.check_constraint "amount_off_cents > 0", name: "promo_codes_amount"
    t.check_constraint "code::text ~ '^[A-Z0-9]{4,20}$'::text", name: "promo_codes_word"
    t.check_constraint "percent_off >= 1 AND percent_off <= 100", name: "promo_codes_percent"
  end

  create_table "push_devices", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "token", null: false
    t.string "platform", null: false
    t.uuid "allowlisted_jwt_id", null: false
    t.uuid "user_id", null: false
    t.boolean "allows_notifications", null: false
    t.boolean "allows_alarm", null: false
    t.string "app_version", null: false
    t.datetime "last_seen_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["allowlisted_jwt_id"], name: "index_push_devices_on_allowlisted_jwt_id", unique: true
    t.index ["token"], name: "index_push_devices_on_token", unique: true
    t.index ["user_id"], name: "index_push_devices_on_user_id"
    t.check_constraint "platform::text = ANY (ARRAY['ios'::character varying, 'android'::character varying]::text[])", name: "push_devices_platform"
  end

  create_table "push_messages", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.uuid "push_device_id"
    t.uuid "notification_id"
    t.string "kind", null: false
    t.string "title", null: false
    t.text "body", null: false
    t.string "address", null: false
    t.boolean "alarm", null: false
    t.string "outcome", null: false
    t.text "answer"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "message_id"
    t.index ["message_id"], name: "index_push_messages_on_message_id"
    t.index ["notification_id"], name: "index_push_messages_on_notification_id"
    t.index ["push_device_id"], name: "index_push_messages_on_push_device_id"
    t.index ["user_id", "created_at"], name: "index_push_messages_on_user_id_and_created_at"
    t.check_constraint "outcome::text = ANY (ARRAY['sent'::character varying, 'recorded_only'::character varying, 'expired'::character varying, 'failed'::character varying]::text[])", name: "push_messages_outcome"
  end

  create_table "recurring_series", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "coach_profile_id", null: false
    t.uuid "sport_id", null: false
    t.uuid "learner_id", null: false
    t.uuid "payer_id"
    t.integer "weekday", null: false
    t.integer "start_minute", null: false
    t.integer "duration_minutes", null: false
    t.string "repeats", default: "weekly", null: false
    t.string "status", default: "waiting_for_coach", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.date "starts_on", null: false
    t.string "location_name"
    t.text "student_note_for_coach"
    t.integer "rate_cents", null: false
    t.integer "cancellation_window_hours", default: 24, null: false
    t.string "court_booker"
    t.string "title"
    t.date "lessons_created_until"
    t.integer "cancellation_night_before_minute"
    t.integer "weather_step_minutes", default: 15, null: false
    t.integer "next_rate_cents"
    t.datetime "next_rate_from"
    t.uuid "price_change_id"
    t.date "ends_on"
    t.uuid "place_id"
    t.string "location_detail"
    t.integer "surcharge_cents", default: 0, null: false
    t.integer "surcharge_km"
    t.jsonb "surcharge_tiers", default: [], null: false
    t.boolean "surcharge_when_no_trip", default: false, null: false
    t.jsonb "class_rates", default: {}, null: false
    t.uuid "group_class_series_id"
    t.datetime "coach_confirmed_at"
    t.uuid "promo_code_id"
    t.integer "promo_most_cents"
    t.index ["coach_profile_id"], name: "index_recurring_series_on_coach_profile_id"
    t.index ["learner_id"], name: "index_recurring_series_on_learner_id"
    t.index ["payer_id"], name: "index_recurring_series_on_payer_id"
    t.index ["price_change_id"], name: "index_recurring_series_on_price_change_id"
    t.index ["promo_code_id"], name: "index_recurring_series_on_promo_code_id", where: "(promo_code_id IS NOT NULL)"
    t.index ["sport_id"], name: "index_recurring_series_on_sport_id"
    t.index ["starts_on"], name: "index_recurring_series_waiting_on_starts_on", where: "((status)::text = 'waiting_for_coach'::text)"
    t.index ["place_id"], name: "index_recurring_series_on_place_id"
    t.index ["group_class_series_id"], name: "index_recurring_series_on_group_class_series_id"
  end

  create_table "reminders", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "kind", null: false
    t.uuid "record_id", null: false
    t.uuid "user_id", null: false
    t.datetime "reminded_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["kind", "record_id", "user_id"], name: "index_reminders_on_kind_and_record_id_and_user_id", unique: true
    t.index ["reminded_at"], name: "index_reminders_on_reminded_at"
    t.index ["user_id"], name: "index_reminders_on_user_id"
  end

  create_table "renewal_switches", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "reason", null: false
    t.uuid "started_by_id"
    t.uuid "ended_by_id"
    t.datetime "started_at", null: false
    t.datetime "ended_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "((ended_at IS NULL))", name: "index_renewal_switches_one_standing", unique: true, where: "(ended_at IS NULL)"
    t.index ["ended_by_id"], name: "index_renewal_switches_on_ended_by_id"
    t.index ["started_by_id"], name: "index_renewal_switches_on_started_by_id"
  end

  create_table "reschedule_request_times", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "reschedule_request_id", null: false
    t.datetime "starts_at", null: false
    t.datetime "ends_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["reschedule_request_id", "starts_at"], name: "index_reschedule_request_times_on_request_and_start", unique: true
  end

  create_table "reschedule_request_weeks", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "reschedule_request_id", null: false
    t.datetime "usual_starts_at", null: false
    t.string "choice", null: false
    t.datetime "new_starts_at"
    t.datetime "new_ends_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["reschedule_request_id", "usual_starts_at"], name: "index_reschedule_request_weeks_on_request_and_week", unique: true
  end

  create_table "reschedule_requests", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "lesson_id", null: false
    t.uuid "requested_by_id", null: false
    t.datetime "new_starts_at", null: false
    t.datetime "new_ends_at", null: false
    t.string "scope", null: false
    t.string "status", default: "waiting", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "student_note_for_coach"
    t.datetime "answered_at"
    t.uuid "answered_by_id"
    t.date "until_on"
    t.index ["answered_by_id"], name: "index_reschedule_requests_on_answered_by_id"
    t.index ["lesson_id"], name: "index_reschedule_requests_on_lesson_id"
    t.index ["new_starts_at"], name: "index_reschedule_requests_waiting_on_new_starts_at", where: "((status)::text = 'waiting'::text)"
    t.index ["requested_by_id"], name: "index_reschedule_requests_on_requested_by_id"
  end

  create_table "review_moderations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "review_id"
    t.uuid "author_id", null: false
    t.uuid "coach_profile_id", null: false
    t.uuid "staff_id", null: false
    t.string "action", null: false
    t.text "reason"
    t.datetime "created_at", null: false
    t.index ["author_id", "coach_profile_id", "created_at"], name: "index_review_moderations_on_author_and_coach"
    t.index ["review_id"], name: "index_review_moderations_on_review_id"
    t.check_constraint "action::text = ANY (ARRAY['hidden'::character varying, 'shown'::character varying]::text[])", name: "review_moderations_action"
  end

  create_table "review_reports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "review_id", null: false
    t.uuid "reporter_id", null: false
    t.text "reason"
    t.datetime "handled_at"
    t.uuid "handled_by_id"
    t.string "outcome"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["reporter_id"], name: "index_review_reports_on_reporter_id"
    t.index ["review_id"], name: "index_review_reports_on_review_id"
    t.index ["review_id", "reporter_id"], name: "index_review_reports_open", unique: true, where: "(handled_at IS NULL)"
    t.check_constraint "(handled_at IS NULL) = (outcome IS NULL)", name: "review_reports_handled"
    t.check_constraint "char_length(reason) <= 300", name: "review_reports_reason"
    t.check_constraint "outcome::text = ANY (ARRAY['hidden'::character varying, 'left'::character varying]::text[])", name: "review_reports_outcome"
  end

  create_table "reviews", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "coach_profile_id", null: false
    t.uuid "author_id", null: false
    t.integer "stars", null: false
    t.text "words"
    t.datetime "hidden_at"
    t.uuid "hidden_by_id"
    t.text "hidden_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "anonymous", default: false, null: false
    t.index ["author_id"], name: "index_reviews_on_author_id"
    t.index ["coach_profile_id", "author_id"], name: "index_reviews_on_coach_profile_id_and_author_id", unique: true
    t.check_constraint "char_length(words) <= 600", name: "reviews_words"
    t.check_constraint "stars >= 1 AND stars <= 5", name: "reviews_stars"
  end

  create_table "route_request_counts", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.date "month", null: false
    t.integer "requests", default: 0, null: false
    t.integer "beyond_shares", default: 0, null: false
    t.index ["month"], name: "index_route_request_counts_on_month", unique: true
  end

  create_table "route_request_shares", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.date "month", null: false
    t.integer "requests", default: 0, null: false
    t.index ["user_id", "month"], name: "index_route_request_shares_on_user_id_and_month", unique: true
  end

  create_table "security_events", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.string "kind", null: false
    t.string "way", null: false
    t.string "place", null: false
    t.datetime "created_at", null: false
    t.index ["created_at"], name: "index_security_events_on_created_at"
    t.index ["user_id", "created_at"], name: "index_security_events_on_user_id_and_created_at"
  end

  create_table "series_periods", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "recurring_series_id", null: false
    t.date "from_on", null: false
    t.date "until_on"
    t.integer "offset_minutes", null: false
    t.uuid "reschedule_request_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["recurring_series_id"], name: "index_series_periods_on_recurring_series_id"
    t.index ["reschedule_request_id"], name: "index_series_periods_on_reschedule_request_id"
  end

  create_table "series_weeks", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "recurring_series_id", null: false
    t.datetime "usual_starts_at", null: false
    t.string "status", null: false
    t.datetime "starts_at"
    t.datetime "ends_at"
    t.string "reason", null: false
    t.uuid "lesson_id"
    t.uuid "coach_holiday_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["coach_holiday_id"], name: "index_series_weeks_on_coach_holiday_id"
    t.index ["lesson_id"], name: "index_series_weeks_on_lesson_id"
    t.index ["recurring_series_id", "usual_starts_at"], name: "index_series_weeks_on_recurring_series_id_and_usual_starts_at", unique: true
  end

  create_table "single_date_hours", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "coach_profile_id", null: false
    t.date "on", null: false
    t.integer "start_minute", null: false
    t.integer "end_minute", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["coach_profile_id", "on", "start_minute"], name: "idx_on_coach_profile_id_on_start_minute_1f992e40b3", unique: true
  end

  create_table "sports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((name)::text)", name: "index_sports_on_lower_name", unique: true
  end

  create_table "staff_actions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "staff_id", null: false
    t.uuid "coach_profile_id"
    t.string "words", null: false
    t.datetime "created_at", null: false
    t.index ["coach_profile_id"], name: "index_staff_actions_on_coach_profile_id"
    t.index ["created_at"], name: "index_staff_actions_on_created_at"
    t.index ["staff_id"], name: "index_staff_actions_on_staff_id"
  end

  create_table "staff_members", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "email", null: false
    t.uuid "user_id"
    t.uuid "added_by_id"
    t.datetime "removed_at"
    t.uuid "removed_by_id"
    t.datetime "last_signed_in_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "approves_payouts", default: false, null: false
    t.index ["added_by_id"], name: "index_staff_members_on_added_by_id"
    t.index ["email"], name: "index_staff_members_on_active_email", unique: true, where: "(removed_at IS NULL)"
    t.index ["removed_by_id"], name: "index_staff_members_on_removed_by_id"
    t.index ["user_id"], name: "index_staff_members_on_user_id"
  end

  create_table "student_holidays", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "learner_id", null: false
    t.date "starts_on", null: false
    t.date "ends_on", null: false
    t.uuid "set_by_id", null: false
    t.uuid "coach_profile_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["coach_profile_id"], name: "index_student_holidays_on_coach_profile_id"
    t.index ["learner_id"], name: "index_student_holidays_on_learner_id"
    t.index ["set_by_id"], name: "index_student_holidays_on_set_by_id"
  end

  create_table "student_notes", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "coach_profile_id", null: false
    t.uuid "learner_id", null: false
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["coach_profile_id", "learner_id"], name: "index_student_notes_on_coach_profile_id_and_learner_id", unique: true
    t.index ["learner_id"], name: "index_student_notes_on_learner_id"
  end

  create_table "student_weather_reports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "lesson_id"
    t.uuid "reported_by_id", null: false
    t.datetime "stopped_at"
    t.datetime "reported_at", null: false
    t.string "status", default: "waiting", null: false
    t.datetime "answered_at"
    t.uuid "answered_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "group_class_place_id"
    t.index ["answered_by_id"], name: "index_student_weather_reports_on_answered_by_id"
    t.index ["group_class_place_id"], name: "index_student_weather_reports_on_group_class_place_id", unique: true
    t.index ["lesson_id"], name: "index_student_weather_reports_on_lesson_id", unique: true
    t.index ["reported_by_id"], name: "index_student_weather_reports_on_reported_by_id"
    t.index ["status"], name: "index_student_weather_reports_on_status"
    t.check_constraint "num_nonnulls(lesson_id, group_class_place_id) = 1", name: "student_weather_reports_one_subject"
  end

  create_table "travel_looks", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "coach_profile_id", null: false
    t.date "month", null: false
    t.string "period", null: false
    t.datetime "looked_at", null: false
    t.index ["coach_profile_id", "month"], name: "index_travel_looks_on_coach_profile_id_and_month", unique: true
  end

  create_table "trip_starts", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "coach_profile_id", null: false
    t.uuid "place_id"
    t.datetime "started_at", null: false
    t.index ["coach_profile_id", "started_at"], name: "index_trip_starts_on_coach_profile_id_and_started_at"
    t.index ["place_id"], name: "index_trip_starts_on_place_id"
  end

  create_table "unpaid_charges", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "lesson_id"
    t.uuid "payer_id", null: false
    t.integer "amount_cents", null: false
    t.string "reason", null: false
    t.datetime "paid_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "covered_at"
    t.uuid "covered_by_id"
    t.string "paid_to"
    t.uuid "marked_paid_by_id"
    t.uuid "group_class_place_id"
    t.uuid "package_purchase_id"
    t.index ["covered_by_id"], name: "index_unpaid_charges_on_covered_by_id"
    t.index ["group_class_place_id"], name: "index_unpaid_charges_on_group_class_place_id", unique: true
    t.index ["lesson_id"], name: "index_unpaid_charges_on_lesson_id", unique: true
    t.index ["marked_paid_by_id"], name: "index_unpaid_charges_on_marked_paid_by_id"
    t.index ["package_purchase_id"], name: "index_unpaid_charges_on_package_purchase_id", unique: true, where: "(paid_at IS NULL)"
    t.index ["payer_id"], name: "index_unpaid_charges_on_payer_id"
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
    t.string "whatsapp_number"
    t.string "airwallex_customer_id"
    t.datetime "reminder_emails_stopped_at"
    t.datetime "last_seen_at"
    t.string "v1_google_uid"
    t.string "v1_apple_uid"
    t.datetime "switched_off_at"
    t.datetime "sign_ins_ended_at"
    t.boolean "name_needed", default: false, null: false
    t.datetime "card_permissions_ended_at"
    t.datetime "closed_at"
    t.datetime "inactive_told_at"
    t.boolean "parent_needed", default: false, null: false
    t.index ["airwallex_customer_id"], name: "index_users_on_airwallex_customer_id", unique: true
    t.index ["apple_uid"], name: "index_users_on_apple_uid", unique: true
    t.index ["email"], name: "index_users_on_open_email", unique: true, where: "(closed_at IS NULL)"
    t.index ["google_uid"], name: "index_users_on_google_uid", unique: true
  end

  create_table "v1_imports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "v1_table", null: false
    t.uuid "v1_id", null: false
    t.string "v2_table"
    t.uuid "v2_id"
    t.string "skip_reason"
    t.datetime "created_at", null: false
    t.datetime "booked_for"
    t.index ["v1_table", "v1_id", "v2_table"], name: "index_v1_imports_on_v1_table_and_v1_id_and_v2_table", unique: true
    t.index ["v1_table", "v1_id"], name: "index_v1_imports_on_v1_table_and_v1_id", unique: true, where: "(v2_table IS NULL)"
    t.index ["v2_id"], name: "index_v1_imports_on_booked_lesson", where: "(booked_for IS NOT NULL)"
    t.index ["v2_table", "v2_id"], name: "index_v1_imports_on_v2_table_and_v2_id"
    t.check_constraint "(v2_table IS NULL) = (v2_id IS NULL) AND (v2_id IS NULL) <> (skip_reason IS NULL)", name: "v1_imports_written_or_skipped"
  end

  create_table "weather_feeds", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.jsonb "payload", default: {}, null: false
    t.datetime "fetched_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_weather_feeds_on_name", unique: true
  end

  create_table "weather_reports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "lesson_id", null: false
    t.uuid "reported_by_id", null: false
    t.datetime "stopped_at", null: false
    t.integer "step_minutes", null: false
    t.integer "played_minutes", null: false
    t.integer "unplayed_minutes", null: false
    t.integer "waived_minutes"
    t.datetime "waived_at"
    t.uuid "waived_by_id"
    t.datetime "reported_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["lesson_id"], name: "index_weather_reports_on_lesson_id", unique: true
    t.index ["reported_by_id"], name: "index_weather_reports_on_reported_by_id"
    t.index ["waived_by_id"], name: "index_weather_reports_on_waived_by_id"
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

  create_table "withdrawals", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "coach_profile_id", null: false
    t.integer "amount_cents", null: false
    t.datetime "requested_at", null: false
    t.date "paid_on", null: false
    t.string "status", default: "requested", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "reduced_cents", default: 0, null: false
    t.datetime "held_at"
    t.string "held_reason"
    t.uuid "held_by_id"
    t.integer "extra_cents", default: 0, null: false
    t.datetime "extra_at"
    t.datetime "extra_dealt_at"
    t.uuid "extra_dealt_by_id"
    t.index ["coach_profile_id"], name: "index_withdrawals_on_coach_profile_id"
    t.index ["extra_dealt_by_id"], name: "index_withdrawals_on_extra_dealt_by_id"
    t.index ["held_by_id"], name: "index_withdrawals_on_held_by_id"
  end

  add_foreign_key "account_joins", "users", column: "ended_by_id"
  add_foreign_key "account_joins", "users", column: "first_id"
  add_foreign_key "account_joins", "users", column: "second_id"
  add_foreign_key "account_joins", "users", column: "started_by_id"
  add_foreign_key "account_switches", "users"
  add_foreign_key "account_switches", "users", column: "staff_id"
  add_foreign_key "allowlisted_jwts", "users", on_delete: :cascade
  add_foreign_key "app_notices", "users", column: "written_by_id"
  add_foreign_key "apple_links", "users"
  add_foreign_key "banners", "users", column: "created_by_id"
  add_foreign_key "booking_page_views", "coach_profiles"
  add_foreign_key "booking_stops", "users"
  add_foreign_key "booking_stops", "users", column: "lifted_by_id"
  add_foreign_key "booking_stops", "users", column: "stopped_by_id"
  add_foreign_key "booking_times", "lessons"
  add_foreign_key "calendar_busy_blocks", "calendar_connections", on_delete: :cascade
  add_foreign_key "calendar_busy_blocks", "users"
  add_foreign_key "calendar_connections", "allowlisted_jwts", on_delete: :cascade
  add_foreign_key "calendar_connections", "users"
  add_foreign_key "calendar_events", "calendar_connections", on_delete: :cascade
  add_foreign_key "cancellations", "coach_holidays"
  add_foreign_key "cancellations", "lessons"
  add_foreign_key "cancellations", "student_holidays"
  add_foreign_key "cancellations", "users", column: "cancelled_by_id"
  add_foreign_key "cancellations", "users", column: "waived_by_id"
  add_foreign_key "card_disputes", "card_payments"
  add_foreign_key "card_disputes", "class_months"
  add_foreign_key "card_disputes", "package_purchases"
  add_foreign_key "card_disputes", "users", column: "ended_by_id"
  add_foreign_key "card_disputes", "users", column: "no_refund_by_id"
  add_foreign_key "card_disputes", "users", column: "refund_recorded_by_id"
  add_foreign_key "card_payments", "group_class_places"
  add_foreign_key "card_payments", "lessons"
  add_foreign_key "card_payments", "payment_cards"
  add_foreign_key "card_payments", "users", column: "payer_id"
  add_foreign_key "card_refunds", "card_payments"
  add_foreign_key "card_refunds", "class_months"
  add_foreign_key "card_refunds", "disagreements"
  add_foreign_key "card_refunds", "package_purchases"
  add_foreign_key "card_refunds", "users", column: "settled_by_id"
  add_foreign_key "chat_openings", "conversations"
  add_foreign_key "chat_openings", "users", column: "staff_id"
  add_foreign_key "chat_reports", "conversations"
  add_foreign_key "chat_reports", "users", column: "dealt_with_by_id"
  add_foreign_key "chat_reports", "users", column: "reporter_id"
  add_foreign_key "class_month_shares", "class_months"
  add_foreign_key "class_month_shares", "class_months", column: "taken_off_id"
  add_foreign_key "class_month_shares", "group_class_places"
  add_foreign_key "class_month_shares", "group_classes"
  add_foreign_key "class_months", "group_class_series"
  add_foreign_key "class_months", "learners"
  add_foreign_key "class_months", "users", column: "payer_id"
  add_foreign_key "coach_bank_accounts", "coach_profiles"
  add_foreign_key "coach_day_hours", "coach_profiles", on_delete: :cascade
  add_foreign_key "coach_earnings", "card_disputes"
  add_foreign_key "coach_earnings", "coach_profiles"
  add_foreign_key "coach_earnings", "group_class_places"
  add_foreign_key "coach_earnings", "lessons"
  add_foreign_key "coach_earnings", "package_purchases"
  add_foreign_key "coach_earnings", "withdrawals"
  add_foreign_key "coach_holidays", "coach_profiles"
  add_foreign_key "coach_profile_old_slugs", "coach_profiles"
  add_foreign_key "coach_profiles", "places", column: "trips_start_place_id"
  add_foreign_key "coach_profiles", "users"
  add_foreign_key "coach_sports", "coach_profiles"
  add_foreign_key "coach_sports", "sports"
  add_foreign_key "coach_students", "coach_profiles"
  add_foreign_key "coach_students", "learners"
  add_foreign_key "coach_students", "users", column: "payer_id"
  add_foreign_key "coach_verifications", "coach_profiles"
  add_foreign_key "coach_verifications", "users", column: "staff_id"
  add_foreign_key "conversations", "coach_profiles"
  add_foreign_key "conversations", "users", column: "person_id"
  add_foreign_key "credit_batches", "coach_profiles"
  add_foreign_key "credit_batches", "lessons"
  add_foreign_key "credit_batches", "package_purchases"
  add_foreign_key "credit_batches", "package_purchases", column: "kept_from_id"
  add_foreign_key "credit_batches", "sports"
  add_foreign_key "credit_batches", "users", column: "payer_id"
  add_foreign_key "credit_extensions", "credit_batches"
  add_foreign_key "credit_extensions", "users", column: "staff_id"
  add_foreign_key "credit_refunds", "lessons"
  add_foreign_key "credit_refunds", "users", column: "waived_by_id"
  add_foreign_key "credit_uses", "credit_batches"
  add_foreign_key "credit_uses", "lessons"
  add_foreign_key "disagreement_files", "disagreements"
  add_foreign_key "disagreement_files", "group_class_places"
  add_foreign_key "disagreement_files", "lessons"
  add_foreign_key "disagreement_files", "users", column: "uploaded_by_id"
  add_foreign_key "disagreements", "group_class_places"
  add_foreign_key "disagreements", "lessons"
  add_foreign_key "disagreements", "users", column: "decided_by_id"
  add_foreign_key "disagreements", "users", column: "made_up_by_id"
  add_foreign_key "disagreements", "users", column: "opened_by_id"
  add_foreign_key "disagreements", "users", column: "replied_by_id"
  add_foreign_key "favourites", "coach_profiles"
  add_foreign_key "favourites", "users"
  add_foreign_key "fees", "users", column: "cancelled_by_id"
  add_foreign_key "fees", "users", column: "entered_by_id"
  add_foreign_key "group_class_hidings", "group_class_series"
  add_foreign_key "group_class_hidings", "group_classes"
  add_foreign_key "group_class_hidings", "learners"
  add_foreign_key "group_class_members", "group_class_series"
  add_foreign_key "group_class_members", "learners"
  add_foreign_key "group_class_members", "users", column: "payer_id"
  add_foreign_key "group_class_places", "group_classes"
  add_foreign_key "group_class_places", "learners"
  add_foreign_key "group_class_places", "users", column: "payer_id"
  add_foreign_key "group_class_series", "coach_profiles"
  add_foreign_key "group_class_series", "places"
  add_foreign_key "group_class_series", "sports"
  add_foreign_key "group_class_series", "learners", column: "started_by_id"
  add_foreign_key "group_class_waits", "group_classes"
  add_foreign_key "group_class_waits", "learners"
  add_foreign_key "group_class_waits", "users", column: "payer_id"
  add_foreign_key "group_classes", "coach_profiles"
  add_foreign_key "group_classes", "fees"
  add_foreign_key "group_classes", "group_class_series"
  add_foreign_key "group_classes", "places"
  add_foreign_key "group_classes", "sports"
  add_foreign_key "group_classes", "users", column: "said_held_by_id"
  add_foreign_key "group_classes", "learners", column: "started_by_id"
  add_foreign_key "guardian_links", "learners"
  add_foreign_key "guardian_links", "users", column: "invited_by_id", on_delete: :nullify
  add_foreign_key "guardian_links", "users", column: "parent_id"
  add_foreign_key "id_pictures", "coach_profiles"
  add_foreign_key "invited_students", "coach_profiles"
  add_foreign_key "learners", "users"
  add_foreign_key "left_over_payments", "card_payments"
  add_foreign_key "left_over_payments", "card_refunds"
  add_foreign_key "left_over_payments", "users", column: "settled_by_id"
  add_foreign_key "lesson_changes", "lessons"
  add_foreign_key "lesson_changes", "users", column: "staff_id"
  add_foreign_key "lesson_events", "group_classes"
  add_foreign_key "lesson_events", "lessons"
  add_foreign_key "lesson_events", "users"
  add_foreign_key "lesson_links", "coach_profiles"
  add_foreign_key "lesson_links", "lessons"
  add_foreign_key "lesson_links", "recurring_series"
  add_foreign_key "lesson_links", "users", column: "claimed_by_id"
  add_foreign_key "lessons", "coach_profiles"
  add_foreign_key "lessons", "fees"
  add_foreign_key "lessons", "learners"
  add_foreign_key "lessons", "places"
  add_foreign_key "lessons", "promo_codes"
  add_foreign_key "lessons", "recurring_series"
  add_foreign_key "lessons", "recurring_series", column: "make_up_series_id"
  add_foreign_key "lessons", "sports"
  add_foreign_key "lessons", "users", column: "payer_id"
  add_foreign_key "lessons", "group_classes"
  add_foreign_key "lost_holds", "card_payments"
  add_foreign_key "lost_holds", "lessons"
  add_foreign_key "lost_holds", "users", column: "answered_by_id"
  add_foreign_key "messages", "conversations"
  add_foreign_key "messages", "lesson_links", on_delete: :nullify
  add_foreign_key "messages", "users", column: "sender_id"
  add_foreign_key "no_show_reports", "group_class_places"
  add_foreign_key "no_show_reports", "lessons"
  add_foreign_key "no_show_reports", "users", column: "answered_by_id"
  add_foreign_key "no_show_reports", "users", column: "reported_by_id"
  add_foreign_key "notifications", "coach_holidays"
  add_foreign_key "notifications", "lessons"
  add_foreign_key "notifications", "recurring_series"
  add_foreign_key "notifications", "users"
  add_foreign_key "old_app_refunds", "lessons"
  add_foreign_key "old_app_refunds", "users", column: "given_back_by_id"
  add_foreign_key "old_app_refunds", "users", column: "undone_by_id"
  add_foreign_key "oldest_app_versions", "users", column: "changed_by_id"
  add_foreign_key "package_fee_changes", "package_purchases"
  add_foreign_key "package_links", "coach_profiles"
  add_foreign_key "package_purchases", "card_payments"
  add_foreign_key "parent_invites", "learners", on_delete: :cascade
  add_foreign_key "parent_invites", "users", column: "invited_by_id", on_delete: :cascade
  add_foreign_key "parent_invites", "users", column: "used_by_id", on_delete: :nullify
  add_foreign_key "package_links", "learners"
  add_foreign_key "package_links", "packages"
  add_foreign_key "package_links", "users", column: "claimed_by_id"
  add_foreign_key "package_links", "users", column: "payer_id"
  add_foreign_key "package_purchases", "coach_profiles"
  add_foreign_key "package_purchases", "fees"
  add_foreign_key "package_purchases", "package_links"
  add_foreign_key "package_purchases", "packages"
  add_foreign_key "package_purchases", "package_purchases", column: "renewed_from_id"
  add_foreign_key "package_purchases", "promo_codes"
  add_foreign_key "package_purchases", "sports"
  add_foreign_key "package_purchases", "users", column: "payer_id"
  add_foreign_key "packages", "coach_profiles"
  add_foreign_key "packages", "sports"
  add_foreign_key "pauses", "users", column: "ended_by_id"
  add_foreign_key "pauses", "users", column: "started_by_id"
  add_foreign_key "payment_cards", "users"
  add_foreign_key "payouts", "users", column: "staff_id"
  add_foreign_key "payouts", "withdrawals"
  add_foreign_key "penalty_points", "coach_profiles"
  add_foreign_key "penalty_points", "group_classes"
  add_foreign_key "penalty_points", "lessons"
  add_foreign_key "penalty_points", "users", column: "added_by_id"
  add_foreign_key "penalty_points", "users", column: "removed_by_id"
  add_foreign_key "price_changes", "coach_profiles"
  add_foreign_key "price_changes", "sports"
  add_foreign_key "profile_reports", "coach_profiles"
  add_foreign_key "profile_reports", "users", column: "dealt_with_by_id"
  add_foreign_key "profile_reports", "users", column: "reporter_id"
  add_foreign_key "promo_code_uses", "lessons"
  add_foreign_key "promo_code_uses", "package_purchases"
  add_foreign_key "promo_code_uses", "promo_codes"
  add_foreign_key "promo_code_uses", "recurring_series"
  add_foreign_key "promo_code_uses", "users"
  add_foreign_key "promo_codes", "coach_profiles"
  add_foreign_key "promo_codes", "users", column: "created_by_id"
  add_foreign_key "push_devices", "allowlisted_jwts", on_delete: :cascade
  add_foreign_key "push_devices", "users", on_delete: :cascade
  add_foreign_key "push_messages", "messages", on_delete: :cascade
  add_foreign_key "push_messages", "notifications", on_delete: :cascade
  add_foreign_key "push_messages", "push_devices", on_delete: :nullify
  add_foreign_key "push_messages", "users", on_delete: :cascade
  add_foreign_key "recurring_series", "coach_profiles"
  add_foreign_key "recurring_series", "learners"
  add_foreign_key "recurring_series", "places"
  add_foreign_key "recurring_series", "price_changes"
  add_foreign_key "recurring_series", "promo_codes"
  add_foreign_key "recurring_series", "sports"
  add_foreign_key "recurring_series", "users", column: "payer_id"
  add_foreign_key "recurring_series", "group_class_series"
  add_foreign_key "reminders", "users", on_delete: :cascade
  add_foreign_key "renewal_switches", "users", column: "ended_by_id"
  add_foreign_key "renewal_switches", "users", column: "started_by_id"
  add_foreign_key "reschedule_request_times", "reschedule_requests"
  add_foreign_key "reschedule_request_weeks", "reschedule_requests"
  add_foreign_key "reschedule_requests", "lessons"
  add_foreign_key "reschedule_requests", "users", column: "answered_by_id"
  add_foreign_key "reschedule_requests", "users", column: "requested_by_id"
  add_foreign_key "review_moderations", "coach_profiles", on_delete: :cascade
  add_foreign_key "review_moderations", "reviews", on_delete: :nullify
  add_foreign_key "review_moderations", "users", column: "author_id", on_delete: :cascade
  add_foreign_key "review_moderations", "users", column: "staff_id"
  add_foreign_key "review_reports", "reviews", on_delete: :cascade
  add_foreign_key "review_reports", "users", column: "handled_by_id"
  add_foreign_key "review_reports", "users", column: "reporter_id"
  add_foreign_key "reviews", "coach_profiles"
  add_foreign_key "reviews", "users", column: "author_id"
  add_foreign_key "reviews", "users", column: "hidden_by_id"
  add_foreign_key "route_request_shares", "users", on_delete: :cascade
  add_foreign_key "security_events", "users"
  add_foreign_key "series_periods", "recurring_series"
  add_foreign_key "series_periods", "reschedule_requests"
  add_foreign_key "series_weeks", "coach_holidays"
  add_foreign_key "series_weeks", "lessons"
  add_foreign_key "series_weeks", "recurring_series"
  add_foreign_key "single_date_hours", "coach_profiles", on_delete: :cascade
  add_foreign_key "staff_actions", "coach_profiles"
  add_foreign_key "staff_actions", "users", column: "staff_id"
  add_foreign_key "staff_members", "users"
  add_foreign_key "staff_members", "users", column: "added_by_id"
  add_foreign_key "staff_members", "users", column: "removed_by_id"
  add_foreign_key "student_holidays", "coach_profiles"
  add_foreign_key "student_holidays", "learners"
  add_foreign_key "student_holidays", "users", column: "set_by_id"
  add_foreign_key "student_notes", "coach_profiles"
  add_foreign_key "student_notes", "learners"
  add_foreign_key "student_weather_reports", "group_class_places"
  add_foreign_key "student_weather_reports", "lessons"
  add_foreign_key "student_weather_reports", "users", column: "answered_by_id"
  add_foreign_key "student_weather_reports", "users", column: "reported_by_id"
  add_foreign_key "travel_looks", "coach_profiles"
  add_foreign_key "trip_starts", "coach_profiles"
  add_foreign_key "trip_starts", "places"
  add_foreign_key "unpaid_charges", "group_class_places"
  add_foreign_key "unpaid_charges", "lessons"
  add_foreign_key "unpaid_charges", "package_purchases"
  add_foreign_key "unpaid_charges", "users", column: "covered_by_id"
  add_foreign_key "unpaid_charges", "users", column: "marked_paid_by_id"
  add_foreign_key "unpaid_charges", "users", column: "payer_id"
  add_foreign_key "weather_reports", "lessons"
  add_foreign_key "weather_reports", "users", column: "reported_by_id"
  add_foreign_key "weather_reports", "users", column: "waived_by_id"
  add_foreign_key "weekly_availabilities", "coach_profiles"
  add_foreign_key "withdrawals", "coach_profiles"
  add_foreign_key "withdrawals", "users", column: "extra_dealt_by_id"
  add_foreign_key "withdrawals", "users", column: "held_by_id"
end
