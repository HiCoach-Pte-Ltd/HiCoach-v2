require "test_helper"

module Lessons
  # A coach who changes where a booked lesson is tells whoever pays (spec, "Distance surcharges": "the student is
  # told, as for any change of place"). Sat 12 Dec 2026, 8:45 am: Chloe's Saturday lessons, paid for by Lisa.
  class EditDetailsPlaceTest < ActiveSupport::TestCase
    def edit(lesson = lessons(:chloe_dec_19), **params)
      EditDetails.new(coach_profiles(:daniel), lesson, params, now: t("2026-12-12 08:45")).call
    end

    def told = Notification.where(kind: "lesson_place_changed")

    test "a new court is told once for all the lessons it changes" do
      edit(location_detail: "Court 3", scope: "all_later")
      notice = told.sole
      assert_equal [ users(:lisa), lessons(:chloe_dec_19) ], [ notice.user, notice.lesson ]
      assert_equal [ "2026-12-19T11:00:00+08:00", 2, "Court 3" ], notice.data.values_at("starts_at", "lessons", "location_detail")
    end

    test "a place taken off is told" do
      edit(location_name: "")
      assert_nil told.sole.data["location_name"]
    end

    test "saving with the same place, or another field, tells nobody" do
      edit(title: "Serve practice", location_name: lessons(:chloe_dec_19).location_name)
      assert_empty told
    end

    test "a lesson waiting for the student to confirm tells nobody" do
      lessons(:chloe_dec_19).update!(status: "waiting_for_student")
      edit(location_detail: "Court 3")
      assert_empty told
    end
  end
end
