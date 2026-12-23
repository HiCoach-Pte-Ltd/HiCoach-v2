require "test_helper"

module Coach
  # A coach's old lessons and finished packages stay in the database: Home, Stats and the booking page read no more
  # records for a coach with a longer past, and answer the same. Sat 12 Dec 2026, 8:45 am.
  class AYearOfLessonsTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:new_coach)
    def ben_packages = @ben_packages ||= Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 5, price_cents: 40_000, expiry_weeks: 26, payout: "per_lesson")

    setup do
      travel_to now
      CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
      coach.weekly_availabilities.create!(weekday: 1, start_minute: 540, end_minute: 780)
    end

    # A 5-hour package Marcus used up in the 5 Mondays from that one, with the lessons it paid for.
    def finished_package(first_monday)
      purchase = PackagePurchase.create!(package: ben_packages, coach_profile: coach, sport: sports(:tennis), payer: users(:marcus), hours: 5, price_cents: 40_000,
                                         expiry_weeks: 60, payout: "per_lesson", status: "paid", paid_at: t("#{first_monday} 08:00"))
      batch = CreditBatch.create!(payer: users(:marcus), coach_profile: coach, sport: sports(:tennis), source: "package", minutes: 300,
                                  added_at: t("#{first_monday} 08:00"), expires_on: "2027-12-01", package_purchase: purchase)
      5.times do |week|
        starts_at = t("#{first_monday} 09:00") + week.weeks
        lesson = create_confirmed(learner: :marcus, coach_profile: coach, starts_at: starts_at, ends_at: starts_at + 1.hour, status: "completed")
        batch.credit_uses.create!(lesson: lesson, minutes: 60, status: "used")
      end
    end

    # How many records the block makes from the database.
    def records(&)
      count = 0
      ActiveSupport::Notifications.subscribed(->(*, payload) { count += payload[:record_count] }, "instantiation.active_record", &)
      count
    end

    test "Home and Stats read no more lessons or used credit for a longer past" do
      finished_package("2026-09-07")
      create_confirmed(learner: :marcus, coach_profile: coach, starts_at: t("2026-12-14 10:00"), ends_at: t("2026-12-14 11:00"))
      screens = { home: -> { HomeSummary.new(coach, now: now).call }, stats: -> { StatsPage.new(coach, now: now).call } }
      DayHours.save(coach, now: now)
      short = screens.transform_values { |screen| records(&screen) }

      %w[2026-03-02 2026-04-13 2026-05-18].each { finished_package(_1) }
      DayHours.save(coach, now: now)
      longer = screens.transform_values { |screen| records(&screen) }
      assert_equal short[:home], longer[:home]
      # A purchase and its credit for each package, and a row for each day whose hours were saved.
      assert_equal short[:stats] + (3 * 2) + coach.day_hours.where(on: ...Date.new(2026, 9, 7)).count, longer[:stats]
    end

    test "a package's hours used and last lesson are its own" do
      finished_package("2026-09-07")
      finished_package("2026-10-19")
      going = give_credit(users(:marcus), 300, expires_on: Date.new(2027, 6, 1), coach_profile: coach)
      going.update!(source: "package", package_purchase: PackagePurchase.last.dup.tap { _1.update!(intent_id: nil) })
      use = PackageUse.new(coach)
      ends = use.batches.to_h { [ use.last_used_at(_1), [ use.used_minutes(_1), use.finished?(_1) ] ] }
      assert_equal({ t("2026-10-05 10:00") => [ 300, true ], t("2026-11-16 10:00") => [ 300, true ], nil => [ 0, false ] }, ends)
    end

    test "credit not used up: reserved credit isn't used yet, and the last minute counts" do
      batch = give_credit(users(:marcus), 120, expires_on: Date.new(2027, 6, 1), coach_profile: coach)
      taken = lambda do |day, status|
        lesson = create_confirmed(learner: :marcus, coach_profile: coach, starts_at: t("2026-12-#{day} 09:00"), ends_at: t("2026-12-#{day} 10:00"))
        batch.credit_uses.find_or_initialize_by(lesson: lesson).tap { _1.update!(minutes: 60, status: status) } # booking it may have reserved credit already
      end
      left = -> { CreditBatch.not_used_up.exists?(batch.id) }
      assert left.call
      taken.call("07", "used")
      last = taken.call("14", "reserved")
      taken.call("21", "returned")
      assert left.call, "one hour is only reserved"
      last.update!(status: "used")
      assert_not left.call
    end

    test "what weather took is the same read on its own" do
      lost = lambda do |day, reason|
        lesson = create_confirmed(learner: :marcus, coach_profile: coach, starts_at: t("2026-12-#{day} 09:00"), ends_at: t("2026-12-#{day} 10:00"), status: "cancelled")
        Cancellation.create!(lesson: lesson, reason: reason, inside_window: false, cancelled_at: now)
      end
      lost.call("01", "weather")
      lost.call("02", "student")
      lost.call("03", "coach")
      stopped = create_confirmed(learner: :marcus, coach_profile: coach, starts_at: t("2026-12-04 09:00"), ends_at: t("2026-12-04 10:00"), status: "completed")
      WeatherReport.create!(lesson: stopped, reported_by: coach.user, stopped_at: t("2026-12-04 09:30"), step_minutes: 15, played_minutes: 30, unplayed_minutes: 30, reported_at: now)
      range = t("2026-12-01 00:00")...t("2027-01-01 00:00")
      all = LostLessons.new(coach, range: range).call
      assert_equal %w[weather coach student weather], all.map(&:reason)
      assert_equal all.select { _1.reason == "weather" }, LostLessons.new(coach, range: range, weather_only: true).call
    end

    test "open hours on a day no night has saved are worked out from its lessons, between days that were" do
      %w[2026-11-23 2026-11-30 2026-12-07].each { |day| create_confirmed(learner: :marcus, coach_profile: coach, starts_at: t("#{day} 09:00"), ends_at: t("#{day} 10:00"), status: "completed") }
      share = -> { OpenHours.new(coach, taught: TaughtTime.new(coach, now: now), now: now).past(Date.new(2026, 11, 1), Date.new(2026, 12, 12)) }
      before = share.call
      assert_equal [ 3.hours, 9.hours ], [ before.lessons, before.free ]
      DayHours.save(coach, now: now)
      assert_equal before, share.call
      coach.day_hours.find_by!(on: "2026-11-30").delete
      assert_equal before, share.call
    end

    test "a diary looked up by day finds what a look through all of it finds, in the same order" do
      random = Random.new(12)
      midnight = t("2026-12-14 00:00")
      entries = Array.new(300) { |i| (midnight + random.rand(0..2880).minutes).then { [ i, _1, _1 + random.rand(1..1500).minutes ] } }
      diary = FreeSlots::ByDay.new(entries)
      200.times do
        from = midnight + random.rand(-120..3000).minutes
        to = from + random.rand(1..180).minutes
        assert_equal entries.select { |_, a, b| Overlap.overlaps?(a, b, from, to) }, diary.overlapping(from, to)
      end
    end
  end
end
