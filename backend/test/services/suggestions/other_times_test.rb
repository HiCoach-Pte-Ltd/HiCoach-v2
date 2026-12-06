require "test_helper"

module Suggestions
  # now = Sat 12 Dec 2026 8:45 am. Daniel's hours: Mon 7-10 am and 5-9 pm; Tue 5-9 pm; Wed 7-10 am and
  # 5-9 pm; Thu 5-9 pm; Fri off; Sat 7 am-12 pm and 4-7 pm; Sun 7-11 am. On Sun 13 Dec Priya Lim has
  # 8:00 am and Alex Tan 10:00 am; busy Tue 15 Dec 7-9 pm; Ravi Nair's Mondays 7 pm and Sarah Chen's
  # Thursdays 6 pm are series; a holiday Thu 24 - Sun 27 Dec.
  class OtherTimesTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)

    def other_times(starts_at:, dates:, ends_at: starts_at + 1.hour, now: self.now, ignore_lesson: nil)
      OtherTimes.new(coach, starts_at: starts_at, ends_at: ends_at, dates: dates, now: now, ignore_lesson: ignore_lesson).call
    end

    def times(suggestions) = suggestions.map { [ _1.starts_at, _1.kind ] }

    test "the nearest free times that day come first: 7:00 am and 9:00 am for a wanted Sun 13 Dec 8:00 am" do
      s = other_times(starts_at: t("2026-12-13 08:00"), dates: Date.new(2026, 12, 13)..Date.new(2026, 12, 13))
      assert_equal [ [ t("2026-12-13 07:00"), "same_day" ], [ t("2026-12-13 09:00"), "same_day" ] ], times(s)
      assert_equal [ t("2026-12-13 08:00"), t("2026-12-13 10:00") ], s.map(&:ends_at)
    end

    test "then the same time on other days, nearest day first, never the wanted time" do
      s = other_times(starts_at: t("2026-12-15 18:00"), dates: Date.new(2026, 12, 14)..Date.new(2026, 12, 20))
      same_time = s.select { _1.kind == "same_time" }
      assert same_time.all? { _1.starts_at.in_time_zone.strftime("%H:%M") == "18:00" }
      assert_equal same_time.sort_by { [ (_1.starts_at.in_time_zone.to_date - Date.new(2026, 12, 15)).abs, _1.starts_at ] }, same_time
      refute s.any? { _1.starts_at == t("2026-12-15 18:00") }
    end

    test "Tue 15 Dec 6:00 pm: 5:00 pm that day, then Mon and Wed (a tie, the earlier first) and Sat" do
      # 7:00 and 8:00 pm are busy; Thu 17 Dec is Sarah Chen's lesson; Fri is a day off; Sun has no evening hours.
      s = other_times(starts_at: t("2026-12-15 18:00"), dates: Date.new(2026, 12, 14)..Date.new(2026, 12, 20))
      assert_equal [ [ t("2026-12-15 17:00"), "same_day" ], [ t("2026-12-14 18:00"), "same_time" ],
                     [ t("2026-12-16 18:00"), "same_time" ], [ t("2026-12-19 18:00"), "same_time" ] ], times(s)
    end

    test "same day: nearest first, the earlier on a tie, at most 3" do
      # Sat 19 Dec: free 7, 8, 10 am and 4, 5, 6 pm (Chloe at 11:00 am); 9:00 am is wanted.
      s = other_times(starts_at: t("2026-12-19 09:00"), dates: Date.new(2026, 12, 19)..Date.new(2026, 12, 19))
      assert_equal [ t("2026-12-19 08:00"), t("2026-12-19 10:00"), t("2026-12-19 07:00") ], s.map(&:starts_at)
    end

    test "at most 3 the same day and 6 on other days" do
      s = other_times(starts_at: t("2027-01-06 12:00"), dates: Date.new(2027, 1, 1)..Date.new(2027, 1, 20), now: t("2027-01-01 09:00"))
      assert_operator s.count { _1.kind == "same_day" }, :<=, 3
      assert_operator s.count { _1.kind == "same_time" }, :<=, 6
    end

    test "at most 6 other days, the nearest ones" do
      # Wed 6 Jan 6:00 pm; Thursdays are Sarah Chen's series, Fridays and Sundays have no evening hours.
      s = other_times(starts_at: t("2027-01-06 18:00"), dates: Date.new(2027, 1, 1)..Date.new(2027, 1, 20), now: t("2027-01-01 09:00"))
      assert_equal [ t("2027-01-05 18:00"), t("2027-01-04 18:00"), t("2027-01-09 18:00"), t("2027-01-02 18:00"),
                     t("2027-01-11 18:00"), t("2027-01-12 18:00") ], s.select { _1.kind == "same_time" }.map(&:starts_at)
      assert_equal 3, s.count { _1.kind == "same_day" }
    end

    test "a time held by a series, a holiday or a busy block is never suggested" do
      s = other_times(starts_at: t("2027-01-19 19:00"), dates: Date.new(2027, 1, 18)..Date.new(2027, 1, 24), now: t("2027-01-01 09:00"))
      refute s.any? { _1.starts_at == t("2027-01-18 19:00") }   # Ravi Nair's Mondays, not created yet
      assert other_times(starts_at: t("2026-12-23 18:00"), dates: Date.new(2026, 12, 21)..Date.new(2026, 12, 27)).none? { (24..27).cover?(_1.starts_at.in_time_zone.day) }
      refute other_times(starts_at: t("2026-12-14 19:00"), dates: Date.new(2026, 12, 14)..Date.new(2026, 12, 20)).any? { _1.starts_at == t("2026-12-15 19:00") }   # busy
    end

    test "Sarah Chen's Thursday series beyond its created weeks takes the time; the hour after it is free" do
      s = other_times(starts_at: t("2027-01-19 18:00"), dates: Date.new(2027, 1, 18)..Date.new(2027, 1, 24), now: t("2027-01-01 09:00"))
      refute s.any? { _1.starts_at == t("2027-01-21 18:00") }
      s = other_times(starts_at: t("2027-01-19 19:00"), dates: Date.new(2027, 1, 18)..Date.new(2027, 1, 24), now: t("2027-01-01 09:00"))
      assert s.any? { _1.starts_at == t("2027-01-21 19:00") }
    end

    test "a lesson that isn't a whole hour: 45 minutes from 5:30 pm on Mon 14 Dec" do
      s = other_times(starts_at: t("2026-12-14 17:30"), ends_at: t("2026-12-14 18:15"), dates: Date.new(2026, 12, 14)..Date.new(2026, 12, 20))
      # the same day on the hour: 5 and 6 pm (a tie), then 8 pm (Ravi Nair at 7 pm); other days at 5:30 pm,
      # except Thu (Sarah Chen at 6 pm), Fri and Sun.
      assert_equal [ [ t("2026-12-14 17:00"), "same_day" ], [ t("2026-12-14 18:00"), "same_day" ], [ t("2026-12-14 20:00"), "same_day" ],
                     [ t("2026-12-15 17:30"), "same_time" ], [ t("2026-12-16 17:30"), "same_time" ], [ t("2026-12-19 17:30"), "same_time" ] ], times(s)
      assert s.all? { _1.ends_at - _1.starts_at == 45.minutes }
    end

    test "a 90-minute lesson only gets times where 90 minutes fit" do
      # Sun 13 Dec: 7:00 runs into Priya Lim at 8:00, 9:00 into Alex Tan at 10:00; Sun 20 Dec fits at 8:00.
      s = other_times(starts_at: t("2026-12-13 08:00"), ends_at: t("2026-12-13 09:30"), dates: Date.new(2026, 12, 13)..Date.new(2026, 12, 20))
      assert_equal [ [ t("2026-12-14 08:00"), "same_time" ], [ t("2026-12-16 08:00"), "same_time" ],
                     [ t("2026-12-19 08:00"), "same_time" ], [ t("2026-12-20 08:00"), "same_time" ] ], times(s)
    end

    test "clock times are Singapore time, and times already started are not suggested" do
      # Sun 13 Dec 7:00 am is Sat 12 Dec 11:00 pm UTC. Sat 12 Dec 7:00 am has started; Sun's own 7:00 am is wanted.
      s = other_times(starts_at: t("2026-12-13 07:00"), dates: Date.new(2026, 12, 12)..Date.new(2026, 12, 20))
      assert_equal [ [ t("2026-12-13 09:00"), "same_day" ], [ t("2026-12-14 07:00"), "same_time" ], [ t("2026-12-16 07:00"), "same_time" ],
                     [ t("2026-12-19 07:00"), "same_time" ], [ t("2026-12-20 07:00"), "same_time" ] ], times(s)
      assert s.all? { _1.starts_at.time_zone.name == "Asia/Singapore" }
    end

    test "the wanted day outside the dates allowed gives only other days" do
      s = other_times(starts_at: t("2026-12-15 18:00"), dates: Date.new(2026, 12, 16)..Date.new(2026, 12, 16))
      assert_equal [ [ t("2026-12-16 18:00"), "same_time" ] ], times(s)
    end

    test "no free time anywhere: no suggestions" do
      assert_empty other_times(starts_at: t("2026-12-24 18:00"), dates: Date.new(2026, 12, 24)..Date.new(2026, 12, 27))   # the holiday
      assert_empty other_times(starts_at: t("2026-12-18 18:00"), dates: Date.new(2026, 12, 18)..Date.new(2026, 12, 18))   # a day off
      assert_empty other_times(starts_at: t("2026-12-13 08:00"), dates: [])
    end

    test "the lesson being moved takes its own time, as in the picker" do
      s = other_times(starts_at: t("2026-12-19 10:00"), dates: Date.new(2026, 12, 19)..Date.new(2026, 12, 19), ignore_lesson: lessons(:chloe_dec_19))
      refute s.any? { _1.starts_at == t("2026-12-19 11:00") }
    end

    test "suggestions cost no query per slot or per day" do
      week = suggestion_queries(Date.new(2026, 12, 14)..Date.new(2026, 12, 20))
      (14..18).each { create_confirmed(learner: :marcus, starts_at: t("2026-12-#{_1} 17:00"), ends_at: t("2026-12-#{_1} 18:00")) }
      recurring_series(:sarah_koh_wednesdays).update!(status: "active", lessons_created_until: Date.new(2026, 12, 12))
      assert_equal week, suggestion_queries(Date.new(2026, 12, 14)..Date.new(2027, 1, 10))
      assert_operator week, :<=, 15
    end

    private

    # The queries one call makes, with the coach read beforehand and no query cache.
    def suggestion_queries(dates)
      coach_profile = CoachProfile.find(coach.id)
      count = 0
      counter = ->(*, payload) { count += 1 unless payload[:name] == "SCHEMA" || payload[:cached] }
      ActiveRecord::Base.uncached do
        ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
          OtherTimes.new(coach_profile, starts_at: t("2026-12-15 18:00"), ends_at: t("2026-12-15 19:00"), dates: dates, now: now).call
        end
      end
      count
    end
  end
end
