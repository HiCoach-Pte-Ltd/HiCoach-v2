require "test_helper"

# Spec, "Charging and credits", 10 (5 Dec 2026): "the batch expiring soonest is used first", whenever it was added.
class CreditsSoonestFirstTest < ActiveSupport::TestCase
  test "credit added later that expires sooner is used first" do
    travel_to t("2026-12-12 08:45")
    sarah = users(:sarah_koh)
    package = give_credit(sarah, 60, added_at: t("2026-11-01 10:00"), expires_on: Date.new(2027, 10, 31))
    given_back = give_credit(sarah, 30, source: "waiver", added_at: t("2026-12-10 10:00"), expires_on: Date.new(2027, 3, 1))
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-20 10:00"), ends_at: t("2026-12-20 11:00"))
    assert_equal({ given_back.id => 30, package.id => 30 }, CreditUse.where(lesson: lesson).pluck(:credit_batch_id, :minutes).to_h)
  end
end
