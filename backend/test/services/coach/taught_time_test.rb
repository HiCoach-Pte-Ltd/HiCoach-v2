require "test_helper"

module Coach
  # The hours a coach has taught, for any period of a long past (a coach's average month asks for each of 12 months).
  class TaughtTimeTest < ActiveSupport::TestCase
    def coach = coach_profiles(:new_coach)

    test "a period has what started in it: its first moment counts, its end only when it is included, and no start or end means all" do
      %w[2026-09-30\ 23:00 2026-10-01\ 00:00 2026-10-31\ 10:00 2026-11-01\ 00:00].each do |at|
        create_confirmed(learner: :marcus, coach_profile: coach, starts_at: t(at), ends_at: t(at) + 1.hour, status: "completed")
      end
      taught = TaughtTime.new(coach, now: t("2026-12-12 08:45"))
      start, over = t("2026-10-01 00:00"), t("2026-11-01 00:00")

      { start...over => 2, start..over => 3, start..nil => 3, nil...start => 1, nil..start => 2,
        t("2026-10-02 00:00")...t("2026-10-30 00:00") => 0, t("2026-12-01 00:00")..nil => 0, t("2025-01-01 00:00")...t("2027-01-01 00:00") => 4 }.each do |range, count|
        assert_equal [ count, count * 60 ], [ taught.count(range), taught.minutes(range) ], range.inspect
      end
    end

    test "the counts of many coaches at once are each coach's own, lessons and group classes together" do
      now = t("2027-02-01 12:00")
      create_confirmed(learner: :marcus, coach_profile: coach, starts_at: t("2026-12-01 10:00"), ends_at: t("2026-12-01 11:00"), status: "completed")
      [ coach, coach_profiles(:mei) ].each do |teacher|
        made = GroupClass.create!(coach_profile: teacher, sport: sports(:tennis), starts_at: t("2026-12-02 09:00"), ends_at: t("2026-12-02 10:00"), capacity: 4,
                                  min_students: 2, location_name: "Kallang Tennis Centre", cancellation_window_hours: 24,
                                  rates: [ 2, 3, 4 ].map { { students: _1, hourly_rate_cents: 6000 } })
        GroupClassPlace.create!(group_class: made, learner: learners(:chloe), payer: users(:lisa), status: "confirmed")
      end
      own = CoachProfile.all.to_h { |one| [ one.id, TaughtTime.new(one, now: now).rows.size ] }.reject { |_, count| count.zero? }
      assert_equal own, TaughtTime.counts(CoachProfile.ids, now: now)
      assert_equal 2, own[coach.id]
    end
  end
end
