require "bcrypt"

# The made-up people of the made-up v1: users, roles and who has which. Nobody here is real. Each
# name is one case the import must handle; the plan's piece 1 lists them.
module V1Database
  # Lisa's password in the old app. Hashed as v1's sign-in library does it: bcrypt, cost 12, no pepper.
  PASSWORD = "old-app-password".freeze
  hashed = BCrypt::Password.create(PASSWORD, cost: 12).to_s
  # v1 gives a Google or Apple login a random password too.
  random = BCrypt::Password.create(SecureRandom.hex(8), cost: 4).to_s

  person = lambda do |name, email, first_name, last_name, **more|
    { id: id(name), email: email, first_name: first_name, last_name: last_name, encrypted_password: random,
      confirmed_at: Time.utc(2024, 3, 5, 2, 0), created_at: Time.utc(2024, 3, 5, 1, 30), updated_at: Time.utc(2026, 11, 20, 9, 0) }.merge(more)
  end

  add "users", [
    # Written to v2.
    person.call(:lisa, "Lisa.Moh@OldApp.example", "Lisa", "Moh", encrypted_password: hashed),
    person.call(:daniel, "daniel@oldapp.example", " Daniel ", "Reyes", google_uid: "google-daniel"),
    person.call(:tom, "tom@oldapp.example", "", nil, apple_uid: "apple-tom"),
    # v1 has no rule against two logins with one Google id.
    person.call(:chloe, "chloe@oldapp.example", "Chloe", "Moh", google_uid: "google-daniel"),
    person.call(:ben, "ben@oldapp.example", "Ben", "Ong", encrypted_password: ""),
    person.call(:nora, "  Nora.Tan@oldapp.example ", "Nora", "Tan"),
    # A v1 admin who also coaches.
    person.call(:maya, "maya@oldapp.example", "Maya", "Goh"),
    # Written switched off: by an admin on a day v1 kept, and marked not active with no day.
    person.call(:switched_off, "alex@oldapp.example", "Alex", "Tan", deactivate_at: Time.utc(2026, 2, 1), encrypted_password: hashed),
    person.call(:inactive, "marcus@oldapp.example", "Marcus", "Tan", active: false),
    # Left out.
    person.call(:closed, "priya_#{id(:closed)}_deleted@oldapp.example", "Priya", "Lim", deleted_at: Time.utc(2026, 1, 9)),
    person.call(:unconfirmed, "sarah@oldapp.example", "Sarah", "Koh", confirmed_at: nil, encrypted_password: hashed),
    person.call(:staff, "ops@oldapp.example", "Ops", "Desk"),
    person.call(:seeded, "seed.coach@hicoach.com", "Seed", "Coach"),
    person.call(:james, "james.wong@oldapp.example", "James", "Wong"),
    person.call(:james_capitals, "James.Wong@oldapp.example", "James", "Wong"),
    person.call(:no_email, "", "Ravi", "Nair"),
    # Switched off and in another left-out group: left out for the other reason.
    person.call(:off_unconfirmed, "wei@oldapp.example", "Wei", "Chua", confirmed_at: nil, deactivate_at: Time.utc(2026, 2, 1)),
    # Switched off, with Lisa's email in other capitals: Lisa is the open one and is still written.
    person.call(:off_twin, "LISA.MOH@oldapp.example", "Lisa", "Moh", active: false),
    # Switched off in v1, and marcus.tan@example.sg is an open login in v2's own test data.
    person.call(:off_in_v2, "Marcus.Tan@Example.sg", "Marcus", "Tan", deactivate_at: Time.utc(2026, 2, 1)),
    # Joined: priya@example.sg is already a login in v2's own test data.
    person.call(:in_v2_already, "Priya@Example.sg", "Priya", "Lim")
  ]

  stamps = { created_at: Time.utc(2024, 1, 1), updated_at: Time.utc(2024, 1, 1) }
  add "roles", %i[admin coach student].map { |name| { id: id("role-#{name}"), name: name.to_s }.merge(stamps) }

  role = ->(person_name, role_name) { { user_id: id(person_name), role_id: id("role-#{role_name}") } }
  add "users_roles", [
    role.call(:lisa, :student), role.call(:lisa, :student), # the same role twice
    role.call(:daniel, :coach), role.call(:tom, :student), role.call(:chloe, :student), role.call(:ben, :student),
    role.call(:staff, :admin), role.call(:seeded, :coach), role.call(:maya, :admin), role.call(:maya, :coach),
    role.call(:in_v2_already, :coach),
    { user_id: id(:nobody), role_id: id("role-admin") },    # a login that doesn't exist
    { user_id: id(:tom), role_id: id("role-gone") }         # a role that doesn't exist
  ]
end
