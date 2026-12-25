require "test_helper"

module Holidays
  # Removing a coach holiday or changing its dates (spec, "Decisions from the plan review", 7 Dec 2026).
  # Daniel's Christmas holiday (Thu 24 - Sun 27 Dec) skips Sarah Chen's Thursday and Chloe's Saturday
  # weeks, before their lessons were made.
  class ChangeTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)
    def christmas = coach_holidays(:daniel_christmas)

    def change(holiday = christmas, now: self.now, starts_on: nil, ends_on: nil)
      Change.new(holiday, now: now, starts_on: starts_on && Date.iso8601(starts_on), ends_on: ends_on && Date.iso8601(ends_on))
    end

    def set(starts_on, ends_on, now: self.now)
      Set.new(coach, starts_on: Date.iso8601(starts_on), ends_on: Date.iso8601(ends_on), now: now).call
      CoachHoliday.find_by!(coach_profile: coach, starts_on: starts_on)
    end

    def lesson_at(text) = Lesson.find_by(coach_profile: coach, starts_at: t(text))

    test "removing a holiday that has not started brings its series weeks back and tells each payer once" do
      result = change.call
      refute CoachHoliday.exists?(christmas.id)
      assert_equal [ "confirmed", "confirmed" ], [ lesson_at("2026-12-24 18:00").status, lesson_at("2026-12-26 11:00").status ]
      refute SeriesWeek.exists?(usual_starts_at: [ t("2026-12-24 18:00"), t("2026-12-26 11:00") ])
      note = Notification.find_by!(user: users(:lisa), kind: "coach_holiday_removed")
      assert_equal [ [ "2026-12-26" ], "Daniel Reyes" ], [ note.data["back_dates"], note.data["coach_name"] ]
      assert_equal "Daniel removed the holiday from Thu 24 Dec. Chloe's lesson on Sat 26 Dec is back on.", note.body
      assert_equal 1, Notification.where(user: users(:sarah_chen), kind: "coach_holiday_removed").count
      assert_equal({ "title" => "Holiday removed",
                     "lines" => [ "2 lessons are back on: Sarah, Thu 24 Dec and Chloe, Sat 26 Dec." ],
                     "told" => "Sarah Chen and Lisa Moh have been told", "long" => nil }, result[:done].deep_stringify_keys)
    end

    test "the review changes nothing and says what comes back" do
      review = nil
      assert_no_difference [ "CoachHoliday.count", "SeriesWeek.count", "Lesson.count", "Notification.count" ] do
        review = change.preview
      end
      assert_nil review[:after]
      assert_equal [ "2026-12-24T18:00:00+08:00", "2026-12-26T11:00:00+08:00" ], review[:back].map { _1[:starts_at] }
      assert_equal "2 lessons are back on: Sarah, Thu 24 Dec and Chloe, Sat 26 Dec.", review[:back_line]
      assert_nil review[:staying_line]
      assert_includes review[:what_happens], "Your hours Thu 24 – Sun 27 Dec are open again, so students can book them."
      assert_equal [ { name: "Sarah Chen", line: "Back on Thu 24 Dec." }, { name: "Lisa Moh, for Chloe", line: "Back on Sat 26 Dec." } ],
                   review[:students]
    end

    test "a cancelled series lesson comes back; one less than 24 hours away and a one-off stay cancelled, with the point" do
      holiday = set("2026-12-12", "2026-12-14")
      assert_equal "cancelled", lessons(:ravi_nair_dec_14).reload.status
      points = coach.penalty_points.count
      result = change(holiday, now: t("2026-12-12 09:00")).call
      refute CoachHoliday.exists?(holiday.id), "a holiday that starts today is removed whole"
      ravi = lessons(:ravi_nair_dec_14).reload
      assert_equal [ "confirmed", nil ], [ ravi.status, ravi.cancellation ]
      refute SeriesWeek.exists?(usual_starts_at: t("2026-12-14 19:00"))
      assert_equal [ "cancelled", "cancelled" ], [ lessons(:chloe_today).reload.status, lessons(:alex_next_sunday).reload.status ]
      assert_equal points, coach.penalty_points.count
      assert_includes result[:staying_line], "Chloe, Sat 12 Dec"
      assert_includes result[:staying_line], "Alex, Sun 13 Dec"
      chloe = lessons(:chloe_today)
      assert_equal({ learner_id: chloe.learner_id, payer_id: chloe.payer_id, sport_id: chloe.sport_id },
                   result[:staying].find { _1[:id] == chloe.id }.slice(:learner_id, :payer_id, :sport_id))
      assert_includes result[:what_happens], Coach::HolidayLines::NOTICE_STAYS
    end

    # Chloe's Saturdays at 11:00 am become Fridays for good.
    def chloe_to_fridays(**more)
      Admin::ChangeLesson.call(lessons(:chloe_dec_19), by: users(:daniel), now: Time.current, reason: "Both agreed",
                                                       starts_at: t("2026-12-18 11:00"), scope: "all_later", **more)
    end

    test "a weekly lesson that moved to another day meanwhile comes back on its new day, unless something else has that time" do
      jan_2 = lessons(:chloe_jan_2)
      holiday = travel_to(now) { set("2027-01-02", "2027-01-03") }
      travel_to(now + 1.hour) { chloe_to_fridays }
      new_day = t("2027-01-01 11:00")
      booked = create_confirmed(learner: :marcus, payer: users(:marcus), starts_at: new_day, ends_at: new_day + 1.hour)
      review = change(holiday, now: now + 2.hours).preview
      assert_equal [ [], [ jan_2.id ] ], [ review[:back], review[:staying].map { _1[:id] } ]

      booked.destroy!
      travel_to(now + 2.hours) { change(holiday, now: Time.current).call }
      assert_equal [ "confirmed", new_day ], jan_2.reload.values_at(:status, :starts_at)
      refute SeriesWeek.exists?(usual_starts_at: t("2027-01-02 11:00"))
    end

    test "its new day is in another holiday of the coach's: it stays cancelled, and comes back once that one goes" do
      jan_2 = lessons(:chloe_jan_2)
      holiday = travel_to(now) { set("2027-01-02", "2027-01-03") }
      travel_to(now + 1.hour) { chloe_to_fridays }
      new_year = travel_to(now + 2.hours) { set("2027-01-01", "2027-01-01") }
      review = travel_to(now + 3.hours) { change(holiday, now: Time.current).call }
      assert_equal [ [], [ jan_2.id ] ], [ review[:back], review[:staying].map { _1[:id] } ]
      assert_equal [ "cancelled", new_year ], [ jan_2.reload.status, SeriesWeek.find_by!(usual_starts_at: t("2027-01-02 11:00")).coach_holiday ]

      travel_to(now + 4.hours) { change(new_year.reload, now: Time.current).call }
      assert_equal [ "confirmed", t("2027-01-01 11:00") ], jan_2.reload.values_at(:status, :starts_at)
    end

    test "moved and made longer meanwhile, it comes back as long as it was, so it costs what it did" do
      jan_2 = lessons(:chloe_jan_2)
      holiday = travel_to(now) { set("2027-01-02", "2027-01-03") }
      travel_to(now + 1.hour) { chloe_to_fridays(minutes: 90) }
      travel_to(now + 2.hours) { change(holiday, now: Time.current).call }
      assert_equal [ "confirmed", t("2027-01-01 11:00"), t("2027-01-01 12:00") ], jan_2.reload.values_at(:status, :starts_at, :ends_at)
    end

    test "a lesson link waiting for its student at the new time keeps it" do
      holiday = travel_to(now) { set("2027-01-02", "2027-01-03") }
      travel_to(now + 1.hour) { chloe_to_fridays }
      link = create_confirmed(learner: :marcus, payer: users(:marcus), starts_at: t("2027-01-01 11:00"), ends_at: t("2027-01-01 12:00"),
                              status: "waiting_for_student")
      travel_to(now + 2.hours) { change(holiday, now: Time.current).call }
      assert_equal [ "cancelled", "waiting_for_student" ], [ lessons(:chloe_jan_2).reload.status, link.reload.status ]
    end

    test "a week too far ahead to have a lesson is on again on its new day too" do
      holiday = travel_to(now) { set("2027-01-16", "2027-01-17") }
      travel_to(now + 1.hour) { chloe_to_fridays }
      assert SeriesWeek.exists?(usual_starts_at: t("2027-01-16 11:00"), status: "skipped")
      review = travel_to(now + 2.hours) { change(holiday, now: Time.current).call }
      assert_equal [ "2027-01-15T11:00:00+08:00" ], review[:back].map { _1[:starts_at] }
      refute SeriesWeek.exists?(usual_starts_at: t("2027-01-16 11:00"))
    end

    # Ravi's Monday 28 Dec is moved to this time, for that week alone.
    def ravi_to(time)
      Admin::ChangeLesson.call(lessons(:ravi_nair_dec_28), by: users(:daniel), now: Time.current, reason: "Both agreed", starts_at: t(time))
    end

    test "a time given to somebody else while the student was away is theirs when both holidays go" do
      jan_2, ravi = lessons(:chloe_jan_2), lessons(:ravi_nair_dec_28)
      away = travel_to(now) do
        StudentHolidays::Set.new(users(:lisa), learners: [ learners(:chloe) ], starts_on: Date.new(2027, 1, 2), ends_on: Date.new(2027, 1, 2),
                                               now: Time.current).call.sole
      end
      travel_to(now + 1.hour) { ravi_to("2027-01-02 11:00") }
      holiday = travel_to(now + 2.hours) { set("2027-01-02", "2027-01-03") }
      travel_to(now + 3.hours) { StudentHolidays::Change.new(away.reload, by: users(:lisa), now: Time.current).call }
      assert_equal holiday, jan_2.reload.cancellation.coach_holiday
      review = travel_to(now + 4.hours) { change(holiday, now: Time.current).call }
      assert_equal [ [ ravi.id ], [ jan_2.id ] ], [ review[:back].map { _1[:id] }, review[:staying].map { _1[:id] } ]
      assert_equal [ "confirmed", t("2027-01-02 11:00"), "cancelled" ], [ *ravi.reload.values_at(:status, :starts_at), jan_2.reload.status ]
    end

    test "a time given to somebody else, with a lesson that stands, isn't taken by one handed from a student's holiday" do
      jan_2 = lessons(:chloe_jan_2)
      holiday = travel_to(now) { set("2027-01-02", "2027-01-03") }
      jan_2.reload.cancellation.update!(reason: "student_holiday")
      create_confirmed(learner: :marcus, payer: users(:marcus), starts_at: t("2027-01-02 11:00"), ends_at: t("2027-01-02 12:00"))
      travel_to(now + 1.hour) { change(holiday, now: Time.current).call }
      assert_equal "cancelled", jan_2.reload.status
    end

    test "a weekly lesson's new time that was somebody else's in the same holiday: theirs comes back, and it stays cancelled" do
      jan_2, ravi = lessons(:chloe_jan_2), lessons(:ravi_nair_dec_28)
      travel_to(now) { ravi_to("2027-01-01 11:00") }
      holiday = travel_to(now + 1.hour) { set("2027-01-01", "2027-01-03") }
      travel_to(now + 2.hours) { chloe_to_fridays }
      travel_to(now + 3.hours) { change(holiday, now: Time.current).call }
      assert_equal [ "confirmed", "cancelled" ], [ ravi.reload.status, jan_2.reload.status ]
    end

    test "a lesson already made that the student is away for too comes back once the student's holiday goes" do
      jan_2 = lessons(:chloe_jan_2)
      holiday = travel_to(now) { set("2027-01-02", "2027-01-03") }
      away = travel_to(now + 1.hour) do
        StudentHolidays::Set.new(users(:lisa), learners: [ learners(:chloe) ], starts_on: Date.new(2027, 1, 2), ends_on: Date.new(2027, 1, 2),
                                               now: Time.current).call.sole
      end
      travel_to(now + 2.hours) { change(holiday, now: Time.current).call }
      assert_equal "cancelled", jan_2.reload.status
      done = travel_to(now + 3.hours) { StudentHolidays::Change.new(away.reload, by: users(:lisa), now: Time.current).call }
      assert_equal [ [ jan_2 ], "confirmed" ], [ done.back.map(&:lesson), jan_2.reload.status ]
    end

    test "a week the student is away for too stays skipped, and comes back once the student's holiday goes" do
      away = StudentHolidays::Set.new(users(:lisa), learners: [ learners(:chloe) ], starts_on: Date.new(2026, 12, 26),
                                                    ends_on: Date.new(2026, 12, 26), now: now).call.sole
      result = change(now: now + 1.hour).call
      assert_equal "confirmed", lesson_at("2026-12-24 18:00").status
      assert_nil lesson_at("2026-12-26 11:00")
      assert_equal [ "2026-12-24T18:00:00+08:00" ], result[:back].map { _1[:starts_at] }
      refute Notification.exists?(user: users(:lisa), kind: "coach_holiday_removed")

      StudentHolidays::Change.new(away, by: users(:lisa), now: now + 2.hours).call
      assert_equal "confirmed", lesson_at("2026-12-26 11:00").status
    end

    test "a holiday that has started ends the day before, and today is free again" do
      holiday = set("2026-12-12", "2026-12-14")
      result = change(holiday, now: t("2026-12-13 09:00")).call
      assert_equal [ Date.new(2026, 12, 12), Date.new(2026, 12, 12) ], [ holiday.reload.starts_on, holiday.ends_on ]
      assert_equal({ starts_on: "2026-12-12", ends_on: "2026-12-12" }, result[:after])
      assert_equal "confirmed", lessons(:ravi_nair_dec_14).reload.status
      assert_includes result[:what_happens], Coach::HolidayLines::PAST_DAYS_STAY
    end

    test "with two holidays, removing one keeps the other" do
      other = set("2026-12-14", "2026-12-16")
      change.call
      assert CoachHoliday.exists?(other.id)
      assert_equal "cancelled", lessons(:ravi_nair_dec_14).reload.status
    end

    test "shortening the dates brings back only the days left out; the others' students are not told" do
      result = change(starts_on: "2026-12-24", ends_on: "2026-12-25").call
      assert_equal [ Date.new(2026, 12, 24), Date.new(2026, 12, 25) ], [ christmas.reload.starts_on, christmas.ends_on ]
      assert_equal "confirmed", lesson_at("2026-12-26 11:00").status
      assert_nil lesson_at("2026-12-24 18:00")
      assert SeriesWeek.exists?(usual_starts_at: t("2026-12-24 18:00"), status: "skipped", coach_holiday: christmas)
      assert_equal [ users(:lisa).id ], Notification.where(kind: "coach_holiday_changed").pluck(:user_id)
      assert_equal "Holiday dates changed", result[:done][:title]
    end

    test "lengthening the dates sets the new days as a holiday: their lessons are cancelled and the students told once" do
      result = change(starts_on: "2026-12-24", ends_on: "2026-12-31").call
      sarah = lessons(:sarah_chen_dec_31).reload
      assert_equal [ "cancelled", "coach_holiday", christmas.id ], [ sarah.status, sarah.cancellation.reason, sarah.cancellation.coach_holiday_id ]
      assert_equal now, christmas.reload.set_at
      note = Notification.find_by!(user: users(:sarah_chen), kind: "coach_holiday_changed")
      assert_equal [ [], [ "2026-12-31" ] ], [ note.data["back_dates"], note.data["cancelled_dates"] ]
      assert_equal 0, Notification.where(kind: "coach_holiday").count
      assert_equal 0, coach.penalty_points.count
      assert_equal "cancelled", lessons(:ravi_nair_dec_28).reload.status
      assert_equal [ "2026-12-28T19:00:00+08:00", "2026-12-31T18:00:00+08:00" ], result[:cancelled].map { _1.dig(:lesson, :starts_at) }
      assert_includes result[:what_happens], "Your hours are blocked Mon 28 – Thu 31 Dec, so no one can book them."
    end

    test "refusals" do
      assert_refused("holiday_over") { change(now: t("2026-12-28 09:00")).preview }
      assert_refused("invalid_date") { change(starts_on: "2026-12-11", ends_on: "2026-12-27").preview }
      assert_refused("invalid_date") { change(starts_on: "2026-12-27", ends_on: "2026-12-24").preview }
      error = assert_refused("invalid_date") { change(starts_on: "2026-12-24", ends_on: "9999-12-31").preview }
      assert_equal "A holiday can last up to 1 year. Pick an earlier last day.", error.message
      started = set("2026-12-12", "2026-12-14")
      error = assert_raises(::Requests::Refused) { change(started, now: t("2026-12-13 09:00"), starts_on: "2026-12-13", ends_on: "2026-12-14").preview }
      assert_equal [ "invalid_date", Copy.refusal("holiday_started") ], [ error.code, error.message ]
      assert_refused("holiday_overlaps") { change(starts_on: "2026-12-14", ends_on: "2026-12-27").preview }
    end

    def assert_refused(code)
      error = assert_raises(::Requests::Refused) { yield }
      assert_equal code, error.code
      error
    end
  end
end
