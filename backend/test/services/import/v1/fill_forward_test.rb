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

  # Lisa's credit with Daniel, 5 h 50 min, and her lessons with him, every one booked on her card in v1.
  def lisas = Lesson.where(payer: moved(:lisa), status: "confirmed", paid_in_old_app: nil).where("starts_at > ?", NOW).order(:starts_at)

  test "moved credit pays for moved lessons booked on a card, the soonest first, and the card pays the rest" do
    assert_equal [ 105, 60, 60, 120, 120, 120 ], lisas.map(&:duration_minutes)
    assert_equal 0, lisas.sum(&:reserved_credit_minutes)

    result = fill

    assert_equal [ 105, 60, 60, 120, 5, 0 ], lisas.first(6).map(&:reserved_credit_minutes)
    assert_equal [ 4, 1, 350 ], [ result.paid_by_credit, result.partly_by_credit, result.moved_credit_minutes ]
    assert_match "booked on a card that moved credit now pays for: 4, and part of 1 more", result.to_s
    assert_equal 0, CreditBatch.find_by!(source: "moved", payer: moved(:lisa), coach_profile: lisas.first.coach_profile).left_minutes
    paid, part = lisas.to_a.values_at(3, 4).map { Lessons::Payment.new(_1, now: NOW).card_cents }
    assert_equal 0, paid
    assert_equal lisas[4].fee.charge_cents(Lesson.price_cents_for(lisas[4].rate_cents, 115)), part
  end

  test "run again it moves no credit, and a dry run moves none" do
    result = fill(write: false)
    assert_equal [ 4, 350 ], [ result.paid_by_credit, result.moved_credit_minutes ]
    assert_equal 0, lisas.sum(&:reserved_credit_minutes)

    fill
    uses = CreditUse.order(:id).pluck(:id, :minutes, :status)
    again = fill
    assert_equal [ 0, 0, 0 ], [ again.paid_by_credit, again.partly_by_credit, again.moved_credit_minutes ]
    assert_equal uses, CreditUse.order(:id).pluck(:id, :minutes, :status)
  end

  test "credit with another coach or for another sport pays for none of them" do
    batch = CreditBatch.find_by!(source: "moved", payer: moved(:lisa), coach_profile: lisas.first.coach_profile)
    [ { coach_profile_id: coach_profiles(:mei).id }, { sport_id: Sport.create!(name: "Squash").id } ].each do |other|
      was = batch.attributes.slice(*other.keys.map(&:to_s))
      batch.update_columns(other)
      assert_equal 0, fill(write: false).moved_credit_minutes, other.keys.first
      batch.update_columns(was)
    end
  end

  test "a parent's credit pays for either child's lesson, whichever is sooner" do
    # The credit is the login's, not the child's.
    sooner, later = lisas.to_a.values_at(0, 2)
    child = Learner.create!(name: "Ella")
    GuardianLink.create!(parent: moved(:lisa), learner: child)
    later.update_columns(learner_id: child.id)
    lisas.where.not(id: [ sooner.id, later.id ]).update_all(status: "declined")
    CreditBatch.where(source: "moved", payer: moved(:lisa)).update_all(minutes: 120)

    fill
    assert_equal [ 105, 15 ], [ sooner, later ].map { _1.reload.reserved_credit_minutes }
  end

  test "whoever credit pays for in full is asked for no card, and every count of who needs one agrees" do
    lisas.last(2).each { _1.update_columns(status: "declined") }
    before = Payments::CardGrace.without_card(NOW).map(&:payer_id).uniq
    assert_includes before, moved(:lisa).id

    fill
    need = travel_to(NOW) { Payments::CardGrace.without_card(NOW).map(&:payer_id).uniq }
    assert_equal before - [ moved(:lisa).id ], need & before
    said = "people in v2 with a lesson to come that needs a card, and no card: #{need.size}"
    assert_includes travel_to(NOW) { Import::V1::SavedCards.call }, said
    assert_includes travel_to(NOW) { Import::V1::Checks.call.to_s }, "note  people with a lesson to come that needs a card, and no card: #{need.size}, "

    never = travel_to(NOW) { Payments::CardGrace.never_asked(Payments::CardGrace.without_card(NOW)) }
    assert_includes travel_to(NOW) { Import::V1::Checks.call.to_s }, "#{never.size} of them are never asked for one"

    with_payments { [ 1.hour, 22.hours, 46.hours ].each { |later| travel_to(NOW + later) { CardHoldsJob.perform_now } } }
    asked = Notification.where(kind: "lesson_card_missing").distinct.pluck(:user_id)
    assert_empty asked - need
    assert_empty asked & never
    assert_not_includes asked, moved(:lisa).id
    assert_equal [ "confirmed" ], lisas.map(&:status).uniq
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

  test "a run that fails says nothing was written, and repeats no word of the database's own message" do
    lessons = Lesson.count
    broken = ->(*) { raise ActiveRecord::StatementInvalid, "Failing row contains (Lisa Moh, 91234567)" }
    error = Credits::TopUp.stub(:call, broken) { assert_raises(Import::V1::Run::Stopped) { fill(write: true) } }
    assert_match(/nothing was written: ActiveRecord::StatementInvalid/, error.message)
    assert_no_match(/Lisa|9123/, error.message)
    assert_equal lessons, Lesson.count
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
