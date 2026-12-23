require "test_helper"

# The month an earning counts in (M200; Joshua, 23 Dec 2026). Sarah's lesson with Daniel is 11:00 pm to midnight on
# Thu 31 Dec 2026, so what is taken as it ends is taken on 1 January.
class CoachEarningTest < ActiveSupport::TestCase
  def coach = coach_profiles(:daniel)
  def december = t("2026-12-01 00:00")...t("2027-01-01 00:00")
  def january = t("2027-01-01 00:00")...t("2027-02-01 00:00")

  def lesson(status: "completed")
    @lesson ||= create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-31 23:00"), ends_at: t("2027-01-01 00:00"), status: status)
  end

  def earned(source, at: "2027-01-01 00:02", **about)
    CoachEarning.create!(coach_profile: coach, amount_cents: 7612, source: source, earned_at: t(at), **about)
  end

  def month_of(earning)
    months = { december: december, january: january }.select { |_, range| coach.coach_earnings.counted_in(range).exists?(id: earning.id) }
    months.keys.sole
  end

  test "money taken as the lesson ends counts in the lesson's month: the card, a package's credit, and HiCoach's part of a code or what is taken back of it" do
    %w[lesson_charge package_credit_used promo_code promo_code_returned].each { |source| assert_equal :december, month_of(earned(source, lesson: lesson)), source }
  end

  test "so does a place in a group class, paid for the class or by the month" do
    group_class = GroupClass.create!(coach_profile: coach, sport: sports(:tennis), starts_at: t("2026-12-31 23:00"), ends_at: t("2027-01-01 00:00"),
                                     capacity: 2, min_students: 1, title: "Late clinic", location_name: "Kallang", rates: { "1" => 6000, "2" => 6000 })
    place = GroupClassPlace.create!(group_class: group_class, learner: learners(:sarah_koh), payer: users(:sarah_koh), status: "confirmed")
    %w[class_charge class_month].each { |source| assert_equal :december, month_of(earned(source, group_class_place: place)), source }
    # The student who started it cancelled it late, and pays for it at once.
    group_class.update!(status: "cancelled", cancelled_reason: "starter")
    assert_equal :january, month_of(earned("class_charge", group_class_place: place))
  end

  test "each row of the wallet shows a day of the month it counts in" do
    [ lesson(status: "cancelled"), create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-31 21:00"), ends_at: t("2026-12-31 22:00"), status: "completed") ].each do |given|
      (CoachEarning::SOURCES - %w[class_charge class_month]).each do |source|
        CoachEarning.where(coach_profile: coach).delete_all
        month = month_of(earned(source, lesson: given))
        day = Coach::Wallet.new(coach, now: t("2027-01-01 09:00")).call[:earnings].sole[:dated_on]
        assert_equal month, day.start_with?("2026-12") ? :december : :january, "#{source} #{given.status}"
      end
    end
  end

  test "a refund, a dispute and package money keep the day they happen" do
    %w[refund chargeback chargeback_returned].each { |source| assert_equal :january, month_of(earned(source, lesson: lesson)), source }
    %w[package_upfront package_credit_expired].each { |source| assert_equal :january, month_of(earned(source)), source }
  end

  test "a cancellation's charge keeps its day, paid by card or with a package's credit, and so does HiCoach's part of it" do
    lesson(status: "cancelled")
    %w[cancellation_charge package_credit_used promo_code promo_code_returned].each { |source| assert_equal :january, month_of(earned(source, lesson: lesson)), source }
  end

  test "a lesson paid more than a day after it ended counts the day it is paid" do
    assert_equal :december, month_of(earned("lesson_charge", at: "2027-01-01 23:59", lesson: lesson))
    assert_equal :january, month_of(earned("lesson_charge", at: "2027-01-02 00:00", lesson: lesson))
  end

  test "the first day anything counts on is the lesson's" do
    CoachEarning.where(coach_profile: coach).delete_all
    assert_nil coach.coach_earnings.first_counted_on
    earned("lesson_charge", lesson: lesson)
    assert_equal Date.new(2026, 12, 31), coach.coach_earnings.first_counted_on
  end
end
