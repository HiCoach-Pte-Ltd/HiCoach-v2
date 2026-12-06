require "test_helper"

class LessonTest < ActiveSupport::TestCase
  test "a lesson ends after it starts" do
    assert_not Lesson.new(starts_at: t("2026-12-12 09:00"), ends_at: t("2026-12-12 09:00")).valid?
  end

  test "the fixture lesson is valid" do
    assert lessons(:alex_sun).valid?
  end

  test "status is one of the six lesson statuses" do
    lesson = lessons(:alex_sun)
    %w[waiting_for_coach waiting_for_student confirmed completed cancelled declined].each do |status|
      lesson.status = status
      assert lesson.valid?, "#{status} should be valid"
    end
    lesson.status = "pending"
    assert_not lesson.valid?
  end

  test "created_via and court_booker only accept their listed values" do
    lesson = lessons(:alex_sun)
    lesson.created_via = "phone_call"
    assert_not lesson.valid?
    lesson.created_via = "payment_link"
    lesson.court_booker = "nobody"
    assert_not lesson.valid?
    lesson.court_booker = "coach"
    assert lesson.valid?
  end

  test "the rate is stored as integer cents" do
    lesson = lessons(:alex_sun)
    lesson.rate_cents = 80.5
    assert_not lesson.valid?
    assert_equal 8000, lessons(:alex_sun).reload.rate_cents
  end

  test "original_starts_at is kept when the lesson moves" do
    l = lessons(:alex_sun)
    first = l.starts_at
    assert_nil l.original_starts_at
    l.move_to!(t("2026-12-13 07:00"), t("2026-12-13 08:00"))
    assert_equal first, l.original_starts_at
    assert_equal 1, l.times_rescheduled
  end

  test "moving twice keeps the first original time and counts both moves" do
    l = lessons(:alex_sun)
    first = l.starts_at
    l.move_to!(t("2026-12-13 07:00"), t("2026-12-13 08:00"))
    l.move_to!(t("2026-12-14 18:00"), t("2026-12-14 19:30"))
    l.reload
    assert_equal first, l.original_starts_at
    assert_equal 2, l.times_rescheduled
    assert_equal t("2026-12-14 18:00"), l.starts_at
    assert_equal 90.minutes, l.ends_at - l.starts_at, "the length the caller gives is kept"
  end

  test "move_to! reads the lesson as it is in the database, not a stale copy" do
    stale = Lesson.find(lessons(:alex_next_sunday).id)
    lessons(:alex_next_sunday).move_to!(t("2026-12-13 07:00"), t("2026-12-13 08:00"))
    stale.move_to!(t("2026-12-14 18:00"), t("2026-12-14 19:00"))
    stale.reload
    assert_equal t("2026-12-13 10:00"), stale.original_starts_at
    assert_equal 2, stale.times_rescheduled
  end

  test "a series lesson keeps the usual start of its week when it moves" do
    l = lessons(:chloe_dec_19)
    l.move_to!(t("2026-12-20 09:00"), t("2026-12-20 10:00"))
    assert_equal t("2026-12-19 11:00"), l.reload.series_usual_starts_at
  end

  test "a series lesson says which week of the series it is; a one-off doesn't need to" do
    l = lessons(:chloe_dec_19)
    l.series_usual_starts_at = nil
    refute l.valid?
    assert lessons(:priya_next_sunday).valid?
  end

  test "one lesson per series week" do
    assert_raises(ActiveRecord::RecordNotUnique) do
      lessons(:chloe_jan_2).update_columns(series_usual_starts_at: lessons(:chloe_dec_19).series_usual_starts_at)
    end
  end

  test "a brand new lesson has not been rescheduled" do
    assert_equal 0, Lesson.new.times_rescheduled
  end

  test "scopes" do
    travel_to t("2026-12-05 12:00") do
      assert_includes Lesson.upcoming, lessons(:chloe_dec_19)
      assert_not_includes Lesson.upcoming, lessons(:alex_sun)
      assert_not_includes Lesson.upcoming, lessons(:james_wong_cancelled)
      assert_includes Lesson.completed, lessons(:priya_done)
      assert_not_includes Lesson.upcoming, lessons(:priya_done)
      assert_includes Lesson.cancelled_or_declined, lessons(:james_wong_cancelled)
      assert_includes Lesson.waiting_for_coach, lessons(:james_wu_request)
      assert_not_includes Lesson.waiting_for_coach, lessons(:chloe_dec_19)
    end
  end

  test "between returns lessons starting from the first time up to, not including, the second" do
    sunday = t("2026-12-06 00:00")
    assert_includes Lesson.between(sunday, sunday + 1.day), lessons(:alex_sun)
    assert_not_includes Lesson.between(sunday + 1.day, sunday + 2.days), lessons(:alex_sun)
    assert_not_includes Lesson.between(sunday - 1.day, sunday), lessons(:alex_sun)
  end

  test "price_cents is the hourly rate for the length of the lesson, in whole cents" do
    l = lessons(:alex_sun)
    assert_equal 8000, l.price_cents
    l.ends_at = l.starts_at + 90.minutes
    assert_equal 12_000, l.price_cents
    l.ends_at = l.starts_at + 45.minutes
    assert_equal 6000, l.price_cents
  end

  test "price_cents rounds half a cent up" do
    l = lessons(:alex_sun)
    l.rate_cents = 8001
    l.ends_at = l.starts_at + 30.minutes
    assert_equal 4001, l.price_cents # 4000.5
  end

  test "Chloe's and Ravi's lessons are paid with credits; Priya's are on card" do
    assert_equal [ 60, 60, 0 ], [ lessons(:chloe_today), lessons(:ravi_nair_dec_14), lessons(:priya_next_sunday) ].map(&:reserved_credit_minutes)
  end

  test "every lesson of Chloe's and Ravi Nair's series reserves 1 credit; no other lesson reserves any" do
    credit = Lesson.where(recurring_series: [ recurring_series(:chloe_saturdays), recurring_series(:ravi_mondays) ])
    assert credit.any?
    assert_equal [ 60 ], credit.distinct.pluck(:reserved_credit_minutes)
    assert_equal [ 0 ], Lesson.where.not(id: credit).distinct.pluck(:reserved_credit_minutes)
  end

  test "a new lesson reserves no credit, and the credit reserved is whole minutes, never below 0" do
    l = lessons(:alex_sun)
    assert_equal 0, Lesson.new.reserved_credit_minutes
    l.reserved_credit_minutes = -6
    assert_not l.valid?
    l.reserved_credit_minutes = 1.5
    assert_not l.valid?
  end

  test "a lesson's length in minutes" do
    assert_equal 60, lessons(:priya_next_sunday).duration_minutes
    assert_equal 90, lessons(:nov_7_ninety_minutes).duration_minutes
  end
end
