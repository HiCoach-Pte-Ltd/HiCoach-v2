require "test_helper"
require "support/v1_database"

class Import::V1::RunTest < ActiveSupport::TestCase
  include V1Database::Connected
  include ActiveJob::TestHelper

  Run = Import::V1::Run

  # Emails are kept for the whole test process: one left by an earlier test isn't the import's.
  setup { ActionMailer::Base.deliveries.clear }

  # What v2 holds that an import could have changed.
  def v2_state = [ User.order(:email).pluck(:email, :name, :updated_at), V1Import.count ]

  # A step that does one thing the import must never do, then reports nothing.
  def step(&misdeed) = Class.new { define_method(:call) { |_report| misdeed.call } }.new

  test "a dry run counts what a real run would write, and writes nothing" do
    before = v2_state

    dry = Run.call
    assert_equal before, v2_state
    assert_not dry.wrote?

    real = Run.call(write: true)
    assert real.wrote?
    assert_equal dry.tables, real.tables
    assert_equal real.tables["users"].written, User.count - before.first.size
  end

  test "a dry run writes nothing even when something around it has a transaction open" do
    before = v2_state

    ApplicationRecord.transaction { Run.call }

    assert_equal before, v2_state
  end

  test "every v1 row it looked at is written or left out for a reason, and the counts add up" do
    report = Run.call(write: true)

    users = report.tables["users"]
    assert_equal 20, users.in_v1
    assert_equal 20, V1Import.where(v1_table: "users").distinct.count(:v1_id)
    assert_equal 20, V1Import.where(v1_table: "users").count
    assert_equal users.written + users.joined.values.sum, V1Import.where(v2_table: "users").count
    assert_equal users.skipped, V1Import.where(v1_table: "users", v2_id: nil).group(:skip_reason).count
  end

  test "the database refuses a v1 row left out twice" do
    left_out = { v1_table: "users", v1_id: V1Database.id(:closed), skip_reason: "closed_in_v1", created_at: Time.current }

    assert_raises(ActiveRecord::RecordNotUnique) { V1Import.insert_all!([ left_out, left_out.merge(skip_reason: "test_account") ]) }
  end

  test "a run that records a v1 row as both written and left out stops, and nothing it wrote stays" do
    before = v2_state
    both = step do
      V1Import.insert_all!([ { v1_table: "users", v1_id: V1Database.id(:lisa), skip_reason: "test_account", created_at: Time.current } ])
    end

    error = assert_raises(Run::Stopped) { Run.call(write: true, steps: [ Import::V1::People.new, both ]) }
    assert_match "WrittenAndLeftOut", error.message
    assert_equal before, v2_state
  end

  test "a run that stops says in which step" do
    students = Import::V1::Students.new
    error = students.stub(:call, ->(_) { raise ActiveRecord::RangeError, "a person's row" }) do
      assert_raises(Run::Stopped) { Run.call(write: true, steps: [ Import::V1::People.new, students ]) }
    end

    assert_match "nothing was written: ActiveRecord::RangeError, in the step Students", error.message
    assert_no_match "a person's row", error.message
  end

  test "a second run is refused and changes nothing" do
    Run.call(write: true)
    after_first = v2_state

    assert_raises(Run::AlreadyImported) { Run.call(write: true) }
    assert_raises(Run::AlreadyImported) { Run.call }
    assert_equal after_first, v2_state
  end

  test "a run that reaches for a person or for money stops, and nothing it wrote stays" do
    before = v2_state
    people = Import::V1::People.new
    misdeeds = {
      "queues a job" => -> { ExtendSeriesJob.perform_later },
      "sends an email" => -> { ActionMailer::Base.mail(from: "no-reply@hicoach.app", to: "lisa.moh@example.sg", subject: "Hi", body: "Hi").deliver_now },
      "calls the payment company" => -> { Payments::Airwallex.new(client_id: "made-up", api_key: "made-up").balance_cents },
      "saves a record with its callbacks" => -> { users(:lisa).update!(name: "Changed") }
    }

    misdeeds.each do |what, misdeed|
      assert_raises(Import::V1::Quiet::Reached, what) { Run.call(write: true, steps: [ people, step(&misdeed) ]) }
      assert_equal before, v2_state, what
    end
    assert_no_enqueued_jobs
    assert_empty ActionMailer::Base.deliveries
  end

  test "the real steps finish with every lock on, so they do none of those things" do
    assert_nothing_raised { Run.call(write: true) }
    assert_no_enqueued_jobs
    assert_empty ActionMailer::Base.deliveries
  end

  test "a run the database refuses stops without quoting anyone's row" do
    before = v2_state
    twice = step { User.insert_all!([ { email: "lisa.moh@example.sg", name: "Lisa Moh" } ]) }

    error = assert_raises(Run::Stopped) { Run.call(write: true, steps: [ Import::V1::People.new, twice ]) }
    assert_match "index_users_on_open_email", error.message
    assert_no_match(/lisa|moh/i, error.message)
    assert_nil error.cause
    assert_equal before, v2_state
  end

  test "a step whose counts don't add up stops the run" do
    lossy = Class.new do
      def call(report) = report.add("users", in_v1: 15, written: 5, joined: { "joined_existing_login" => 1 }, skipped: { "closed_in_v1" => 8 })
    end.new

    assert_raises(Run::Stopped) { Run.call(write: true, steps: [ lossy ]) }
  end

  test "the report and the SQL log hold counts and codes, never a person's details" do
    log = StringIO.new
    kept, ActiveRecord::Base.logger = ActiveRecord::Base.logger, ActiveSupport::Logger.new(log, level: :debug)
    text = Run.call(write: true).to_s
    User.first # the log is back on afterwards
    ActiveRecord::Base.logger = kept

    details = V1Database::ROWS["users"].flat_map do |row|
      row.values_at(:email, :google_uid, :apple_uid, :encrypted_password) << row.values_at(:first_name, :last_name).join(" ")
    end
    details = details.map { _1.to_s.strip.downcase }.compact_blank.uniq
    assert_operator details.size, :>=, 25
    details.each do |detail|
      assert_not_includes text.downcase, detail
      assert_not_includes log.string.downcase, detail
    end
    assert_match "users: 20 in v1, 9 written to v2, 1 joined to a row v2 already has, 10 left out", text
    assert_match "joined, joined_existing_login: 1", text
    assert_match(/"users"/, log.string)
  end
end
