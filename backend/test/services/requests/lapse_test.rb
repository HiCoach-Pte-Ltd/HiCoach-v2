require "test_helper"
require "minitest/mock"

module Requests
  class LapseTest < ActiveSupport::TestCase
    def lapse(at) = Lapse.new(now: at).call
    def james = lessons(:james_wu_request)
    def alex_request = reschedule_requests(:alex_moves_sunday)
    def sarah_koh = recurring_series(:sarah_koh_wednesdays)

    test "test_lapses_exactly_at_answer_by" do
      Requests::Lapse.new(now: t("2026-12-15 16:59")).call
      assert_equal "waiting_for_coach", lessons(:james_wu_request).reload.status
      Requests::Lapse.new(now: t("2026-12-15 17:00")).call
      assert_equal [ "cancelled", "no_answer_from_coach" ], [ lessons(:james_wu_request).reload.status, lessons(:james_wu_request).cancellation.reason ]
      assert_equal 0, PenaltyPoint.count
    end

    test "Alex's reschedule lapses at 6:00 am Sun 13 Dec and his lesson stays at 10:00 am" do
      Requests::Lapse.new(now: t("2026-12-13 06:00")).call
      assert_equal "lapsed", reschedule_requests(:alex_moves_sunday).reload.status
      assert_equal t("2026-12-13 10:00"), lessons(:alex_next_sunday).reload.starts_at
    end

    test "a minute before its deadline Alex's reschedule still waits" do
      lapse(t("2026-12-13 05:59"))
      assert_equal "waiting", alex_request.reload.status
    end

    test "a lapsed reschedule is not answered by anyone and the lesson stays confirmed and unmoved" do
      lapse(t("2026-12-13 06:00"))
      alex_request.reload
      assert_equal [ nil, nil ], [ alex_request.answered_at, alex_request.answered_by ]
      l = lessons(:alex_next_sunday).reload
      assert_equal [ "confirmed", nil, 0 ], [ l.status, l.original_starts_at, l.times_rescheduled ]
    end

    test "the side that asked is told the reschedule got no answer, with the time asked for and the lesson's own time" do
      assert_no_difference("Notification.count") { lapse(t("2026-12-13 05:59")) }
      lapse(t("2026-12-13 06:00"))
      n = Notification.find_by!(kind: "reschedule_lapsed")
      assert_equal [ alex_request.requested_by, lessons(:alex_next_sunday) ], [ n.user, n.lesson ]
      assert_equal({ "starts_at" => alex_request.new_starts_at.in_time_zone.iso8601, "ends_at" => alex_request.new_ends_at.in_time_zone.iso8601,
                     "lesson_starts_at" => "2026-12-13T10:00:00+08:00", "scope" => "this_lesson" }, n.data)
    end

    test "the coach is told when their own proposal gets no answer" do
      RescheduleRequest.create!(lesson: lessons(:chloe_dec_19), requested_by: users(:daniel), scope: "this_lesson",
                                new_starts_at: t("2026-12-20 09:00"), new_ends_at: t("2026-12-20 10:00"), created_at: t("2026-12-12 08:00"))
      lapse(t("2026-12-19 11:00"))
      n = Notification.where(kind: "reschedule_lapsed", user: users(:daniel)).sole
      assert_equal [ lessons(:chloe_dec_19), recurring_series(:chloe_saturdays) ], [ n.lesson, n.recurring_series ]
    end

    test "James Wu is told his request expired, with the time he wanted; the cancellation is free" do
      lapse(t("2026-12-15 17:00"))
      n = Notification.find_by!(user: users(:james_wu), kind: "request_expired")
      assert_equal [ james, "2026-12-15T18:00:00+08:00", "2026-12-15T19:00:00+08:00" ],
                   [ n.lesson, n.data["starts_at"], n.data["ends_at"] ]
      c = james.reload.cancellation
      assert_equal [ false, t("2026-12-15 17:00") ], [ c.charged?, c.cancelled_at ]
      assert_nil c.cancelled_by
    end

    test "the deadline is worked out in Singapore time whatever zone now is given in" do
      lapse(Time.utc(2026, 12, 15, 8, 59))
      assert_equal "waiting_for_coach", james.reload.status
      lapse(Time.utc(2026, 12, 15, 9, 0))
      assert_equal "cancelled", james.reload.status
    end

    test "a booking made inside the hour lapses at its start, not an hour before" do
      late = create_request(learner: :marcus, starts_at: t("2026-12-12 17:00"), ends_at: t("2026-12-12 18:00"),
                            created_at: t("2026-12-12 16:30"))
      lapse(t("2026-12-12 16:59"))
      assert_equal "waiting_for_coach", late.reload.status
      lapse(t("2026-12-12 17:00"))
      assert_equal "cancelled", late.reload.status
    end

    test "Sarah Koh's series request lapses at its first lesson's deadline, Wed 16 Dec 6:00 pm" do
      lapse(t("2026-12-16 17:59"))
      assert_equal "waiting_for_coach", sarah_koh.reload.status
      lapse(t("2026-12-16 18:00"))
      assert_equal "cancelled", sarah_koh.reload.status
      n = Notification.find_by!(user: users(:sarah_koh), kind: "request_expired")
      assert_equal [ sarah_koh, "2026-12-16T19:00:00+08:00", "2026-12-16T20:00:00+08:00" ],
                   [ n.recurring_series, n.data["starts_at"], n.data["ends_at"] ]
      assert_equal 0, PenaltyPoint.count
    end

    test "a lesson waiting as part of a lapsed series request is cancelled with it, not left as a booking" do
      waiting = create_request(learner: :sarah_koh, starts_at: t("2026-12-16 19:00"), ends_at: t("2026-12-16 20:00"),
                               recurring_series: sarah_koh, series_usual_starts_at: t("2026-12-16 19:00"), created_via: "series")
      result = lapse(t("2026-12-16 18:00"))
      assert_equal [ "cancelled", "no_answer_from_coach" ], [ waiting.reload.status, waiting.cancellation.reason ]
      assert_not_includes result[:lessons], waiting
      assert_equal 1, Notification.where(user: users(:sarah_koh), kind: "request_expired").count
    end

    test "the coach's own reschedule proposal lapses too" do
      req = RescheduleRequest.create!(lesson: lessons(:chloe_dec_19), requested_by: users(:daniel), scope: "this_lesson",
                                      new_starts_at: t("2026-12-20 09:00"), new_ends_at: t("2026-12-20 10:00"),
                                      created_at: t("2026-12-12 08:00"))
      lapse(t("2026-12-19 10:59"))
      assert_equal "waiting", req.reload.status
      lapse(t("2026-12-19 11:00")) # the lesson's own start comes before the new time's deadline
      assert_equal "lapsed", req.reload.status
    end

    test "every coach's requests lapse, and the result lists what lapsed" do
      result = lapse(t("2026-12-16 18:00"))
      assert_equal [ james, lessons(:mei_nina_request), lessons(:priya_request) ].sort_by(&:id), result[:lessons].sort_by(&:id)
      assert_equal [ sarah_koh ], result[:series]
      assert_equal [ alex_request ], result[:reschedules]
      assert_equal "cancelled", lessons(:mei_nina_request).reload.status
      assert_equal 0, Coach::Requests.waiting_count(coach_profiles(:daniel))
    end

    test "confirmed lessons, lesson links and active series are left alone" do
      link = create_confirmed(learner: :marcus, starts_at: t("2026-12-14 09:00"), ends_at: t("2026-12-14 10:00"),
                              status: "waiting_for_student", created_via: "payment_link")
      lapse(t("2026-12-16 18:00"))
      assert_equal "waiting_for_student", link.reload.status
      assert_equal "confirmed", lessons(:alex_next_sunday).reload.status
      assert_equal "active", recurring_series(:ravi_mondays).reload.status
    end

    test "test_second_call_changes_nothing" do
      lapse(t("2026-12-16 18:00"))
      assert_no_difference([ "Notification.count", "Cancellation.count", "PenaltyPoint.count" ]) do
        assert_equal({ lessons: [], series: [], reschedules: [] }, lapse(t("2026-12-16 18:05")))
      end
    end

    test "a request answered while the timer waits for the lock is not lapsed" do
      original = CoachLock.method(:with)
      answering_first = lambda do |coach, &block|
        Lesson.where(id: james.id).update_all(status: "confirmed") # the coach's accept got the lock first
        original.call(coach, &block)
      end
      CoachLock.stub(:with, answering_first) { lapse(t("2026-12-15 17:00")) }
      assert_equal "confirmed", james.reload.status
      assert_nil james.cancellation
      refute Notification.exists?(user: users(:james_wu), kind: "request_expired")
    end

    # Another waiting series request with Daniel, made Fri 11 Dec, first lesson Wed 16 Dec 7:00 pm unless
    # the attributes say otherwise.
    def create_series_request(**attributes)
      RecurringSeries.create!({ coach_profile: coach_profiles(:daniel), sport: sports(:tennis), learner: learners(:marcus),
                                payer: users(:marcus), weekday: 3, start_minute: 1140, duration_minutes: 60,
                                starts_on: Date.new(2026, 12, 16), status: "waiting_for_coach", rate_cents: 8000,
                                created_at: t("2026-12-11 09:00") }.merge(attributes))
    end

    def answering_first(&answer)
      original = CoachLock.method(:with)
      lambda do |coach, &block|
        answer.call # the coach's answer got the lock first
        original.call(coach, &block)
      end
    end

    test "a series request accepted while the timer waits for the lock is not lapsed" do
      accept = answering_first { RecurringSeries.where(id: sarah_koh.id).update_all(status: "active") }
      result = CoachLock.stub(:with, accept) { lapse(t("2026-12-16 18:00")) }
      assert_equal "active", sarah_koh.reload.status
      assert_empty result[:series]
      refute Notification.exists?(user: users(:sarah_koh), kind: "request_expired")
    end

    test "a reschedule answered while the timer waits for the lock is not lapsed" do
      decline = answering_first { RescheduleRequest.where(id: alex_request.id).update_all(status: "declined") }
      result = CoachLock.stub(:with, decline) { lapse(t("2026-12-13 06:00")) }
      assert_equal "declined", alex_request.reload.status
      assert_empty result[:reschedules]
    end

    test "a series whose starts_on comes before its weekday lapses at its first lesson's deadline" do
      sarah_koh.update!(starts_on: Date.new(2026, 12, 14)) # a Monday; the first lesson is still Wed 16 Dec 7:00 pm
      lapse(t("2026-12-16 17:59"))
      assert_equal "waiting_for_coach", sarah_koh.reload.status
      lapse(t("2026-12-16 18:00"))
      assert_equal "cancelled", sarah_koh.reload.status
    end

    test "a series request made inside the hour lapses at its first lesson's start" do
      sarah_koh.update!(created_at: t("2026-12-16 18:30"))
      lapse(t("2026-12-16 18:59"))
      assert_equal "waiting_for_coach", sarah_koh.reload.status
      lapse(t("2026-12-16 19:00"))
      assert_equal "cancelled", sarah_koh.reload.status
    end

    test "waiting changes to a series, until a date and for good, lapse at the lesson's start" do
      changes = [ { scope: "until", until_on: Date.new(2027, 1, 2) }, { scope: "all_later" } ].map do |scope|
        RescheduleRequest.create!({ lesson: lessons(:chloe_dec_19), requested_by: users(:daniel),
                                    new_starts_at: t("2026-12-20 09:00"), new_ends_at: t("2026-12-20 10:00"),
                                    created_at: t("2026-12-12 08:00") }.merge(scope))
      end
      lapse(t("2026-12-19 10:59"))
      assert_equal %w[waiting waiting], changes.map { _1.reload.status }
      lapse(t("2026-12-19 11:00"))
      assert_equal %w[lapsed lapsed], changes.map { _1.reload.status }
    end

    test "a series whose deadline can't be worked out is reported and the rest still lapse" do
      bad = create_series_request(start_minute: 1200) # Wed 16 Dec 8:00 pm
      original = Lesson.method(:answer_by_for)
      failing = lambda do |starts_at, asked_at:|
        raise ArgumentError, "bad series" if starts_at == t("2026-12-16 20:00")

        original.call(starts_at, asked_at: asked_at)
      end
      Lesson.stub(:answer_by_for, failing) do
        assert_error_reported(ArgumentError) { lapse(t("2026-12-16 18:00")) }
      end
      assert_equal "waiting_for_coach", bad.reload.status
      assert_equal "cancelled", sarah_koh.reload.status
      assert_equal "cancelled", james.reload.status
    end

    test "one request that fails is reported, rolled back, and the others still lapse" do
      original = Notify.method(:record)
      failing = lambda do |**args|
        raise ActiveRecord::RecordInvalid if args[:user] == users(:james_wu)

        original.call(**args)
      end
      Notify.stub(:record, failing) do
        assert_error_reported(ActiveRecord::RecordInvalid) { lapse(t("2026-12-15 17:00")) }
      end
      assert_equal "waiting_for_coach", james.reload.status
      assert_nil james.cancellation
      assert_equal "cancelled", lessons(:priya_request).reload.status
      assert_equal "lapsed", alex_request.reload.status
    end
  end
end
