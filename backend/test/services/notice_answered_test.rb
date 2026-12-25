require "test_helper"

# The bell shouldn't count a request the coach has answered: its own notice is read with the answer, and no other.
class NoticeAnsweredTest < ActiveSupport::TestCase
  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)

  def notice(kind, user: coach.user, at: now - 1.hour, **about)
    Notification.create!(user: user, kind: kind, data: {}, created_at: at, updated_at: at, **about)
  end

  def read?(notice) = notice.reload.read_at.present?

  test "accepting or declining a booking reads its notice, and leaves the other requests' unread" do
    james, priya = %i[james_wu_request priya_request].map { notice("booking_requested", lesson: lessons(_1)) }
    earlier = notice("lesson_cancelled_by_student", lesson: lessons(:james_wu_request))
    Requests::DeclineBooking.new(coach, lessons(:priya_request), now: now).call
    assert_equal [ false, true, false ], [ james, priya, earlier ].map { read?(_1) }
    assert_equal now, priya.reload.read_at

    Requests::AcceptBooking.new(coach, lessons(:james_wu_request), now: now).call
    assert_equal [ true, false ], [ james, earlier ].map { read?(_1) }
  end

  test "an answer that is refused leaves the notice unread" do
    james = notice("booking_requested", lesson: lessons(:james_wu_request))
    assert_raises(Requests::Refused) { Requests::AcceptBooking.new(coach, lessons(:james_wu_request), now: t("2026-12-15 17:00")).call }
    create_confirmed(learner: :marcus, starts_at: t("2026-12-15 18:00"), ends_at: t("2026-12-15 19:00"))
    assert_raises(Requests::Refused) { Requests::AcceptBooking.new(coach, lessons(:james_wu_request), now: now).call }
    assert_not read?(james)
  end

  test "a weekly request, accepted or declined" do
    [ Requests::AcceptSeries, Requests::DeclineSeries ].each do |answer|
      Notification.transaction do
        asked = notice("series_requested", recurring_series: recurring_series(:sarah_koh_wednesdays))
        answer.new(coach, recurring_series(:sarah_koh_wednesdays), now: now).call
        assert read?(asked), answer.name
        raise ActiveRecord::Rollback
      end
    end
  end

  test "a request to move a lesson: only the one answered, not an earlier one, and not when the student answers the coach's" do
    request = reschedule_requests(:alex_moves_sunday)
    lesson = request.lesson
    earlier = notice("reschedule_requested", lesson: lesson, at: request.created_at - 1.day)
    asked = notice("reschedule_requested", lesson: lesson, at: request.created_at)
    Reschedules::Answer.new(request, by: coach.user, accept: false, now: now).call
    assert_equal [ false, true ], [ earlier, asked ].map { read?(_1) }

    other = notice("reschedule_requested", lesson: lesson, at: now)
    proposed = RescheduleRequest.create!(lesson: lesson, requested_by: coach.user, scope: "this_lesson", created_at: now,
                                         new_starts_at: t("2026-12-14 10:00"), new_ends_at: t("2026-12-14 11:00"))
    Reschedules::Answer.new(proposed, by: users(:alex), accept: false, now: now).call
    assert_not read?(other)
  end
end
