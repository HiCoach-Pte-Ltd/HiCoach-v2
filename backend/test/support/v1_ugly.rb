require "support/v1_database"

# A made-up v1 full of untidy rows: 1,000 accounts and everything they hold, with whatever v1's tables let in (empty and
# shared phone numbers, emails with capitals and spaces, names in any writing, times before 2020 and after 2030, amounts
# below zero, rows whose other half is gone). Nobody in it is real. The same seed always gives the same rows.
#
# It has a Postgres schema of its own, "v1_ugly", beside the small one of V1Database.
class V1Ugly
  # A Monday noon in Singapore, months from any date the other tests use.
  NOW = Time.utc(2027, 3, 1, 4)
  SCHEMA = "v1_ugly".freeze

  FIRST = [ "Wei Ling", "陈", "美玲", "José", "Siti", "O'Brien", "Ann-Marie", "🎾", "Max 🎾🏆", "", nil, "   ", "x" * 200, "்தமிழ்", "Zoë\u200d", "a\nb", "<b>Bo</b>", "محمد" ].freeze
  LAST = [ "Tan", "伟", "", nil, "  Lim ", "de la Cruz", "👨‍👩‍👧", "NULL" ].freeze
  PHONES = [ nil, "", " ", "91234567", "9123 4567", "6591234567", "+6591234567", "0", "+", "abc", "1234", "+65 1234", "07700 900123", "９１２３４５６７", "9" * 40, "+++65 9123 4567" ].freeze
  CODES = [ nil, "", "65", "+65", "44", "+44", "SG", "0065" ].freeze
  # Moments people booked, or could have, from the ordinary to the far.
  FAR = [ Time.utc(1970, 1, 1), Time.utc(2011, 5, 6, 7), Time.utc(2019, 12, 31, 16), Time.utc(2031, 1, 1), Time.utc(2099, 12, 31, 23, 59) ].freeze

  attr_reader :rows

  def initialize(seed: 1, accounts: 1000)
    @random = Random.new(seed)
    @accounts = accounts
    @rows = Hash.new { |all, table| all[table] = [] }
    people
    coaches
    students
    bookings
    credit
    weekly
    chats
    about_coaches
  end

  def self.config = V1Database.base.merge(schema_search_path: SCHEMA)

  def build!
    plain = PG.connect(V1Database.base.slice(:host, :port, :password).merge(dbname: V1Database.base[:database], user: V1Database.base[:username]).compact)
    plain.exec("SET client_min_messages TO warning; DROP SCHEMA IF EXISTS #{SCHEMA} CASCADE; CREATE SCHEMA #{SCHEMA}; SET search_path TO #{SCHEMA}; BEGIN")
    plain.exec(File.read(File.join(__dir__, "v1/schema.sql")))
    rows.each do |table, list|
      list.each do |row|
        values = row.values.map { _1.is_a?(Time) ? _1.utc.strftime("%Y-%m-%d %H:%M:%S.%6N") : _1&.to_s }
        plain.exec_params("INSERT INTO #{table} (#{row.keys.join(', ')}) VALUES (#{(1..row.size).map { "$#{_1}" }.join(', ')})", values)
      end
    end
    plain.exec("COMMIT")
    self
  ensure
    plain&.close
  end

  private

  def pick(list) = list[@random.rand(list.size)]
  # The first of the list 9 times in 10, else any of it: enough ordinary rows for every step to have work.
  def mostly(list) = chance(90) ? list.first : pick(list)
  def chance(percent) = @random.rand(100) < percent
  def id = Digest::UUID.uuid_v5(Digest::UUID::OID_NAMESPACE, "ugly-#{@ids = @ids.to_i + 1}")
  # Mostly within a year of now, seldom far away.
  def time(from: -365, to: 60) = chance(4) ? pick(FAR) : NOW + @random.rand((from * 48)..(to * 48)) * 30.minutes
  def past = time(to: -1)
  def add(table, **row) = row.reverse_merge(id: id, created_at: (made = past), updated_at: made).tap { @rows[table] << _1 }
  # Somebody, or seldom nobody: a row that points at a row that is gone.
  def one_of(list) = chance(2) ? id : pick(list)[:id]

  def people
    roles = %w[admin coach student].to_h { |name| [ name, add("roles", name:)[:id] ] }
    taken = Set.new
    @accounts.times do |n|
      email = pick([ "person#{n}@example.com", "Person#{n}@Example.COM", " person#{n}@example.com ", "person#{n - 1}@EXAMPLE.com", "person#{n}+x@example.com",
                     "person#{n}", "", "p #{n}@example.com", "人#{n}@example.com", "person#{n}@example.com\n", "person#{n}@@example.com", "#{'long' * 70}#{n}@example.com" ].then { chance(70) ? _1.first(1) : _1 })
      email = "again#{n}@example.com" unless taken.add?(email)
      off = chance(5)
      add("users", email:, first_name: pick(FIRST), last_name: pick(LAST), encrypted_password: pick([ "$2a$12$#{'a' * 53}", "", "not a hash" ]),
          confirmed_at: (past unless chance(3)), deleted_at: (past if chance(4)), deactivate_at: (time if off && chance(50)), active: !off,
          google_uid: pick([ nil, "", "g#{n}", "g1" ]), apple_uid: pick([ nil, "a#{n}" ]))
    end
    @users = @rows["users"]
    @users.each do |user|
      @random.rand(0..2).times { @rows["users_roles"] << { user_id: user[:id], role_id: roles[pick(%w[student student coach admin])] } }
    end
  end

  def coaches
    150.times do |n|
      user = chance(3) && n.positive? ? @rows["coaches"].last[:user_id] : one_of(@users)
      add("coaches", user_id: user, bio: pick([ nil, "", " ", "Coach.", "我教网球 🎾", "b" * 20_000 ]), hourly_rate: mostly([ 80, nil, 0, -5, 0.01, 1, 65.5, 5000 ]),
          verified: chance(50), hidden_from_search: chance(10), deleted_at: (past if chance(5)), phone_number: pick(PHONES))
    end
    @coaches = @rows["coaches"]
    @coaches.each do |coach|
      next if chance(5)

      (chance(4) ? 2 : 1).times { hours(add("schedules", coach_id: coach[:id], buffer_time_minutes: pick([ nil, 0, 7, 15, 30, -10, 900 ]), same_time_everyday: chance(20))[:id]) }
    end
  end

  def hours(schedule)
    piece = -> { { start_time: (from = NOW + @random.rand(48) * 30.minutes + pick([ 0, 0, 0, 7 ]).minutes), end_time: from + pick([ 60, 60, 60, 90, 0, -60, 1440, 3000 ]).minutes } }
    @random.rand(0..8).times { add("weekly_availabilities", schedule_id: schedule, weekday: pick(%w[monday Tuesday WEDNESDAY friday sunday Mon] + [ "" ]), **piece.call) }
    @random.rand(0..2).times { add("daily_availabilities", schedule_id: schedule, **piece.call) }
    @random.rand(0..3).times do
      date = add("specific_date_availabilities", schedule_id: schedule, date: (time.to_date unless chance(5)), unavailable: pick([ true, true, false, nil ]),
                 time_zone: pick([ nil, "", "UTC", "Asia/Singapore", "+08:00", "Mars" ]))
      @random.rand(0..2).times { add("specific_date_availability_slots", specific_date_availability_id: date[:id], **piece.call) }
    end
  end

  def students
    850.times do
      user = chance(3) && @rows["students"].any? ? @rows["students"].last[:user_id] : one_of(@users)
      add("students", user_id: user, dob: pick([ nil, "2015-02-29".then { "2016-02-29" }, "1899-01-01", "1990-05-05", "2099-01-01" ]), phone_code: pick(CODES), phone_number: pick(PHONES),
          deleted_at: (past if chance(4)))
    end
    @students = @rows["students"]
  end

  def bookings
    reasons = [ [ "Rain", true, "due_to_weather" ], [ "Card", false, "failed_card" ], [ "Other", nil, nil ] ].map { |name, rain, type| add("cancellation_reasons", name:, due_to_weather: rain, reason_type: type)[:id] }
    3000.times { booking(reasons) }
    100.times { |n| add("demerits", reason: pick(%w[late_cancellation no_show] + [ "" ]), points: pick([ 0, 1, -1, 50 ]), owner_type: pick(%w[Coach Coach Student]), owner_id: one_of(@coaches), created_at: NOW - (n % 40).days,
                                    resourceable_type: "Booking", resourceable_id: one_of(@rows["bookings"])) }
    add("platform_settings", key: "late_policy", value: pick([ "24", "", "soon" ]))
  end

  def booking(reasons, **more)
    coach, student = one_of(@coaches), one_of(@students)
    status = pick(%w[completed completed upcoming upcoming waiting_for_confirmation cancelled booked refunded cancellation_pending])
    start = more[:start_at] || (time unless chance(1))
    user = pick([ nil, id, @coaches.find { _1[:id] == coach }&.dig(:user_id), @students.find { _1[:id] == student }&.dig(:user_id) ])
    row = add("bookings", coach_id: coach, student_id: student, status:, sub_total: pick([ 0, 80, 80, 80, 0.01, -80, 133.33, 100_000 ]), start_at: start, payment_type: pick([ "card", "card", "credit", "" ]),
              weekly_repeat: chance(20), cancelled_at: (pick([ nil, past, start ]) if status == "cancelled"), cancelled_user_id: (user if status == "cancelled"),
              cancellation_reason_id: (pick([ nil, id, *reasons ]) if status == "cancelled"), refund_amount: pick([ nil, "", "No Credits", "$80.00", "1 hour", "1 hour and 30 minutes", "0" ]),
              is_refund: pick([ nil, false, false, true ]), wait_refund: chance(1), deleted_at: (past if chance(2)), **more)
    # Lengths of nothing, below nothing (a lesson that ends before it starts) and of a whole day.
    (chance(90) ? 1 : @random.rand(0..3)).times { add("booking_items", booking_id: row[:id], bookable_type: mostly(%w[LessonSession HotSlot]), bookable_id: id, price: 80, duration_minutes: mostly([ 60, 30, 45, 7, 0, -60, 1440 ])) }
    add("locations", locationable_type: "Booking", locationable_id: row[:id], address: pick([ nil, "", " ", "Court 1", "场地 🎾", "c" * 5000 ]), display_name: pick([ nil, "Court" ])) if chance(50)
    add("payment_transactions", amount: pick([ 8000, 0, -1 ]), currency: "sgd", status: pick(%w[succeeded failed]), transaction_type: pick(%w[captured authorized]), user_id: id, coach_id: coach, payable_type: "Booking", payable_id: row[:id]) if chance(40)
    row
  end

  def credit
    600.times do
      add("wallets", coach_id: one_of(@coaches), student_id: one_of(@students), available_credits: pick([ nil, 0, -2, 0.25, 0.1, 1, 1.5, 3, 10, 9999, 0.001 ]), total_credits: pick([ 0, 10 ]), expired_at: (time(from: -30, to: 700) unless chance(5)))
      # Credit lessons to come of the same two, most of them booked for the next 4 weeks.
      wallet = @rows["wallets"].last
      booking([], start_at: NOW + @random.rand(2..1300) * 30.minutes, coach_id: wallet[:coach_id], student_id: wallet[:student_id], payment_type: "credit", status: "upcoming", sub_total: pick([ 0, 80 ])) if chance(50)
    end
    100.times do
      add("lesson_packages", coach_id: one_of(@coaches), name: pick([ nil, "", "十小时" ]), credits: mostly([ 10, nil, 0, -1, 1, 5, 20, 101 ]), discount_rate: mostly([ 10, nil, 0, 12.5, -5, 100, 150 ]),
          status: pick([ nil, "active", "inactive" ]), deleted_at: (past if chance(10)))
    end
  end

  def weekly
    300.times do
      next_time = mostly([ NOW + @random.rand(48..600) * 30.minutes, nil, time ])
      series = add("recurring_lessons", coach_id: one_of(@coaches), student_id: one_of(@students), status: mostly([ "processing", "cancelled", nil ]), interval: mostly([ "weekly", "monthly", nil ]),
                   start_time: pick([ nil, past ]), next_time:, recurrence_times: mostly([ '[{"start_time":"02:00","end_time":"03:00"}]', "[]", "null", "{}", '[{"start_time":"02:00","end_time":"03:00"},{"start_time":"03:00","end_time":"04:00"}]',
                                                                                              '[{"start_time":"23:00","end_time":"01:00"}]', '[{"start_time":"99:99","end_time":"100:00"}]', '["x"]', '[{"start_time":"02:07","end_time":"02:08"}]' ]))
      @random.rand(0..4).times do |n|
        made = booking([], start_at: (next_time || NOW) + (n - 2).weeks, coach_id: series[:coach_id], student_id: series[:student_id], weekly_repeat: true)
        add("recurring_lesson_items", recurring_lesson_id: series[:id], booking_id: chance(5) ? id : made[:id], created_at: made[:start_at] - 2.days)
      end
      add("locations", locationable_type: "Student", locationable_id: series[:student_id], address: pick([ nil, "", "Home", "h" * 3000 ]), is_default: pick([ nil, true, false ]))
    end
  end

  def chats
    400.times do
      coach, student = pick(@coaches)[:user_id], pick(@students)[:user_id]
      chat = add("conversations", creator_id: id)[:id]
      members = pick([ [ coach, student ], [ coach, student ], [ coach, student ], [ student, coach ], [], [ coach ], [ coach, coach ], [ coach, student, pick(@users)[:id] ], [ id, id ] ])
      members.each { add("participants", user_id: _1, conversation_id: chat, deleted: chance(10)) }
      @random.rand(0..5).times do
        message = add("messages", conversation_id: chance(1) ? id : chat, sender_id: members.any? && !chance(5) ? pick(members) : id, content: pick([ nil, "", "  ", "Hi", "好的 🎾", "word " * 900, "字" * 4500, "\n\nok\n" ]))
        add("message_reads", message_id: message[:id], user_id: pick([ *members, id ]), seen_at: (time if chance(80)))
      end
    end
  end

  def about_coaches
    300.times { add("reviews", author_id: pick([ nil, one_of(@users) ]), reviewable_type: "Coach", reviewable_id: pick([ nil, one_of(@coaches), one_of(@coaches) ]), rating: mostly([ 5, nil, -1, 0, 1, 5, 5, 11 ]), comment: pick([ nil, "", "好 🎾", "w" * 6000 ])) }
    300.times { add("favorites", user_id: pick([ nil, one_of(@users) ]), favoritable_type: "Coach", favoritable_id: one_of(@coaches)) }
    tags = [ nil, "", "Kids", "kids", "Beginners", "🎾", *CoachProfile::TAGS.keys.map(&:humanize) ].map { |name| add("categories", name:)[:id] }
    200.times { add("categorizations", category_id: pick([ nil, id, *tags ]), categorizable_type: "Coach", categorizable_id: one_of(@coaches)) }
    @users.first(400).each { |user| add("payment_methods", user_id: user[:id], active: pick([ true, true, false, nil ]), is_default: pick([ true, true, false, nil ]), expiry_month: pick([ nil, 0, 5, 13 ]), expiry_year: pick([ nil, 27, 2026, 2030 ])) }
  end
end
