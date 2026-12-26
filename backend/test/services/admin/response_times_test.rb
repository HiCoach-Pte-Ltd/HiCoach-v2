require "test_helper"

# How long people take to answer, for the admin panel (Joshua, 9 Dec 2026).
module Admin
  class ResponseTimesTest < ActiveSupport::TestCase
    def coach = coach_profiles(:daniel)

    test "bookings: the typical answer, the slowest 1 in 10 and those nobody answered" do
      [ 15, 45, 120 ].each_with_index do |minutes, i|
        lesson = create_request(learner: :marcus, starts_at: t("2027-01-0#{i + 5} 07:00"), ends_at: t("2027-01-0#{i + 5} 08:00"),
                                created_at: t("2026-12-11 11:00"))
        travel_to(t("2026-12-11 11:00") + minutes.minutes) { Requests::AcceptBooking.new(coach, lesson, now: Time.current).call }
      end
      lapsed = create_request(learner: :priya, starts_at: t("2027-01-08 07:00"), ends_at: t("2027-01-08 08:00"), created_at: t("2026-12-11 11:00"))
      Cancellation.create!(lesson: lapsed, reason: "no_answer_from_coach", inside_window: false, cancelled_at: t("2026-12-12 11:00"))

      bookings = ResponseTimes.new(now: t("2026-12-14 12:00")).overall[:bookings]
      assert_equal [ 4, 3, 45 * 60, 120 * 60, 1, 25 ],
                   [ bookings.count, bookings.answered, bookings.typical, bookings.slowest, bookings.missed, bookings.missed_share ]

      busiest, figures = ResponseTimes.new(now: t("2026-12-14 12:00")).by_coach.first
      assert_equal [ coach.user, 4 ], [ busiest, figures[:bookings].count ]
    end

    test "one coach's bookings: a weekly request counts once, its first answer counts, and one that expired is missed" do
      series = recurring_series(:chloe_saturdays)
      ask = lambda do |answers, day, **more|
        lesson = create_request(learner: :marcus, starts_at: t("2027-01-#{day} 07:00"), ends_at: t("2027-01-#{day} 08:00"), created_at: t("2026-12-11 11:00"), **more)
        answers.each { |kind, at| LessonEvent.record!(lesson, kind, at: t("2026-12-11 #{at}")) }
      end
      ask.({ "declined" => "11:20", "accepted" => "11:50" }, "05")
      ask.({ "expired" => "13:00" }, "06")
      ask.({}, "07")
      %w[09 16].each { |day| ask.({ "accepted" => "11:40" }, day, recurring_series: series, series_usual_starts_at: t("2027-01-#{day} 07:00")) }

      times = ResponseTimes.bookings_of(coach, range: t("2026-12-11 00:00")..t("2026-12-12 00:00"), now: t("2026-12-14 12:00"))
      assert_equal [ 4, 2, 20 * 60, 40 * 60, 1 ], [ times.count, times.answered, times.typical, times.slowest, times.missed ]
      other = ResponseTimes.bookings_of(coach_profiles(:new_coach), range: t("2026-12-11 00:00")..t("2026-12-12 00:00"), now: t("2026-12-14 12:00"))
      assert_equal 0, other.count
    end

    test "cancellations: how long until the other side saw it" do
      lesson = create_confirmed(learner: :priya, starts_at: t("2026-12-20 08:00"), ends_at: t("2026-12-20 09:00"))
      travel_to(t("2026-12-12 11:00")) do
        Lessons::CancelByCoach.new(coach, lesson, reason: "other", scope: "this_lesson", now: Time.current, note: "Court closed").call
      end
      travel_to(t("2026-12-12 11:40")) { LessonEvent.seen!(lesson.reload, users(:priya)) }

      cancellations = ResponseTimes.new(now: t("2026-12-14 12:00")).overall[:cancellations]
      assert_equal [ 1, 1, 40 * 60 ], [ cancellations.count, cancellations.answered, cancellations.typical ]
    end

    test "cancellations: each is matched with its own first opening after it, never one from before or of another" do
      lessons = (20..22).map { |day| create_confirmed(learner: :priya, starts_at: t("2026-12-#{day} 08:00"), ends_at: t("2026-12-#{day} 09:00")) }
      note = ->(lesson, kind, at) { LessonEvent.record!(lesson, kind, at: t(at), user: users(:priya)) }
      lessons.each { note.(_1, "cancelled", "2026-12-12 11:00") }
      note.(lessons[0], "seen", "2026-12-12 10:00") # from an earlier time it was cancelled
      note.(lessons[0], "seen", "2026-12-12 11:50")
      note.(lessons[0], "seen", "2026-12-12 11:20")
      note.(lessons[1], "seen", "2026-12-12 11:30")

      cancellations = ResponseTimes.new(now: t("2026-12-14 12:00")).overall[:cancellations]
      assert_equal [ 3, 2, 20 * 60, 30 * 60 ], [ cancellations.count, cancellations.answered, cancellations.typical, cancellations.slowest ]
    end

    test "links: a declined link counts as answered" do
      CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
      params = ActionController::Parameters.new(student: { new: true },
                                                starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: false,
                                                place_chosen_by: "coach", location_name: "Condo court", court_booker: "student")
      link = travel_to(t("2026-12-12 11:00")) { LessonLinks::Create.new(coach, params, now: Time.current).call }
      travel_to(t("2026-12-12 11:30")) { LessonLinks::Decline.new(link, users(:lisa), now: Time.current).call }

      links = ResponseTimes.new(now: t("2026-12-14 12:00")).overall[:links]
      assert_equal [ 1, 1, 30 * 60, 0 ], [ links.count, links.answered, links.typical, links.missed ]
    end

    test "nothing yet" do
      figure = ResponseTimes.new(now: t("2026-12-14 12:00")).overall[:links]
      assert_equal [ 0, nil, 0 ], [ figure.count, figure.typical, figure.missed_share ]
    end
  end
end
