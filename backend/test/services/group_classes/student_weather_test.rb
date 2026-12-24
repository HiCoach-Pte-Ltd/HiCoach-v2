require "test_helper"

# A student reports rain in a group class, by a lesson's rules, and the coach's yes counts for everybody in it
# (Decided, Joshua, M130). Three places in Daniel's 1-hour class on Wed 16 Dec, 8:00 am: Marcus, Priya and Lisa's
# Chloe, at S$50 each with 3 in it. Daniel's step is 15 minutes.
class GroupClasses::StudentWeatherTest < ActiveSupport::TestCase
  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)
  def daniel = users(:daniel)
  def lisa = users(:lisa)
  def at(clock) = t("2026-12-16 #{clock}")
  def place(learner = :chloe) = @class.places.find_by!(learner: learners(learner))

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    coach.update!(cancellation_window_hours: 24, cancellation_night_before_minute: nil, weather_step_minutes: 15)
    %i[marcus priya lisa].each { give_card(users(_1)) }
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre",
               capacity: 4, min_students: 2, title: "Beginners' clinic",
               rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 }, { students: 4, hourly_rate_cents: 5500 } ] }
    travel_to(now) { @class = GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: now).call }
  end

  def everyone_joins
    travel_to(now) do
      %i[marcus priya].each { GroupClasses::Join.new(@class, users(_1), now: now, myself: true).call }
      GroupClasses::Join.new(@class, lisa, now: now, child_names: [ "Chloe" ]).call
    end
  end

  def report(stopped = "08:30", on: place, by: lisa, clock: "08:32")
    travel_to(at(clock)) { Weather::StudentReport.new(by, on, stopped_at: stopped && at(stopped), now: at(clock)).call }
  end
  def answer(agree, on = place, clock: "08:40") = travel_to(at(clock)) { Weather::AnswerStudentReport.new(on, agree: agree, now: at(clock), by: daniel).call }
  def run_job(time) = travel_to(time) { ClassPaymentsJob.perform_now }
  def refusal(&) = assert_raises(Requests::Refused, &).code
  def words(kind) = Notification.where(kind: kind).to_h { [ _1.user, _1.body ] }
  # { learner's first name => what their card was charged }
  def charged = CardPayment.where(status: "charged", group_class_place: @class.places).to_h { [ Copy.first_name(_1.learner.name), _1.charged_cents ] }

  test "agreed: the class stops for everybody, and each pays S$25 of S$50 with no credit" do
    with_payments do
      everyone_joins
      assert_no_difference("CreditBatch.count") do
        report
        assert_equal({ daniel => "Lisa reported that weather stopped play at 8:30 am in Beginners' clinic on Wed 16 Dec. Answer by 10:00 am. If you don't, it is accepted." },
                     words("student_weather_reported"))
        assert_equal [ "accepted", daniel ], answer(true).then { [ _1.status, _1.answered_by ] }
        assert_equal [ at("08:30"), 30, "open" ], @class.reload.then { [ _1.weather_stopped_at, _1.weather_played_minutes, _1.status ] }
        assert_equal [ lisa, users(:marcus), users(:priya) ].sort_by(&:id), words("class_weather_stopped").keys.sort_by(&:id)
        assert_empty words("weather_report_accepted")
        run_job(at("09:00"))
      end
      assert_equal({ "Marcus" => 2500, "Priya" => 2500, "Chloe" => 2500 }, charged)
      assert_equal at("09:00"), @class.reload.settled_at
      assert_empty coach.penalty_points
    end
  end

  test "the coach agrees as the charging job already has the class in hand: each pays S$25, not S$50" do
    with_payments do
      everyone_joins
      report
      in_hand = GroupClass.find(@class.id)
      in_hand.shown_places.load
      answer(true)
      travel_to(at("09:00")) { GroupClasses::Settle.new(in_hand, now: at("09:00")).call }
      assert_equal({ "Marcus" => 2500, "Priya" => 2500, "Chloe" => 2500 }, charged)
    end
  end

  test "the coach agrees between the job's look at the report and at the class: each pays S$25" do
    with_payments do
      everyone_joins
      report
      in_hand = GroupClass.find(@class.id)
      agree = -> { Weather::AnswerStudentReport.new(place, agree: true, now: Time.current, by: daniel).call }
      in_hand.define_singleton_method(:waiting_weather_report) do
        agree.call
        super()
      end
      travel_to(at("09:00")) { GroupClasses::Settle.new(in_hand, now: at("09:00")).call }
      assert_equal({ "Marcus" => 2500, "Priya" => 2500, "Chloe" => 2500 }, charged)
    end
  end

  test "nobody is charged while it waits; unanswered an hour after the class it is accepted" do
    with_payments do
      everyone_joins
      report
      run_job(at("09:30"))
      assert_equal [ {}, nil ], [ charged, @class.reload.settled_at ]
      assert_empty Weather::AcceptUnanswered.new(now: at("09:59")).call
      travel_to(at("10:00")) { LapseRequestsJob.perform_now }
      assert_equal [ "accepted", nil ], place.student_weather_report.then { [ _1.status, _1.answered_by ] }
      run_job(at("10:05"))
      assert_equal({ "Marcus" => 2500, "Priya" => 2500, "Chloe" => 2500 }, charged)
    end
  end

  # Lisa asked before the class to cancel it, Daniel said nothing, and the class is over for an hour. sam: staff who approve payouts.
  def silent_coach
    everyone_joins
    report(nil, clock: "07:00")
    run_job(at("09:30"))
    travel_to(at("10:00")) { LapseRequestsJob.perform_now }
    run_job(at("10:05"))
    assert_equal [ "waiting", {}, nil ], [ place.student_weather_report.status, charged, @class.reload.settled_at ]
    approver
  end

  def approver
    User.create!(email: "sam@hicoach.app", name: "Sam Staff", roles: [ "admin" ], password: "correct-horse").tap do |sam|
      StaffMember.create!(email: sam.email, user: sam, approves_payouts: true)
    end
  end
  def mark(sam, rained:) = travel_to(at("10:30")) { Weather::AskTheCoach.answer(place, rained: rained, by: sam, now: at("10:30")) }

  test "asked before the class and never answered: nobody pays or is let off by silence, and staff mark that it was played" do
    with_payments do
      sam = silent_coach
      assert_equal [ [], [ place ] ], %w[09:59 10:00].map { |clock| Weather::AskTheCoach.to_ask(at(clock)).map(&:group_class_place) }
      assert_match(/Only staff named to approve payouts/, assert_raises(Admin::Refused) { mark(users(:nina), rained: false) }.message)
      mark(sam, rained: false)
      2.times { run_job(at("10:35")) }
      assert_equal({ "Marcus" => 5000, "Priya" => 5000, "Chloe" => 5000 }, charged)
      assert_equal 3, CoachEarning.where(group_class_place: @class.places).count
      assert_equal "The coach told HiCoach that it was played, marked by Sam Staff", Admin::LessonReports.student_weather(place.student_weather_report).text
      assert_match(/answered in the meantime/, assert_raises(Admin::Refused) { mark(sam, rained: true) }.message)
    end
  end

  test "asked before the class and never answered: staff mark that the weather stopped it, and nobody pays" do
    with_payments do |fake|
      mark(silent_coach, rained: true)
      2.times { run_job(at("10:35")) }
      assert_equal [ {}, 3, at("10:35") ], [ charged, fake.released.size, @class.reload.settled_at ]
      assert_empty CoachEarning.where(group_class_place: @class.places)
    end
  end

  test "asked before the class, and the coach neither answers nor comes: Lisa can say so, nobody pays, and staff aren't asked about the rain" do
    with_payments do
      everyone_joins
      report(nil, clock: "07:00")
      travel_to(at("08:15")) { NoShows::Report.new(lisa, place, now: at("08:15")).call }
      travel_to(t("2026-12-17 00:05")) { LapseRequestsJob.perform_now }
      assert_equal "accepted", place.no_show_report.status
      assert_equal "closed", place.student_weather_report.status
      assert_empty Weather::AskTheCoach.to_ask(t("2026-12-17 09:00"))
      run_job(t("2026-12-17 09:00"))
      # The coach didn't come, so nobody pays for the class (M150).
      assert_empty charged
    end
  end

  test "the coach agrees that they didn't come while rain reported before the class waits: that is closed, and nobody is told that weather stopped the class" do
    with_payments do
      everyone_joins
      report(nil, clock: "07:00")
      travel_to(at("08:20")) { NoShows::Report.new(users(:marcus), place(:marcus), now: at("08:20")).call }
      travel_to(at("08:40")) { NoShows::Answer.new(place(:marcus), agree: true, now: at("08:40"), by: daniel).call }
      travel_to(at("10:00")) { LapseRequestsJob.perform_now }
      assert_equal [ "closed", nil ], [ place.student_weather_report.status, @class.reload.weather_stopped_at ]
      assert_equal "the coach didn't show up, so it wasn't asked any more", Admin::LessonReports.answer(place.student_weather_report)
      assert_empty words("class_weather_stopped")
      run_job(at("10:05"))
      assert_empty charged
    end
  end

  test "the coach stops it for weather, and then agrees that they didn't come: the page doesn't say what each student pays for the time played" do
    everyone_joins
    travel_to(at("08:20")) { NoShows::Report.new(users(:marcus), place(:marcus), now: at("08:20")).call }
    travel_to(at("08:40")) { GroupClasses::WeatherStop.new(@class.reload, now: at("08:40")).report(stopped_at: at("08:30")) }
    line = -> { GroupClasses::Details.call(GroupClass.find(@class.id), now: at("08:45"))[:weather_line] }
    assert_not_nil line.call
    travel_to(at("08:45")) { NoShows::Answer.new(place(:marcus), agree: true, now: at("08:45"), by: daniel).call }
    assert_nil line.call
  end

  test "play reported as stopped during the class still waits alone: silence is a yes to that" do
    everyone_joins
    report
    assert_equal "not_reportable", refusal { travel_to(at("08:40")) { NoShows::Report.new(lisa, place, now: at("08:40")).call } }
  end

  test "the coach can still answer in the app while staff are asking" do
    with_payments do
      silent_coach
      answer(false, clock: "10:20")
      assert_empty Weather::AskTheCoach.to_ask(at("10:30"))
      run_job(at("10:35"))
      assert_equal({ "Marcus" => 5000, "Priya" => 5000, "Chloe" => 5000 }, charged)
    end
  end

  test "said no: everybody pays in full, only Lisa is told, and another student can still report it" do
    with_payments do
      everyone_joins
      report
      answer(false)
      assert_equal({ lisa => "Daniel said no to the weather report for Beginners' clinic on Wed 16 Dec, so the class is charged in full. " \
                             "If that's not right, write to hello@hicoach.app." }, words("weather_report_declined"))
      assert_equal("not_waiting", refusal { answer(true) })
      assert_equal("not_reportable", refusal { report(clock: "08:45") })
      report("08:45", on: place(:marcus), by: users(:marcus), clock: "08:46")
      answer(false, place(:marcus), clock: "08:50")
      run_job(at("09:00"))
      assert_equal({ "Marcus" => 5000, "Priya" => 5000, "Chloe" => 5000 }, charged)
    end
  end

  test "before the start it asks to cancel: agreed in time, the class is cancelled for everybody and nobody pays" do
    with_payments do |fake|
      everyone_joins
      assert_equal [ false, true ], %w[06:29 06:30].map { Weather::StudentReport.open?(place, now: at(_1)) }
      report(nil, clock: "07:00")
      answer(true, clock: "07:10")
      assert_equal %w[cancelled weather], @class.reload.values_at(:status, :cancelled_reason)
      assert_equal "accepted", place.student_weather_report.status
      run_job(at("09:00"))
      assert_empty charged
      assert_equal 3, fake.released.size
      assert_empty coach.penalty_points
    end
  end

  test "asked before the start and agreed after it: nothing counts as played" do
    with_payments do
      everyone_joins
      report(nil, clock: "07:50")
      answer(true, clock: "08:10")
      assert_equal [ at("08:00"), 0, "open" ], @class.reload.then { [ _1.weather_stopped_at, _1.weather_played_minutes, _1.status ] }
      run_job(at("09:00"))
      assert_equal [ {}, at("09:00") ], [ charged, @class.reload.settled_at ]
    end
  end

  test "one report on a class waits at a time, and Daniel answers it instead of reporting the weather himself" do
    everyone_joins
    report
    assert_equal("not_reportable", refusal { report(on: place(:marcus), by: users(:marcus), clock: "08:33") })
    assert_equal("not_reportable", refusal { travel_to(at("08:35")) { GroupClasses::WeatherStop.new(@class, now: at("08:35")).report(stopped_at: at("08:30")) } })
    answer(true)
    assert_equal("not_reportable", refusal { report(on: place(:marcus), by: users(:marcus), clock: "08:45") })
  end

  test "a class cancelled another way while it waits closes the report" do
    everyone_joins
    report(nil, clock: "07:00")
    travel_to(at("07:05")) { GroupClasses::Cancel.new(coach, @class, scope: "this_class", reason: "other", now: at("07:05")).call }
    travel_to(at("07:06")) { assert_not Coach::Requests.waiting_class_weather(coach).exists? }
    Weather::AcceptUnanswered.new(now: at("10:00")).call
    assert_equal "closed", place.student_weather_report.status
  end

  test "a time that wasn't offered is refused" do
    everyone_joins
    assert_equal("invalid_time", refusal { report("08:31") })
    assert_equal("invalid_time", refusal { report(nil) })
  end

  test "a lesson's record that the student didn't show up still counts while a class's report waits" do
    lesson = Lesson.where(status: "completed", coach_profile: coach).first
    lesson.update!(student_no_show_at: Time.current)
    before = StudentNoShows.recorded.count
    everyone_joins
    report
    assert_operator before, :positive?
    assert_equal before, StudentNoShows.recorded.count
  end
end
