require "test_helper"

# A reschedule request for one lesson can offer several times; the other side picks one (spec,
# "Decisions from the plan review", decided 7 Dec 2026).
module Reschedules
  class SeveralTimesTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)

    setup { reschedule_requests(:alex_moves_sunday).destroy }

    def propose(fixture, times, scope: "this_lesson", at: now)
      Propose.new(coach, lessons(fixture), times: times, scope: scope, now: at).call
    end

    # Alex Tan asks to move his Sun 13 Dec 10:00 am lesson, offering several times.
    def alex_offers(*starts, created_at: t("2026-12-12 07:30"))
      starts = starts.sort
      request = RescheduleRequest.create!(lesson: lessons(:alex_next_sunday), requested_by: users(:alex), scope: "this_lesson",
                                          new_starts_at: starts.first, new_ends_at: starts.first + 1.hour, created_at: created_at)
      starts.each { request.reschedule_request_times.create!(starts_at: _1, ends_at: _1 + 1.hour) }
      request.reload
    end

    def answer(request, starts_at: nil, accept: true, at: now)
      Answer.new(request, by: users(:daniel), accept: accept, now: at, starts_at: starts_at).call
    end

    def refusal(&) = assert_raises(Requests::Refused, &)

    test "the coach offers Lisa three times for one lesson; the earliest is the request's time until she picks" do
      r = propose(:chloe_today, [ t("2026-12-16 07:00"), t("2026-12-13 09:00"), t("2026-12-16 08:00") ])
      assert_equal [ t("2026-12-13 09:00"), t("2026-12-16 07:00"), t("2026-12-16 08:00") ], r.times.map(&:starts_at)
      assert_equal [ t("2026-12-13 09:00"), t("2026-12-13 10:00") ], [ r.new_starts_at, r.new_ends_at ]
      assert r.several_times?
      n = Notification.find_by!(user: users(:lisa), kind: "reschedule_proposed")
      assert_equal %w[2026-12-13T09:00:00+08:00 2026-12-16T07:00:00+08:00 2026-12-16T08:00:00+08:00],
                   n.data["times"].map { _1["starts_at"] }
    end

    test "one time sent as a list is an ordinary request" do
      r = propose(:chloe_today, [ t("2026-12-13 09:00") ])
      assert_not r.several_times?
      assert_empty r.reschedule_request_times
      assert_nil Notification.find_by!(kind: "reschedule_proposed").data["times"]
    end

    test "no more times than the coach's own setting allows, and always one" do
      coach.update!(reschedule_times_limit: 2)
      error = refusal { propose(:chloe_today, [ t("2026-12-13 09:00"), t("2026-12-16 07:00"), t("2026-12-16 08:00") ]) }
      assert_equal [ "too_many_times", "Offer up to 2 times." ], [ error.code, error.message ]
      coach.update!(reschedule_times_limit: 0)   # students can't ask, the coach still may
      assert propose(:priya_next_sunday, [ t("2026-12-13 09:00") ]).persisted?
    end

    test "every time must be one the picker offers, each once" do
      assert_equal "slot_not_offered", refusal { propose(:chloe_today, [ t("2026-12-13 09:00"), t("2026-12-13 08:00") ]) }.code   # Priya's lesson
      assert_equal "slot_not_offered", refusal { propose(:chloe_today, [ t("2026-12-13 09:00"), t("2026-12-13 09:00") ]) }.code
      assert_equal "slot_not_offered", refusal { propose(:chloe_today, [ t("2026-12-13 09:00"), nil ]) }.code
      assert_equal "slot_not_offered", refusal { propose(:chloe_today, []) }.code
      assert_equal 0, RescheduleRequest.where(requested_by: users(:daniel)).count
    end

    test "a change to a series offers one time" do
      code = refusal { propose(:chloe_today, [ t("2026-12-13 09:00"), t("2026-12-16 07:00") ], scope: "all_later") }.code
      assert_equal "one_time_for_series", code
    end

    test "the coach picks one of Alex's times and the lesson moves there" do
      r = alex_offers(t("2026-12-13 07:00"), t("2026-12-13 09:00"), t("2026-12-16 07:00"))
      answer(r, starts_at: t("2026-12-16 07:00"))
      assert_equal t("2026-12-16 07:00"), lessons(:alex_next_sunday).reload.starts_at
      assert_equal [ "accepted", t("2026-12-16 07:00"), t("2026-12-16 08:00") ], [ r.reload.status, r.new_starts_at, r.new_ends_at ]
      n = Notification.find_by!(user: users(:alex), kind: "reschedule_accepted")
      assert_equal "2026-12-16T07:00:00+08:00", n.data["starts_at"]
    end

    test "accepting needs one of the times offered; declining doesn't" do
      r = alex_offers(t("2026-12-13 07:00"), t("2026-12-13 09:00"))
      assert_equal "pick_a_time", refusal { answer(r) }.code
      assert_equal "pick_a_time", refusal { answer(r, starts_at: t("2026-12-16 07:00")) }.code
      answer(r, accept: false)
      assert_equal "declined", r.reload.status
      assert_equal t("2026-12-13 10:00"), lessons(:alex_next_sunday).reload.starts_at
    end

    test "a time someone else has taken can't be picked; the others still can" do
      r = alex_offers(t("2026-12-13 07:00"), t("2026-12-13 08:00"), t("2026-12-16 07:00"))   # 8:00 am is Priya's lesson
      assert_equal "time_not_free", refusal { answer(r, starts_at: t("2026-12-13 08:00")) }.code
      assert_equal "waiting", r.reload.status
      answer(r, starts_at: t("2026-12-13 07:00"))
      assert_equal t("2026-12-13 07:00"), lessons(:alex_next_sunday).reload.starts_at
    end

    test "a time too close to pick can't be; the request stays open until its last time can't be picked" do
      r = alex_offers(t("2026-12-13 07:00"), t("2026-12-16 07:00"))
      # The lesson's own start, Sun 13 Dec 10:00 am, is the latest any answer can come.
      assert_equal t("2026-12-13 10:00"), r.answer_by
      at = t("2026-12-13 06:30")   # 7:00 am is less than an hour away
      assert_equal "time_not_free", refusal { answer(r, starts_at: t("2026-12-13 07:00"), at: at) }.code
      answer(r, starts_at: t("2026-12-16 07:00"), at: at)
      assert_equal "accepted", r.reload.status
    end

    test "the deadline timer lapses it only once no time is left to pick" do
      r = alex_offers(t("2026-12-13 07:00"), t("2026-12-16 07:00"))
      Requests::Lapse.new(now: t("2026-12-13 06:00")).call
      assert_equal "waiting", r.reload.status
      Requests::Lapse.new(now: t("2026-12-13 10:00")).call
      assert_equal "lapsed", r.reload.status
      n = Notification.find_by!(user: users(:alex), kind: "reschedule_lapsed")
      assert_equal 2, n.data["times"].size
    end

    test "a booking accepted at one of the times leaves the request open with the others" do
      r = alex_offers(t("2026-12-13 07:00"), t("2026-12-16 07:00"))
      booking = create_request(learner: :marcus, starts_at: t("2026-12-13 07:00"), ends_at: t("2026-12-13 08:00"))
      Requests::AcceptBooking.new(coach, booking, now: now).call
      assert_equal "waiting", r.reload.status
      assert_equal [ false, true ], r.times.map { Answer.free?(r, _1, r.lesson, now: now) }
    end

    test "a booking that takes the last free time declines it, and Alex is told" do
      r = alex_offers(t("2026-12-13 07:00"), t("2026-12-13 08:00"))   # 8:00 am is taken already
      booking = create_request(learner: :marcus, starts_at: t("2026-12-13 07:00"), ends_at: t("2026-12-13 08:00"))
      Requests::AcceptBooking.new(coach, booking, now: now).call
      assert_equal "declined", r.reload.status
      assert Notification.exists?(user: users(:alex), kind: "time_taken", lesson: lessons(:alex_next_sunday))
    end

    test "the Requests list shows each time, and which can't be picked any more" do
      alex_offers(t("2026-12-13 07:00"), t("2026-12-13 08:00"), t("2026-12-16 07:00"))
      entry = Coach::Requests.new(coach).call(now: now)[:requests].find { _1[:kind] == "reschedule" }
      assert_equal [ [ "Sun 13 Dec, 7:00 am", true, nil ], [ "Sun 13 Dec, 8:00 am", false, "No longer free" ], [ "Wed 16 Dec, 7:00 am", true, nil ] ],
                   entry[:times].map { [ _1[:label], _1[:free], _1[:line] ] }
    end

    test "a request with one time has no list of times" do
      create_request(learner: :marcus, starts_at: t("2026-12-14 07:00"), ends_at: t("2026-12-14 08:00"))
      RescheduleRequest.create!(lesson: lessons(:alex_next_sunday), requested_by: users(:alex), scope: "this_lesson",
                                new_starts_at: t("2026-12-13 07:00"), new_ends_at: t("2026-12-13 08:00"), created_at: now)
      entry = Coach::Requests.new(coach).call(now: now)[:requests].find { _1[:kind] == "reschedule" }
      assert_nil entry[:times]
    end

    test "the lesson page lists the times the coach offered while Lisa picks" do
      propose(:chloe_today, [ t("2026-12-13 09:00"), t("2026-12-16 07:00") ])
      details = Coach::LessonDetails.new(coach, lessons(:chloe_today).reload, now: now).call
      assert_equal [ "Sun 13 Dec, 9:00 am", "Wed 16 Dec, 7:00 am" ], details[:reschedule][:times].map { _1[:label] }
      assert_includes details[:reschedule][:lines], "Lisa picks one of the 2 times you offered."
    end

    test "a holiday over one of the times keeps the request; over all of them, declines it" do
      # Alex's lesson is on Sun 13 Dec; a holiday over that day cancels the lesson itself, so these
      # holidays start the day after.
      r = alex_offers(t("2026-12-14 07:00"), t("2026-12-16 07:00"))
      preview = Coach::HolidayPreview.new(coach, starts_on: Date.new(2026, 12, 16), ends_on: Date.new(2026, 12, 16), now: now)
      assert_not_includes preview.send(:declined_requests), r
      both = Coach::HolidayPreview.new(coach, starts_on: Date.new(2026, 12, 14), ends_on: Date.new(2026, 12, 16), now: now)
      assert_includes both.send(:declined_requests), r
    end
  end
end
