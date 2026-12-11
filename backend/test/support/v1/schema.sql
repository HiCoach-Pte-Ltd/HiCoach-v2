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
