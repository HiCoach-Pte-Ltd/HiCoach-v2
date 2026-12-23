require "test_helper"

module Coach
  # Travel once a month for each coach (TravelOnce). Sat 12 Dec 2026, 8:45 am.
  class TravelOnceTest < ActiveSupport::TestCase
    setup do
      home, court = %w[home court].map { Place.create!(google_place_id: "ChIJ#{_1}0000", address: _1) }
      coach.update!(trips_start_place: home)
      [ "2026-11-10 09:00", "2026-12-07 09:00" ].each do |starts|
        create_confirmed(learner: :marcus, starts_at: t(starts), ends_at: t(starts) + 1.hour, coach_profile: coach, status: "completed", place: court)
      end
    end

    def coach = coach_profiles(:new_coach)
    def once(at = "2026-12-12 08:45", period: nil) = TravelOnce.new(coach, period: period, now: t(at))

    test "it can be asked once, and again from the 1st of the next month" do
      with_trips do |google|
        assert_equal({ period: "2026-12", ready: true, figures: nil, opens: nil, line: "For December 2026. You can do this once a month, and the figures go when you close the app." }, once.call)
        assert_empty google.asked, "looking whether it can be asked costs nothing"
        answer = once.look!
        assert_equal [ false, "7 km" ], [ answer[:ready], answer[:figures][:distance][:line] ]
        assert_equal "You can do this again from 1 January. The figures go when you close the app.", answer[:line]

        later = once("2026-12-31 23:59")
        assert_equal [ false, "You worked out your travel on 12 Dec. You can do it again from 1 January." ], later.call.values_at(:ready, :line)
        assert_raises(TravelOnce::Used) { later.look! }
        assert_raises(TravelOnce::Used, "another period is another look") { once(period: "2026-11").look! }
        assert_equal 1, google.asked.size
        assert once("2027-01-01 00:00", period: "2026-12").call[:ready]
      end
    end

    test "an answer that never arrived can be asked for again within 10 minutes" do
      with_trips do
        once.look!
        assert once("2026-12-12 08:54").call[:ready]
        assert once("2026-12-12 08:54").look![:figures]
        assert_raises(TravelOnce::Used) { once("2026-12-12 08:56").look! }
      end
    end

    test "each coach has their own" do
      with_trips { once.look! }
      assert_empty coach_profiles(:daniel).travel_looks
    end

    test "the look isn't used when Google doesn't answer, or when its free requests are gone" do
      with_trips do |google|
        google.down = true
        assert_raises(Trips::Unavailable) { once.look! }
        google.down = false
        RouteRequestCount.add(Travel::FREE_REQUESTS)
        assert_raises(Trips::NoneLeft) { once.look! }
        assert_empty google.asked
      end
      # Later than an answer that never arrived can be asked for again, and for another period.
      assert once("2026-12-12 09:00", period: "2026-11").call[:ready]
    end

    test "with no trip to measure it says why, and nothing is used" do
      coach.trip_starts.delete_all
      assert_equal [ false, "To see this, pick where your trips start in Settings.", "trips_start", nil ],
                   once.call.values_at(:ready, :line, :opens, :figures)
      assert_equal once.call, once.look!
      assert_empty coach.travel_looks
    end

    test "the period in words" do
      lines = %w[3m 12m 2026 all].map { once(period: _1).call[:line][/\AFor [^.]+/] }
      assert_equal [ "For the last 3 months", "For the last 12 months", "For 2026", "For all time" ], lines
    end
  end
end
