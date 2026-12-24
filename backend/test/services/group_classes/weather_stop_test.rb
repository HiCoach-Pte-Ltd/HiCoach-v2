require "test_helper"

# Weather stops a class partway (spec, "Paying for a class", Joshua, 11 Dec 2026), to the cent at his
# figures: three in a 1-hour class pay S$50 each, and it stops after 20 minutes.
class GroupClasses::WeatherStopTest < ActiveSupport::TestCase
  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)
  def stopped = t("2026-12-16 08:20")

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    coach.update!(cancellation_window_hours: 24, cancellation_night_before_minute: nil)
    %i[marcus priya sarah_koh].each { give_card(users(_1)) }
  end

  def class_of_three(step: 15)
    coach.update!(weather_step_minutes: step)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre",
               capacity: 4, min_students: 2, title: "Beginners' clinic",
               rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 },
                        { students: 4, hourly_rate_cents: 5500 } ] }
    group_class = travel_to(now) { GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: now).call }
    travel_to(now) { %i[marcus priya sarah_koh].each { GroupClasses::Join.new(group_class, users(_1), now: now, myself: true).call } }
    group_class
  end

  def report(group_class, at: stopped, now: at) = GroupClasses::WeatherStop.new(group_class, now: now).report(stopped_at: at)
  def run_job(at) = travel_to(at) { ClassPaymentsJob.perform_now }
  def line(group_class) = GroupClasses::Details.call(group_class.reload, now: stopped)[:weather_line]

  def refusal
    yield
    nil
  rescue Requests::Refused => e
    e.code
  end

  # What 20 minutes of a S$50 class costs, by the coach's weather step: the minutes that count, and the
  # cents each student pays.
  { 15 => [ 30, 2500 ], 20 => [ 20, 1667 ], WeatherReport::WHOLE_LESSON => [ 60, 5000 ] }.each do |step, (played, cents)|
    test "stopped after 20 minutes with a step of #{step}: each pays #{cents} cents, with no credit" do
      with_payments do |fake|
        group_class = class_of_three(step: step)
        # The class keeps the step it was made with.
        coach.update!(weather_step_minutes: 60)
        assert_no_difference "CreditBatch.count" do
          report(group_class)
          assert_equal [ stopped, played ], [ group_class.reload.weather_stopped_at, group_class.weather_played_minutes ]
          run_job(t("2026-12-16 08:30"))
          assert_empty fake.captured, "charged for when it would have ended"
          run_job(t("2026-12-16 09:00"))
        end
        assert_equal [ cents ] * 3, fake.captured.map(&:last)
        assert_equal [ group_class.fee.coach_receives_cents(cents) ] * 3, CoachEarning.where(group_class_place: group_class.places).map(&:amount_cents)
      end
    end
  end

  test "a class that started with everyone gone says no price" do
    group_class = class_of_three
    group_class.places.update_all(status: "cancelled", cancelled_at: t("2026-12-16 07:59"))
    assert_empty GroupClasses::Details.call(group_class.reload, now: t("2026-12-16 08:00"))[:lines]
  end

  test "once it has started the page stops filling the class, and once it has ended says what each student pays" do
    group_class = class_of_three
    page = ->(at) { GroupClasses::Details.call(group_class.reload, now: at).values_at(:lines, :can_share) }
    prices = ->(at) { GroupClasses::Details.call(group_class.reload, now: at)[:rates].pluck(:price) }
    assert_match(/\ANeeds at least 2 students/, page.(now).first.sole)
    assert page.(now).last
    assert_equal [ "S$60", "S$50", "S$55" ], prices.(now)
    assert_equal [ [ "Each student pays S$50." ], false ], page.(t("2026-12-16 08:00"))
    assert_empty prices.(t("2026-12-16 08:00")), "the one price it came to, not every size's"
    assert_equal [ [ "This class has ended. Each student pays S$50." ], false ], page.(t("2026-12-16 09:00"))

    report(group_class)
    assert_empty page.(t("2026-12-16 08:45")).first, "weather_line says what they pay"
    assert_equal [ "This class has ended." ], page.(t("2026-12-16 09:00")).first, "weather_line says what they pay"
    group_class.update_columns(weather_stopped_at: nil, weather_played_minutes: nil)
    group_class.places.destroy_all
    assert_equal [ "This class has ended. Nobody joined." ], page.(t("2026-12-16 09:00")).first
  end

  test "a class whose last student cancelled late doesn't say nobody joined, as that student pays" do
    with_payments do
      group_class = class_of_three
      leave = lambda do |name, at|
        travel_to(at) { GroupClasses::Leave.new(group_class, users(name), learner_id: learners(name).id, scope: "this_class", now: at).call }
      end
      leave.(:marcus, now)
      leave.(:priya, now)
      leave.(:sarah_koh, t("2026-12-16 07:00"))
      assert_equal [ "This class has ended. Everyone who joined cancelled." ],
                   GroupClasses::Details.call(group_class.reload, now: t("2026-12-16 09:00"))[:lines]
    end
  end

  test "nothing played: nobody is charged or owes anything, and the holds are let go" do
    with_payments do |fake|
      group_class = class_of_three
      report(group_class, at: t("2026-12-16 08:00"), now: t("2026-12-16 08:03"))
      assert_equal "Weather stopped the class at 8:00 am. Nothing was played, so nobody is charged.", line(group_class)
      run_job(t("2026-12-16 09:00"))
      assert_empty fake.captured
      assert_equal 3, fake.released.size
      assert_empty UnpaidCharge.where(group_class_place: group_class.places)
      assert_equal t("2026-12-16 09:00"), group_class.reload.settled_at
    end
  end

  # Airwallex won't cancel a payment whose money it took, and its message was lost.
  test "nothing played, and the money of one hold was taken: the others are let go, staff have that money, and the class is settled" do
    with_payments do |fake|
      group_class = class_of_three
      taken = group_class.places.find_by!(learner: learners(:marcus)).card_payments.sole
      fake.intent_becomes(taken.intent_id, "SUCCEEDED")
      report(group_class, at: t("2026-12-16 08:00"), now: t("2026-12-16 08:03"))
      2.times { run_job(t("2026-12-16 09:00")) }

      assert_equal 2, fake.released.uniq.size
      assert_empty fake.held
      assert_empty fake.captured
      assert_equal [ taken, taken.amount_cents ], LeftOverPayment.sole.then { [ _1.card_payment, _1.amount_cents ] }
      assert_equal t("2026-12-16 09:00"), group_class.reload.settled_at
    end
  end

  # Joshua, 12 Dec 2026: nothing is charged to a switched-off account. Letting a hold go is no charge.
  test "nothing played, and one of them is switched off: their hold is let go with the others', and the class is settled" do
    with_payments do |fake|
      group_class = class_of_three
      users(:sarah_koh).update_columns(switched_off_at: t("2026-12-16 07:59"))
      report(group_class, at: t("2026-12-16 08:00"), now: t("2026-12-16 08:03"))
      run_job(t("2026-12-16 09:00"))

      assert_empty fake.captured
      assert_empty fake.held
      assert_equal 3, fake.released.size
      assert_equal t("2026-12-16 09:00"), group_class.reload.settled_at
    end
  end

  test "someone who cancelled late pays for the same time, whatever the coach chose about them" do
    with_payments do |fake|
      group_class = class_of_three
      late = t("2026-12-16 07:00")
      GroupClasses::Leave.new(group_class, users(:priya), learner_id: learners(:priya).id, scope: "this_class", now: late).call
      place = group_class.places.find_by!(learner: learners(:priya))
      GroupClasses::AnswerLateCancel.new(group_class, place.id, counts: false, now: late).call
      report(group_class)
      run_job(t("2026-12-16 09:00"))
      assert_equal [ 2500, 3000, 3000 ], fake.captured.map(&:last).sort
      assert_equal 2500, place.card_payments.sole.charged_cents
      # Each is told what they pay: the late one's own price, not the one those who stayed pay.
      words = ->(who) { Push::Words.for(Notification.find_by!(kind: "class_weather_stopped", user: users(who))).body }
      assert_includes words.(:priya), "so you pay S$25."
      assert_includes words.(:marcus), "so you pay S$30."
    end
  end

  test "the sheet says what each time means, and everybody is told what they pay" do
    with_payments do
      group_class = class_of_three
      options = GroupClasses::WeatherStop.new(group_class, now: t("2026-12-16 08:22")).options
      assert_equal "Time played rounds up to the next 15 minutes.", options[:step_line]
      assert_equal [ "8:00 am", "8:05 am", "8:10 am", "8:15 am", "8:20 am" ], options[:stop_times].map { _1[:label] }
      assert_equal [ "2026-12-16T08:20:00+08:00", 30, 30, "Weather stop at 8:20 am" ],
                   options[:stop_times].last.values_at(:stopped_at, :played_minutes, :unplayed_minutes, :button)
      assert_equal [ "30 min counts as played. Each student pays S$25 instead of S$50.", "You earn S$69.30 instead of S$141.60.",
                     "No credit is given for the rest." ], options[:stop_times].last[:lines]
      assert_equal [ "Nothing was played, so nobody is charged.", "You earn nothing for this class." ], options[:stop_times].first[:lines]

      report(group_class)
      assert_equal "Weather stopped the class at 8:20 am. 30 min counts as played, so each student pays S$25.", line(group_class)
      told = Notification.where(kind: "class_weather_stopped")
      assert_equal %i[marcus priya sarah_koh].map { users(_1).id }.sort, told.map(&:user_id).sort
      assert_equal [ [ "2026-12-16T08:20:00+08:00", 30, 2500 ] ], told.map { _1.data.values_at("stopped_at", "played_minutes", "amount_cents") }.uniq
    end
  end

  test "once only, while the class is on, at one of the times offered, with somebody in it" do
    with_payments do
      group_class = class_of_three
      assert_equal "not_reportable", refusal { report(group_class, at: t("2026-12-16 07:59")) }
      assert_equal "not_reportable", refusal { report(group_class, at: stopped, now: t("2026-12-16 09:00")) }
      assert_equal "invalid_time", refusal { report(group_class, at: t("2026-12-16 08:21"), now: t("2026-12-16 08:30")) }
      assert_equal "invalid_time", refusal { report(group_class, at: t("2026-12-16 08:25"), now: t("2026-12-16 08:21")) }
      assert GroupClasses::Details.call(group_class.reload, now: stopped)[:can_report_weather]
      report(group_class)
      assert_not GroupClasses::Details.call(group_class.reload, now: stopped)[:can_report_weather]
      assert_equal "not_reportable", refusal { report(group_class) }
    end
  end
end
