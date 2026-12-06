require "test_helper"

class RescheduleRequestTest < ActiveSupport::TestCase
  def build(**overrides)
    RescheduleRequest.new({ lesson: lessons(:alex_sun), requested_by: users(:alex),
                            new_starts_at: t("2026-12-13 07:00"), new_ends_at: t("2026-12-13 08:00"),
                            scope: "this_lesson" }.merge(overrides))
  end

  test "a request starts out waiting" do
    request = build
    assert request.valid?
    assert_equal "waiting", request.status
  end

  test "the new time ends after it starts" do
    assert_not build(new_ends_at: t("2026-12-13 07:00")).valid?
  end

  test "scope and status only accept their listed values" do
    assert build(scope: "all_later").valid?
    assert_not build(scope: "everything").valid?
    %w[waiting accepted declined lapsed].each { |s| assert build(status: s).valid?, s }
    assert_not build(status: "maybe").valid?
  end

  test "the scopes are this lesson, until a date, and all later" do
    assert_equal %w[this_lesson until all_later], RescheduleRequest::SCOPES
  end

  test "an until request names its last date; the others have none" do
    assert build(scope: "until", until_on: Date.new(2027, 1, 2)).valid?
    assert_not build(scope: "until").valid?
    assert_not build(scope: "this_lesson", until_on: Date.new(2027, 1, 2)).valid?
  end

  test "records who answered and when" do
    request = reschedule_requests(:alex_moves_sunday)
    request.update!(status: "accepted", answered_by: users(:daniel), answered_at: t("2026-12-12 08:50"))
    assert_equal [ users(:daniel), t("2026-12-12 08:50") ], [ request.reload.answered_by, request.answered_at ]
  end
end
