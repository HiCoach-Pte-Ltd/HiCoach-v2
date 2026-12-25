require "test_helper"
require "support/v1_database"

# The go or no-go numbers, on the made-up v1 after its import and fill forward.
class Import::V1::ChecksTest < ActiveSupport::TestCase
  include V1Database::Connected

  # Monday 1 Mar 2027, noon in Singapore.
  NOW = Time.utc(2027, 3, 1, 4)

  # A method, not a setup block: the made-up v1 is connected first (V1Database::Connected).
  def setup
    travel_to(NOW) do
      Import::V1::Run.call(write: true)
      Import::V1::FillForward.call(write: true)
    end
  end

  def check = travel_to(NOW) { Import::V1::Checks.call }

  def moved_lesson(name) = Lesson.find(V1Import.find_by!(v1_table: "bookings", v1_id: V1Database.id("booking-#{name}")).v2_id)

  def line(result, start) = result.lines.find { _1.include?(start) }

  def series(name) = RecurringSeries.find(V1Import.find_by!(v1_table: "recurring_lessons", v1_id: V1Database.id("weekly-#{name}")).v2_id)

  test "after the import and the fill forward every number passes but the refund v1 still owes" do
    result = check

    failed = result.lines.grep(/\ANO/)
    assert_equal 1, failed.size, result.to_s
    assert_match "bookings v1 still owes a refund on: 1", failed.first
    assert_equal 1, result.failed
    assert_not result.go?
    assert_match(/\Aok  v1's bookings for the next 4 weeks: \d+ in v1, \d+ the same in v2, \d+ left out with a reason, 0 different in v2, 0 not accounted for/,
                 line(result, "v1's bookings"))
    assert_match "0 with neither", line(result, "weeks of moved weekly lessons")
    assert_match "NO-GO: 1 check failed.", result.to_s
  end

  # What it prints after the made-up v1 was changed, inside this test's own transaction.
  def check_after(*changes)
    own = ActiveRecord::Base.connection
    in_v1 = lambda do |sql|
      own.transaction(requires_new: true) do
        own.execute("SET LOCAL search_path TO v1")
        found = own.select_all(sql).to_a
        own.execute("SET LOCAL search_path TO public")
        found
      end
    end
    changes.each { own.execute(_1) }
    Import::V1::Source.stub(:rows, in_v1) { check }
  end

  def noted(result) = result.lines.drop_while { !_1.start_with?("The four numbers") }.first(5).drop(1).map(&:strip)

  test "it gives the four numbers to compare with the old app, which a copy taken too early or with rows missing doesn't match" do
    before = noted(check)
    assert_equal [ "people: 19, or 20 with the deleted ones", "bookings: 53, or 54 with the deleted ones" ], before.last(2).map { _1.split(". ").first }
    assert_equal noted(check_after), before, "read the other way, the same"

    # The old app went on for an hour after the copy: one booking, one message and one person more.
    id = SecureRandom.uuid
    later = noted(check_after(
      "INSERT INTO v1.bookings (id, student_id, coach_id, status, sub_total, short_id, created_at, updated_at) VALUES ('#{id}', '#{id}', '#{id}', 'upcoming', 80, 'HC1234', '2027-03-25 03:42', '2027-03-25 03:42')",
      "INSERT INTO v1.messages SELECT '#{id}', conversation_id, sender_id, 'See you', '2027-03-25 03:50', '2027-03-25 03:50' FROM v1.messages LIMIT 1",
      "INSERT INTO v1.users (id, email, created_at, updated_at) VALUES ('#{id}', 'new@oldapp.example', now(), now())"
    ))
    assert_equal [ "newest booking made: #{Copy.day_time(Time.utc(2027, 3, 25, 3, 42).in_time_zone)} 2027 (HC1234)", "newest message: #{Copy.day_time(Time.utc(2027, 3, 25, 3, 50).in_time_zone)} 2027",
                   "people: 20, or 21 with the deleted ones", "bookings: 54, or 55 with the deleted ones" ], later.map { _1.split(". ").first }
    before.zip(later).each { |one, other| assert_not_equal one, other }

    # An old booking that got lost on the way: the newest is the same, and the count isn't.
    lost = noted(check_after("DELETE FROM v1.bookings WHERE id = '#{V1Database.id('booking-lisa_single')}'"))
    assert_equal later.first(3), lost.first(3)
    assert_not_equal later.last, lost.last
  end

  test "it fails when the copy has a person or a past lesson the import never saw" do
    accounted = "0 not accounted for"
    result = check
    assert_match(/\Aok  v1's people: 20 in v1, 10 in v2, 10 left out with a reason, #{accounted}/, line(result, "v1's people"))
    assert_match(/\Aok  v1's lessons, past ones too: \d+ in v1, \d+ in v2, \d+ left out with a reason, #{accounted}/, line(result, "v1's lessons"))

    id = SecureRandom.uuid
    result = check_after(
      "INSERT INTO v1.bookings (id, student_id, coach_id, status, sub_total, start_at, created_at, updated_at) VALUES ('#{id}', '#{id}', '#{id}', 'completed', 80, '2027-02-28', now(), now())",
      "INSERT INTO v1.users (id, email, created_at, updated_at) VALUES ('#{id}', 'new@oldapp.example', now(), now())"
    )
    assert_match(/\ANO  v1's people: 21 in v1, .* 1 not accounted for/, line(result, "v1's people"))
    assert_match(/\ANO  v1's lessons, .* 1 not accounted for/, line(result, "v1's lessons"))
    assert_equal 3, result.failed, "with the refund v1 still owes"
  end

  test "it says how many lessons are cancelled with nobody asked, and by when the jobs must run" do
    words = "lessons with no card that are cancelled with nobody asked"
    Lesson.where(status: "confirmed").update_all(status: "declined")
    assert_match "asked: 0 at the first run of the jobs, and 0 more in the day after the import if the jobs aren't running", line(check, words)

    # Starting 27 and 48 hours after the import, both kept whatever the free cancellation is; then 50 hours after it with a
    # free cancellation of 48 hours, and 49 hours after it with one of 72.
    ids = V1Import.where(v2_table: "lessons").where.not(booked_for: nil).where(v2_id: Lesson.where(paid_in_old_app: nil)).limit(4).pluck(:v2_id)
    assert_equal 4, ids.size
    CreditUse.where(lesson_id: ids).delete_all
    { 27 => 24, 48 => 72, 50 => 48, 49 => 72 }.zip(ids).each do |(hours, window), id|
      Lesson.where(id: id).update_all(status: "confirmed", starts_at: NOW + hours.hours, ends_at: NOW + (hours + 1).hours,
                                      reserved_credit_minutes: 0, cancellation_window_hours: window)
      V1Import.where(v2_id: id).update_all(booked_for: NOW + hours.hours)
    end
    assert_match(/asked: 1 at the first run of the jobs, and 1 more in the day after the import if the jobs aren't running well before Mon 1 Mar, 2:00 pm\z/,
                 line(check, words))
  end

  test "it names a coach with two lessons at once, and counts credit below zero and card lessons with no price" do
    # Lisa has two lessons with Daniel on Tuesday 2 March, both at about 10 am.
    daniel = moved(:daniel).coach_profile
    result = check
    assert_match "one coach: 1", line(result, "pairs of lessons to come")
    assert_includes result.lines, "    v2 coach ids: #{daniel.id}"
    assert_match "in v2: 0 balances, 0 minutes", line(result, "credit below zero")
    assert_match "unless a price is given: 0", line(result, "card lessons to come with no price")

    lesson = Lesson.find(V1Import.find_by!(v1_table: "bookings", v1_id: V1Database.id("booking-lisa_single")).v2_id)
    booking = V1Database.id("booking-lisa_single")
    read = Import::V1::Source.method(:rows)
    rows = lambda do |sql|
      case sql
      when Import::V1::Checks::BELOW_ZERO then [ { "n" => 1, "minutes" => 120 } ]
      when Import::V1::Checks::NO_PRICE then [ { "id" => booking } ]
      else read.call(sql)
      end
    end
    result = Import::V1::Source.stub(:rows, rows) { check }

    assert_match "in v2: 1 balance, 120 minutes", line(result, "credit below zero")
    assert_includes result.lines, "    v2 lesson ids: #{lesson.id} (S$80)"
  end

  test "it names the lessons under way at the move, with who pays" do
    line_of = -> { result = check; [ line(result, "lessons under way at the move"), result.lines[result.lines.index { _1.include?("lessons under way at the move") } + 1] ] }
    lesson = moved_lesson(:lisa_under_way)
    assert_equal [ "note  lessons under way at the move: 1", "    v2 lesson ids: #{lesson.id} (S$80, paid in the old app)" ], line_of.call

    lesson.update_columns(paid_in_old_app: nil, reserved_credit_minutes: 60)
    assert_equal "    v2 lesson ids: #{lesson.id} (S$80, credit pays)", line_of.call.last

    # Read after it ended, it is still named.
    assert_equal "note  lessons under way at the move: 1", line(travel_to(NOW + 2.hours) { Import::V1::Checks.call }, "lessons under way at the move")
  end

  test "a lesson under way at the move with no card is owed after it, as the check says" do
    lesson = moved_lesson(:lisa_under_way)
    PaymentCard.where(user_id: lesson.payer_id).delete_all
    lesson.update_columns(paid_in_old_app: nil)
    assert_includes check.lines, "    v2 lesson ids: #{lesson.id} (S$80, no card: the student owes it after the lesson)"

    with_payments { travel_to(lesson.ends_at + 1.minute) { CardChargesJob.perform_now } }
    assert_equal [ "completed", 8_000, lesson.payer_id ], [ lesson.reload.status, lesson.unpaid_charge.amount_cents, lesson.unpaid_charge.payer_id ]
    assert_empty CoachEarning.where(lesson: lesson)
  end

  test "it names the lessons whose payment can't be told while a coach can still give credit back for them" do
    lessons = %i[lisa_refund_waiting late_no_text late_other_text].map { moved_lesson(_1) }
    named = lambda do |at|
      lines = travel_to(at) { Import::V1::Checks.call }.lines
      lines[lines.index { _1.include?("payment in v1 can't be told") }, 2]
    end
    first, ids = named.(NOW - 5.days)
    assert_match(/told: 3, of them 3 that ended in the last 2 weeks or are to come\z/, first)
    assert_equal lessons.map { "#{_1.id} (S$80)" }.sort, ids.delete_prefix("    v2 lesson ids: ").split(", ")

    # Two weeks after the last of them nobody can give credit back any more, so none is named.
    first, following = named.(NOW + 14.days)
    assert_match(/told: 3, of them 0 that/, first)
    assert_match(/\Anote/, following)
  end

  # Q90. Lisa's card was refused in the old app for a finished lesson of S$80. Two more finished with no payment at all: one
  # of Lisa's of S$80 and one of Priya's of S$80.
  test "it counts the finished lessons the old app was never paid for, with the total by v1's prices, and where staff find the names" do
    lesson = moved_lesson(:finished_charge_failed)
    lessons = %i[finished_charge_failed daniel_lisa_first daniel_priya_first].map { moved_lesson(_1) }
    assert_equal lessons.map(&:id).sort, Lesson.not_paid_in_old_app.ids.sort, "not the ones paid, by credit, refunded or cancelled"
    found = lambda do |result|
      at = result.lines.index { _1.include?("weren't paid in v1") }
      result.lines[at, 3].take_while.with_index { |line, i| i.zero? || line.start_with?("    ") }
    end
    counts = -> { [ UnpaidCharge, CardPayment, Notification ].map(&:count) }
    before = counts.()
    assert_equal [ "note  finished lessons that weren't paid in v1: 3, S$240 in all (a payment failed: 1, no payment recorded: 2). HiCoach charges nothing for them",
                   "    who, which coach, when and how much: /admin/lessons?view=not_paid_in_old_app in the admin panel" ], found.(check)
    assert_equal before, counts.()

    # With no price in v1 nobody owes for it, though v2 shows the coach's own price.
    free = check_after("UPDATE v1.bookings SET sub_total = 0 WHERE id = '#{V1Database.id('booking-finished_charge_failed')}'")
    assert_equal [ "note  finished lessons that weren't paid in v1: 2, S$160 in all (a payment failed: 0, no payment recorded: 2). HiCoach charges nothing for them",
                   "    who, which coach, when and how much: /admin/lessons?view=not_paid_in_old_app in the admin panel",
                   "    v2 lesson ids on that list with no price in v1, so nothing to settle: #{lesson.id}" ], found.(free)
  end

  test "it names by v1's id what the old app never finished" do
    lines = check.lines
    at = lines.index { _1.include?("to settle, still_open_after_its_end") }
    assert at
    assert_includes lines[at + 1], "#{V1Database.id("booking-lisa_this_morning")} (S$80)"
    assert_equal lines[at][/\d+\z/].to_i, lines[at + 1].scan("(S$").size
  end

  test "it gives the reason of each booking left out, and the credit in v1 that didn't move" do
    result = check
    left_out = line(result, "v1's bookings")[/(\d+) left out with a reason/, 1].to_i
    reasons = line(result, "    left out: ").scan(/([a-z_\d]+) (\d+)/).to_h.transform_values(&:to_i)

    assert_operator left_out, :>, 0
    assert_equal left_out, reasons.values.sum
    assert_equal 1, reasons["weather_request_open"]
    credit = result.lines.grep(/credit in v1 that didn't move/)
    assert_includes credit, "note  credit in v1 that didn't move, no_expiry_date: 1 balance, 120 minutes"
    assert_includes credit, "note  credit in v1 that didn't move, expired_in_v1: 1 balance, 180 minutes"
    assert_not_includes credit.join, "no_credit_left"
  end

  # Priya's credit lesson to come stays behind. Then the old app has also taken Lisa's card for the lesson she asked to cancel.
  test "it counts what v1 had taken for lessons that didn't move, credit and card" do
    taken = ->(result) { result.lines.grep(/taken in v1 for lessons/) }
    priya = "note  taken in v1 for lessons that didn't move, credit_lesson_with_no_usable_wallet: 60 minutes of credit for 1"
    assert_equal [ priya ], taken.(check)

    own = ActiveRecord::Base.connection
    %i[lisa_pending_cancel lisa_single].each do |name|
      own.execute(<<~SQL)
        INSERT INTO v1.payment_transactions (id, amount, currency, status, transaction_type, user_id, coach_id, payable_type, payable_id, created_at, updated_at)
        VALUES ('#{SecureRandom.uuid}', 8000, 'sgd', 'succeeded', 'captured', '#{V1Database.id(:lisa)}', '#{V1Database.id("coach-daniel")}',
                'Booking', '#{V1Database.id("booking-#{name}")}', now(), now())
      SQL
    end
    read = Import::V1::Source.method(:rows)
    # Read inside this test's own transaction, where the two charges are.
    rows = lambda do |sql|
      sql == Import::V1::CreditLeft::TAKEN ? own.select_all(sql.gsub(/(FROM|JOIN) (?=booking|payment)/, '\1 v1.')).to_a : read.call(sql)
    end
    result = Import::V1::Source.stub(:rows, rows) { check }
    assert_equal [ "note  taken in v1 for lessons that didn't move, cancellation_pending_in_v1: S$80 by card for 1", priya ], taken.(result),
                 "not Lisa's single lesson, which moved"
  end

  test "it names the logins whose WhatsApp number looks like a Singapore mobile behind another country's code, and changes none" do
    words = "note  WhatsApp numbers that look like"
    assert_match(/code: 0\z/, line(check, words))

    moved(:lisa).update_columns(whatsapp_number: "+4491234567")
    moved(:daniel).update_columns(whatsapp_number: "+447911123456")
    result = check
    assert_match(/code: 1\z/, line(result, words))
    assert_includes result.lines, "    v2 login ids: #{moved(:lisa).id}"
    assert_equal 1, result.failed
    assert_equal "+4491234567", moved(:lisa).reload.whatsapp_number
  end

  test "it lists each date to come on which a coach had other hours in v1, by v2 coach id" do
    coach = moved(:daniel).coach_profile.id
    listed = ->(result) { result.lines.drop_while { !_1.start_with?("note  dates to come") }.take_while { _1.start_with?("note  dates to come", "    v2 coach ") } }

    # Not the dates whose hours moved (1 Feb, 8 and 15 Mar), or Nora, who isn't moved.
    result = check
    assert_equal [
      "note  dates to come on which a coach had other hours in v1 than v2 offers: 3",
      "    v2 coach #{coach}, Tue 9 Mar 2027: no hours in v1, 6:00 to 7:00 pm in v2. v1 does not say whether the day was blocked",
      "    v2 coach #{coach}, Wed 17 Mar 2027: 11:00 pm to 1:00 am in v1, no hours in v2",
      "    v2 coach #{coach}, a date v1 does not give: no hours in v1"
    ], listed.(result)
    assert_equal 1, result.failed, "the list fails nothing"

    # The day itself still counts, and is gone the day after. A holiday the coach has set by then takes the hours away.
    CoachHoliday.create!(coach_profile_id: coach, starts_on: "2027-03-09", ends_on: "2027-03-09", set_at: NOW)
    # A date that moved is listed once v2 no longer offers its hours.
    SingleDateHours.where(on: "2027-03-08").delete_all
    assert_equal "    v2 coach #{coach}, Mon 8 Mar 2027: 9:00 to 11:00 am in v1, 7:00 to 9:00 am in v2",
                 listed.(travel_to(t("2027-03-08 23:30")) { Import::V1::Checks.call })[1]
    assert_match "Wed 17 Mar 2027", listed.(travel_to(t("2027-03-09 00:30")) { Import::V1::Checks.call })[1]
  end

  test "it writes nothing and names nobody" do
    before = [ Lesson.count, V1Import.count, SeriesWeek.count, Notification.count ]
    text = check.to_s

    assert_equal before, [ Lesson.count, V1Import.count, SeriesWeek.count, Notification.count ]
    User.pluck(:name, :email).flatten.compact.each { assert_not_includes text, _1 }
  end

  test "a moved booking that v2 no longer has at v1's time fails, with its coach's id" do
    lesson = Lesson.where(id: V1Import.where(v1_table: "bookings", v2_table: "lessons").select(:v2_id), status: "confirmed")
                   .where("starts_at > ?", NOW).order(:starts_at).first
    lesson.update_columns(starts_at: lesson.starts_at + 1.hour, ends_at: lesson.ends_at + 1.hour)

    result = check

    assert_match(/\ANO  v1's bookings.* 1 different in v2/, line(result, "v1's bookings"))
    assert_includes result.lines.join("\n"), "v2 coach ids: #{lesson.coach_profile_id}"
  end

  test "a week the fill forward did not book fails" do
    priya = series(:daniel_priya)
    priya.lessons.where(starts_at: t("2027-03-27 09:00")).update_all(recurring_series_id: nil, series_usual_starts_at: nil)

    assert_match(/\ANO  weeks of moved weekly lessons.* 1 with neither/, line(check, "weeks of moved weekly lessons"))
  end

  test "two lessons of a weekly lesson on one date, and a week v2 does not recognise, both fail" do
    priya = series(:daniel_priya)
    week = priya.lessons.find_by!(starts_at: t("2027-03-27 09:00"))
    week.update_columns(starts_at: t("2027-03-20 15:00"), ends_at: t("2027-03-20 16:00"), series_usual_starts_at: t("2027-03-25 09:00"))

    result = check

    assert_match(/\ANO  moved weekly lessons with two lessons on one date: 1/, line(result, "two lessons on one date"))
    assert_match(/\ANO  .*not a week v2 recognises: 1/, line(result, "not a week v2 recognises"))
  end

  test "moved credit with more taken than it holds fails" do
    used = CreditUse.where.not(status: "returned").joins(:credit_batch).where(credit_batches: { source: "moved" }).first!
    used.credit_batch.update_columns(minutes: used.minutes - 1)

    assert_match(/\ANO  moved credit.* 1 with more taken than they hold/, line(check, "moved credit"))
  end

  test "every experience text and bullet point is counted, and a text no longer in its coach's bio fails" do
    texts = "coaches' experience texts"
    assert_match(/\Aok  .*: 8 in v1, 6 in the coach's bio in v2, 2 left out with a reason, 0 moved but not in the bio, 0 not accounted for/, line(check, texts))
    assert_match(/\Aok  .*: 2 in v1, 0 in .* 2 left out with a reason/, line(check, "packages' bullet points"))

    moved(:daniel).coach_profile.update_columns(bio: "Tennis coach in Bishan.")
    assert_match(/\ANO  .* 3 moved but not in the bio/, line(check, texts))
  end

  test "an experience text the import didn't record fails" do
    V1Import.find_by!(v1_table: "experiences", v1_id: V1Database.id("experience-maya_empty")).delete

    assert_match(/\ANO  .* 1 not accounted for/, line(check, "coaches' experience texts"))
  end

  test "moved credit of somebody who never was in v1, such as the store reviewers' student, isn't counted" do
    before = line(check, "moved credit")
    reviewer = User.create!(name: "Sam", email: "student@app-review.example", password: "old-password-1", roles: %w[student])
    CreditBatch.create!(payer: reviewer, coach_profile: coach_profiles(:daniel), sport: sports(:tennis),
                        source: "moved", minutes: 480, expires_on: 1.year.from_now.to_date, added_at: Time.current)

    assert_equal before, line(check, "moved credit")
  end

  test "with nothing imported there is nothing to check" do
    V1Import.delete_all

    assert_raises(Import::V1::Checks::NothingImported) { check }
  end
end
