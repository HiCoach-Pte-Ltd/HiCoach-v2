require "test_helper"

module Coach
  class HolidayPreviewTest < ActiveSupport::TestCase
    # Sat 12 Dec 2026, 8:45 am.
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)

    def preview(starts_on, ends_on, now: self.now)
      HolidayPreview.new(coach, starts_on: Date.iso8601(starts_on), ends_on: Date.iso8601(ends_on), now: now).call
    end

    # The 24 - 27 Dec state: no holiday yet, so Series::Extend makes Sarah Chen's Thu 24 Dec and Chloe's Sat 26 Dec lessons.
    def without_the_christmas_holiday
      coach_holidays(:daniel_christmas).destroy!
      SeriesWeek.delete_all
      # Chloe's lessons are paid with Lisa's credit: an hour of it for the week Extend makes.
      give_credit(users(:lisa), 60)
      RecurringSeries.where(status: "active").find_each { Series::Extend.new(_1, now: now).call }
    end

    test "the Holiday-review board, Thu 24 - Sun 27 Dec" do
      without_the_christmas_holiday
      p = preview("2026-12-24", "2026-12-27")
      assert_equal [ "Sarah Chen", "Chloe" ], p[:lessons].map { _1.dig(:lesson, :learner_name) }
      assert_equal [ "Lessons resume Thu 31 Dec.", "Chloe's lessons resume Sat 2 Jan." ], p[:students].map { _1[:line] }
      assert_equal [ "Sarah Chen", "Lisa Moh, for Chloe" ], p[:students].map { _1[:name] }
      assert_equal "No penalty: every lesson is more than 24 hours away.", p[:what_happens].first
      assert_equal [ "Sarah isn't charged. Nothing is taken from the card." ], p[:lessons].first[:outcome]
      assert_equal [ "1 h of credit goes back to Lisa's credits." ], p[:lessons].last[:outcome]
      assert_equal [ false, false ], p[:lessons].map { _1[:within_24_hours] }
      assert_equal [ "No penalty: every lesson is more than 24 hours away.",
                     "The lessons leave your Google Calendar and your students'.",
                     "Your hours are blocked Thu 24 – Sun 27 Dec, so no one can book them." ], p[:what_happens]
      assert_equal [ 4, "2026-12-12T08:45:00+08:00", { count: 0, line: nil }, nil ], p.values_at(:days, :set_at, :requests, :done)
      assert_nil p.fetch(:warning)
    end

    test "the short-notice board: set Sun 13 Dec 8:00 pm for Mon 14 - Wed 16 Dec" do
      create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-16 08:00"), ends_at: t("2026-12-16 09:00"), reserved_credit_minutes: 60)
      p = preview("2026-12-14", "2026-12-16", now: t("2026-12-13 20:00"))
      assert_equal [ "Ravi gets the lesson back as 1 h of credit.", "You get 1 penalty point." ], p[:lessons].first[:outcome]
      assert_equal [ "1 h of credit goes back to Lisa's credits.", "No penalty: more than 24 hours away." ], p[:lessons].last[:outcome]
      assert_equal [ true, false ], p[:lessons].map { _1[:within_24_hours] }
      assert_equal [ "Lessons resume Mon 21 Dec.", "Chloe's lessons carry on Sat 19 Dec." ], p[:students].map { _1[:line] }
      assert_equal "2 requests in these dates are declined: James Wu and Priya Lim.", p.dig(:requests, :line)
      assert_equal 2, p.dig(:requests, :count)
      assert_equal [ "The lessons leave your Google Calendar and your students'.",
                     "Your hours are blocked Mon 14 – Wed 16 Dec, so no one can book them." ], p[:what_happens]
    end

    test "a holiday beyond the created weeks lists the series weeks it skips" do
      p = preview("2027-02-01", "2027-02-07")
      ravi = p[:lessons].find { _1.dig(:lesson, :learner_name) == "Ravi Nair" }
      assert_nil ravi.dig(:lesson, :id)
      assert_equal [ "Skipped. Nothing is charged." ], ravi[:outcome]
      assert_equal [ "2027-02-01T19:00:00+08:00", false ], [ ravi.dig(:lesson, :starts_at), ravi[:within_24_hours] ]
      assert_equal [ "Ravi Nair", "Sarah Chen", "Chloe" ], p[:lessons].map { _1.dig(:lesson, :learner_name) }
      assert_nil p[:what_happens].find { _1.start_with?("No penalty") }
      assert_equal 3, p[:students].size
    end

    test "a week already skipped, or whose lesson is not open, is not listed" do
      SeriesWeek.create!(recurring_series: recurring_series(:ravi_mondays), usual_starts_at: t("2027-02-01 19:00"), status: "skipped", reason: "student_holiday")
      p = preview("2027-02-01", "2027-02-01")
      assert_empty p[:lessons]
      assert_equal 1, p[:days]
    end

    test "a one-off lesson only: carries on at the next lesson, and with none the dates alone" do
      create_confirmed(learner: :marcus, starts_at: t("2026-12-14 07:00"), ends_at: t("2026-12-14 08:00"))
      p = preview("2026-12-14", "2026-12-14")
      marcus = p[:students].find { _1[:name] == "Marcus Tan" }
      assert_equal "Gets your holiday dates.", marcus[:line]
      create_confirmed(learner: :marcus, starts_at: t("2026-12-30 07:00"), ends_at: t("2026-12-30 08:00"))
      p = preview("2026-12-14", "2026-12-14")
      assert_equal "Marcus's lessons carry on Wed 30 Dec.", p[:students].find { _1[:name] == "Marcus Tan" }[:line]
    end

    test "a holiday longer than one month says its length, in case the dates were a slip, and one of over 1 year is refused" do
      assert_nil preview("2027-03-01", "2027-03-31")[:warning], "exactly one month"
      assert_equal "This holiday is more than 1 month long (32 days). Is that right?", preview("2027-03-01", "2027-04-01")[:warning]
      assert_equal "This holiday is 3 months long. Is that right?", preview("2027-03-01", "2027-05-31")[:warning]
      assert_equal "This holiday is more than 2 months long (75 days). Is that right?", preview("2027-03-01", "2027-05-14")[:warning]
      assert_equal "This holiday is more than 12 months long (367 days). Is that right?", preview("2027-03-01", "2028-03-01")[:warning]
    refused = assert_raises(::Requests::Refused) { preview("2027-03-01", "2028-03-02") }
    assert_equal [ "invalid_date", "A holiday can last up to 1 year. Pick an earlier last day." ], [ refused.code, refused.message ]
    end

    test "a lesson that overlaps the dates from the night before is listed; one that ends as they start is not" do
      create_confirmed(learner: :marcus, starts_at: t("2026-12-13 23:30"), ends_at: t("2026-12-14 00:30"))
      create_confirmed(learner: :alex, starts_at: t("2026-12-13 22:00"), ends_at: t("2026-12-14 00:00"))
      p = preview("2026-12-14", "2026-12-14")
      assert_equal [ "2026-12-13T23:30:00+08:00", "2026-12-14T19:00:00+08:00" ], p[:lessons].map { _1.dig(:lesson, :starts_at) }
    end

    test "a lesson that has started is left out" do
      create_confirmed(learner: :marcus, starts_at: t("2026-12-12 08:00"), ends_at: t("2026-12-12 09:00"))
      p = preview("2026-12-12", "2026-12-12")
      assert_equal [ "2026-12-12T09:00:00+08:00", "2026-12-12T11:00:00+08:00" ], p[:lessons].map { _1.dig(:lesson, :starts_at) }
    end

    test "a lesson exactly 24 hours away gets no point" do
      p = preview("2026-12-14", "2026-12-14", now: t("2026-12-13 19:00"))
      assert_equal [ false ], p[:lessons].map { _1[:within_24_hours] }
    end

    test "one request is named in the singular" do
      lessons(:priya_request).update!(status: "declined")
      p = preview("2026-12-14", "2026-12-16")
      assert_equal({ count: 1, line: "1 request in these dates is declined: James Wu." }, p[:requests])
    end

    test "a student's request to move a lesson into the dates is counted and named with the bookings, a coach proposal is not" do
      reschedule_requests(:alex_moves_sunday).update!(new_starts_at: t("2026-12-15 07:00"), new_ends_at: t("2026-12-15 08:00"))
      RescheduleRequest.create!(lesson: lessons(:priya_next_sunday), requested_by: coach.user, scope: "this_lesson", status: "waiting",
                                new_starts_at: t("2026-12-16 09:00"), new_ends_at: t("2026-12-16 10:00"))
      p = preview("2026-12-14", "2026-12-16")
      assert_equal "3 requests in these dates are declined: James Wu, Priya Lim, and Alex Tan.", p.dig(:requests, :line)
      assert_equal 3, p.dig(:requests, :count)
    end

    test "refusals" do
      assert_equal "invalid_date", refusal { HolidayPreview.new(coach, starts_on: Date.new(2026, 12, 11), ends_on: Date.new(2026, 12, 14), now: now).call }
      assert_equal "invalid_date", refusal { HolidayPreview.new(coach, starts_on: Date.new(2026, 12, 16), ends_on: Date.new(2026, 12, 14), now: now).call }
      assert_equal "invalid_date", refusal { HolidayPreview.new(coach, starts_on: "2026-12-16", ends_on: Date.new(2026, 12, 18), now: now).call }
      assert_equal "holiday_overlaps", refusal { preview("2026-12-27", "2026-12-28") }
      assert_nil refusal { preview("2026-12-12", "2026-12-12") }, "today is allowed"
    end

    def refusal
      yield
      nil
    rescue ::Requests::Refused => e
      e.code
    end
  end
end
