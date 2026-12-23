require "test_helper"
require "support/v1_ugly"

# The whole import on 1,000 made-up accounts full of untidy rows (test/support/v1_ugly.rb). To try other rows, change the
# seed: V1_UGLY_SEED=7 bin/rails test test/services/import/v1/ugly_test.rb
class Import::V1::UglyTest < ActiveSupport::TestCase
  Run = Import::V1::Run
  WRITTEN = [ User, CoachProfile, CoachSport, WeeklyAvailability, CoachHoliday, Learner, CoachStudent, CreditBatch, CreditUse, Package,
              RecurringSeries, SeriesWeek, Lesson, Cancellation, PenaltyPoint, Conversation, Message, Review, Favourite ].freeze

  setup do
    travel_to V1Ugly::NOW
    @v1 = V1Ugly.new(seed: ENV.fetch("V1_UGLY_SEED", "1").to_i).build!
    Import::V1::Source.connect!(V1Ugly.config)
  end

  teardown { Import::V1::Source.remove_connection }

  test "untidy rows never stop it, a second run is refused, and the check finds only what v1 left open" do
    before = WRITTEN.to_h { [ _1, _1.ids ] }

    dry = Run.call
    real = Run.call(write: true)
    assert_equal dry.tables, real.tables
    assert_raises(Run::AlreadyImported) { Run.call(write: true) }

    # The import writes past the models' own rules, so each row is held against them here.
    broken = WRITTEN.flat_map { |model| model.where.not(id: before[model]).reject(&:valid?).map { "#{model}: #{_1.errors.full_messages.to_sentence}" } }
    assert_empty broken.tally
    assert_operator User.where.not(id: before[User]).maximum("length(name)"), :<=, User::NAME_MAX
    assert_empty Lesson.where.not(id: before[Lesson]).where("btrim(location_name) = ''")

    Import::V1::FillForward.call(write: true)
    assert_equal 0, Import::V1::FillForward.call(write: true).lessons

    failed = Import::V1::Checks.call.lines.grep(/\ANO/)
    assert_equal 1, failed.size, failed.join("\n")
    assert_match "bookings v1 still owes a refund on: #{@v1.rows['bookings'].count { _1[:wait_refund] && !_1[:deleted_at] }} ", failed.first
  end

  # The table is written from the old rows alone: what each wallet shows, and what each unfinished credit lesson took from one.
  test "every minute of credit v1 shows or took for a lesson to come is in v2, or in the list of what stayed behind" do
    minutes = @v1.rows["booking_items"].group_by { _1[:booking_id] }.transform_values { |items| items.sum { _1[:duration_minutes] } }
    shown = @v1.rows["wallets"].sum { [ (_1[:available_credits].to_d * 60).round, 0 ].max }
    taken = @v1.rows["bookings"].select do |b|
      %w[waiting_for_confirmation upcoming cancellation_pending].include?(b[:status]) && b[:payment_type] != "card" && !b[:deleted_at]
    end.sum { [ minutes[_1[:id]].to_i, 0 ].max }
    before = CreditBatch.ids

    Run.call(write: true)

    moved = CreditBatch.where.not(id: before).sum(:minutes)
    behind = Import::V1::CreditLeft.wallets + Import::V1::CreditLeft.taken.select { Import::V1::CreditLeft.by_credit?(_1) }
    assert_operator moved, :>, 0
    assert_equal shown + taken, moved + behind.sum { _1["minutes"].to_i }
  end

  test "the rehearsal's contact scrub takes them too" do
    scrub = Import::V1::ContactScrub.new(env: { Import::V1::ContactScrub::SITE => ActiveRecord::Base.connection.current_database })

    assert Run.call(write: true, scrub:).contacts
    moved = User.where(id: V1Import.where(v2_table: "users").select(:v2_id))
    assert_empty moved.where("email LIKE '%@example.com'").or(moved.where.not(whatsapp_number: nil))
  end
end
