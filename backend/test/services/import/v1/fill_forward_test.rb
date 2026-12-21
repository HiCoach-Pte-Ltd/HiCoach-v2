require "test_helper"
require "support/v1_database"

# After the made-up v1 is imported: what booking its weekly lessons 4 weeks ahead does to v2.
class Import::V1::FillForwardTest < ActiveSupport::TestCase
  include V1Database::Connected
  include ActiveJob::TestHelper
  include ActionMailer::TestHelper

  # Monday 1 Mar 2027, noon in Singapore. Priya's weekly lesson with Daniel is on Saturdays at 9am, and
  # v1 had booked it up to 13 Mar.
  NOW = Time.utc(2027, 3, 1, 4)

  # A method, not a setup block: the made-up v1 is connected first (V1Database::Connected).
  def setup = travel_to(NOW) { Import::V1::Run.call(write: true) }

  def fill(write: true) = travel_to(NOW) { Import::V1::FillForward.call(write: write) }

  def series(name) = RecurringSeries.find(V1Import.find_by!(v1_table: "recurring_lessons", v1_id: V1Database.id("weekly-#{name}")).v2_id)

  def coming(series) = series.lessons.where(status: "confirmed").where("starts_at > ?", NOW).order(:starts_at)

  def give_credit(series, minutes)
    travel_to(NOW) do
      CreditBatch.create!(payer: series.payer, coach_profile: series.coach_profile, sport: series.sport, source: "package", minutes: minutes,
                          added_at: NOW, expires_on: Date.new(2028, 1, 1))
    end
  end

  test "each active weekly lesson is booked 4 weeks ahead, at its time and price" do
    result = fill

    priya = series(:daniel_priya)
    assert_equal [ t("2027-03-20 09:00"), t("2027-03-27 09:00") ], coming(priya).pluck(:starts_at)
    assert_equal [ [ "series", 8000, 12 ] ], coming(priya).pluck(:created_via, :rate_cents, :cancellation_window_hours).uniq
    assert_equal Date.new(2027, 3, 28), priya.reload.lessons_created_until
    assert_equal [ 2, 2 ], [ result.series, result.lessons ]
  end

  test "no week is booked twice, and a weekly lesson still waiting for its coach is left alone" do
    waiting = series(:chloe_waiting).lessons.count
    fill
    assert_no_difference("Lesson.count") { fill }

    days = Lesson.where(status: "confirmed").where.not(recurring_series_id: nil).map { [ _1.recurring_series_id, _1.starts_at.to_date ] }
    assert_equal days.uniq, days
    assert_equal waiting, series(:chloe_waiting).lessons.count
  end

  test "a student with credit has it reserved for the weeks made, the soonest first" do
    give_credit(series(:daniel_priya), 90)

    result = fill

    assert_equal [ 60, 30 ], coming(series(:daniel_priya)).pluck(:reserved_credit_minutes)
    assert_equal 90, result.credit_minutes
  end

  test "a week on a coach's blocked date is skipped, and the notice of it is removed" do
    priya = series(:daniel_priya)
    travel_to(NOW) { CoachHoliday.create!(coach_profile: priya.coach_profile, starts_on: Date.new(2027, 3, 27), ends_on: Date.new(2027, 3, 27), set_at: NOW) }

    result = nil
    assert_no_difference("Notification.count") { result = fill }

    assert_equal [ t("2027-03-20 09:00") ], coming(priya).pluck(:starts_at)
    assert_equal({ "holiday" => 1 }, result.weeks_skipped)
    assert_equal 1, result.notices_removed
  end

  test "nothing is queued, emailed or pushed, and no money moves" do
    priya = series(:daniel_priya)
    travel_to(NOW) { CoachHoliday.create!(coach_profile: priya.coach_profile, starts_on: Date.new(2027, 3, 27), ends_on: Date.new(2027, 3, 27), set_at: NOW) }

    assert_no_difference([ "PushMessage.count", "CardPayment.count", "UnpaidCharge.count", "CoachEarning.count" ]) do
      assert_no_enqueued_jobs { assert_no_emails { fill } }
    end
  end

  test "a dry run counts the same and writes nothing" do
    give_credit(series(:daniel_priya), 90)

    result = nil
    assert_no_difference([ "Lesson.count", "CreditUse.count", "LessonEvent.count" ]) { result = fill(write: false) }

    assert_equal [ false, 2, 90 ], [ result.wrote, result.lessons, result.credit_minutes ]
    assert_match "dry run. Nothing was written", result.to_s
  end

  test "it refuses a v2 that holds no import" do
    V1Import.delete_all

    assert_raises(Import::V1::FillForward::NothingImported) { fill }
  end

  test "while muted a job is dropped, and a web request stops the run" do
    Import::V1::Quiet.muted do
      assert_no_enqueued_jobs { ExtendSeriesJob.perform_later }
      assert_raises(Import::V1::Quiet::Reached) { Net::HTTP.get(URI("https://example.com/")) }
    end
  end
end
