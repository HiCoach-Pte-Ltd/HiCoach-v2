require "test_helper"
require "support/v1_database"
require Rails.root.join("db/seeds/reviewer_sign_ins")

# What may be emptied before the import, and what stops it.
class Import::V1::EmptyingTest < ActiveSupport::TestCase
  include V1Database::Connected

  NOW = Time.utc(2027, 3, 1, 4)

  # The live server as the night finds it: the reviewers, two of the staff, and nothing else. The jobs' tables are in a
  # database of their own, which the tests don't have: they are made inside the test's transaction.
  def setup
    travel_to NOW
    ActiveRecord::Schema.verbose = false
    load Rails.root.join("db/queue_schema.rb")
    SolidQueue::Process.reset_column_information
    ApplicationRecord.connection.execute("TRUNCATE users, sports, fees CASCADE")
    ReviewerSignIns.reset!(coach_password: "courtside-1", student_password: "courtside-2")
    @staff = User.create!(name: "Sam", email: "sam@hicoach.app", roles: %w[student], password: "courtside-3")
    StaffMember.create!(email: @staff.email, user: @staff)
    StaffMember.create!(email: "never.signed.in@hicoach.app")
  end

  def refusal(**options) = assert_raises(Import::V1::Emptying::Refused) { Import::V1::Emptying.new(**options).check! }.message

  def join(name) = User.create!(name: name, email: "#{name.downcase}@example.com", roles: %w[student], password: "courtside-4")

  def card(user) = PaymentCard.create!(user: user, consent_id: "cst_1", last4: "4242", expiry_month: 1, expiry_year: 2030)

  test "the reviewers and the staff may go" do
    assert_nil Import::V1::Emptying.new.check!
  end

  test "somebody who joined by themselves stops it, and is counted, not named" do
    join("Nadia")

    assert_equal "People who joined v2 themselves: 1. They are not reviewers, staff or moved from v1. Tell Claude. Nothing was deleted.", refusal
  end

  test "somebody taken off the staff list counts as anyone else" do
    StaffMember.find_by!(user: @staff).update!(removed_at: NOW)

    assert_match "People who joined v2 themselves: 1.", refusal
  end

  test "the people an earlier try of the import brought may go, and one who joined after it may not" do
    # The import wants v2 without the reviewers; they are made again after it.
    ReviewerSignIns.clear!
    Import::V1::Run.call(write: true)
    ReviewerSignIns.reset!(coach_password: "courtside-1", student_password: "courtside-2")
    assert_operator User.count, :>, 5
    assert_nil Import::V1::Emptying.new.check!

    join("Nadia")
    assert_match "People who joined v2 themselves: 1.", refusal
  end

  test "real money or a card stops it unless exactly that many rows were expected" do
    card(User.find_by!(email: ReviewerSignIns::STUDENT))

    assert_equal "Rows of real money or cards: 1 (payment_cards: 1). Expected: 0. Tell Claude. Nothing was deleted.", refusal
    assert_match "Expected: 2.", refusal(money_rows: 2)
    assert_nil Import::V1::Emptying.new(money_rows: 1).check!

    PaymentCard.delete_all
    assert_match "Rows of real money or cards: 0. Expected: 1.", refusal(money_rows: 1)
  end

  test "the refusal names each payment that is held or taken at Airwallex, and none that was let go" do
    student = User.find_by!(email: ReviewerSignIns::STUDENT)
    coach = CoachProfile.first!
    lesson = Lesson.create!(coach_profile: coach, sport: Sport.first!, payer: student, learner: Learner.create!(user: student, name: "Sample"),
                            status: "confirmed", starts_at: NOW + 2.days, ends_at: NOW + 2.days + 1.hour, rate_cents: 8000,
                            cancellation_window_hours: 24, created_via: "student_booking")
    saved = card(student)
    { "int_held" => "held", "int_gone" => "released", "int_taken" => "charged" }.each do |intent, status|
      CardPayment.new(lesson: lesson, payer: student, payment_card: saved, amount_cents: 8000, intent_id: intent, status: status).save!(validate: false)
    end

    assert_match "Held or taken at Airwallex, to cancel or pay back there first: int_held, int_taken. Tell Claude. Nothing was deleted.", refusal
  end

  test "running jobs stop it, until 5 minutes after they were last heard from" do
    worker = SolidQueue::Process.create!(kind: "Worker", name: "worker-1", pid: 1, last_heartbeat_at: 4.minutes.ago)
    assert_match "The jobs are on", refusal

    worker.update!(last_heartbeat_at: 6.minutes.ago)
    assert_nil Import::V1::Emptying.new.check!
  end
end
