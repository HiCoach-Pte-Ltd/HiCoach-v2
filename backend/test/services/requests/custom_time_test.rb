require "test_helper"

module Requests
  # A custom time on the booking page (spec, "A custom time, 11 Dec 2026"). Sat 12 Dec 2026 8:45 am:
  # Daniel teaches tennis at S$80 an hour. His weekly hours have no Friday; on Sun 13 Dec Priya has
  # 8:00 am and Alex 10:00 am; his Google Calendar is busy Tue 15 Dec 7:00 to 9:00 pm; Chloe has
  # Saturdays at 11:00 am every week; 24 to 27 Dec is his holiday.
  class CustomTimeTest < ActiveSupport::TestCase
    setup { CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000) }

    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)

    def book(day, starts, minutes, by: :marcus, **options)
      Book.new(users(by), coach, times: [], now: now, custom: { day: day, starts: starts, minutes: minutes }, **options).call
    end

    def refusal(*time, **options) = assert_raises(Refused) { book(*time, **options) }

    def check(day, starts, minutes) = CustomTime.read(day: day, starts: starts, minutes: minutes).check(coach, now: now)

    def outside_hours_line(lesson)
      Coach::Requests.new(coach).call(now: now)[:requests].find { _1[:id] == lesson.id }[:outside_hours_line]
    end

    test "outside the weekly hours: one lesson at the hourly rate for its minutes, which the coach accepts like any booking" do
      lesson = book("2026-12-18", "06:00", "75").lessons.sole
      assert_equal [ t("2026-12-18 06:00"), t("2026-12-18 07:15"), 75, 10_000 ],
                   [ lesson.starts_at, lesson.ends_at, lesson.duration_minutes, lesson.price_cents ]
      assert_equal [ "waiting_for_coach", "student_booking" ], [ lesson.status, lesson.created_via ]
      assert_equal 1, Notification.where(kind: "booking_requested", lesson: lesson).count
      assert_equal "Outside your weekly hours", outside_hours_line(lesson)

      AcceptBooking.new(coach, lesson, now: now + 1.hour).call
      assert_equal "confirmed", lesson.reload.status
    end

    test "inside the weekly hours the coach's request says nothing about hours" do
      # Wed 16 Dec, hours 7:00 to 10:00 am.
      lesson = book("2026-12-16", "07:15", "45").lessons.sole
      assert_equal [ t("2026-12-16 07:15"), t("2026-12-16 08:00") ], [ lesson.starts_at, lesson.ends_at ]
      assert_nil outside_hours_line(lesson)
      # Over the end of a block of hours is outside them.
      assert_equal "Outside your weekly hours", outside_hours_line(book("2026-12-16", "09:30", "60", by: :alex).lessons.sole)
    end

    test "it can't clash with a lesson, a class, a weekly time, a holiday or Google Calendar busy time" do
      group_class = GroupClass.create!(coach_profile: coach, sport: sports(:tennis), starts_at: t("2026-12-18 15:00"),
                                       ends_at: t("2026-12-18 16:00"), location_name: "Kallang Tennis Centre", capacity: 4,
                                       min_students: 2, rates: { "2" => 6000, "3" => 5000, "4" => 5500 })
      GroupClassPlace.create!(group_class: group_class, learner: learners(:alex), payer: users(:alex))
      {
        "Priya's lesson" => [ "2026-12-13", "07:45", "30" ],
        "a class with a student in it" => [ "2026-12-18", "15:30", "60" ],
        "Chloe's Saturdays, in a week not made yet" => [ "2027-01-09", "10:30", "60" ],
        "the holiday" => [ "2026-12-24", "12:00", "60" ],
        "Google Calendar busy time" => [ "2026-12-15", "18:30", "60" ]
      }.each do |what, time|
        assert_equal :taken, check(*time), what
        assert_equal "slot_not_offered", refusal(*time).code, what
      end
      assert_empty Lesson.where(payer: users(:marcus), status: "waiting_for_coach")
    end

    test "with no Google Calendar connected only what is in HiCoach is checked" do
      calendar_connections(:daniel).destroy
      assert_equal t("2026-12-15 18:30"), book("2026-12-15", "18:30", "60").lessons.sole.starts_at
    end

    # Sun 13 Dec: Priya 8:00 to 9:00 am and Alex 10:00 to 11:00 am; 15 minutes of travel.
    test "the coach's travel time before and after a lesson still applies" do
      coach.update!(travel_minutes: 15)
      assert_equal "slot_not_offered", refusal("2026-12-13", "07:00", "60").code, "ends as Priya's starts"
      assert_equal "slot_not_offered", refusal("2026-12-13", "09:00", "30").code, "starts as Priya's ends"
      assert_equal t("2026-12-13 06:45"), book("2026-12-13", "06:45", "60").lessons.sole.starts_at
      assert_equal t("2026-12-13 09:15"), book("2026-12-13", "09:15", "30", by: :alex).lessons.sole.starts_at
    end

    test "starts and ends go in 15-minute steps, and a lesson is 30 minutes to 2 hours on one day" do
      assert_equal 30, book("2026-12-18", "10:00", "30").lessons.sole.duration_minutes
      assert_equal 120, book("2026-12-18", "12:00", 120).lessons.sole.duration_minutes
      [ [ "2026-12-18", "06:10", "60" ], [ "2026-12-18", "06:00", "20" ], [ "2026-12-18", "06:00", "135" ],
        [ "2026-12-18", "06:00", "50" ], [ "2026-12-18", "23:15", "60" ], [ "2026-02-30", "06:00", "60" ],
        [ "18 Dec", "06:00", "60" ], [ "2026-12-18", "6 am", "60" ], [ nil, nil, nil ] ].each do |time|
        error = refusal(*time)
        assert_equal [ "book_custom_time", "Pick a custom time in 15-minute steps, 30 minutes to 2 hours long, for one lesson." ],
                     [ error.code, error.message ], time.inspect
        assert_equal 422, error.http_status
      end
    end

    test "the coach's minimum notice, and a time that has started" do
      assert_equal "slot_not_offered", refusal("2026-12-12", "08:30", "60").code
      coach.update!(minimum_notice_hours: 24)
      assert_equal :too_soon, check("2026-12-12", "21:00", "60")
      assert_equal "slot_not_offered", refusal("2026-12-13", "06:00", "60").code
      assert_equal t("2026-12-13 12:00"), book("2026-12-13", "12:00", "60").lessons.sole.starts_at
    end

    test "4 weeks ahead and no further" do
      assert_equal t("2027-01-09 06:00"), book("2027-01-09", "06:00", "60").lessons.sole.starts_at
      assert_equal :too_far, check("2027-01-10", "06:00", "60")
      assert_equal "slot_not_offered", refusal("2027-01-10", "06:00", "60").code
    end

    test "a coach who turned custom times off takes none" do
      coach.update!(custom_times: false)
      error = refusal("2026-12-18", "06:00", "60")
      assert_equal [ "book_custom_off", 409 ], [ error.code, error.http_status ]
      assert_empty Lesson.where(payer: users(:marcus), status: "waiting_for_coach")
    end

    test "the same time asked for twice; someone else can still ask for it" do
      book("2026-12-18", "06:00", "60")
      assert_equal "book_asked_already", refusal("2026-12-18", "06:30", "60").code
      assert_equal 1, book("2026-12-18", "06:00", "60", by: :alex).lessons.size
    end

    test "a custom time is one lesson, never weekly, and isn't sent with starts" do
      assert_equal "book_custom_time", refusal("2026-12-18", "06:00", "60", repeat: "1").code
      error = assert_raises(Refused) do
        Book.new(users(:marcus), coach, times: [ t("2026-12-13 09:00") ], now: now,
                                        custom: { day: "2026-12-18", starts: "06:00", minutes: "60" }).call
      end
      assert_equal "book_custom_time", error.code
      assert_empty RecurringSeries.where(payer: users(:marcus))
    end

    test "credit pays it by its minutes, and the card the rest" do
      give_credit(users(:marcus), 60)
      give_card(users(:marcus))
      with_payments do |fake|
        lesson = book("2026-12-16", "11:00", "75").lessons.sole
        assert_equal [ 60, 2000 ], [ lesson.reload.reserved_credit_minutes, lesson.card_payments.sole.amount_cents ]
        assert_equal [ 2000 ], fake.held.map(&:last)
      end
    end
  end
end
