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

  test "it says how many lessons are cancelled with nobody asked if the jobs start late, and by when they must run" do
    assert_match "note  lessons with no card yet, starting 24 to 48 hours after the import: ", line(check, "lessons with no card yet")

    Lesson.where(status: "confirmed").update_all(status: "declined")
    assert_match(/after the import: 0\z/, line(check, "lessons with no card yet"))

    id = V1Import.where(v2_table: "lessons").where.not(booked_for: nil).pick(:v2_id)
    lesson = Lesson.find(id)
    lesson.credit_uses.destroy_all
    lesson.update_columns(status: "confirmed", starts_at: NOW + 27.hours, ends_at: NOW + 28.hours, reserved_credit_minutes: 0)
    assert_match(/after the import: 1\. Start the jobs well before Mon 1 Mar, 3:00 pm, or the first is cancelled with nobody asked\z/,
                 line(check, "lessons with no card yet"))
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

  test "with nothing imported there is nothing to check" do
    V1Import.delete_all

    assert_raises(Import::V1::Checks::NothingImported) { check }
  end
end
