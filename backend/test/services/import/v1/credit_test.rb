require "test_helper"
require "support/v1_database"

# Given the made-up v1 wallets and packages (test/support/v1/credit.rb), what v2 holds after the import.
class Import::V1::CreditTest < ActiveSupport::TestCase
  include V1Database::Connected

  # The made-up v1's lessons to come are in March 2027, and Tom's credit moves over with his.
  NOW = Time.utc(2027, 3, 1, 4)

  def import(**options) = travel_to(NOW) { Import::V1::Run.call(write: true, **options) }

  def where(v1_table, name) = V1Import.find_by!(v1_table: v1_table, v1_id: V1Database.id(name))

  def batch(payer) = CreditBatch.find_by!(payer: moved(payer), coach_profile: moved(:daniel).coach_profile)

  # A batch also holds what its upcoming credit lessons reserve (piece 7).
  def left(payer) = batch(payer).minutes - CreditUse.where(credit_batch: batch(payer), status: "reserved").sum(:minutes)

  test "each student's credit left in v2 equals v1's, to the minute" do
    import

    # 5.5 hours and 0.33 hours (19.8 minutes, so 20) for Lisa; 2 and 1 hours on Chloe's two student rows.
    assert_equal 350, left(:lisa)
    assert_equal 180, left(:chloe)
    assert_equal 0, left(:tom)
  end

  test "moved credit is Tennis, from the old app, with no purchase behind it, so v2 never pays the coach for it again" do
    import

    lisa = batch(:lisa)
    assert_equal "moved", lisa.source
    assert_equal "Tennis", lisa.sport.name
    assert_nil lisa.package_purchase_id
    assert_nil lisa.lesson_id
    assert_equal 0, lisa.paid_back_minutes
  end

  test "two wallets for one pair keep the later expiry, as v1's date in Singapore time" do
    import

    # 23:59:59 UTC on 30 Jun is 7:59am on 1 Jul in Singapore.
    assert_equal Date.new(2030, 7, 1), batch(:lisa).expires_on
    assert_equal Time.utc(2025, 12, 5), batch(:lisa).added_at
    assert_equal where("wallets", "wallet-daniel_lisa").v2_id, where("wallets", "wallet-daniel_lisa_more").v2_id
  end

  test "wallets with nothing left, an expiry past or none, or a side that wasn't moved are left out and counted" do
    report = import

    assert_equal "expired_in_v1", where("wallets", "wallet-daniel_priya_expired").skip_reason
    assert_equal "no_expiry_date", where("wallets", "wallet-daniel_priya_no_expiry").skip_reason
    assert_not CreditBatch.exists?(payer: users(:priya))
    wallets = report.tables["wallets"]
    assert_equal({ "coach_not_moved" => 1, "expired_in_v1" => 1, "no_credit_left" => 2, "no_expiry_date" => 1, "student_not_moved" => 1 },
                 wallets.skipped)
    assert_equal({ "added_to_the_same_pair" => 2 }, wallets.joined)
    assert_equal({ "minutes_rounded" => 1 }, wallets.notes)
  end

  test "moved credit shows on the coach's Students tab as credit left to book with" do
    import

    lisa = Coach::StudentsOverview.new(moved(:daniel).coach_profile).call[:students].find { _1[:name] == "Lisa Moh" }
    assert_match "5 h 50 min", lisa.to_s
  end

  test "packages on sale keep their hours and discount, priced by v2's own rule from the coach's rate, paid upfront as in v1" do
    import

    ten = Package.find(where("lesson_packages", "package-daniel_ten").v2_id)
    assert_equal [ 10, 68_000, 15, "upfront", "active" ], [ ten.hours, ten.price_cents, ten.discount_percent, ten.payout, ten.status ]
    assert_equal moved(:daniel).coach_profile, ten.coach_profile
    assert ten.valid?, ten.errors.full_messages.to_sentence

    five = Package.find(where("lesson_packages", "package-daniel_five").v2_id)
    assert_equal [ 40_000, nil, "paused" ], [ five.price_cents, five.discount_percent, five.status ]

    # S$235.80 rounds up to S$236.
    assert_equal 23_600, Package.find(where("lesson_packages", "package-maya_four").v2_id).price_cents
  end

  test "packages v2 can't sell as they are are left out and counted" do
    report = import

    assert_equal({ "coach_has_no_rate" => 1, "coach_not_moved" => 1, "deleted_in_v1" => 1, "discount_not_a_whole_percent" => 1,
                   "hours_outside_2_to_100" => 1 }, report.tables["lesson_packages"].skipped)
    assert_equal 3, report.tables["lesson_packages"].written
  end
end
