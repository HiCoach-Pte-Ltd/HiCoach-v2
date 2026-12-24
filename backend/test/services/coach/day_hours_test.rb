require "test_helper"

module Coach
  # A coach's past days kept as they were on the day, and busy times deleted a day after they end
  # (Joshua, 17 Dec 2026). Sat 12 Dec 2026, 8:45 am. Ben has nothing in the sample data.
  class DayHoursTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:new_coach)
    def stats(period = nil) = StatsPage.new(coach, period: period, now: now).call
    def taken = MoneyPage.new(coach, now: now).call[:figures].first

    def lesson(starts, minutes: 60)
      create_confirmed(learner: :marcus, starts_at: t(starts), ends_at: t(starts) + minutes.minutes, coach_profile: coach, status: "completed")
    end

    def calendar(user, account) = CalendarConnection.create!(user: user, google_account: account)
    def busy(connection, from, to) = connection.calendar_busy_blocks.create!(starts_at: t(from), ends_at: t(to))
    def figures = [ stats[:hours], stats("2026-11")[:hours], stats[:busy_hours], taken ]

    test "a saved day stays as it was after the coach changes their hours, holidays, travel or busy times" do
      coach.weekly_availabilities.create!(weekday: 1, start_minute: 540, end_minute: 780) # Mondays, 9 am to 1 pm
      coach.update!(travel_minutes: 30)
      lesson("2026-11-30 09:00", minutes: 120)
      lesson("2026-12-07 10:00")
      busy(calendar(coach.user, "ben@gmail.example"), "2026-12-07 12:00", "2026-12-07 13:00")
      before = figures
      assert_equal [ "33% taken", [ "1 h", "1 h", "1 h" ] ], [ before[0][:line], before[0][:parts].map { _1[:line] } ]

      assert DayHours.save(coach, now: now)
      day = coach.day_hours.find_by!(on: Date.new(2026, 12, 7))
      assert_equal [ 0, 3600, 0 ], day.lessons_seconds.values_at(9, 10, 12)
      assert_equal [ 1800, 0, 1800 ], day.travel_seconds.values_at(9, 10, 11)
      assert_equal [ 3600, 1800 ], [ day.busy_seconds[12], day.free_seconds[11] ]
      assert_equal [ 24 ], [ day.lessons_seconds, day.travel_seconds, day.free_seconds, day.busy_seconds ].map(&:size).uniq
      assert_equal before, figures, "saved days read the same as worked out live"

      coach.weekly_availabilities.destroy_all
      coach.weekly_availabilities.create!(weekday: 1, start_minute: 480, end_minute: 1080) # Mondays, 8 am to 6 pm
      coach.update!(travel_minutes: 0)
      CoachHoliday.create!(coach_profile: coach, starts_on: "2026-11-30", ends_on: "2026-12-07")
      CalendarBusyBlock.where(user: coach.user).delete_all
      assert_equal before, figures

      coach.weekly_availabilities.create!(weekday: 6, start_minute: 465, end_minute: 585) # Saturdays, 7:45 am to 9:45 am
      assert_equal "25% taken", stats[:hours][:line], "today isn't saved yet: its free hour counts"
    end

    test "nothing is saved before the first lesson or for today, and a missed day is caught up once" do
      coach.weekly_availabilities.create!(weekday: 1, start_minute: 540, end_minute: 780)
      assert DayHours.save(coach, now: now)
      assert_empty coach.day_hours

      lesson("2026-12-07 10:00")
      travel_to(now) { DayHoursJob.perform_now }
      assert_equal (Date.new(2026, 12, 7)..Date.new(2026, 12, 11)).to_a, coach.day_hours.order(:on).pluck(:on)

      coach.day_hours.find_by!(on: Date.new(2026, 12, 9)).destroy!
      kept = coach.day_hours.pluck(:id)
      DayHours.save(coach, now: now + 1.day)
      assert_equal (Date.new(2026, 12, 7)..Date.new(2026, 12, 12)).to_a, coach.day_hours.order(:on).pluck(:on)
      assert_equal kept.sort, (coach.day_hours.pluck(:id) & kept).sort, "the saved days are left alone"
    end

    test "busy times that ended over a day ago are deleted, for coaches and students; later ones stay" do
      lesson("2026-12-07 10:00")
      blocks = [ calendar(coach.user, "ben@gmail.example"), calendar(users(:marcus), "marcus@gmail.example") ].map do |connection|
        { old: busy(connection, "2026-12-11 07:00", "2026-12-11 08:44"),
          recent: busy(connection, "2026-12-11 07:00", "2026-12-11 08:46"),
          now: busy(connection, "2026-12-12 08:00", "2026-12-12 09:00"),
          ahead: busy(connection, "2026-12-14 08:00", "2026-12-14 09:00") }
      end
      DayHours.sweep(now: now)
      blocks.each do |of|
        assert_not CalendarBusyBlock.exists?(of[:old].id)
        assert_equal 3, CalendarBusyBlock.where(id: of.values_at(:recent, :now, :ahead).map(&:id)).count
      end
    end

    test "a coach whose days can't be saved keeps their busy times until a night they are" do
      lesson("2026-12-07 10:00")
      old = busy(calendar(coach.user, "ben@gmail.example"), "2026-12-08 09:00", "2026-12-08 10:00")
      OpenHours.stub(:new, ->(*, **) { raise ArgumentError }) { DayHours.sweep(now: now) }
      assert CalendarBusyBlock.exists?(old.id)
      assert_empty coach.day_hours

      DayHours.sweep(now: now)
      assert_not CalendarBusyBlock.exists?(old.id)
      assert_equal 5, coach.day_hours.count
    end

    # A coach who closed their account has their totals deleted at closing (Q60); the nightly sweep
    # must leave them out, so the totals aren't saved back, and still not count them as "unsaved", so
    # their old busy times are cleared like anyone else's.
    test "a closed coach's day totals aren't rebuilt by the sweep, and their old busy times still go" do
      lesson("2026-12-07 10:00")
      old = busy(calendar(coach.user, "ben@gmail.example"), "2026-12-08 09:00", "2026-12-08 10:00")
      coach.user.update!(closed_at: now)

      DayHours.sweep(now: now)
      assert_empty coach.day_hours, "a closed coach's deleted totals aren't saved back"
      assert_not CalendarBusyBlock.exists?(old.id), "a closed coach's old busy times are still cleared"
    end
  end
end
