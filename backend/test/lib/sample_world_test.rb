require "test_helper"
require Rails.root.join("db/seeds/sample_world")

class SampleWorldTest < ActiveSupport::TestCase
  EXAMPLES = Rails.root.join("..", "docs", "api", "examples")
  DESIGN_SATURDAY = Date.new(2026, 12, 12)
  # This Saturday's date as 9:00 am Singapore time.
  ZONE_NOW = ->(date) { ActiveSupport::TimeZone["Asia/Singapore"].parse("#{date} 09:00").iso8601 }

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
    assert_equal [ 139_956, 7_612 ], home[:money].values_at(:wallet_cents, :pending_cents)
    assert_equal 4, home[:requests_waiting]
    assert_equal({ name: "December", earned_cents: 159_852, booked_cents: 38_060, best_month_cents: 468_336, best_since_moving: false, old_app_line: nil }, home[:month])
  end

  test "the schedule and the requests list drawn from the seed equal the examples the app is tested against, apart from ids" do
    SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY)
    now = t("2026-12-12 08:45")
    assert_equal without_ids(example("coach_schedule.json")), without_ids(as_json_text(Coach::Schedule.new(daniel, now: now).call))
    # The endpoint adds the rain notices, the snooze of the alarm, which nobody has pressed, the Messages
    # number and the news mark, which is made from the login's id.
    assert_equal without_ids(example("coach_requests.json").except("news_mark")),
                 without_ids(as_json_text(Coach::Requests.new(daniel).call.merge(rain_notices: [], snoozed_until: nil, unread_messages: 0)))
  end

  test "the lesson details drawn from the seed equal the two lesson examples, apart from ids" do
    SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY)
    now = t("2026-12-12 08:45")
    lessons = Lesson.where(coach_profile: daniel)
    chloe = lessons.find_by!(starts_at: t("2026-12-12 11:00"))
    james = lessons.find_by!(starts_at: t("2026-12-12 16:00"), status: "cancelled")
    { chloe => "coach_lesson.json", james => "coach_lesson_cancelled_late.json" }.each do |lesson, name|
      # The signed "Add to calendar" link differs every time; the example leaves it out (null).
      # The child's age ("9 this year") comes from the year the code runs in, so it runs at the sample time.
      details = travel_to(now) { Coach::LessonDetails.new(daniel, lesson, now: now).call.merge(calendar_file_url: nil) }
      assert_equal without_ids(example(name)), without_ids(as_json_text(details)), name
    end
  end

  test "moved to another Saturday, the same week, wallet and requests hold" do
    anchor = Date.new(2027, 3, 6)
    SampleWorld.load!(anchor_saturday: anchor)
    home = Coach::HomeSummary.new(daniel, now: now_for(anchor)).call
    assert_equal [ 139_956, 7_612 ], home[:money].values_at(:wallet_cents, :pending_cents)
    assert_equal 4, home[:requests_waiting]
    assert_equal "March", home.dig(:month, :name)
    assert_equal Date.new(2027, 3, 6), home.dig(:today, :date).then { Date.iso8601(_1) }
    assert_equal [ Date.new(2027, 3, 18), Date.new(2027, 3, 21) ], daniel.coach_holidays.pick(:starts_on, :ends_on)
    assert_equal "2027-03-06T09:00:00+08:00", Lesson.find_by!(location_name: "Farrer Park Tennis Centre", coach_private_note: "Bring the ball machine").starts_at.in_time_zone.iso8601
  end

  test "the coach's Students are everyone with a booked lesson or an accepted series, and not Daniel himself" do
    SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY)
    names = Coach::StudentSearch.new(daniel, query: nil, now: now_for(DESIGN_SATURDAY)).call[:students].map { _1[:learner_name] }
    assert_includes names, "Alex Tan"
    assert_includes names, "Ravi Nair"
    assert_not_includes names, "Daniel Reyes"
    waiting = Lesson.where(coach_profile: daniel, status: "waiting_for_coach").map { _1.learner.name }
    assert_empty waiting & names - Lesson.where(coach_profile: daniel, status: %w[confirmed completed]).map { _1.learner.name },
                 "someone whose only booking is waiting for an answer isn't a student yet"
  end

  test "Lisa is Chloe's parent, linked as every real parent is" do
    SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY)
    lisa = User.find_by!(email: SampleWorld::PEOPLE.dig(:lisa, 1))
    assert_equal [ "Chloe" ], Admin::Students::Page.new(lisa, now: now_for(DESIGN_SATURDAY)).children.map(&:name)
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
    assert_equal [ [ "Tennis", 10, 75_000, 52, "per_lesson", "active" ] ],
                 daniel.packages.map { [ _1.sport.name, _1.hours, _1.price_cents, _1.expiry_weeks, _1.payout, _1.status ] }
  end

  test "the coach and Lisa can sign in with the password given, and only then; nobody else can" do
    can_sign_in = -> { User.where(email: SampleWorld::EMAILS).select { _1.valid_password?("sample-only-password") }.map(&:name).sort }
    SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY, coach_password: "sample-only-password")
    assert_equal [ "Daniel Reyes", "Lisa Moh" ], can_sign_in.call
    SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY)
    assert_empty can_sign_in.call
  end

  test "Lisa gets the password where the sample week was loaded before she had one, and keeps the one she has" do
    SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY)
    lisa = User.find_by!(email: "lisa.moh@example.sg")
    assert_not SampleWorld.let_lisa_sign_in!("")
    assert SampleWorld.let_lisa_sign_in!("sample-only-password")
    assert lisa.reload.valid_password?("sample-only-password")
    assert_not SampleWorld.let_lisa_sign_in!("another-password")
    assert lisa.reload.valid_password?("sample-only-password")
  end

  test "the sample photos are files the website serves, and old made-up addresses are mended" do
    SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY)
    james_wu = Learner.find_by!(name: "James Wu")
    assert_equal SampleWorld::PHOTOS, { daniel: daniel.photo_url, james_wu: james_wu.photo_url }
    SampleWorld::PHOTOS.each_value do |address|
      assert Rails.root.join("../website/public", URI(address).path.delete_prefix("/")).file?, "#{address} is not on the website"
    end
    assert_equal 0, SampleWorld.mend_photos!

    daniel.update_columns(photo_url: "https://hicoach.app/images/coaches/daniel-reyes.jpg")
    james_wu.update_columns(photo_url: "https://hicoach.app/images/learners/james-wu.jpg")
    assert_equal 2, SampleWorld.mend_photos!
    assert_equal SampleWorld::PHOTOS, { daniel: daniel.reload.photo_url, james_wu: james_wu.reload.photo_url }
  end

  test "the sample places are put on Google Maps while place search works, so their lessons can show rain" do
    SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY)
    marcus = Lesson.find_by!(coach_profile: daniel, starts_at: t("2026-12-12 09:00"))
    assert_nil marcus.place_id, "place search is off: the places stay typed"

    with_places do |google|
      # The stand-in for Google knows the two tennis centres, and no condo area.
      assert_equal 2, SampleWorld.link_places!
      assert_equal "ChIJfarrer02", marcus.reload.place.google_place_id
      assert Lesson.where(coach_profile: daniel, location_name: "Kallang Tennis Centre").all? { _1.place&.google_place_id == "ChIJkallang01" }
      assert Lesson.where(coach_profile: daniel, location_name: "Condo court, East Coast").all? { _1.place_id.nil? }
      assert_equal "Farrer Park Tennis Centre", marcus.location_name

      asked = google.searches.size
      assert_equal 0, SampleWorld.link_places!, "running again links nothing new"
      assert_not google.searches.drop(asked).any? { _1.first.include?("Tennis Centre") }, "a place already linked isn't searched again"
    end
  end

  test "four made-up coaches for Find a coach are added when missing, can't sign in, and are listed except the one at 5 points" do
    assert_equal 4, SampleWorld.add_explore_coaches!(now: t("2026-12-14 10:00"))
    assert_equal 0, SampleWorld.add_explore_coaches!(now: t("2026-12-14 10:00")), "running again adds nothing"

    users = User.where(email: SampleWorld::EXPLORE_EMAILS)
    assert_equal 4, users.count
    assert users.all? { _1.email.end_with?("@example.sg") && _1.encrypted_password.blank? && _1.google_uid.nil? && _1.apple_uid.nil? && _1.whatsapp_number.nil? }
    assert_equal 0, users.select { _1.valid_password?("") }.size

    travel_to(t("2026-12-14 10:00")) do
      listed = Explore::Search.call(now: Time.current).cards
      assert_equal [ "Ethan Goh", "Nadia Rahim", "Siti Aminah" ], listed.map(&:name).sort
      assert_equal({ "Ethan Goh" => "Verified Coach", "Siti Aminah" => "ID checked" }, listed.select(&:badge).to_h { [ _1.name, _1.badge.label ] })
      ethan = listed.find { _1.name == "Ethan Goh" }
      assert_equal %w[pickleball tennis], ethan.sports.map { _1[:key] }
      assert_equal [ "tennis", "pickleball" ], Explore::Sports.call(now: Time.current).map(&:key)
      assert User.find_by!(email: "raymond.teo@example.sg").coach_profile.hidden_from_search?(Time.current)
    end
  end

  test "someone at a sample coach's address who is no longer a coach is left as they are" do
    nadia = User.create!(name: "Nadia Rahim", email: "nadia.rahim@example.sg", roles: %w[student])

    assert_equal 3, SampleWorld.add_explore_coaches!(now: t("2026-12-14 10:00"))
    assert_nil nadia.reload.coach_profile
    assert_equal 1, User.where(email: "nadia.rahim@example.sg").count
  end

  test "the sample coaches are put on the map while place search works, and the one with no place stays without" do
    with_places do |google|
      google.define_singleton_method(:suggest) { |text, session: nil| [ Places::Suggestion.new(google_place_id: "ChIJfarrer02", name: text, address: "Singapore") ] }
      SampleWorld.add_explore_coaches!(now: t("2026-12-14 10:00"))
    end
    placed = SampleWorld::EXPLORE_EMAILS.to_h { [ _1, User.find_by!(email: _1).coach_profile.trips_start_place&.google_place_id ] }
    assert_equal [ "ChIJfarrer02" ] * 3 + [ nil ], placed.values_at("nadia.rahim@example.sg", "ethan.goh@example.sg", "raymond.teo@example.sg", "siti.aminah@example.sg")
  end

  test "the coach at 5 points is given the points again once they have run out" do
    SampleWorld.add_explore_coaches!(now: t("2026-12-14 10:00"))
    raymond = User.find_by!(email: "raymond.teo@example.sg").coach_profile
    assert raymond.hidden_from_search?(t("2026-12-14 11:00"))
    assert_not raymond.hidden_from_search?(t("2026-12-30 11:00")), "points reset after 14 days"

    assert_equal 0, SampleWorld.add_explore_coaches!(now: t("2026-12-30 11:00"))
    assert raymond.reload.hidden_from_search?(t("2026-12-30 12:00"))
    assert_equal 5, PenaltyPoint.count_now(raymond.penalty_points.to_a, t("2026-12-30 12:00"))
    SampleWorld.add_explore_coaches!(now: t("2026-12-30 12:00"))
    assert_equal 10, raymond.penalty_points.count, "points still counting are not added again"
  end

  test "one sample coach's first payout waits for the ID, and Daniel's go, until staff take his badge away" do
    with_payments do
      now = t("2026-12-14 10:00")
      2.times { SampleWorld.add_explore_coaches!(now: now) }
      nadia = CoachProfile.joins(:user).find_by!(users: { email: "nadia.rahim@example.sg" })
      asked = nadia.withdrawals.sole
      assert_equal [ 13_600, "requested", Date.new(2026, 12, 20) ], asked.values_at(:amount_cents, :status, :paid_on)
      assert_equal [ true ], Payouts::List.new(now: t("2026-12-20 10:00")).due.select { _1.withdrawal == asked }.map(&:id_waits)

      daniel = coach_profiles(:daniel)
      assert Payouts::IdFirst.waits?(daniel)
      assert SampleWorld.check_daniels_id!(now: now)
      assert_not Payouts::IdFirst.waits?(daniel)
      Admin::Verification.new(daniel.reload, by: users(:nina), now: now).take_away!("To see what a coach reads")
      assert_not SampleWorld.check_daniels_id!(now: now)
      assert_nil daniel.reload.id_checked_at
    end
  end

  test "nothing is added in production unless it is the test server" do
    Rails.env.stub(:production?, true) do
      assert_equal 0, SampleWorld.add_explore_coaches!
    end
    assert_equal 0, User.where(email: SampleWorld::EXPLORE_EMAILS).count
  end

  test "reloading Daniel's sample week leaves the four coaches alone" do
    SampleWorld.add_explore_coaches!(now: t("2026-12-14 10:00"))
    SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY)
    assert_equal 4, User.where(email: SampleWorld::EXPLORE_EMAILS).count
  end

  test "an anchor that is not a Saturday is refused" do
    assert_raises(ArgumentError) { SampleWorld.load!(anchor_saturday: Date.new(2026, 12, 13)) }
  end

  test "loading twice does not duplicate anything" do
    SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY)
    counts = [ User, Learner, Lesson, RecurringSeries, CoachEarning, Withdrawal, CoachHoliday, CalendarBusyBlock,
               RescheduleRequest, Cancellation, WeeklyAvailability, CoachSport, CoachProfile, Sport, CalendarConnection,
               SeriesWeek, Package, CreditBatch, CreditUse ].to_h { [ _1, _1.count ] }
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

  test "in production it may load only on the test server (HICOACH_STAGING=1)" do
    old = ENV["HICOACH_STAGING"]
    Rails.env.stub(:production?, true) do
      ENV["HICOACH_STAGING"] = nil
      assert_not SampleWorld.allowed_here?
      ENV["HICOACH_STAGING"] = "1"
      assert SampleWorld.allowed_here?
    end
  ensure
    ENV["HICOACH_STAGING"] = old
  end

  test "reloading leaves other development data alone" do
    other_user = User.create!(name: "Other Coach", email: "other.coach@dev.example", roles: %w[coach])
    other_coach = CoachProfile.create!(user: other_user, slug: "other-coach")
    student = User.create!(name: "Other Student", email: "other.student@dev.example", roles: %w[student])
    learner = Learner.create!(name: "Other Student", user: student)
    sport = Sport.find_or_create_by!(name: "Tennis")
    lesson = Lesson.create!(coach_profile: other_coach, sport: sport, learner: learner, payer: student,
                            starts_at: t("2026-12-14 10:00"), ends_at: t("2026-12-14 11:00"), status: "confirmed",
                            created_via: "student_booking", rate_cents: 9000, cancellation_window_hours: 24)
    earning = CoachEarning.create!(coach_profile: other_coach, amount_cents: 500, source: "lesson_charge", earned_at: t("2026-12-01 10:00"))
    2.times { SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY) }
    [ other_user, other_coach, student, learner, lesson, earning ].each { assert _1.class.exists?(_1.id), "#{_1.class} was deleted by the reload" }
  end

  test "a reload clears student holidays, and cancellations and reschedule requests made by sample people" do
    SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY)
    alex_user = User.find_by!(email: "alex@example.sg")
    alex = Learner.find_by!(user: alex_user)
    holiday = StudentHoliday.create!(learner: alex, starts_on: Date.new(2026, 12, 20), ends_on: Date.new(2026, 12, 22),
                                     set_by: User.find_by!(email: "daniel@example.sg"), coach_profile: daniel)
    other = CoachProfile.create!(user: User.create!(name: "O", email: "o@dev.example", roles: %w[coach]), slug: "o-coach")
    other_lesson = Lesson.create!(coach_profile: other, sport: Sport.first, learner: alex, payer: alex_user,
                                  starts_at: t("2026-12-14 10:00"), ends_at: t("2026-12-14 11:00"), status: "cancelled",
                                  created_via: "student_booking", rate_cents: 9000, cancellation_window_hours: 24)
    Cancellation.create!(lesson: other_lesson, cancelled_by: alex_user, reason: "student_holiday", inside_window: true, student_holiday: holiday)
    RescheduleRequest.create!(lesson: other_lesson, requested_by: alex_user, new_starts_at: t("2026-12-14 12:00"),
                              new_ends_at: t("2026-12-14 13:00"), scope: "this_lesson")
    james_wong = User.find_by!(email: "james.wong@example.sg")
    other_lesson2 = Lesson.create!(coach_profile: other, sport: Sport.first, learner: Learner.find_by!(user: james_wong), payer: james_wong,
                                   starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"), status: "cancelled",
                                   created_via: "student_booking", rate_cents: 9000, cancellation_window_hours: 24)
    other_cancellation = Cancellation.create!(lesson: other_lesson2, cancelled_by: james_wong, reason: "student", inside_window: false)
    Cancellation.create!(lesson: Lesson.where(coach_profile: daniel, status: "confirmed").first, reason: "coach_holiday",
                         inside_window: true, coach_holiday: daniel.coach_holidays.first)

    assert_nothing_raised { SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY) }
    assert_equal 0, StudentHoliday.count
    assert_not Cancellation.exists?(other_cancellation.id)
    assert_equal 0, RescheduleRequest.where(lesson: other_lesson).count
    assert_equal 1, Cancellation.joins(:lesson).where(lessons: { coach_profile_id: daniel.id }).count
    assert_equal 1, User.where(email: "alex@example.sg").count
    assert_equal 1, Learner.where(name: "Alex Tan").count
    assert_equal 1, daniel.coach_holidays.count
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
        marcus = Lesson.find_by!(coach_private_note: "Bring the ball machine")
        assert_equal ZONE_NOW.call(today.beginning_of_week + 5), marcus.starts_at.in_time_zone.iso8601
      end

      # Anywhere but development (CI, test, production) the seeds do nothing and need no password.
      ENV.delete("SAMPLE_COACH_PASSWORD")
      assert_nothing_raised { load seeds }
    ensure
      ENV["SAMPLE_COACH_PASSWORD"] = old if old
    end
  end

  # The slice 2 facts about the sample world, in names and Singapore times (no ids), for comparing
  # the fixtures with the seed.
  def journey_facts
    coach = daniel
    name = ->(learner) { learner.name }
    {
      lessons: Lesson.where(coach_profile: coach).includes(:learner)
                     .map { [ name.(_1.learner), _1.starts_at.in_time_zone.iso8601, _1.reserved_credit_minutes,
                            _1.series_usual_starts_at&.in_time_zone&.iso8601.to_s ] }.sort,
      series: RecurringSeries.where(coach_profile: coach).includes(:learner)
                             .map { [ name.(_1.learner), _1.rate_cents, _1.cancellation_window_hours,
                                      _1.lessons_created_until&.iso8601, _1.court_booker, _1.title ] }.sort_by(&:first),
      weeks: SeriesWeek.joins(:recurring_series).where(recurring_series: { coach_profile_id: coach.id }).includes(recurring_series: :learner)
                       .map { [ name.(_1.recurring_series.learner), _1.usual_starts_at.in_time_zone.iso8601, _1.status, _1.reason,
                                _1.coach_holiday&.starts_on&.iso8601 ] }.sort,
      calendars: CalendarConnection.includes(:user).where(user: User.where(email: SampleWorld::EMAILS)).map { _1.user.name }.sort
    }
  end

  test "the seed carries the same payment facts, series snapshots and calendar connections" do
    SampleWorld.load!(anchor_saturday: Date.new(2026, 12, 12))
    assert_equal 60, Lesson.joins(:learner).where(learners: { name: "Chloe" }).where.not(recurring_series_id: nil).first.reserved_credit_minutes
    assert_equal 8000, RecurringSeries.joins(:learner).find_by!(learners: { name: "Sarah Koh" }).rate_cents
    assert CalendarConnection.joins(:user).exists?(users: { name: "Priya Lim" })
  end

  test "the seed's lessons, series, skipped weeks and calendar connections equal the fixtures'" do
    from_fixtures = journey_facts
    assert_equal [ "Daniel Reyes", "Lisa Moh", "Priya Lim", "Ravi Nair", "Sarah Chen" ], from_fixtures[:calendars]
    assert_equal 2, from_fixtures[:weeks].size
    SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY)
    from_seed = journey_facts
    from_fixtures.each_key { |key| assert_equal from_fixtures[key], from_seed[key], key }
  end

  test "moved to another Saturday, the series snapshots and skipped weeks move with it" do
    SampleWorld.load!(anchor_saturday: Date.new(2027, 3, 6))
    ravi = RecurringSeries.joins(:learner).find_by!(learners: { name: "Ravi Nair" })
    assert_equal Date.new(2027, 3, 22), ravi.lessons_created_until
    weeks = SeriesWeek.order(:usual_starts_at).map { _1.usual_starts_at.in_time_zone.iso8601 }
    assert_equal [ "2027-03-18T18:00:00+08:00", "2027-03-20T11:00:00+08:00" ], weeks
  end

  test "a reload clears what the coach journeys record about the sample world" do
    SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY)
    # Ravi Nair's first series lesson: two weeks later is not one of the sample's skipped holiday weeks.
    lesson = Lesson.joins(:learner).where(coach_profile: daniel, status: "confirmed", learners: { name: "Ravi Nair" })
                   .where.not(recurring_series_id: nil).order(:starts_at).first
    series = lesson.recurring_series
    PenaltyPoint.create!(coach_profile: daniel, lesson: lesson, reason: "cancelled_within_24_hours")
    Notify.record(user: lesson.payer, kind: "coach_holiday", lesson: lesson, series: series, holiday: daniel.coach_holidays.first)
    request = RescheduleRequest.create!(lesson: lesson, requested_by: daniel.user, scope: "all_later",
                                        new_starts_at: lesson.starts_at + 1.day, new_ends_at: lesson.ends_at + 1.day)
    request.reschedule_request_weeks.create!(usual_starts_at: lesson.starts_at + 1.week, choice: "skip")
    SeriesPeriod.create!(recurring_series: series, from_on: lesson.starts_at.to_date, offset_minutes: 1440, reschedule_request: request)
    SeriesWeek.create!(recurring_series: series, usual_starts_at: lesson.starts_at + 2.weeks, status: "skipped", reason: "taken", lesson: lesson)
    WeatherReport.create!(lesson: lesson, reported_by: daniel.user, stopped_at: lesson.starts_at + 30.minutes, reported_at: lesson.starts_at + 35.minutes,
                          step_minutes: 15, played_minutes: 30, unplayed_minutes: 30,
                          waived_minutes: 15, waived_at: lesson.starts_at + 40.minutes, waived_by: daniel.user)

    assert_nothing_raised { SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY) }
    assert_equal [ 0, 0, 0, 0, 2, 0 ],
                 [ PenaltyPoint, Notification, RescheduleRequestWeek, SeriesPeriod, SeriesWeek, WeatherReport ].map(&:count)
  end

  test "a reload clears the sample world's chats" do
    SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY)
    # Alex has no sample chat, so this one is new.
    alex = User.find_by!(email: "alex@example.sg")
    chat = Conversation.create!(coach_profile: daniel, person: alex)
    Chat::Post.new(chat, sender: alex, as: "student", text: "Is Saturday still on?", now: t("2026-12-11 18:05")).call
    Chat::Post.new(chat, sender: daniel.user, as: "coach", text: "Yes, see you at 11.", now: t("2026-12-11 18:20")).call

    assert_nothing_raised { SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY) }
    # Only the sample chats are left.
    assert_equal [ 3, 6 ], [ Conversation.count, Message.count ]
    refute Message.exists?(body: "Is Saturday still on?")
  end

  # On the test site on 11 Dec 2026 a reload stopped at a lesson that still had its link: the list of tables
  # to clear had fallen behind the tables added since it was written.
  test "a reload clears lesson links, card payments, group classes and what hangs on them" do
    SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY)
    lesson = Lesson.where(coach_profile: daniel, recurring_series_id: nil).order(:starts_at).first
    payer = lesson.payer
    LessonLink.create!(coach_profile: daniel, lesson: lesson, claimed_by: payer)
    LessonLink.create!(coach_profile: daniel, recurring_series: RecurringSeries.where(coach_profile: daniel).first)
    payment = CardPayment.create!(lesson: lesson, payer: payer, payment_card: give_card(payer), status: "charged",
                                  amount_cents: 8000, charged_cents: 8000, intent_id: "int_1")
    CardDispute.create!(card_payment: payment, airwallex_id: "dst_1", stage: "CHARGEBACK", status: "REQUIRES_RESPONSE",
                        amount_cents: 8000, reason: "PRODUCT_NOT_RECEIVED", opened_at: t("2026-12-12 08:45"))
    UnpaidCharge.create!(lesson: lesson, payer: payer, amount_cents: 8000, reason: "issuer_declined")
    group_class = GroupClass.create!(coach_profile: daniel, sport: lesson.sport, starts_at: t("2026-12-19 09:00"),
                                     ends_at: t("2026-12-19 10:30"), location_name: "Farrer Park Tennis Centre",
                                     capacity: 4, min_students: 2, rates: { "2" => 6000, "3" => 5000, "4" => 5500 })
    GroupClassPlace.create!(group_class: group_class, learner: lesson.learner, payer: payer)

    assert_nothing_raised { SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY) }
    assert_equal [ 0, 0, 0, 0, 0, 0, 0 ],
                 [ LessonLink, CardPayment, CardDispute, PaymentCard, UnpaidCharge, GroupClass, GroupClassPlace ].map(&:count)
  end

  test "the sample world has three chats Daniel has read, and nobody has a WhatsApp number" do
    SampleWorld.load!(anchor_saturday: DESIGN_SATURDAY)
    list = Coach::ConversationList.new(daniel, page: nil, now: now_for(DESIGN_SATURDAY)).call
    assert_equal [ "Lisa Moh", "Marcus Tan", "Priya Lim" ], list[:conversations].map { _1[:name] }
    assert_equal "Great, see you at 11.", list[:conversations].first[:last_message][:text]
    assert_equal 0, Chat::Unread.total_for_coach(daniel)
    assert_empty User.where(email: SampleWorld::EMAILS).where.not(whatsapp_number: nil)

    # Lisa has read Daniel's reply, so his screen shows "Seen" under it.
    lisa = Conversation.find_by!(person: User.find_by!(email: "lisa.moh@example.sg"))
    view = Coach::ConversationView.new(daniel, lisa, now: now_for(DESIGN_SATURDAY)).call
    assert_equal [ false, true, false ], view[:messages].map { _1[:seen] }
  end
end
