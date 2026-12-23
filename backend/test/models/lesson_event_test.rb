require "test_helper"

# Each step of a lesson's or group class's life, with its time (Joshua, 9 Dec 2026).
class LessonEventTest < ActiveSupport::TestCase
  def coach = coach_profiles(:daniel)
  def kinds(record) = LessonEvent.for(record).in_order.pluck(:kind)

  test "a booking asked for and accepted: who asked, who answered and when" do
    lesson = create_request(learner: :marcus, starts_at: t("2026-12-15 19:00"), ends_at: t("2026-12-15 20:00"))
    travel_to(t("2026-12-11 09:45")) { Requests::AcceptBooking.new(coach, lesson, now: Time.current).call }

    made, accepted = LessonEvent.for(lesson).in_order.to_a
    assert_equal %w[made accepted], [ made.kind, accepted.kind ]
    assert_equal [ t("2026-12-11 09:00"), users(:marcus), "waiting_for_coach" ], [ made.at, made.user, made.data["status"] ]
    assert_equal [ t("2026-12-11 09:45"), coach.user, "waiting_for_coach" ], [ accepted.at, accepted.user, accepted.data["from"] ]
  end

  test "a booking declined, and one taken by another booking" do
    accepted = lessons(:james_wu_request)
    travel_to(t("2026-12-12 08:45")) { Requests::AcceptBooking.new(coach, accepted, now: Time.current).call }
    assert_equal %w[taken], LessonEvent.for(lessons(:priya_request)).pluck(:kind)

    declined = create_request(learner: :marcus, starts_at: t("2026-12-16 19:00"), ends_at: t("2026-12-16 20:00"))
    travel_to(t("2026-12-12 08:45")) { Requests::DeclineBooking.new(coach, declined, now: Time.current).call }
    assert_equal [ %w[made declined], coach.user ], [ kinds(declined), LessonEvent.for(declined).in_order.last.user ]
  end

  test "a lesson moved, then cancelled by the coach and seen once by the student, never by the coach" do
    lesson = travel_to(t("2026-12-12 08:00")) do
      create_confirmed(learner: :priya, starts_at: t("2026-12-20 08:00"), ends_at: t("2026-12-20 09:00"))
    end
    # Its own time: two steps in the same instant have no order.
    travel_to(t("2026-12-12 08:10")) { lesson.update!(starts_at: t("2026-12-20 10:00"), ends_at: t("2026-12-20 11:00")) }
    travel_to(t("2026-12-12 08:45")) do
      Lessons::CancelByCoach.new(coach, lesson, reason: "other", scope: "this_lesson", now: Time.current, note: "Court closed").call
    end
    cancelled = LessonEvent.for(lesson).find_by(kind: "cancelled")
    assert_equal [ coach.user, "coach" ], [ cancelled.user, cancelled.data["reason"] ]

    assert_nil LessonEvent.seen!(lesson.reload, coach.user)
    travel_to(t("2026-12-12 09:10")) { LessonEvent.seen!(lesson, users(:priya)) }
    LessonEvent.seen!(lesson, users(:priya))
    assert_equal %w[made moved cancelled seen], kinds(lesson)
    seen = LessonEvent.for(lesson).find_by(kind: "seen")
    assert_equal [ users(:priya), t("2026-12-12 09:10") ], [ seen.user, seen.at ]
  end

  test "a lesson still on is never marked seen" do
    assert_nil LessonEvent.seen!(lessons(:priya_next_sunday), users(:priya))
  end

  test "a group class: made, joined, left and cancelled" do
    group_class = place = nil
    travel_to(t("2026-12-12 08:00")) do
      group_class = GroupClass.create!(coach_profile: coach, sport: sports(:tennis), starts_at: t("2026-12-19 09:00"),
                                       ends_at: t("2026-12-19 10:30"), location_name: "Kallang Tennis Centre", capacity: 4,
                                       min_students: 2, title: "Beginners' clinic", rates: { "2" => 6000, "3" => 5000, "4" => 5500 })
      place = GroupClassPlace.create!(group_class: group_class, learner: learners(:chloe), payer: users(:lisa))
    end
    travel_to(t("2026-12-12 08:30")) { place.update!(status: "cancelled") }
    travel_to(t("2026-12-18 09:00")) do
      group_class.update!(status: "cancelled", cancelled_reason: "too_few", cancelled_at: Time.current)
    end

    assert_equal %w[made joined left cancelled], kinds(group_class)
    assert_equal users(:lisa), LessonEvent.for(group_class).find_by(kind: "joined").user
    assert_nil LessonEvent.for(group_class).find_by(kind: "cancelled").user
  end
end
