require "test_helper"

class CreditBatchTest < ActiveSupport::TestCase
  def build(**attributes)
    CreditBatch.new({ payer: users(:sarah_koh), coach_profile: coach_profiles(:daniel), sport: sports(:tennis), source: "package",
                      minutes: 120, added_at: t("2026-12-01 10:00"), expires_on: Date.new(2027, 6, 30) }.merge(attributes))
  end

  test "a batch has a source, minutes and a last day" do
    assert build.valid?
    assert_not build(source: "gift").valid?
    assert_not build(minutes: 0).valid?
    assert_not build(expires_on: nil).valid?
  end

  test "credit moved from the old app has its own source, and the admin panel says so" do
    batch = build(source: "moved")
    assert batch.valid?
    assert_equal "Moved from the old app", Admin::Students.origin(batch)
  end

  test "what is left is what lessons haven't reserved or used; credit that went back counts again" do
    batch = build.tap(&:save!)
    lessons = %w[10:00 12:00 14:00].map do |time|
      create_confirmed(learner: :marcus, starts_at: t("2026-12-16 #{time}"), ends_at: t("2026-12-16 #{time}") + 1.hour)
    end
    %w[reserved used returned].zip(lessons, [ 30, 45, 60 ]) do |status, lesson, minutes|
      CreditUse.create!(credit_batch: batch, lesson: lesson, minutes: minutes, status: status)
    end

    assert_equal [ 75, 45 ], [ batch.reload.taken_minutes, batch.left_minutes ]
  end

  test "a lesson takes from a batch once" do
    batch = build.tap(&:save!)
    lesson = create_confirmed(learner: :marcus, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"))
    CreditUse.create!(credit_batch: batch, lesson: lesson, minutes: 30)
    assert_not CreditUse.new(credit_batch: batch, lesson: lesson, minutes: 30).valid?
  end
end
