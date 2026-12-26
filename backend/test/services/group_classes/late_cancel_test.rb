require "test_helper"

# Cancelling a place in a class late (spec, "Paying for a class", Joshua, 11 Dec 2026). The class is 1
# hour on Wed 16 Dec at 8:00 am, for up to 4 and needing 2, at his figures: S$60 each for two, S$50
# each for three, S$55 each for four. Free cancellation ends on Tue 15 Dec at 8:00 am.
class GroupClasses::LateCancelTest < ActiveSupport::TestCase
  def now = t("2026-12-12 08:45")
  # An hour before the class.
  def late = t("2026-12-16 07:00")
  def coach = coach_profiles(:daniel)

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    coach.update!(cancellation_window_hours: 24, cancellation_night_before_minute: nil)
    %i[marcus priya sarah_koh lisa].each { give_card(users(_1)) }
  end

  def make_class(**overrides)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre",
               capacity: 4, min_students: 2, title: "Beginners' clinic",
               rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 },
                        { students: 4, hourly_rate_cents: 5500 } ] }.merge(overrides)
    travel_to(now) { GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: now).call }
  end

  def join(group_class, user, at: now, **who)
    who = { myself: true } if who.empty?
    travel_to(at) { GroupClasses::Join.new(group_class, users(user), now: at, **who).call }
  end

  def leave(group_class, user, at:, learner: user, scope: "this_class")
    GroupClasses::Leave.new(group_class, users(user), learner_id: learners(learner).id, scope: scope, now: at).call
  end

  def answer(group_class, learner, counts:, at: late)
    GroupClasses::AnswerLateCancel.new(group_class, place_of(group_class, learner).id, counts: counts, now: at).call
  end

  def run_job(at) = travel_to(at) { ClassPaymentsJob.perform_now }
  def place_of(group_class, learner) = group_class.places.find_by!(learner: learners(learner))
  def asked(group_class, at: late) = GroupClasses::LateCancel.waiting(group_class.reload, now: at)
  def listed(group_class, at: late) = GroupClasses::Details.call(group_class.reload, now: at)[:late_cancels]
  def told(user, kind) = Notification.where(user: users(user), kind: kind)

  # What each student was charged, by learner.
  def charged(group_class)
    group_class.places.includes(:learner, :card_payments).to_h { |place| [ place.learner.name, place.card_payments.sum { _1.charged_cents.to_i } ] }
  end

  def refusal
    yield
    nil
  rescue Requests::Refused => e
    e.code
  end

  # Marcus, Priya and Sarah have joined; Priya cancels an hour before.
  def class_priya_left(**overrides)
    make_class(**overrides).tap do |group_class|
      %i[marcus priya sarah_koh].each { join(group_class, _1) }
      leave(group_class, :priya, at: late)
    end
  end

  test "with no answer from the coach, Priya counts: all three pay S$50" do
    with_payments do |fake|
      group_class = class_priya_left
      assert_equal 5000, place_of(group_class, :priya).late_charge_cents
      run_job(late)
      assert_empty fake.released, "her hold is kept until the class ends"

      run_job(t("2026-12-16 09:00"))
      assert_equal({ "Marcus Tan" => 5000, "Priya Lim" => 5000, "Sarah Koh" => 5000 }, charged(group_class))
      assert_equal [ 4720 ] * 3, CoachEarning.where(group_class_place: group_class.places).map(&:amount_cents)
      assert_equal "Priya cancelled late and pays S$50. You didn't choose before the class started, so Priya still counts towards the class size.",
                   listed(group_class, at: t("2026-12-16 09:00")).sole[:line]
    end
  end

  test "the coach says Priya counts: the same S$50 each" do
    with_payments do
      group_class = class_priya_left
      answer(group_class, :priya, counts: true)
      run_job(t("2026-12-16 09:00"))
      assert_equal({ "Marcus Tan" => 5000, "Priya Lim" => 5000, "Sarah Koh" => 5000 }, charged(group_class))
    end
  end

  test "the coach says Priya doesn't count: the other two pay S$60, and Priya still pays S$50" do
    with_payments do
      group_class = class_priya_left
      answer(group_class, :priya, counts: false)
      run_job(t("2026-12-16 09:00"))
      assert_equal({ "Marcus Tan" => 6000, "Priya Lim" => 5000, "Sarah Koh" => 6000 }, charged(group_class))
    end
  end

  test "the coach is asked what the others pay, with each answer's price, once" do
    with_payments do
      group_class = class_priya_left
      asked = travel_to(late) { Coach::Requests.new(coach).call[:late_class_cancels].sole }
      assert_equal [ "Priya Lim", "Priya cancelled late and pays S$50.", "What do the other 2 students pay?",
                     "Choose before Wed 16 Dec, 8:00 am. If you don't, Priya still counts. You can't change your answer afterwards." ],
                   asked.values_at(:learner_name, :line, :question, :answer_by_line)
      assert_equal [ [ true, "S$50 each, as if Priya came" ], [ false, "S$60 each, the rate for 2" ] ], asked[:choices].map(&:values)
      assert_equal [ group_class.id, "Beginners' clinic" ], asked[:group_class].values_at(:id, :title)
      before = travel_to(late) { Coach::Requests.waiting_count(coach) }

      answer(group_class, :priya, counts: false)
      assert_equal before - 1, travel_to(late) { Coach::Requests.waiting_count(coach) }
      assert_equal [ "Priya cancelled late and pays S$50. You chose that Priya doesn't count towards the class size.", nil, [] ],
                   listed(group_class).sole.values_at(:line, :question, :choices)
      assert_equal "not_waiting", refusal { answer(group_class, :priya, counts: true) }
      assert_equal false, place_of(group_class, :priya).still_counts
    end
  end

  test "once the class starts there is nothing to answer" do
    with_payments do
      group_class = class_priya_left
      start = t("2026-12-16 08:00")
      assert_equal "not_waiting", refusal { answer(group_class, :priya, counts: false, at: start) }
      assert_empty travel_to(start) { Coach::Requests.waiting_late_class_cancels(coach) }
      assert_nil place_of(group_class, :priya).still_counts
    end
  end

  test "with two in the class, one who cancels late pays S$60 and nothing is asked: the other pays S$60 either way" do
    with_payments do
      group_class = make_class
      %i[marcus priya].each { join(group_class, _1) }
      leave(group_class, :priya, at: late)
      assert_empty asked(group_class)
      assert_equal "Priya cancelled late and pays S$60.", listed(group_class).sole[:line]
      run_job(t("2026-12-16 09:00"))
      assert_equal({ "Marcus Tan" => 6000, "Priya Lim" => 6000 }, charged(group_class))
    end
  end

  test "cancelling in time is free: free cancellation ends at 8:00 am the day before" do
    with_payments do |fake|
      group_class = make_class
      %i[marcus priya sarah_koh].each { join(group_class, _1) }
      leave(group_class, :priya, at: t("2026-12-15 08:00"))
      leave(group_class, :marcus, at: t("2026-12-15 08:01"))
      assert_equal [ 6000, nil ], [ place_of(group_class, :marcus).late_charge_cents, place_of(group_class, :priya).late_charge_cents ]
      run_job(t("2026-12-15 08:05"))
      assert_equal 1, fake.released.size
      assert_empty told(:priya, "class_late_charge")
      assert_equal 6000, told(:marcus, "class_late_charge").sole.data["amount_cents"]
    end
  end

  test "the coach is told what a late one pays" do
    with_payments { class_priya_left }
    assert_equal [ "Priya Lim", 5000, 2 ],
                 told(:daniel, "class_left").sole.data.values_at("learner_name", "late_charge_cents", "joined")
  end

  test "someone else takes the last place: Priya pays nothing and is told, and the coach is asked nothing" do
    with_payments do
      group_class = class_priya_left(capacity: 3, rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 } ])
      assert_equal 1, asked(group_class).size
      assert_equal :joined, join(group_class, :lisa, at: late + 5.minutes).status
      assert_nil place_of(group_class, :priya).late_charge_cents
      assert_equal 1, told(:priya, "class_place_taken").count
      assert_empty asked(group_class)
      # The coach still had the question open.
      said = assert_raises(Requests::Refused) { answer(group_class, :priya, counts: false, at: late + 6.minutes) }.message
      assert_equal "There's nothing to choose any more: somebody took Priya's place, so Priya pays nothing for it.", said

      run_job(t("2026-12-16 09:00"))
      assert_equal [ 0, 5000, 5000, 5000 ], charged(group_class).values.sort
      assert_equal 0, charged(group_class)["Priya Lim"]
    end
  end

  test "Priya and then Marcus cancel late and one person joins: only Priya, who left first, pays nothing" do
    with_payments do
      group_class = class_priya_left(capacity: 3, rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 } ])
      leave(group_class, :marcus, at: late + 5.minutes)
      join(group_class, :lisa, at: late + 10.minutes)
      assert_equal [ 1, 0 ], [ told(:priya, "class_place_taken").count, told(:marcus, "class_place_taken").count ]

      run_job(t("2026-12-16 09:00"))
      assert_equal({ "Marcus Tan" => 5000, "Priya Lim" => 0, "Sarah Koh" => 5000 }, charged(group_class).slice("Marcus Tan", "Priya Lim", "Sarah Koh"))
    end
  end

  test "with a place to spare, someone joining doesn't take Priya's: four pay the rate for four" do
    with_payments do
      group_class = class_priya_left
      join(group_class, :lisa, at: late + 5.minutes)
      run_job(t("2026-12-16 09:00"))
      assert_equal 5000, charged(group_class)["Priya Lim"], "the price when she cancelled"
      assert_equal [ 5000, 5500, 5500, 5500 ], charged(group_class).values.sort
    end
  end

  test "Priya joins again: the charge for cancelling is gone, and she pays as the others do" do
    with_payments do
      group_class = class_priya_left
      answer(group_class, :priya, counts: false)
      assert_equal :joined, join(group_class, :priya, at: late + 10.minutes).status
      assert_equal [ "confirmed", nil, nil ], place_of(group_class, :priya).attributes.values_at("status", "late_charge_cents", "still_counts")
      run_job(t("2026-12-16 09:00"))
      assert_equal [ 5000 ], charged(group_class).values.uniq
    end
  end

  test "the coach cancels the class afterwards: Priya is told with the others, and nobody is charged" do
    with_payments do |fake|
      group_class = class_priya_left
      assert_equal "Its 3 students are told, and nobody is charged.", GroupClasses::Details.call(group_class.reload, now: late)[:cancel_line]
      GroupClasses::Cancel.new(coach, group_class, scope: "this_class", reason: "other", now: late + 10.minutes).call
      assert_equal 1, told(:priya, "class_cancelled").count
      run_job(t("2026-12-16 09:00"))
      assert_empty fake.captured
      assert_equal 3, fake.released.size
      assert_empty listed(group_class)
    end
  end

  test "a late cancel doesn't make the class too small, and with everybody gone late they still pay" do
    with_payments do
      group_class = make_class
      %i[marcus priya].each { join(group_class, _1) }
      %i[marcus priya].each { leave(group_class, _1, at: t("2026-12-15 12:00")) }
      GroupClasses::MinimumCheck.call(now: t("2026-12-15 20:00"))
      assert_equal "open", group_class.reload.status
      assert_empty asked(group_class, at: t("2026-12-15 20:00")), "there are no others"
      run_job(t("2026-12-16 09:00"))
      assert_equal({ "Marcus Tan" => 6000, "Priya Lim" => 6000 }, charged(group_class))
    end
  end

  test "another booking takes the time of a class everybody left late: they pay nothing and are told" do
    with_payments do
      group_class = make_class(min_students: 1, capacity: 2,
                               rates: [ { students: 1, hourly_rate_cents: 8000 }, { students: 2, hourly_rate_cents: 5000 } ])
      join(group_class, :marcus)
      leave(group_class, :marcus, at: late)
      assert_equal 8000, place_of(group_class, :marcus).late_charge_cents
      Requests::DeclineCompeting.call(coach, starts_at: group_class.starts_at, ends_at: group_class.ends_at, except: [], now: late)
      assert_nil place_of(group_class, :marcus).late_charge_cents
      assert_equal 1, told(:marcus, "class_place_taken").count
    end
  end

  test "a declined card is owed for the late place's own price" do
    with_payments do |fake|
      group_class = class_priya_left
      answer(group_class, :priya, counts: false)
      place = place_of(group_class, :priya)
      place.card_payments.sole.update!(status: "released")
      fake.decline_with = "issuer_declined"
      run_job(t("2026-12-16 09:00"))
      assert_equal 5000, place.reload.unpaid_charge.amount_cents
      assert_equal "Priya cancelled late and pays S$50. Not paid yet. You chose that Priya doesn't count towards the class size.",
                   listed(group_class, at: t("2026-12-16 09:00")).sole[:line]
    end
  end

  test "a student's holiday set late is charged the same way, and its review says so" do
    with_payments do
      group_class = make_class
      %i[marcus priya sarah_koh].each { join(group_class, _1) }
      plan = StudentHolidays::Plan.new(users(:priya), learners: [ learners(:priya) ], starts_on: Date.new(2026, 12, 16),
                                                      ends_on: Date.new(2026, 12, 17), now: late)
      line = Student::HolidayReview.new(plan, users(:priya), now: late).lines.find { _1.title.start_with?("Beginners' clinic") }
      assert_equal "Your place is given up. It's less than 24 hours before the class, so you pay S$50 for the place.", line.detail
      assert line.charged

      StudentHolidays::Set.new(users(:priya), learners: [ learners(:priya) ], starts_on: Date.new(2026, 12, 16), ends_on: Date.new(2026, 12, 17),
                                              now: late).call
      assert_equal 5000, place_of(group_class, :priya).late_charge_cents
    end
  end

  def coach_holiday(learner, at:, **more)
    { learners: [ learners(learner) ], starts_on: Date.new(2026, 12, 16), ends_on: Date.new(2026, 12, 17), now: at, coach: coach, **more }
  end

  def coach_review(learner, at: late)
    Coach::StudentHolidayReview.new(StudentHolidays::Plan.new(coach.user, **coach_holiday(learner, at: at)), now: at)
  end

  # Whether the same holiday, sent again an hour later, is answered as done.
  def sent_again?(learner, waive:)
    Coach::SentAgain.new(coach).student_holiday(learners(learner), starts_on: Date.new(2026, 12, 16), ends_on: Date.new(2026, 12, 17), waive: waive, now: late + 1.hour).present?
  end

  test "a holiday the coach sets for a student late charges the place as it charges a lesson, and the coach reads it first" do
    with_payments do
      group_class = make_class
      %i[marcus priya].each { join(group_class, _1) }
      join(group_class, :lisa, child_names: [ "Chloe" ])
      review = coach_review(:chloe)
      line = review.lines.find { _1.title.start_with?("Beginners' clinic") }
      assert_equal [ "Chloe's place is given up. It's less than 24 hours before the class, so Lisa pays S$50 for the place.", true ], [ line.detail, line.charged ]
      assert_equal({ label: "Waive the late charges", detail: "Lisa pays nothing for the class place, so you aren't paid for it." }, review.waive)

      travel_to(late) { StudentHolidays::Set.new(coach.user, **coach_holiday(:chloe, at: late)).call }
      assert_equal 5000, place_of(group_class, :chloe).late_charge_cents
      set = StudentHoliday.find_by!(learner: learners(:chloe), starts_on: Date.new(2026, 12, 16))
      stays = "Chloe's place in Beginners' clinic on Wed 16 Dec, 8:00 am stays given up."
      { coach.user => [ Coach::StudentHolidayChangeReview, :rejoin_lines, "#{stays} Lisa still pays S$50 for it." ],
        users(:lisa) => [ Student::HolidayChangeReview, :rejoins, "#{stays} You still pay S$50 for it. You can join the class again while there's a place." ] }.each do |who, (review, lines, words)|
        change = StudentHolidays::Change.new(set, by: who, now: late)
        asked = who == users(:lisa) ? review.new(change, who, now: late) : review.new(change, now: late)
        assert_equal [ words ], asked.public_send(lines).map { _1.respond_to?(:line) ? _1.line : _1 }
      end
      assert_equal [ 5000 ], told(:lisa, "class_late_charge").map { _1.data["amount_cents"] }
      assert_equal [ true, false ], [ false, true ].map { sent_again?(:chloe, waive: _1) }, "asking for the same with the charges waived is something else"
      run_job(late)
      run_job(t("2026-12-16 09:00"))
      assert_equal 5000, charged(group_class)["Chloe"]
      assert_equal 4720, CoachEarning.find_by!(group_class_place: place_of(group_class, :chloe)).amount_cents
    end
  end

  { false => "weren't waived", true => "are waived" }.each do |waive, says|
    test "a day added gives up the class place late, and the charges #{says}: the same dates sent again with the switch the other way are refused" do
      with_payments do
        group_class = make_class
        %i[marcus priya sarah_koh].each { join(group_class, _1) }
        day = group_class.starts_at.to_date
        away = StudentHolidays::Set.new(coach.user, learners: [ learners(:priya) ], coach: coach, starts_on: day + 1, ends_on: day + 1, now: late - 1.hour).call.sole
        press = ->(on) { StudentHolidays::Change.new(StudentHoliday.find(away.id), by: coach.user, now: late, dates: [ day, day + 1 ], waive: on).call }
        press.(waive)
        cost = -> { place_of(group_class, :priya).reload.late_charge_cents }
        assert_equal waive, cost.call.nil?
        assert_no_changes(cost) do
          assert_nothing_raised { press.(waive) }
          assert_includes assert_raises(Requests::Refused) { press.(!waive) }.message, says
        end
      end
    end
  end

  test "waived, or set before free cancellation ends, the coach's holiday for a student charges nothing for the class" do
    with_payments do
      # It needs one student, so it is held with Sarah alone.
      group_class = make_class(min_students: 1, rates: [ 6000, 6000, 5000, 5500 ].each_with_index.map { |cents, i| { students: i + 1, hourly_rate_cents: cents } })
      %i[marcus priya sarah_koh].each { join(group_class, _1) }
      early = t("2026-12-14 08:00")
      assert_nil coach_review(:marcus, at: early).waive
      assert_equal "Marcus's place is given up. Nothing is charged.", coach_review(:marcus, at: early).lines.sole.detail
      travel_to(early) { StudentHolidays::Set.new(coach.user, **coach_holiday(:marcus, at: early)).call }
      travel_to(late) { StudentHolidays::Set.new(coach.user, **coach_holiday(:priya, at: late, waive: true)).call }
      assert_equal [ true, false ], [ true, false ].map { sent_again?(:priya, waive: _1) }, "asking for the same with the charges kept is something else"
      assert_equal [ true, true ], [ true, false ].map { sent_again?(:marcus, waive: _1) }, "his was free all the same"
      run_job(late)
      run_job(t("2026-12-16 09:00"))
      assert_equal({ "Marcus Tan" => 0, "Priya Lim" => 0, "Sarah Koh" => 6000 }, charged(group_class))
      assert_empty told(:priya, "class_late_charge")
    end
  end

  test "a holiday the coach makes longer charges a late place in the days added, unless the switch is on" do
    with_payments do
      { priya: false, marcus: true }.each do |learner, waive|
        group_class = make_class(starts_at: "2026-12-1#{waive ? 7 : 6}T08:00:00+08:00")
        [ :sarah_koh, learner ].each { join(group_class, _1) }
        day = group_class.starts_at.in_time_zone.to_date
        at = group_class.starts_at - 1.hour
        holiday = StudentHolidays::Set.new(coach.user, learners: [ learners(learner) ], starts_on: day + 1, ends_on: day + 2, now: at, coach: coach).call.sole
        change = StudentHolidays::Change.new(holiday, by: coach.user, now: at, dates: [ day, day + 2 ], waive: waive)
        assert_equal "Waive the late charges", Coach::StudentHolidayChangeReview.new(change, now: at).waive[:label]
        change.call
        assert_equal [ (6000 unless waive) ], [ place_of(group_class, learner).late_charge_cents ]
      end
    end
  end

  test "with payments off, or for someone who never saved a card, cancelling late is free" do
    group_class = make_class
    join(group_class, :marcus)
    leave(group_class, :marcus, at: late)
    assert_nil place_of(group_class, :marcus).late_charge_cents
  end

  test "Home's more booked counts a late canceller's payment" do
    with_payments do
      group_class = class_priya_left
      expected = -> { Coach::ExpectedEarnings.new(coach, now: late).classes(late..t("2026-12-17 00:00")) }
      assert_equal [ [ group_class, 4720 * 3 ] ], expected.call
      answer(group_class, :priya, counts: false)
      assert_equal [ [ group_class, 4720 + (5684 * 2) ] ], expected.call
    end
  end

  test "from a later week's page the entire series says which week it starts with, and what that week costs" do
    with_payments do
      first = make_class(repeats: true)
      join(first, :marcus)
      join(first, :priya)
      third = first.group_class_series.group_classes.order(:starts_at).third
      asked = lambda do |at|
        page = GroupClasses::Page.new(third.reload, users(:marcus), now: at)
        learner = page.my_learners.sole
        [ learner.note, learner.cost, page.leave_line(learner) ]
      end

      assert_equal [ "Just this class is Wed 30 Dec, 8:00 am. The entire series is every Wednesday from Wed 16 Dec.", nil,
                     "You aren't charged for cancelling. Daniel is told." ], asked.(now)
      assert_equal [ "Just this class is Wed 30 Dec, 8:00 am. The entire series is every Wednesday from Wed 16 Dec.",
                     "Cancelling just this class is free. The entire series isn't: it's less than 24 hours before the class, " \
                     "so you pay S$60 for the place on Wed 16 Dec.", "Daniel is told." ], asked.(late)

      leave(third, :marcus, at: late)
      assert_equal [ "You have already cancelled Wed 30 Dec. The entire series starts on Wed 16 Dec.",
                     "It's less than 24 hours before the class, so you pay S$60 for the place on Wed 16 Dec.", "Daniel is told." ], asked.(late)

      leave(third, :marcus, at: late, scope: "every_week")
      assert_equal 6000, place_of(first, :marcus).late_charge_cents
      assert_equal [ first.id, "2026-12-16T08:00:00+08:00", true, 6000 ],
                   told(:daniel, "class_left").order(:created_at, :id).last.data.values_at("group_class_id", "starts_at", "every_week", "late_charge_cents")
      assert_equal [ 0, nil ], [ GroupClassPlace.confirmed.where(learner: learners(:marcus)).count, place_of(third, :marcus).late_charge_cents ]
    end
  end
end
