require "test_helper"
require Rails.root.join("db/seeds/sample_world")

class SampleWorldTest < ActiveSupport::TestCase
  EXAMPLES = Rails.root.join("..", "docs", "api", "examples")
  DESIGN_SATURDAY = Date.new(2026, 12, 12)

  def daniel = CoachProfile.find_by!(slug: "daniel-reyes")

  # The sample "now" (Sat 8:45 am) in the week the world was moved to.
  def now_for(anchor) = t("2026-12-12 08:45") + (anchor - DESIGN_SATURDAY).to_i.days

  def without_ids(value)
    case value
    when Hash then value.except("id").transform_values { without_ids(_1) }
    when Array then value.map { without_ids(_1) }
    else value
    end
  end

  def as_json_text(hash) = JSON.parse(hash.to_json)
  def example(name) = JSON.parse(EXAMPLES.join(name).read)

  def inside_weekly_hours?(lesson)
    from = lesson.starts_at.in_time_zone
    to = lesson.ends_at.in_time_zone
    return false unless from.to_date == to.to_date || to == to.beginning_of_day

    start_minute = from.hour * 60 + from.min
    end_minute = to == to.beginning_of_day ? 1440 : to.hour * 60 + to.min
    daniel.weekly_availabilities.where(weekday: from.to_date.cwday)
          .exists?([ "start_minute <= ? AND end_minute >= ?", start_minute, end_minute ])
  end

  test "the sample week, moved to a given Saturday, matches the designs" do
    SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY)
    home = Coach::HomeSummary.new(daniel, now: t("2026-12-12 08:45")).call
    assert_equal 40_000, home.dig(:money, :this_week_cents)
    assert_equal 148_600, home.dig(:money, :wallet_cents)
    assert_equal 4, home[:requests_waiting]
    assert_equal 248_000, home.dig(:month, :so_far_cents)
    assert_equal 324_000, home.dig(:month, :best_month_cents)
  end

  test "the schedule and the requests list drawn from the seed equal the examples the app is tested against, apart from ids" do
    SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY)
    now = t("2026-12-12 08:45")
    assert_equal without_ids(example("coach_schedule.json")), without_ids(as_json_text(Coach::Schedule.new(daniel, now: now).call))
    assert_equal without_ids(example("coach_requests.json")), without_ids(as_json_text(Coach::Requests.new(daniel).call))
  end

  test "moved to another Saturday, the same week, wallet and requests hold" do
    anchor = Date.new(2027, 3, 6)
    SampleWorld.load!(anchor_saturday: anchor)
    home = Coach::HomeSummary.new(daniel, now: now_for(anchor)).call
    assert_equal 40_000, home.dig(:money, :this_week_cents)
    assert_equal 148_600, home.dig(:money, :wallet_cents)
    assert_equal 4, home[:requests_waiting]
    assert_equal Date.new(2027, 3, 6), home.dig(:today, :date).then { Date.iso8601(_1) }
    assert_equal [ Date.new(2027, 3, 18), Date.new(2027, 3, 21) ], daniel.coach_holidays.pick(:starts_on, :ends_on)
    assert_equal "2027-03-06T09:00:00+08:00", Lesson.find_by!(location_name: "Farrer Park Tennis Centre", coach_private_note: "Bring the ball machine").starts_at.in_time_zone.iso8601
  end

  test "every sample lesson sits inside Daniel's weekly hours" do
    SampleWorld.load!(anchor_saturday: Date.new(2027, 3, 6))
    assert_operator Lesson.where(coach_profile: daniel).count, :>, 70
    Lesson.where(coach_profile: daniel).find_each { |l| assert inside_weekly_hours?(l), "#{l.starts_at.in_time_zone} #{l.status} is outside Daniel's weekly hours" }
  end

  test "Daniel's weekly hours and rate are as designed" do
    SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY)
    hours = daniel.weekly_availabilities.order(:weekday, :start_minute).map { [ _1.weekday, _1.start_minute / 60, _1.end_minute / 60 ] }
    assert_equal [ [ 1, 7, 10 ], [ 1, 17, 21 ], [ 2, 17, 21 ], [ 3, 7, 10 ], [ 3, 17, 21 ], [ 4, 17, 21 ],
                   [ 6, 7, 12 ], [ 6, 16, 19 ], [ 7, 7, 11 ] ], hours
    assert_equal [ [ "Tennis", 8000 ] ], daniel.coach_sports.map { [ _1.sport.name, _1.hourly_rate_cents ] }
  end

  test "the coach can sign in with the password given, and only then" do
    SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY, coach_password: "sample-only-password")
    user = User.find_by!(email: "daniel@example.sg")
    assert user.valid_password?("sample-only-password")
    SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY)
    assert_not User.find_by!(email: "daniel@example.sg").valid_password?("sample-only-password")
  end

  test "an anchor that is not a Saturday is refused" do
    assert_raises(ArgumentError) { SampleWorld.load!(anchor_saturday: Date.new(2026, 12, 13)) }
  end

  test "loading twice does not duplicate anything" do
    SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY)
    counts = [ User, Learner, Lesson, RecurringSeries, CoachEarning, Withdrawal, CoachHoliday, CalendarBusyBlock,
               RescheduleRequest, Cancellation, WeeklyAvailability, CoachSport, CoachProfile, Sport ].to_h { [ _1, _1.count ] }
    SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY)
    assert_equal counts, counts.to_h { |model, _| [ model, model.count ] }
    assert_equal 1, CoachProfile.where(slug: "daniel-reyes").count
  end

  test "refuses to run in production" do
    Rails.env.stub(:production?, true) do
      assert_raises(RuntimeError) { SampleWorld.load!(anchor_saturday: Date.new(2026, 12, 12)) }
    end
    assert_equal 0, User.where(email: "priya@example.sg").where.not(id: users(:priya).id).count
  end

  test "db:seed loads the sample world in development only, and only with a password" do
    seeds = Rails.root.join("db/seeds.rb")
    old = ENV.delete("SAMPLE_COACH_PASSWORD")
    begin
      Rails.env.stub(:development?, true) do
        error = assert_raises(RuntimeError) { load seeds }
        assert_match(/SAMPLE_COACH_PASSWORD/, error.message)

        ENV["SAMPLE_COACH_PASSWORD"] = "sample-only-password"
        2.times { capture_io { load seeds } }
        assert_equal 1, User.where(email: "daniel@example.sg").count
        assert User.find_by!(email: "daniel@example.sg").valid_password?("sample-only-password")
        today = Time.use_zone("Asia/Singapore") { Time.zone.today }
        assert_equal today.beginning_of_week + 5, Date.iso8601(Coach::HomeSummary.new(daniel).call.dig(:today, :date)).then { _1.beginning_of_week + 5 }
      end

      # Anywhere but development (CI, test, production) the seeds do nothing and need no password.
      ENV.delete("SAMPLE_COACH_PASSWORD")
      assert_nothing_raised { load seeds }
    ensure
      ENV["SAMPLE_COACH_PASSWORD"] = old if old
    end
  end
end
