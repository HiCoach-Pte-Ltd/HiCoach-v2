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

CREATE TABLE students (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  dob date,
  gender varchar,
  phone_code varchar,
  phone_number varchar,
  user_id uuid NOT NULL,
  created_at timestamp(6) NOT NULL,
  updated_at timestamp(6) NOT NULL,
  deleted_at timestamp(6)
);
CREATE INDEX index_students_on_user_id ON students (user_id);

CREATE TABLE payment_transactions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  amount integer NOT NULL,
  currency varchar NOT NULL,
  payment_intent_id varchar,
  status varchar,
  transaction_type varchar,
  payment_type varchar,
  user_id uuid NOT NULL,
  coach_id uuid NOT NULL,
  payable_type varchar NOT NULL,
  payable_id uuid NOT NULL,
  created_at timestamp(6) NOT NULL,
  updated_at timestamp(6) NOT NULL,
  parent_transaction_id uuid,
  charge_id varchar
);

CREATE TABLE bookings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id uuid NOT NULL,
  cancelled_user_id uuid,
  coach_id uuid NOT NULL,
  status varchar NOT NULL DEFAULT 'booked',
  sub_total decimal(10,2) NOT NULL,
  cancelled_at timestamp(6),
  lesson_package_id uuid,
  payment_transaction_id uuid,
  created_at timestamp(6) NOT NULL,
  updated_at timestamp(6) NOT NULL,
  payment_intent_id varchar,
  payment_type varchar NOT NULL DEFAULT 'card',
  weekly_repeat boolean NOT NULL DEFAULT false,
  promotion_code varchar DEFAULT '',
  promotion_rate decimal(10,2) DEFAULT 0.0,
  due_to_weather boolean,
  tax decimal(10,2) NOT NULL DEFAULT 0.0,
  start_at timestamp(6),
  cancellation_reason_id uuid,
  refund_amount varchar,
  is_full_capture boolean NOT NULL DEFAULT false,
  travel_time integer DEFAULT 0,
  payment_authorized boolean NOT NULL DEFAULT false,
  short_id varchar,
  tax_percentage decimal(5,2) NOT NULL DEFAULT 0.0,
  deleted_at timestamp(6),
  wait_refund boolean NOT NULL DEFAULT false,
  is_refund boolean DEFAULT false,
  credit_balance_at_booking decimal(10,2)
);
CREATE INDEX index_bookings_on_cancellation_reason_id ON bookings (cancellation_reason_id);
CREATE INDEX index_bookings_on_cancelled_user_id ON bookings (cancelled_user_id);
CREATE INDEX index_bookings_on_coach_id ON bookings (coach_id);
CREATE INDEX index_bookings_on_lesson_package_id ON bookings (lesson_package_id);
CREATE UNIQUE INDEX index_bookings_on_payment_intent_id ON bookings (payment_intent_id);
CREATE INDEX index_bookings_on_payment_transaction_id ON bookings (payment_transaction_id);
CREATE UNIQUE INDEX index_bookings_on_short_id ON bookings (short_id);
CREATE INDEX index_bookings_on_student_id ON bookings (student_id);

CREATE TABLE wallets (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id uuid NOT NULL,
  coach_id uuid NOT NULL,
  available_credits double precision,
  total_credits double precision NOT NULL DEFAULT 0.0,
  expired_at timestamp(6),
  unit_price decimal(10,2),
  created_at timestamp(6) NOT NULL,
  updated_at timestamp(6) NOT NULL
);
CREATE INDEX index_wallets_on_coach_id ON wallets (coach_id);
CREATE INDEX index_wallets_on_student_id ON wallets (student_id);

CREATE TABLE recurring_lessons (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  status varchar,
  interval varchar,
  start_time timestamp(6),
  next_time timestamp(6),
  cancelled_at timestamp(6),
  demerit_points integer DEFAULT 0,
  recurrence_times jsonb DEFAULT '[]',
  coach_id uuid NOT NULL,
  student_id uuid NOT NULL,
  cancelled_user_id uuid,
  created_at timestamp(6) NOT NULL,
  updated_at timestamp(6) NOT NULL,
  deleted_at timestamp(6)
);
CREATE INDEX index_recurring_lessons_on_cancelled_user_id ON recurring_lessons (cancelled_user_id);
CREATE INDEX index_recurring_lessons_on_coach_id ON recurring_lessons (coach_id);
CREATE INDEX index_recurring_lessons_on_student_id ON recurring_lessons (student_id);

CREATE TABLE lesson_packages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name varchar,
  credits integer,
  description text,
  discount_rate decimal,
  coach_id uuid NOT NULL,
  created_at timestamp(6) NOT NULL,
  updated_at timestamp(6) NOT NULL,
  status varchar DEFAULT 'active',
  deleted_at timestamp(6)
);
CREATE INDEX index_lesson_packages_on_coach_id ON lesson_packages (coach_id);

CREATE TABLE recurring_lesson_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  status varchar,
  booking_id uuid,
  recurring_lesson_id uuid NOT NULL,
  created_at timestamp(6) NOT NULL,
  updated_at timestamp(6) NOT NULL
);

CREATE TABLE locations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  address varchar,
  display_name varchar,
  state varchar,
  country_code varchar,
  city varchar,
  is_default boolean DEFAULT false,
  latitude numeric(10,6),
  longitude numeric(10,6),
  locationable_type varchar,
  locationable_id uuid,
  created_at timestamp(6) NOT NULL,
  updated_at timestamp(6) NOT NULL
);

CREATE TABLE platform_settings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  key varchar,
  value varchar,
  description text,
  created_at timestamp(6) NOT NULL,
  updated_at timestamp(6) NOT NULL
);

