# The made-up students of the made-up v1, and who has met which coach (bookings, wallets and weekly lessons,
# with only the columns piece 4 reads filled in; later pieces fill in more). Nobody here is real.
module V1Database
  stamps = { created_at: Time.utc(2025, 6, 1), updated_at: Time.utc(2025, 6, 1) }
  student = ->(name, person, **more) { { id: id("student-#{name}"), user_id: id(person) }.merge(stamps).merge(more) }

  add "students", [
    student.call(:lisa, :lisa, phone_code: "+65", phone_number: "9123 4567"),
    # No country code: 8 digits are a Singapore number. Under 18, with a login of his own.
    student.call(:tom, :tom, phone_number: "81234567", dob: Date.new(2012, 4, 1)),
    # Two live rows for one login: one learner. The newer row's number is the one that fits.
    student.call(:chloe_one, :chloe, phone_number: "12"),
    student.call(:chloe_two, :chloe, phone_code: "65", phone_number: "9765-4321", created_at: Time.utc(2025, 7, 1)),
    # A coach who also learns; a number v2 can't use.
    student.call(:ben, :ben, phone_code: "+65", phone_number: "12"),
    # A login v2 already had, with its own learner and WhatsApp number.
    student.call(:priya, :in_v2_already, phone_code: "+65", phone_number: "88887777"),
    # Left out.
    student.call(:nora_deleted, :nora, deleted_at: Time.utc(2025, 8, 1)),
    student.call(:seeded, :seeded)
  ]

  booking = lambda do |name, coach_name, student_name, at, **more|
    { id: id("booking-#{name}"), coach_id: id("coach-#{coach_name}"), student_id: id("student-#{student_name}"), sub_total: 80,
      created_at: at, updated_at: at, start_at: at + 7.days }.merge(more)
  end
  add "bookings", [
    # 17:00 UTC on 1 Jul is 1am on 2 Jul in Singapore.
    booking.call(:daniel_lisa, :daniel, :lisa, Time.utc(2025, 7, 1, 17)),
    booking.call(:daniel_lisa_later, :daniel, :lisa, Time.utc(2025, 9, 1)),
    booking.call(:daniel_chloe, :daniel, :chloe_one, Time.utc(2025, 10, 1)),
    booking.call(:daniel_priya, :daniel, :priya, Time.utc(2025, 10, 2)),
    # A deleted booking makes no pair.
    booking.call(:daniel_ben_deleted, :daniel, :ben, Time.utc(2025, 8, 1), deleted_at: Time.utc(2025, 8, 2)),
    # A coach or a student who wasn't moved.
    booking.call(:nora_lisa, :nora_one, :lisa, Time.utc(2025, 8, 1)),
    booking.call(:daniel_seeded, :daniel, :seeded, Time.utc(2025, 8, 1))
  ]
  # Met through a wallet only.
  add "wallets", [ { id: id("wallet-maya_tom"), coach_id: id("coach-maya"), student_id: id("student-tom"),
                     created_at: Time.utc(2025, 8, 10, 2), updated_at: Time.utc(2025, 8, 10, 2) } ]
  # Met through a weekly lesson, on Chloe's second student row: the same learner as her booking with Daniel.
  add "recurring_lessons", [ { id: id("weekly-daniel_chloe"), coach_id: id("coach-daniel"), student_id: id("student-chloe_two"),
                               created_at: Time.utc(2025, 9, 5), updated_at: Time.utc(2025, 9, 5) } ]
end
