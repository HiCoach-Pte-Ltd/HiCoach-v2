require "test_helper"
require "support/v1_database"

# What each coach earned in the made-up v1. The payments are added here, inside each test's own transaction.
class Import::V1::CoachStatementsTest < ActiveSupport::TestCase
  include V1Database::Connected

  # A booking of S$80 or so, its charge and what v1 passed on to the coach. Gives the charge's id.
  def paid(coach, at, cents, received, transfer: "succeeded", refunded: false, currency: "sgd", package: false, sent_to: coach, booked_with: coach)
    booking, charge = Array.new(2) { SecureRandom.uuid }
    insert("bookings", id: booking, student_id: V1Database.id("student-lisa"), coach_id: V1Database.id("coach-#{booked_with}"), status: "completed",
                       sub_total: cents / 100.0, start_at: (at unless package), created_at: package ? at : at - 40.days, updated_at: at - 40.days, is_refund: refunded)
    row = { currency:, user_id: V1Database.id(:lisa), coach_id: V1Database.id("coach-#{coach}"), payable_type: "Booking", payable_id: booking, created_at: at, updated_at: at }
    insert("payment_transactions", **row, id: charge, amount: cents, status: "succeeded", transaction_type: "captured")
    insert("payment_transactions", **row, coach_id: V1Database.id("coach-#{sent_to}"), id: SecureRandom.uuid, amount: received, status: transfer, transaction_type: "transferred_to_coach", parent_transaction_id: charge) if transfer
    charge
  end

  def insert(table, **row)
    own = ActiveRecord::Base.connection
    own.execute("INSERT INTO v1.#{table} (#{row.keys.join(', ')}) VALUES (#{row.values.map { own.quote(_1) }.join(', ')})")
  end

  def read
    source = Import::V1::Source.method(:rows)
    rows = lambda do |sql|
      next source.call(sql) unless sql == Import::V1::CoachStatements::ROWS

      ActiveRecord::Base.connection.select_all(sql.gsub(/(FROM|JOIN) (?=booking|payment)/, '\1 v1.')).to_a
    end
    Import::V1::Source.stub(:rows, rows) { yield }
  end

  def statement(coach) = read { Import::V1::CoachStatements.new.statements.find { _1.v1_id == V1Database.id("coach-#{coach}") } }
  def money(year) = year.months.select { _1.paid.positive? }.map { [ _1.label, _1.paid, _1.fee, _1.received ] }

  test "a page for each year: a lesson in its own Singapore month, a package in the month it was bought, and the fee v1 really took" do
    paid(:maya, Time.utc(2025, 12, 31, 15), 8_000, 7_360)          # 11 pm on 31 December in Singapore
    paid(:maya, Time.utc(2025, 12, 31, 17), 6_550, 6_026)          # 1 am on 1 January
    paid(:maya, Time.utc(2026, 1, 9), 65_000, 59_800, package: true)

    years = statement(:maya).years
    assert_equal [ 2025, 2026, 2027 ], years.map(&:year)
    assert_equal [ [ "December", 8_000, 640, 7_360 ] ], money(years[0])
    assert_equal [ [ "January", 71_550, 5_724, 65_826 ] ], money(years[1])
    assert_empty money(years[2])
    assert_equal Import::V1::Source.newest.to_date, years.last.to
  end

  test "money given back or never sent isn't counted, and the statement says so" do
    paid(:maya, Time.utc(2026, 2, 2), 8_000, 7_360)
    back = paid(:maya, Time.utc(2026, 2, 3), 9_000, 8_280, refunded: true)
    paid(:maya, Time.utc(2026, 2, 4), 12_000, 11_040, transfer: "pending")

    maya = statement(:maya)
    assert_equal 7_360, maya.years.sum(&:received)
    assert_includes maya.years.first.notes.join("\n"), "Not included: S$110.40 that HiCoach still had to pay you on"
    assert_includes maya.years.first.notes, "Not included: 1 payment that went back to the student."
    output = read { Import::V1::CoachStatements.call }
    assert_includes output, "still owed to coaches, not in the sums: S$110.40"
    assert_includes output, "v1 payment #{back}"
  end

  test "each page says only what was left out of its own year, also a year before the first that counts" do
    paid(:maya, Time.utc(2024, 5, 2), 7_000, 6_440, refunded: true)
    paid(:maya, Time.utc(2025, 2, 2), 8_000, 7_360)
    paid(:maya, Time.utc(2026, 2, 3), 9_000, 8_280, refunded: true)
    paid(:maya, Time.utc(2026, 2, 4), 12_000, 11_040, transfer: "pending")

    left_out = statement(:maya).years.to_h { |year| [ year.year, year.notes.grep(/Not included/).map { _1[/1 payment|S\$[\d.]+/] } ] }
    assert_equal({ 2024 => [ "1 payment" ], 2025 => [], 2026 => [ "S$110.40", "1 payment" ], 2027 => [] }, left_out)
  end

  test "a coach whose only money is still owed is counted, and what is owed is in the total" do
    paid(:maya, Time.utc(2026, 2, 4), 12_000, 11_040, transfer: "pending")
    Dir.mktmpdir do |folder|
      output = read { Import::V1::CoachStatements.call(folder:) }
      assert_includes output, "still owed to coaches, not in the sums: S$110.40"
      assert_includes output, "coaches whose payments are all still owed or given back, so none is made: 1"
      assert_empty Dir.children(folder)
    end
  end

  test "a payment whose charge, transfer and booking name two coaches is unclear for both, and printed once" do
    { sent_to: :daniel, booked_with: :daniel }.each do |where, other|
      ActiveRecord::Base.transaction(requires_new: true) do
        paid(:maya, Time.utc(2026, 2, 2), 8_000, 7_360)
        charge = paid(:maya, Time.utc(2026, 2, 3), 8_000, 7_360, where => other)
        %i[maya daniel].each { |coach| assert_includes statement(coach).of(:unclear).map(&:id), charge, "#{where}, #{coach}" }
        assert_equal 1, read { Import::V1::CoachStatements.call }.scan("v1 payment #{charge}").size
        raise ActiveRecord::Rollback
      end
    end
  end

  test "a coach with a payment that doesn't add up gets no statement until somebody has looked" do
    { no_transfer: { transfer: nil }, failed: { transfer: "failed" }, dollars: { currency: "usd" }, more_than_paid: { received: 9_000 } }.each do |what, odd|
      ActiveRecord::Base.transaction(requires_new: true) do
        paid(:maya, Time.utc(2026, 2, 2), 8_000, 7_360)
        charge = paid(:maya, Time.utc(2026, 2, 3), 8_000, odd.fetch(:received, 7_360), **odd.except(:received))
        assert statement(:maya).unclear?, what
        assert_includes read { Import::V1::CoachStatements.call }, "v1 payment #{charge}"
        raise ActiveRecord::Rollback
      end
    end
  end

  test "each coach's PDF goes in the folder under their own address, and nothing printed names anybody" do
    paid(:maya, Time.utc(2026, 2, 2), 8_000, 7_360)
    paid(:seeded, Time.utc(2026, 2, 2), 8_000, 7_360)
    Dir.mktmpdir do |folder|
      output = read { Import::V1::CoachStatements.call(folder:) }

      # Daniel's charges in the made-up v1 have no transfer, and the seeded coach is HiCoach's own test account.
      assert_equal [ "maya@oldapp.example #{V1Database.id('coach-maya').first(8)}.pdf" ], Dir.children(folder)
      pdf = File.binread(Dir.glob("#{folder}/*").first)
      [ "(Maya Goh)", "(Income statement 2026)", "(80.00)", "(6.40)", "(73.60)", "old HiCoach app" ].each { assert_includes pdf, _1 }
      assert_includes output, "1. Written to the folder. Nobody was sent one."
      assert_no_match(/@|Maya|Daniel/, output)
    end
  end
end
