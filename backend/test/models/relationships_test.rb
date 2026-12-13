require "test_helper"

class RelationshipsTest < ActiveSupport::TestCase
  setup do
    @coach = coach_profiles(:daniel)
    @parent = users(:daniel_two)
    @learner = Learner.create!(name: "Mia")
  end

  test "a parent is linked to a learner without a login of their own" do
    GuardianLink.create!(parent: @parent, learner: @learner)
    assert_nil @learner.user
    assert_equal [ @learner ], @parent.guardian_links.map(&:learner)
  end

  test "a coach's student record names the payer and the learner" do
    cs = CoachStudent.create!(coach_profile: @coach, payer: @parent, learner: @learner,
                              invited_by_coach: true, joined_on: "2026-12-05")
    assert cs.invited_by_coach
    assert_equal @parent, cs.payer
  end

  test "busy blocks end after they start" do
    assert_not CalendarBusyBlock.new(calendar_connection: calendar_connections(:daniel), starts_at: 1.hour.from_now, ends_at: Time.current).valid?
    assert CalendarBusyBlock.new(calendar_connection: calendar_connections(:daniel), starts_at: Time.current, ends_at: 1.hour.from_now).valid?
  end
end
