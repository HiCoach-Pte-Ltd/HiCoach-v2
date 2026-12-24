require "test_helper"

module Coach
  # The booking page, the students and the weather on "Stats" (spec, "Coach insights" and "Earnings
  # dashboard"). Sat 12 Dec 2026, 8:45 am; Ben has nothing in the sample data.
  class StatsPageInsightsTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:new_coach)
    def stats(period = nil) = StatsPage.new(coach, period: period, now: now).call

    def lesson(starts, learner: :marcus, status: "completed", **attributes)
      create_confirmed(learner: learner, starts_at: t(starts), ends_at: t(starts) + 1.hour, coach_profile: coach, status: status, **attributes)
    end

    def view(at, visitor: SecureRandom.uuid) = coach.booking_page_views.create!(visitor: visitor, viewed_at: t(at))

    test "nobody has opened the booking page" do
      assert_equal({ rows: [], note: "This fills in when someone opens your booking page." }, stats[:booking_page])
      view("2026-11-10 10:00")
      assert_equal "No one opened it this month.", stats[:booking_page][:note]
    end

    test "views, people, bookings asked for and bookings made" do
      lisa = SecureRandom.uuid
      3.times { view("2026-12-02 10:00", visitor: lisa) }
      view("2026-12-03 10:00")
      ask = ->(starts, at) { create_request(learner: :marcus, starts_at: t(starts), ends_at: t(starts) + 1.hour, coach_profile: coach, created_at: t(at)) }
      ask["2027-01-04 07:00", "2026-12-01 09:00"] # before the first view that was counted
      accepted = ask["2027-01-05 07:00", "2026-12-02 11:00"]
      LessonEvent.record!(accepted, "accepted", at: t("2026-12-02 12:00"), user: coach.user)
      ask["2027-01-06 07:00", "2026-12-03 11:00"]
      page = stats[:booking_page]
      assert_equal [ [ "Views", "from 2 people", "4", 100 ], [ "Asked to book", nil, "2", 50 ], [ "Booked", nil, "1", 25 ] ], page[:rows].map(&:values)
      assert_equal "Counted from 2 Dec 2026. Your own visits don't count.", page[:note]
    end

    test "a weekly lesson asked for is one booking, and a lesson the coach made is none" do
      view("2026-12-02 10:00")
      series = RecurringSeries.create!(coach_profile: coach, sport: sports(:tennis), learner: learners(:marcus), payer: users(:marcus), weekday: 1,
                                       start_minute: 420, duration_minutes: 60, starts_on: "2027-01-04", status: "waiting_for_coach", rate_cents: 8000)
      [ "2027-01-04 07:00", "2027-01-11 07:00" ].each do |starts|
        create_request(learner: :marcus, starts_at: t(starts), ends_at: t(starts) + 1.hour, coach_profile: coach, recurring_series: series,
                       series_usual_starts_at: t(starts), created_at: t("2026-12-03 09:00"))
      end
      lesson("2026-12-20 17:00", status: "confirmed", created_at: t("2026-12-03 10:00"))
      assert_equal [ [ "Views", "1" ], [ "Asked to book", "1" ], [ "Booked", "0" ] ], stats[:booking_page][:rows].map { _1.values_at(:label, :line) }
    end

    test "new and returning students" do
      assert_nil stats[:students]
      lesson("2026-11-10 17:00")
      lesson("2026-12-01 17:00")
      lesson("2026-12-02 17:00", learner: :priya)
      lesson("2026-12-03 17:00", learner: :priya)
      lesson("2026-12-20 17:00", learner: :alex, status: "confirmed")
      assert_equal({ new: 1, returning: 1, note: nil, packages: nil }, stats[:students])
      assert_equal [ 1, 0 ], stats("2026-11")[:students].values_at(:new, :returning)
      assert_nil stats("all")[:students], "everyone is new once"
    end

    test "new and returning students says that classes aren't counted, to a coach who taught one in the period" do
      lesson("2026-11-10 17:00")
      lesson("2026-12-01 17:00")
      group_class = lambda do |starts|
        GroupClass.create!(coach_profile: coach, sport: sports(:tennis), title: "Clinic", starts_at: t(starts), ends_at: t(starts) + 1.hour,
                           location_name: "Kallang Tennis Centre", capacity: 4, min_students: 1, rates: (1..4).to_h { [ _1.to_s, 6000 ] })
      end
      done = group_class["2026-12-05 09:00"]
      group_class["2026-12-19 09:00"].places.create!(learner: learners(:priya), payer: users(:priya), status: "confirmed")
      assert_nil stats[:students][:note], "nobody came to the first, and the second is still to come"
      done.places.create!(learner: learners(:priya), payer: users(:priya), status: "confirmed")
      assert_equal "Lessons only: students in your group classes aren't counted here.", stats[:students][:note]
      assert_nil stats("2026-11")[:students][:note]
    end

    test "packages bought again within 30 days of the last lesson" do
      package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 2, price_cents: 16_000)
      buy = lambda do |who, at|
        purchase = PackagePurchase.create!(package: package, coach_profile: coach, sport: sports(:tennis), payer: users(who), hours: 2,
                                           price_cents: 16_000, expiry_weeks: 52, payout: "per_lesson")
        ::Packages::Buy.grant(purchase, charged_cents: 0, now: t(at))
      end
      use = lambda do |who, *days|
        days.each { |day| lesson("#{day} 17:00", learner: who, status: "confirmed").update!(status: "completed") }
      end
      travel_to now
      %i[marcus priya ravi_nair].each { buy[_1, "2026-09-01 10:00"] }
      use[:marcus, "2026-10-01", "2026-10-05"]
      use[:priya, "2026-10-01", "2026-10-06"]
      use[:ravi_nair, "2026-12-01", "2026-12-02"]
      buy[:marcus, "2026-10-20 10:00"]
      assert_equal({ label: "Packages bought again", line: "1 of 2", note: "Within 30 days of finishing the last one" }, stats("2026-10")[:students][:packages])
      assert_nil stats[:students][:packages], "Ravi Nair has until 1 January"

      # Marcus's first package was finished on 5 Oct at 6:00 pm.
      again = PackagePurchase.where(payer: users(:marcus)).order(:paid_at).last
      { "2026-11-04 18:00" => "1 of 2", "2026-11-04 18:01" => "0 of 2" }.each do |bought, line|
        again.update_columns(paid_at: t(bought))
        assert_equal line, stats("2026-10")[:students][:packages][:line]
      end
    end

    test "what weather took, by time of day, over the months the graphs draw" do
      assert_nil stats[:weather]
      [ "2026-12-01 09:00", "2026-12-02 14:00", "2026-11-03 16:00" ].each do |starts|
        Cancellation.create!(lesson: lesson(starts, status: "cancelled"), reason: "weather", inside_window: false, cancelled_at: now)
      end
      Cancellation.create!(lesson: lesson("2026-12-04 18:00", status: "cancelled"), reason: "student", inside_window: false, cancelled_at: now)
      CoachEarning.create!(coach_profile: coach, amount_cents: 100, source: "lesson_charge", earned_at: t("2026-11-01 10:00"))
      weather = stats[:weather]
      assert_equal "Nov 2026 to Dec 2026", weather[:note]
      assert_equal [ [ "Morning", "before 12 pm", "-S$76.12", "1 lesson", 50 ], [ "Afternoon", "12 pm to 5 pm", "-S$152.24", "2 lessons", 100 ],
                     [ "Evening", "after 5 pm", "None", "0 lessons", 0 ] ], weather[:rows].map(&:values)
    end
  end
end
