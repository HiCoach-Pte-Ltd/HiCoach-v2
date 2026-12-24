require "test_helper"

# A student in a group class reports that the coach didn't show up, by a lesson's rules (Joshua, 9 Dec 2026:
# "everything else should just follow the same rules as a normal lesson"). One accepted report is enough: nobody pays. Three places
# in Daniel's 1-hour class on Wed 16 Dec, 8:00 am: Marcus, Priya and Lisa's Chloe, at S$50 each with 3 in it.
class GroupClasses::NoShowTest < ActiveSupport::TestCase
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

  def report(on = place, by: lisa, clock: "08:12") = travel_to(at(clock)) { NoShows::Report.new(by, on, now: at(clock)).call }
  def answer(agree, on = place, clock: "08:20", by: daniel) = travel_to(at(clock)) { NoShows::Answer.new(on, agree: agree, now: at(clock), by: by).call }
  def run_job(time) = travel_to(time) { ClassPaymentsJob.perform_now }
  def refusal(&) = assert_raises(Requests::Refused, &).code
  def words(kind) = Notification.where(kind: kind).order(:user_id).map { [ _1.user, _1.body ] }
  # { learner's first name => what their card was charged }
  def charged = CardPayment.where(status: "charged", group_class_place: @class.places).to_h { [ Copy.first_name(_1.learner.name), _1.charged_cents ] }

  test "agreed: nobody in the class pays, everyone is told, and Daniel earns nothing" do
    with_payments do |fake|
      everyone_joins
      report
      assert_equal [ [ daniel, "Lisa reported that you didn't show up for Chloe's place in Beginners' clinic on Wed 16 Dec, 8:00 am. " \
                               "Answer by midnight. If you don't, nobody pays for this class and you aren't paid for it." ] ], words("no_show_reported")
      assert_equal [ "accepted", daniel ], answer(true).then { [ _1.status, _1.answered_by ] }
      assert_equal [ "confirmed", "open" ], [ place.status, @class.reload.status ]
      missed = "Daniel didn't show up for Beginners' clinic on Wed 16 Dec, 8:00 am, so nothing is charged for"
      assert_equal [ [ lisa, "#{missed} Chloe's place." ], [ users(:marcus), "#{missed} your place." ], [ users(:priya), "#{missed} your place." ] ].to_set,
                   words("no_show_accepted").to_set
      # Marcus and Priya reported nothing, so theirs doesn't speak of a report.
      titles = Notification.where(kind: "no_show_accepted").to_h { [ _1.user, _1.title ] }
      assert_equal({ lisa => "No-show report accepted", users(:marcus) => "Daniel didn't show up", users(:priya) => "Daniel didn't show up" }, titles)

      run_job(at("09:00"))
      assert_empty charged
      assert_equal 3, fake.released.size
      assert_equal at("09:00"), @class.reload.settled_at
      assert_empty CoachEarning.where(group_class_place: @class.places)
      assert_empty UnpaidCharge.where(group_class_place: @class.places)
      assert_empty coach.penalty_points
    end
  end

  # Airwallex took the whole S$60 though HiCoach has it as held: its message was lost.
  def money_taken(fake, on)
    payment = on.card_payments.sole
    assert_equal "held", payment.status
    fake.intent_becomes(payment.intent_id, "SUCCEEDED")
    payment
  end

  # The money goes back to the card once, and the student isn't told that nothing was charged.
  def assert_goes_back(payment, cents: payment.amount_cents)
    left = LeftOverPayment.sole
    assert_equal [ payment, cents, false ], [ left.card_payment, left.amount_cents, left.settled? ]
    assert_equal [ "returned", CardRefund.sole, cents ], [ payment.reload.status, left.card_refund, left.card_refund.amount_cents ]
    assert_equal "#{Copy.money(cents)} charged to your card, #{Copy.money(cents)} is going back", line(payment)
  end

  def line(payment) = Student::PaymentLine.new(payment.group_class_place.reload, payment.payer).call

  test "agreed, and that place's money was taken without HiCoach hearing: it goes back to the card, and the class is settled" do
    with_payments do |fake|
      everyone_joins
      report(place(:marcus), by: users(:marcus))
      answer(true, place(:marcus))
      payment = money_taken(fake, place(:marcus))

      2.times { run_job(at("09:00")) }
      assert_empty charged
      assert_equal %w[released released], [ place(:priya), place ].map { _1.card_payments.sole.status }
      assert_equal 0, CoachEarning.where(group_class_place: @class.places).count
      assert_equal at("09:00"), @class.reload.settled_at
      travel_to(at("09:05")) { assert_goes_back(payment) }
    end
  end

  test "the same when Airwallex's message comes, and when the bank was still to approve the payment" do
    with_payments do |fake|
      everyone_joins
      report(place(:marcus), by: users(:marcus))
      answer(true, place(:marcus))
      payment = money_taken(fake, place(:marcus))
      payment.update!(status: "needs_action", held_at: nil)
      travel_to(at("08:30")) { Payments::Sync.new(payment, now: at("08:30")).call }
      assert_equal 1, LeftOverPayment.count

      run_job(at("09:00"))
      assert_equal at("09:00"), @class.reload.settled_at
      travel_to(at("09:05")) { assert_goes_back(payment) }
    end
  end

  test "a place given up in time whose money was taken: it goes back too" do
    with_payments do |fake|
      everyone_joins
      payment = money_taken(fake, place(:marcus))
      travel_to(now) { GroupClasses::Leave.new(@class, users(:marcus), learner_id: learners(:marcus).id, scope: "this_class", now: now).call }

      2.times { run_job(now + 5.minutes) }
      travel_to(now + 10.minutes) { assert_goes_back(payment) }
    end
  end

  test "money taken for a place that is to be paid for isn't put on staff's list" do
    with_payments do |fake|
      everyone_joins
      payment = money_taken(fake, place(:marcus))
      assert_raises(Payments::Unavailable) { Payments::ReleaseHold.new(payment, now: now).call }
      assert_empty LeftOverPayment.all
      assert_equal "held", payment.reload.status
    end
  end

  test "Airwallex can't be reached: nothing is recorded, and the class waits" do
    with_payments do |fake|
      everyone_joins
      report(place(:marcus), by: users(:marcus))
      answer(true, place(:marcus))
      payment = money_taken(fake, place(:marcus))
      fake.down = true
      run_job(at("09:00"))
      assert_empty LeftOverPayment.all
      assert_equal "held", payment.reload.status
      assert_nil @class.reload.settled_at
    end
  end

  test "while it waits nobody is charged; unanswered at midnight nobody pays" do
    with_payments do
      everyone_joins
      report
      run_job(at("09:00"))
      assert_empty charged
      assert_nil @class.reload.settled_at

      assert_empty NoShows::AcceptUnanswered.new(now: at("23:59")).call
      travel_to(t("2026-12-17 00:00")) { LapseRequestsJob.perform_now }
      assert_equal [ "accepted", nil ], place.no_show_report.then { [ _1.status, _1.answered_by ] }
      assert_includes words("no_show_accepted"), [ daniel, "You didn't answer Lisa's report in time, so nobody pays for Beginners' clinic on Wed 16 Dec, 8:00 am and you aren't paid for it. " \
                                                       "If you disagree, you can report it for 48 hours after the class." ]
      assert_includes words("no_show_accepted"), [ lisa, "Daniel didn't answer in time. Daniel didn't show up for Beginners' clinic on Wed 16 Dec, 8:00 am, so nothing is charged for Chloe's place." ]
      # Marcus reported nothing, so he isn't told of an answer.
      assert_includes words("no_show_accepted"), [ users(:marcus), "Daniel didn't show up for Beginners' clinic on Wed 16 Dec, 8:00 am, so nothing is charged for your place." ]
      run_job(t("2026-12-17 00:05"))
      assert_empty charged
      assert_equal t("2026-12-17 00:05"), @class.reload.settled_at
    end
  end

  test "Daniel was there: the place is charged in full, also when he says so after the class" do
    with_payments do
      everyone_joins
      report
      run_job(at("09:00"))
      answer(false, clock: "09:30")
      assert_includes words("no_show_declined"), [ lisa, "Daniel says Beginners' clinic on Wed 16 Dec, 8:00 am went ahead, so Chloe's place is charged in full. " \
                                                         "If you disagree, you can report it for 48 hours after the class." ]
      run_job(at("09:35"))
      assert_equal({ "Marcus" => 5000, "Priya" => 5000, "Chloe" => 5000 }, charged)
      assert_equal("not_waiting", refusal { answer(true, clock: "09:40") })
    end
  end

  test "weather stops the class while a report waits: what is paid hangs on the report, and it is for the time played" do
    with_payments do
      everyone_joins
      report
      travel_to(at("08:31")) { GroupClasses::WeatherStop.new(@class.reload, now: at("08:31")).report(stopped_at: at("08:30")) }
      paid = "Weather stopped the class at 8:30 am. 30 min counts as played, so you pay S$25"
      line = -> { GroupClasses::Page.new(@class.reload, lisa, now: at("08:32")).weather_line }
      assert_equal "#{paid}, unless Daniel didn't show up.", line.call
      assert_includes words("class_weather_stopped"), [ lisa, "Beginners' clinic on Wed 16 Dec: #{paid}, unless Daniel didn't show up." ]
      assert_equal "#{paid}.", GroupClasses::Page.new(@class, users(:marcus), now: at("08:32")).weather_line, "who reported nothing"

      answer(false, clock: "08:35")
      assert_equal "#{paid}.", line.call
      said = ->(clock) { travel_to(at(clock)) { GroupClasses::Page.new(@class, lisa, now: at(clock)).no_show_lines.sole } }
      ahead = "Daniel says the class went ahead, so Chloe's place is charged for the time played."
      assert_equal "#{ahead} If you disagree, you can report it for 48 hours after the class.", said.call("08:36")
      assert_equal ahead, said.call("09:01"), "the button is there now"
      run_job(at("09:00"))
      assert_equal 2500, charged["Chloe"]
    end
  end

  test "no price is named while Daniel is asked whether anybody pays" do
    everyone_joins
    lines = ->(clock) { GroupClasses::Details.call(@class.reload, now: at(clock))[:lines] }
    assert_equal [ "Each student pays S$50." ], lines.("08:11")
    report
    assert_empty lines.("08:13")
    assert_equal [ "This class has ended." ], lines.("09:00")
    answer(false)
    assert_equal [ "This class has ended. Each student pays S$50." ], lines.("09:00")
  end

  test "Daniel reads about a student who reported for themselves without their name twice" do
    everyone_joins
    settled = -> { travel_to(at("08:40")) { GroupClasses::Details.call(@class.reload) }[:no_show_reports].map { _1[:line] } }
    report(place(:marcus), by: users(:marcus))
    answer(false, place(:marcus))
    assert_equal [ "Marcus reported that you didn't show up. You said the class went ahead." ], settled.call
    report
    answer(false)
    assert_includes settled.call, "Lisa reported that you didn't show up for Chloe. You said the class went ahead."
  end

  test "it can be reported from 10 minutes in until the end, once, and taken back" do
    everyone_joins
    assert_equal [ false, true, true, false ], %w[08:09 08:10 08:59 09:00].map { NoShows::Report.open?(place, now: at(_1)) }
    report
    assert_equal("not_reportable", refusal { report(clock: "08:13") })
    travel_to(at("08:14")) { NoShows::TakeBack.new(place, by: lisa, now: at("08:14")).call }
    assert_equal [ [ daniel, "Lisa took back the report that you didn't show up for Chloe's place in Beginners' clinic on Wed 16 Dec, 8:00 am. The place stays as booked." ] ],
                 words("no_show_withdrawn")
    report(clock: "08:30")
    assert_equal 1, NoShowReport.count
  end

  test "pressed a second before the end, and saved only after the class was charged: refused, so the money taken stands" do
    with_payments do
      everyone_joins
      lock = CoachLock.method(:with)
      waited = false
      wait = lambda do |coach, &work|
        unless waited
          waited = true
          travel_to(at("09:00"))
          ClassPaymentsJob.perform_now
        end
        lock.call(coach, &work)
      end
      travel_to(at("08:59:59"))
      code = CoachLock.stub(:with, wait) { refusal { NoShows::Report.new(lisa, place, now: Time.current).call } }
      assert_equal [ "not_reportable", 0, 5000 ], [ code, NoShowReport.count, charged["Chloe"] ]
    end
  end

  test "two students report the same class: one yes settles both, and nobody can report it again" do
    with_payments do
      everyone_joins
      report
      report(place(:marcus), by: users(:marcus), clock: "08:15")
      requests = travel_to(at("08:16")) { Coach::Requests.new(coach).call }[:class_no_show_reports]
      assert_equal [ place.id, place(:marcus).id ].sort, requests.map { _1[:id] }.sort
      travel_to(at("08:16")) { assert_operator Coach::Requests.waiting_count(coach), :>=, 2 }
      answer(true, place(:marcus))
      assert_equal [ [ "accepted", daniel ] ], NoShowReport.all.map { [ _1.status, _1.answered_by ] }.uniq
      assert_equal 3, words("no_show_accepted").size
      assert_equal("not_waiting", refusal { answer(false) })
      assert_equal("not_reportable", refusal { report(place(:priya), by: users(:priya), clock: "08:30") })
      run_job(at("09:00"))
      assert_empty charged
    end
  end

  test "no to one student's report answers that one alone: another's still decides for everyone" do
    with_payments do
      everyone_joins
      report
      report(place(:marcus), by: users(:marcus), clock: "08:15")
      answer(false)
      run_job(at("09:00"))
      assert_empty charged
      travel_to(t("2026-12-17 00:00")) { LapseRequestsJob.perform_now }
      run_job(t("2026-12-17 00:05"))
      assert_empty charged
      page = GroupClasses::Page.new(@class.reload, lisa, now: t("2026-12-17 00:06"))
      assert_equal [ "Daniel didn't show up for Chloe, so nothing is charged for Chloe's place." ], page.no_show_lines
    end
  end

  test "a student who cancelled late pays nothing either, and is told" do
    with_payments do
      everyone_joins
      travel_to(at("07:00")) { GroupClasses::Leave.new(@class, users(:priya), learner_id: learners(:priya).id, scope: "this_class", now: at("07:00")).call }
      late = place(:priya)
      assert late.late?
      report
      run_job(at("09:00"))
      assert_empty charged
      answer(true, clock: "09:10")
      assert_includes words("no_show_accepted"), [ users(:priya), "Daniel didn't show up for Beginners' clinic on Wed 16 Dec, 8:00 am, so nothing is charged for your place." ]
      run_job(at("09:15"))
      assert_empty charged
      assert_empty UnpaidCharge.where(group_class_place: @class.places)
      assert_equal "Daniel didn't show up, nothing charged", Student::PaymentLine.new(late.reload, users(:priya)).short
      assert_equal [ "Priya cancelled late, but nobody pays for this class." ], GroupClasses::Details.call(@class.reload, now: at("09:20"))[:late_cancels].map { _1[:line] }
      page = GroupClasses::Page.new(@class, users(:priya), now: at("09:20"))
      assert_equal [ "Daniel didn't show up", nil, [ "Daniel didn't show up, so nothing is charged for your place." ] ], [ page.title, page.intro, page.late_lines ]
    end
  end

  test "money taken for a place cancelled late, in a class the coach missed: the page doesn't stop at nothing is charged" do
    with_payments do |fake|
      everyone_joins
      travel_to(at("07:00")) { GroupClasses::Leave.new(@class, users(:priya), learner_id: learners(:priya).id, scope: "this_class", now: at("07:00")).call }
      report
      answer(true)
      said = -> { GroupClasses::Page.new(@class.reload, users(:priya), now: at("09:05")).then { [ *_1.late_lines, *_1.money_back_line ] } }
      assert_equal [ "Daniel didn't show up, so nothing is charged for your place." ], said.call
      payment = money_taken(fake, place(:priya))
      run_job(at("09:00"))
      travel_to(at("09:05")) do
        assert_equal [ "Daniel didn't show up, so nothing is charged for your place.", "The S$#{payment.amount_cents / 100} already taken from your card goes back to it." ], said.call
        assert_goes_back(payment)
      end
    end
  end

  test "an adult's own place isn't named after them again, to the coach" do
    with_payments do
      everyone_joins
      priya = users(:priya)
      line = ->(clock) { GroupClasses::Details.call(@class.reload, now: at(clock))[:no_show_reports].sole[:line] }
      report(place(:priya), by: priya)
      assert_includes words("no_show_reported").sole.last, "Priya reported that you didn't show up for Beginners' clinic on Wed 16 Dec, 8:00 am. "
      travel_to(at("08:14")) { NoShows::TakeBack.new(place(:priya), by: priya, now: at("08:14")).call }
      assert_equal "Priya took back the report that you didn't show up for Beginners' clinic on Wed 16 Dec, 8:00 am. The place stays as booked.",
                   words("no_show_withdrawn").sole.last
      report(place(:priya), by: priya, clock: "08:15")
      answer(false, place(:priya))
      assert_equal "Priya reported that you didn't show up. You said the class went ahead.", line.("08:21")
      place(:priya).no_show_report.update!(status: "accepted")
      assert_equal "You agreed that you didn't show up, so nobody pays for this class.", line.("08:21")
      place(:priya).no_show_report.update!(answered_by: nil)
      assert_equal "You didn't answer Priya's report in time, so nobody pays for this class.", line.("08:21")
    end
  end

  test "siblings: each child's place has its own button until one report waits, which is enough" do
    with_payments do
      everyone_joins
      travel_to(now) { GroupClasses::Join.new(@class, lisa, now: now, child_names: [ "Ethan" ], child_birth_years: [ "2016" ]).call }
      page = ->(clock) { GroupClasses::Page.new(@class.reload, lisa, now: at(clock)) }
      both = [ "My coach didn't show up for Chloe", "My coach didn't show up for Ethan" ]
      assert_equal both, page.("08:11").no_show_buttons.map(&:label).sort
      report
      assert_empty page.("08:13").no_show_buttons
      assert_equal [ "Take back Chloe's report" ], page.("08:13").no_show_take_backs.map(&:label)
      assert_equal [ "You reported that Daniel didn't show up for Chloe. Daniel can answer until midnight. If Daniel doesn't, nobody pays for this class." ],
                   page.("08:13").no_show_lines
      travel_to(at("08:14")) { NoShows::TakeBack.new(place, by: lisa, now: at("08:14")).call }
      assert_equal both, page.("08:14").no_show_buttons.map(&:label).sort
      report(clock: "08:15")
      answer(true)
      page = GroupClasses::Page.new(@class.reload, lisa, now: at("08:21"))
      assert_empty page.no_show_buttons
      assert_equal %w[Chloe Ethan].map { "Daniel didn't show up for #{_1}, so nothing is charged for #{_1}'s place." }.sort, page.no_show_lines.sort
      run_job(at("09:00"))
      assert_empty charged
    end
  end

  test "siblings: 'I was there' to the report for one child counts for the other, so each place can be disagreed about" do
    with_payments do
      everyone_joins
      travel_to(now) { GroupClasses::Join.new(@class, lisa, now: now, child_names: [ "Ethan" ], child_birth_years: [ "2016" ]).call }
      ethan = @class.places.joins(:learner).find_by!(learners: { name: "Ethan" })
      assert_includes Student::ClassNoShowPage.new(place, lisa).intro_lines, "This report counts for Ethan's place too."
      report
      report(place(:priya), by: users(:priya), clock: "08:15")
      # After the class, when Lisa can't report Ethan's any more.
      answer(false, clock: "09:30")
      assert_equal %w[declined declined waiting], [ place, ethan, place(:priya) ].map { _1.reload.no_show_report.status }
      assert_equal [ lisa.id, place.no_show_report.reported_at, daniel.id ], ethan.no_show_report.then { [ _1.reported_by_id, _1.reported_at, _1.answered_by_id ] }
      assert_nil place(:marcus).no_show_report
      assert_equal %w[Chloe's Ethan's].map { "Daniel says Beginners' clinic on Wed 16 Dec, 8:00 am went ahead, so #{_1} place is charged in full. If you disagree, you can report it for 48 hours after the class." },
                   words("no_show_declined").map(&:last).sort
      answer(false, place(:priya), clock: "09:31")
      run_job(at("09:35"))
      assert_equal [ "Report for Chloe", "Report for Ethan" ], GroupClasses::Page.new(@class.reload, lisa, now: at("09:40")).disagree_buttons.map(&:label).sort
      travel_to(at("09:41")) { Disagreements::Write.new(ethan.reload, user: lisa, side: "student", text: "Nobody came.", now: at("09:41")).call }
      assert_equal ethan, Disagreement.sole.subject
    end
  end

  test "siblings: a report counts for no place that has its own report or whose money is taken, and one child has no such line" do
    with_payments do
      everyone_joins
      assert_empty Student::ClassNoShowPage.new(place, lisa).intro_lines.grep(/counts for/)
      travel_to(now) { GroupClasses::Join.new(@class, lisa, now: now, child_names: [ "Ethan" ], child_birth_years: [ "2016" ]).call }
      ethan = @class.places.joins(:learner).find_by!(learners: { name: "Ethan" })
      also = -> { NoShows::Report.also_for(place, lisa) }
      assert_equal [ ethan ], also.call
      own = NoShowReport.create!(group_class_place: ethan, reported_by: lisa, reported_at: at("08:11"), status: "waiting")
      assert_empty also.call
      own.update!(status: "withdrawn")
      assert_equal [ ethan ], also.call
      ethan.card_payments.sole.update!(status: "charged", charged_cents: 5000)
      assert_empty also.call
    end
  end

  test "siblings: the other parent's report doesn't take the button away, as they may take it back too late to report" do
    with_payments do
      everyone_joins
      travel_to(now) { GroupClasses::Join.new(@class, lisa, now: now, child_names: [ "Ethan" ], child_birth_years: [ "2016" ]).call }
      [ lisa, users(:james_wu) ].each { GuardianLink.find_or_create_by!(parent: _1, learner: learners(:chloe)) }
      report(by: users(:james_wu))
      page = GroupClasses::Page.new(@class.reload, lisa, now: at("08:13"))
      assert_equal [ "My coach didn't show up for Ethan" ], page.no_show_buttons.map(&:label)
      assert_equal [ "Take back Chloe's report" ], page.no_show_take_backs.map(&:label)
    end
  end

  test "a place given up, also one paid for late, can't be reported" do
    with_payments do
      everyone_joins
      travel_to(at("07:00")) { GroupClasses::Leave.new(@class, lisa, learner_id: learners(:chloe).id, scope: "this_class", now: at("07:00")).call }
      assert place.late?
      assert_equal("not_reportable", refusal { report })
    end
  end

  test "once Daniel stopped the class for weather it can't be reported, and a waiting report doesn't stop him" do
    with_payments do
      everyone_joins
      report(place(:marcus), by: users(:marcus))
      travel_to(at("08:20")) { GroupClasses::WeatherStop.new(@class, now: at("08:20")).report(stopped_at: at("08:20")) }
      assert_equal("not_reportable", refusal { report(clock: "08:21") })
      answer(true, place(:marcus), clock: "08:30")
      run_job(at("09:00"))
      assert_empty charged
    end
  end

  test "a month paid before monthly payments were taken out: the class's share waits, then goes back to the card" do
    with_payments do
      weekly = travel_to(now) do
        GroupClasses::Create.new(coach, ActionController::Parameters.new(
                                          starts_at: "2026-12-17T08:00:00+08:00", duration_minutes: 60, repeats: true, location_name: "Kallang Tennis Centre",
                                          capacity: 4, min_students: 1, rates: (1..4).map { { students: _1, hourly_rate_cents: 6000 } }
                                        ), now: now).call
      end
      weekly.group_class_series.update!(monthly_price_cents: 18_000)
      travel_to(now) { give_month(weekly.group_class_series, learner: learners(:marcus), payer: users(:marcus), now: now) }
      place = weekly.places.confirmed.sole
      assert place.monthly
      travel_to(t("2026-12-17 08:12")) { NoShows::Report.new(users(:marcus), place, now: Time.current).call }
      share = ClassMonthShare.find_by!(group_class: weekly)
      # The class of the week before, which nobody reported.
      before = weekly.dup.tap { _1.update!(code: nil, starts_at: weekly.starts_at - 1.week, ends_at: weekly.ends_at - 1.week) }
      earned = share.dup.tap { _1.update!(group_class: before) }
      run_job(t("2026-12-17 09:05"))
      assert_equal %w[kept earned], [ share, earned ].map { _1.reload.status }
      travel_to(t("2026-12-17 09:10")) { NoShows::Answer.new(place, agree: true, now: Time.current, by: daniel).call }
      run_job(t("2026-12-17 09:15"))
      assert_equal "back", share.reload.status
      assert_equal share.cents, share.class_month.card_refunds.sum(:amount_cents)
      assert_equal [ t("2026-12-17 09:05") ], CoachEarning.where(source: "class_month").pluck(:earned_at), "for the week before alone"
    end
  end

  test "the parent who paid the month hears the answer too, when the place that week is the other parent's" do
    weekly = travel_to(now) do
      GroupClasses::Create.new(coach, ActionController::Parameters.new(
                                        starts_at: "2026-12-17T08:00:00+08:00", duration_minutes: 60, repeats: true, location_name: "Kallang Tennis Centre",
                                        capacity: 4, min_students: 1, rates: (1..4).map { { students: _1, hourly_rate_cents: 6000 } }
                                      ), now: now).call
    end
    weekly.group_class_series.update!(monthly_price_cents: 18_000)
    travel_to(now) { give_month(weekly.group_class_series, learner: learners(:chloe), payer: users(:priya), now: now) }
    GuardianLink.find_or_create_by!(parent: lisa, learner: learners(:chloe))
    place = weekly.places.confirmed.sole
    place.update!(payer: lisa)
    travel_to(t("2026-12-17 08:12")) { NoShows::Report.new(lisa, place, now: Time.current).call }
    travel_to(t("2026-12-17 09:10")) { NoShows::Answer.new(place, agree: true, now: Time.current, by: daniel).call }
    assert_equal [ lisa, users(:priya) ].map(&:name).sort, Notification.where(kind: "no_show_accepted").map { _1.user.name }.sort
  end

  test "a family can't close their account while a report waits, and HiCoach can't pay the coach for the place" do
    with_payments do
      everyone_joins
      report
      items = travel_to(at("09:05")) { Student::CloseAccount.new(lisa, now: at("09:05")).outstanding }
      assert_equal "A report you sent about a class is waiting for the coach's answer.", items.find { _1.code == "my_reports" }.line
      lisa.update!(switched_off_at: at("09:06"))
      staff = StaffMember.first
      StaffMember.stub(:approves_payouts?, true) do
        error = travel_to(at("09:10")) { assert_raises(Admin::Refused) { SwitchedOff.cover(place, by: staff, now: at("09:10")) } }
        assert_match(/waiting for an answer on that class place/, error.message)
      end
    end
  end

  test "the coach's class says how each report stands, and nobody in it can rate the coach for a class he missed" do
    with_payments do
      everyone_joins
      report
      reports = ->(clock) { GroupClasses::Details.call(@class.reload, now: at(clock))[:no_show_reports] }
      assert_equal [ { id: place.id, learner_name: "Chloe",
                       line: "Lisa reported at 8:12 am that you didn't show up. If you agree, nobody pays for this class. " \
                             "You get no penalty point.",
                       answer_by_line: "Answer by midnight. If you don't, nobody pays for this class and you aren't paid for it.",
                       disagreement: nil, disagree: nil } ], reports.("08:13")
      answer(true)
      assert_equal [ [ "You agreed that you didn't show up, so nobody pays for this class.", nil ] ], reports.("08:21").map { _1.values_at(:line, :answer_by_line) }
      # Only the class could let them.
      Lesson.where(payer: [ lisa, users(:priya) ]).update_all(status: "declined")
      rates = ->(user) { Reviews::Allowed.call(author: users(user), coach: coach, now: at("10:00")) }
      assert_equal [ false, false ], [ rates.(:lisa), rates.(:priya) ]
    end
  end
end
