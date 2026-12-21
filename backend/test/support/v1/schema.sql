-- The made-up v1 database the import's tests read (test/support/v1_database.rb). It has the shape of
-- v1's own schema (version 2026_05_25_110854), table by table, for the tables the import reads so far.
--
-- To add a table for a later piece: write it here as v1's schema has it, with the same columns,
-- defaults, NOT NULLs and unique indexes, and no rule v1 doesn't have. The odd rows the import must
-- cope with are the ones v1's database lets in, so a stricter table here would hide them. Then give
-- it rows in a file beside this one.

CREATE TABLE users (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  email varchar NOT NULL DEFAULT '',
  encrypted_password varchar NOT NULL DEFAULT '',
  first_name varchar DEFAULT '',
  last_name varchar DEFAULT '',
  reset_password_token varchar,
  reset_password_sent_at timestamp(6),
  sign_in_count integer NOT NULL DEFAULT 0,
  current_sign_in_at timestamp(6),
  last_sign_in_at timestamp(6),
  current_sign_in_ip varchar,
  last_sign_in_ip varchar,
  confirmation_token varchar,
  confirmed_at timestamp(6),
  confirmation_sent_at timestamp(6),
  unconfirmed_email varchar,
  active boolean NOT NULL DEFAULT true,
  settings jsonb NOT NULL DEFAULT '{}',
  apple_uid varchar,
  google_uid varchar,
  facebook_uid varchar,
  created_at timestamp(6) NOT NULL,
  updated_at timestamp(6) NOT NULL,
  otp_secret varchar,
  consumed_timestep integer,
  otp_required_for_login boolean DEFAULT true,
  payment_provider varchar NOT NULL DEFAULT 'stripe',
  time_zone varchar DEFAULT 'UTC',
  deleted_at timestamp(6),
  deactivate_at timestamp(6)
);
CREATE UNIQUE INDEX index_users_on_confirmation_token ON users (confirmation_token);
CREATE UNIQUE INDEX index_users_on_email ON users (email);
CREATE UNIQUE INDEX index_users_on_reset_password_token ON users (reset_password_token);

CREATE TABLE roles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name varchar,
  resource_type varchar,
  resource_id uuid,
  created_at timestamp(6) NOT NULL,
  updated_at timestamp(6) NOT NULL
);

-- No primary key and no foreign keys, as in v1.
CREATE TABLE users_roles (
  user_id uuid,
  role_id uuid
);

-- v1 has foreign keys from coaches to users and down from there (coaches, schedules, the hours and the
-- dates). They are left out here: Rails' fixture check walks every foreign key in the test database and
-- fails on this schema's. That makes these tables looser than v1's, never stricter, and the import reads
-- them without relying on the keys.
CREATE TABLE coaches (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  bio text,
  dob date,
  gender varchar,
  phone_code varchar,
  phone_number varchar,
  last_demerit_at timestamp(6),
  last_demerit_warning_at timestamp(6),
  demerit_points integer DEFAULT 0,
  languages varchar[] DEFAULT '{}',
  hourly_rate decimal(10,2),
  verified boolean NOT NULL DEFAULT false,
  rating decimal(10,2) DEFAULT 0.0,
  hidden_from_search boolean NOT NULL DEFAULT false,
  age_ranges varchar[] NOT NULL DEFAULT '{}',
  user_id uuid NOT NULL,
  created_at timestamp(6) NOT NULL,
  updated_at timestamp(6) NOT NULL,
  deleted_at timestamp(6)
);
CREATE INDEX index_coaches_on_user_id ON coaches (user_id);

CREATE TABLE schedules (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  coach_id uuid NOT NULL,
  buffer_time_minutes integer DEFAULT 0,
  same_time_everyday boolean NOT NULL DEFAULT false,
  weekdays varchar[] DEFAULT '{}',
  created_at timestamp(6) NOT NULL,
  updated_at timestamp(6) NOT NULL
);
CREATE INDEX index_schedules_on_coach_id ON schedules (coach_id);

-- start_time and end_time are UTC moments whose date part v1 never reads.
CREATE TABLE weekly_availabilities (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  schedule_id uuid NOT NULL,
  weekday varchar NOT NULL,
  start_time timestamp(6) NOT NULL,
  end_time timestamp(6) NOT NULL,
  created_at timestamp(6) NOT NULL,
  updated_at timestamp(6) NOT NULL
);
CREATE INDEX index_weekly_availabilities_on_schedule_id ON weekly_availabilities (schedule_id);

CREATE TABLE daily_availabilities (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  start_time timestamp(6) NOT NULL,
  end_time timestamp(6) NOT NULL,
  schedule_id uuid NOT NULL,
  created_at timestamp(6) NOT NULL,
  updated_at timestamp(6) NOT NULL
);
CREATE INDEX index_daily_availabilities_on_schedule_id ON daily_availabilities (schedule_id);

CREATE TABLE specific_date_availabilities (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  schedule_id uuid NOT NULL,
  date date,
  unavailable boolean DEFAULT false,
  created_at timestamp(6) NOT NULL,
  updated_at timestamp(6) NOT NULL,
  time_zone varchar DEFAULT 'UTC'
);
CREATE INDEX index_specific_date_availabilities_on_schedule_id ON specific_date_availabilities (schedule_id);

CREATE TABLE specific_date_availability_slots (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  specific_date_availability_id uuid NOT NULL,
  start_time timestamp(6) NOT NULL,
  end_time timestamp(6) NOT NULL,
  created_at timestamp(6) NOT NULL,
  updated_at timestamp(6) NOT NULL
);
CREATE INDEX idx_on_specific_date_availability_id_5f7f02e540 ON specific_date_availability_slots (specific_date_availability_id);
