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
    ActiveRecord::Schema.verbose = false
    # Before the clock is set: loading refuses when a migration is dated a day or more after "now".
    load Rails.root.join("db/queue_schema.rb")
    travel_to NOW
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

  test "the pictures of IDs are deleted from their bucket first, and nothing is emptied while that can't be done" do
    store = MediaStore.current = MediaStore::Fake.new
    coach = CoachProfile.first
    %w[front back].each { |side| IdPicture.create!(coach_profile: coach, side: side, key: "ids/#{side}.jpg", content_type: "image/jpeg") }
    down = MediaStore::Fake.new
    down.define_singleton_method(:delete) { |_| raise MediaStore::Unavailable, "down" }
    MediaStore.current = down
    assert_match "couldn't be deleted (down)", assert_raises(Import::V1::Emptying::Refused) { Import::V1::Emptying.empty! }.message
    assert_equal 2, IdPicture.count

    MediaStore.current = store
    Import::V1::Emptying.delete_id_pictures!
    assert_equal %w[ids/back.jpg ids/front.jpg], store.deleted.sort
  ensure
    MediaStore.current = MediaStore::Fake.new
  end

  test "somebody who joined by themselves stops it, and is counted, not named" do
    nadia = join("Nadia")

    assert_equal <<~SAID.strip, refusal
      People who joined v2 themselves: 1. Expected: 0. They are not reviewers, staff or moved from v1.
      - admin.hicoach.app/students/#{nadia.id}
      Tell Claude.
      Nothing was deleted.
    SAID
  end

  test "exactly the number of people who joined that was given back may go, not one more who came since" do
    join("Nadia")
    assert_nil Import::V1::Emptying.new(people: 1).check!

    join("Omar")
    assert_match "People who joined v2 themselves: 2. Expected: 1.", refusal(people: 1)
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

    assert_equal "Rows of real money or cards: 1 (payment_cards: 1). Expected: 0.\nTell Claude.\nNothing was deleted.", refusal
    assert_match "Expected: 2.", refusal(money_rows: 2)
    assert_nil Import::V1::Emptying.new(money_rows: 1).check!

    PaymentCard.delete_all
    assert_match "Rows of real money or cards: 0. Expected: 1.", refusal(money_rows: 1)
  end

  # What the refusal says of the money at Airwallex, by its id there.
  def named(**options) = refusal(**options).scan(/^- (\S+): (.+)$/).to_h
  def student = User.find_by!(email: ReviewerSignIns::STUDENT)
  def page = "admin.hicoach.app/students/#{student.id}"

  def pay(intent, status, **more)
    @saved ||= card(student)
    @learner ||= Learner.create!(user: student, name: "Sample")
    @hours = @hours.to_i + 1
    lesson = Lesson.create!(coach_profile: CoachProfile.first!, sport: Sport.first!, payer: student, learner: @learner, status: "confirmed",
                            starts_at: NOW + 2.days + @hours.hours, ends_at: NOW + 2.days + (@hours + 1).hours, rate_cents: 8000,
                            cancellation_window_hours: 24, created_via: "student_booking")
    CardPayment.create!(lesson: lesson, payer: student, payment_card: @saved, amount_cents: 8000, intent_id: intent, status: status, **more)
  end

  def buy(intent, status, **more)
    PackagePurchase.new(coach_profile: CoachProfile.first!, sport: Sport.first!, payer: student, price_cents: 30_000, expiry_weeks: 26, hours: 4,
                        payout: "upfront", intent_id: intent, status: status, package: a_package, **more).tap { _1.save!(validate: false) }
  end

  def a_package
    @package ||= Package.new(coach_profile: CoachProfile.first!, sport: Sport.first!, hours: 4, price_cents: 30_000, payout: "upfront", status: "active")
                        .tap { _1.save!(validate: false) }
  end

  test "each payment still at Airwallex is named with its amount, where it stands and who paid; one let go isn't" do
    pay("int_held", "held")
    pay("int_gone", "released")
    pay("int_taken", "charged", charged_cents: 7000)
    pay("int_asked", "needs_action")
    pay("int_unsure", "held", charged_cents: 6000)

    assert_equal({ "int_held" => "S$80 held, not taken: cancel it. #{page}", "int_taken" => "S$70 taken. #{page}",
                   "int_asked" => "S$80 asked for, not heard to be taken: cancel it there if it wasn't. #{page}",
                   "int_unsure" => "S$60 asked for, not heard to be taken: cancel it there if it wasn't. #{page}" }, named)
  end

  test "a package whose form was opened and not finished is named with its price, and staff who paid by their id" do
    buy("int_form", "starting")
    buy("int_staff", "starting", payer: @staff)

    assert_equal({ "int_form" => "S$300 asked for, not heard to be taken: cancel it there if it wasn't. #{page}",
                   "int_staff" => "S$300 asked for, not heard to be taken: cancel it there if it wasn't. Staff, no page: #{@staff.id}" }, named)
  end

  test "no number lets money at Airwallex through, only its own id, and one that came in since still stops it" do
    pay("int_held", "held")
    assert_equal %w[int_held], named(money_rows: 2).keys
    assert_nil Import::V1::Emptying.new(money_rows: 2, settled: %w[int_held]).check!

    pay("int_new", "held")
    assert_equal %w[int_new], named(money_rows: 3, settled: %w[int_held]).keys
  end

  test "a package try that failed after its money was taken is named, and one that only failed isn't" do
    buy("int_failed", "failed")
    late = buy("int_late", "failed")
    CardRefund.create!(package_purchase: late, amount_cents: 30_000)

    assert_equal({ "int_late" => "S$300 taken, S$300 of it to go back: not with Airwallex yet. #{page}" }, named)
  end

  test "what went back or is with the bank is said, and nothing is named once nothing is left" do
    part = buy("int_part", "paid", charged_cents: 30_000)
    CardRefund.create!(package_purchase: part, amount_cents: 10_000, status: "done")
    whole = buy("int_whole", "paid", charged_cents: 30_000)
    CardRefund.create!(package_purchase: whole, amount_cents: 30_000, status: "done")
    { "int_lost" => %w[CHARGEBACK LOST], "int_open" => %w[RFI REQUIRES_RESPONSE] }.each do |intent, (stage, status)|
      CardDispute.create!(card_payment: pay(intent, "charged", charged_cents: 8000), airwallex_id: "dis_#{intent}", stage: stage, status: status,
                          amount_cents: 8000, opened_at: NOW)
    end

    assert_equal({ "int_part" => "S$300 taken, S$100 of it paid back. #{page}",
                   "int_open" => "S$80 taken, disputed for S$80: REQUIRES_RESPONSE. #{page}" }, named)
  end

  test "money taken early that became credit is named once, less what went back of it" do
    early = pay("int_early", "credited", charged_cents: 8000, taken_early_at: NOW)
    credit = buy("int_early", "paid", charged_cents: 8000, card_payment: early)
    CardRefund.create!(package_purchase: credit, amount_cents: 3000, status: "done")

    assert_equal({ "int_early" => "S$80 taken, S$30 of it paid back. #{page}" }, named)
  end

  test "a payout sent to a coach is named, and one that failed isn't" do
    coach = CoachProfile.first!
    withdrawal = Withdrawal.create!(coach_profile: coach, amount_cents: 5000, requested_at: NOW, paid_on: NOW.to_date, status: "sending")
    sent = { staff: @staff, amount_cents: 5000, recipient_id: "ben_1", bank: Payouts::Banks::ALL.first.code, last4: "4321" }
    withdrawal.payouts.create!(**sent, request_id: "ask_1", airwallex_id: "tra_1", status: "sent")
    withdrawal.payouts.create!(**sent, request_id: "ask_2", airwallex_id: "tra_2", status: "failed", failed_at: NOW)

    assert_equal({ "tra_1" => "payout of S$50 to a coach, sent. admin.hicoach.app/coaches/#{coach.id}" }, named(money_rows: 1))
    assert_nil Import::V1::Emptying.new(money_rows: 1, settled: %w[tra_1]).check!
  end

  test "emptying deletes every row and keeps the tables, their rules and the list of what was built" do
    connection = ApplicationRecord.connection
    card(join("Ella"))
    rules = -> { connection.select_value("SELECT count(*) FROM pg_constraint") }
    before = [ connection.tables.sort, rules.call, connection.select_value("SELECT count(*) FROM schema_migrations") ]

    Import::V1::Emptying.truncate(connection)

    left = (connection.tables - %w[schema_migrations ar_internal_metadata]).select { connection.select_value("SELECT EXISTS (SELECT FROM #{_1})") }
    assert_equal [], left
    assert_equal before, [ connection.tables.sort, rules.call, connection.select_value("SELECT count(*) FROM schema_migrations") ]
  end

  test "running jobs stop it, until 5 minutes after they were last heard from" do
    worker = SolidQueue::Process.create!(kind: "Worker", name: "worker-1", pid: 1, last_heartbeat_at: 4.minutes.ago)
    assert_match "The jobs are on", refusal

    worker.update!(last_heartbeat_at: 6.minutes.ago)
    assert_nil Import::V1::Emptying.new.check!
  end
end