CREATE TABLE booking_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  booking_id uuid NOT NULL,
  bookable_type varchar NOT NULL,
  bookable_id uuid NOT NULL,
  price decimal(10,2) NOT NULL,
  credits double precision NOT NULL DEFAULT 0.0,
  created_at timestamp(6) NOT NULL,
  updated_at timestamp(6) NOT NULL,
  metadata jsonb,
  duration_minutes integer NOT NULL DEFAULT 0
);

CREATE TABLE cancellation_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  cancellable_type varchar NOT NULL,
  cancellable_id uuid NOT NULL,
  coach_id uuid NOT NULL,
  student_id uuid NOT NULL,
  status varchar NOT NULL DEFAULT 'pending',
  created_at timestamp(6) NOT NULL,
  updated_at timestamp(6) NOT NULL
);

CREATE TABLE cancellation_reasons (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name varchar NOT NULL,
  description text,
  active boolean NOT NULL DEFAULT true,
  created_at timestamp(6) NOT NULL,
  updated_at timestamp(6) NOT NULL,
  due_to_weather boolean DEFAULT false,
  reason_type varchar DEFAULT ''
);

CREATE TABLE demerits (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  reason varchar NOT NULL,
  points integer NOT NULL DEFAULT 0,
  owner_type varchar NOT NULL,
  owner_id uuid NOT NULL,
  resourceable_type varchar NOT NULL,
  resourceable_id uuid NOT NULL,
  created_at timestamp(6) NOT NULL,
  updated_at timestamp(6) NOT NULL
);

CREATE TABLE conversations (
  id uuid PRIMARY KEY,
  name varchar,
  creator_id uuid NOT NULL,
  created_at timestamp NOT NULL,
  updated_at timestamp NOT NULL
);

CREATE TABLE participants (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL,
  conversation_id uuid NOT NULL,
  created_at timestamp NOT NULL,
  updated_at timestamp NOT NULL,
  deleted boolean NOT NULL DEFAULT false
);

CREATE TABLE messages (
  id uuid PRIMARY KEY,
  conversation_id uuid NOT NULL,
  sender_id uuid NOT NULL,
  content text,
  created_at timestamp NOT NULL,
  updated_at timestamp NOT NULL
);

CREATE TABLE message_reads (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  message_id uuid NOT NULL,
  user_id uuid NOT NULL,
  seen_at timestamp,
  created_at timestamp NOT NULL,
  updated_at timestamp NOT NULL
);

-- The next four are written from the findings (docs/migration/v1-findings.md, sections 2 and 7 and queries 8.46
-- to 8.49), not from v1's own schema: which columns exist is not checked against it yet. The import looks for
-- each by the names it may have (Import::V1::AboutCoaches).
CREATE TABLE reviews (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  author_id uuid,
  reviewable_type varchar,
  reviewable_id uuid,
  sourceable_type varchar,
  sourceable_id uuid,
  rating integer,
  comment text,
  created_at timestamp NOT NULL,
  updated_at timestamp NOT NULL
);

CREATE TABLE favorites (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid,
  favoritable_type varchar,
  favoritable_id uuid,
  created_at timestamp NOT NULL,
  updated_at timestamp NOT NULL
);

CREATE TABLE categories (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name varchar,
  created_at timestamp NOT NULL,
  updated_at timestamp NOT NULL
);

CREATE TABLE categorizations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  category_id uuid,
  categorizable_type varchar,
  categorizable_id uuid,
  created_at timestamp NOT NULL,
  updated_at timestamp NOT NULL
);

-- The columns as the dry run on a copy of v1 named them on 2 Jan 2027. What v1 writes in resource is a guess.
CREATE TABLE experiences (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  experienceable_type varchar,
  experienceable_id uuid,
  resource varchar,
  description text,
  created_at timestamp(6) NOT NULL,
  updated_at timestamp(6) NOT NULL
);

-- In words only in the findings (bullet points on a package), so the names of the columns are guesses.
CREATE TABLE achievements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  lesson_package_id uuid,
  description text,
  created_at timestamp(6) NOT NULL,
  updated_at timestamp(6) NOT NULL
);

-- The findings give payment_methods and stripe_credentials in words and in count queries, which v1 answered
-- on 18 Dec 2026. The names of the brand and last 4 digits on payment_methods are not among them.
CREATE TABLE payment_methods (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid,
  provider varchar,
  payment_method_id varchar,
  brand varchar,
  last_4 varchar,
  expiry_month integer,
  expiry_year integer,
  is_default boolean DEFAULT false,
  active boolean DEFAULT true,
  created_at timestamp(6) NOT NULL,
  updated_at timestamp(6) NOT NULL
);
CREATE UNIQUE INDEX index_payment_methods_on_payment_method_id ON payment_methods (payment_method_id);

CREATE TABLE stripe_credentials (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid,
  customer_id varchar,
  account_id varchar,
  last_4 varchar,
  created_at timestamp(6) NOT NULL,
  updated_at timestamp(6) NOT NULL
);

-- Rails' own two tables (Active Storage). v1's ids are uuids everywhere the findings show one.
CREATE TABLE active_storage_blobs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  key varchar NOT NULL,
  filename varchar NOT NULL,
  content_type varchar,
  metadata text,
  service_name varchar NOT NULL,
  byte_size bigint NOT NULL,
  checksum varchar,
  created_at timestamp(6) NOT NULL
);

CREATE TABLE active_storage_attachments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name varchar NOT NULL,
  record_type varchar NOT NULL,
  record_id uuid NOT NULL,
  blob_id uuid NOT NULL,
  created_at timestamp(6) NOT NULL
);
