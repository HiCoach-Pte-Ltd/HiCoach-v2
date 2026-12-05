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
end
