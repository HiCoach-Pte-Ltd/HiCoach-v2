# The made-up credit and packages of the made-up v1: wallets (credit a student holds with a coach) and the
# packages coaches sell. Nobody here is real. Loaded after students.rb, whose students and pairs these use.
module V1Database
  # v1 ends a wallet at the end of a UTC day: 23:59:59 UTC is 7:59am the next day in Singapore.
  ends = ->(year, month, day) { Time.utc(year, month, day, 23, 59, 59) }
  wallet = lambda do |name, coach_name, student_name, hours, expires, **more|
    { id: id("wallet-#{name}"), coach_id: id("coach-#{coach_name}"), student_id: id("student-#{student_name}"),
      available_credits: hours, total_credits: 10, expired_at: expires,
      created_at: Time.utc(2025, 12, 1), updated_at: Time.utc(2025, 12, 2) }.merge(more)
  end

  add "wallets", [
    # Two wallets for Lisa and Daniel: added together (5.5 hours and 0.33 hours, which is 19.8 minutes, so 20),
    # keeping the later expiry.
    wallet.call(:daniel_lisa, :daniel, :lisa, 5.5, ends.(2030, 3, 31)),
    wallet.call(:daniel_lisa_more, :daniel, :lisa, 0.33, ends.(2030, 6, 30), updated_at: Time.utc(2025, 12, 5)),
    # Chloe's two student rows are one payer: one batch.
    wallet.call(:daniel_chloe_one, :daniel, :chloe_one, 2, ends.(2030, 2, 1)),
    wallet.call(:daniel_chloe_two, :daniel, :chloe_two, 1, ends.(2030, 1, 1)),
    # Left out.
    wallet.call(:daniel_priya_expired, :daniel, :priya, 3, ends.(2025, 1, 1)),
    wallet.call(:daniel_priya_no_expiry, :daniel, :priya, 2, nil),
    wallet.call(:nora_lisa, :nora_one, :lisa, 4, ends.(2030, 1, 1)),
    wallet.call(:daniel_seeded, :daniel, :seeded, 4, ends.(2030, 1, 1))
  ]

  package = lambda do |name, coach_name, credits, discount, **more|
    { id: id("package-#{name}"), name: "Package #{name}", coach_id: id("coach-#{coach_name}"), credits: credits,
      discount_rate: discount, created_at: Time.utc(2025, 6, 1), updated_at: Time.utc(2025, 6, 2) }.merge(more)
  end
  add "lesson_packages", [
    # S$80 x 10 hours, 15% off: S$680.
    package.call(:daniel_ten, :daniel, 10, 15),
    # No discount, switched off in v1.
    package.call(:daniel_five, :daniel, 5, 0, status: "inactive"),
    # S$65.50 x 4 hours, 10% off is S$235.80, which v2 rounds up to S$236.
    package.call(:maya_four, :maya, 4, 10),
    # Left out.
    package.call(:daniel_one, :daniel, 1, 0),
    package.call(:daniel_half_percent, :daniel, 10, 12.5),
    package.call(:daniel_deleted, :daniel, 10, 10, deleted_at: Time.utc(2025, 9, 1)),
    package.call(:ben_no_rate, :ben, 5, 0),
    package.call(:nora, :nora_one, 10, 10)
  ]
end
