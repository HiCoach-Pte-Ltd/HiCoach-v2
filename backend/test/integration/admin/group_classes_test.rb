require "test_helper"
require_relative "admin_test_helper"

# Who is in a group class and in line for it, with each place's money, on the class's page in the admin panel. The
# class is Daniel's, 1 hour on Wed 16 Dec at 8:00 am, for up to 3 and needing 2: S$60 each for two, S$50 each for three.
# Free cancellation ends on Tue 15 Dec at 8:00 am.
class AdminGroupClassPagesTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  def coach = coach_profiles(:daniel)
  def now = t("2026-12-12 08:45")
  def late = t("2026-12-16 07:00")

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    coach.update!(cancellation_window_hours: 24, cancellation_night_before_minute: nil)
    %i[marcus priya sarah_koh lisa alex].each { give_card(users(_1)) }
  end

  def make_class(**overrides)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre",
               capacity: 3, min_students: 2, title: "Beginners' clinic",
               rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 } ] }.merge(overrides)
    travel_to(now) { GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: now).call }
  end

  def join(group_class, user, at: now, **who)
    who = { myself: true } if who.empty?
    travel_to(at) { GroupClasses::Join.new(group_class, users(user), now: at, **who).call }
  end

  # Marcus, Priya and Sarah, in that order.
  def join_all(group_class) = %i[marcus priya sarah_koh].each_with_index { |user, i| join(group_class, user, at: now + i.minutes) }

  def leave(group_class, user, at:)
    travel_to(at) { GroupClasses::Leave.new(group_class, users(user), learner_id: learners(user).id, scope: "this_class", now: at).call }
  end

  def queue_up(group_class, user, way:, at: now)
    travel_to(at) { GroupClasses::JoinWaitingList.new(group_class, users(user), way: way, now: at, myself: true).call }
  end

  def open_page(group_class, at: now)
    travel_to(at) { get admin_group_class_path(group_class) }
    assert_response :ok
  end

  # The rows of a section's table, each cell's words with a money line's label and value joined.
  def rows(id)
    css_select("##{id} tbody tr").map do |row|
      row.css("> td").map do |cell|
        lines = cell.css("dt").zip(cell.css("dd")).map { |label, value| "#{label.text}: #{value.text}" }
        lines.any? ? lines.join("; ") : cell.text.squish
      end
    end
  end

  # Lisa pays for Chloe's place, Marcus waits, and Priya has nothing to do with the class.
  test "the Lessons page finds a class by a student in it, who pays and who waits" do
    group_class = make_class
    join(group_class, :lisa, child_names: [ "Chloe" ])
    GroupClassWait.create!(group_class: group_class, learner: learners(:marcus), payer: users(:marcus), way: "tell", status: "waiting")
    sign_in_staff
    { "Chloe" => 1, "lisa.moh" => 1, "Marcus" => 1, "Daniel" => 1, "Priya" => 0 }.each do |query, found|
      get admin_lessons_path(q: query)
      assert_select "a[href=?]", admin_group_class_path(group_class), { count: found }, query
    end
  end

  test "who has a place with the money held for it, and who is in line, each payer linked to their page" do
    with_payments do
      group_class = make_class
      join_all(group_class)
      queue_up(group_class, :lisa, way: "tell", at: now + 5.minutes)
      queue_up(group_class, :alex, way: "automatic", at: now + 6.minutes)
      sign_in_staff
      open_page(group_class, at: now + 1.hour)

      assert_equal [ [ "Marcus Tan", "Marcus Tan", "Has a place", "Held on the card: S$60" ],
                     [ "Priya Lim", "Priya Lim", "Has a place", "Held on the card: S$60" ],
                     [ "Sarah Koh", "Sarah Koh", "Has a place", "Held on the card: S$60" ] ], rows("places")
      assert_includes response.body, "Wed 16 Dec 2026, 8:00 am to 9:00 am"
      assert_select "#places .admin-hint", "3 of 3 joined"
      assert_select "#places a[href=?]", admin_student_path(users(:priya)), "Priya Lim"
      assert_equal [ [ "Lisa Moh", "Asked to be told" ], [ "Alex Tan", "Joins automatically" ] ], rows("waiting-list").map { _1.values_at(0, 2) }
      assert_select "#waiting-list a[href=?]", admin_student_path(users(:lisa)), "Lisa Moh"
      assert_equal [ "Who pays" ] * 2, css_select("#places th:nth-child(2), #waiting-list th:nth-child(2)").map(&:text)
      # Read only.
      assert_select "#places form, #places button, #waiting-list form, #waiting-list button", 0
    end
  end

  test "a class that is on, over, stopped by weather or cancelled says so, and a place nothing is charged for says why" do
    with_payments do
      group_class = make_class
      join_all(group_class)
      state = lambda do |at|
        open_page(group_class, at: at)
        on_the_page = css_select(".admin-hint").first.text.split(" · ")[2]
        travel_to(at) { get admin_lessons_path(q: "Daniel") }
        assert_includes css_select("table").last.text.squish, on_the_page
        on_the_page
      end
      sign_in_staff
      starts = t("2026-12-16 08:00")
      assert_equal [ "Open", "Under way" ], [ starts - 1.minute, starts ].map(&state)

      place = group_class.places.find_by!(learner: learners(:priya))
      travel_to(starts + 15.minutes) { NoShows::Report.new(users(:priya), place, now: Time.current).call }
      # Agreed, the coach didn't show up, so nobody in the class pays.
      travel_to(starts + 20.minutes) { NoShows::Answer.new(place, agree: true, now: Time.current, by: users(:daniel)).call }
      travel_to(starts + 1.hour) { ClassPaymentsJob.perform_now }
      assert_equal "Ended", state.(starts + 1.hour)
      open_page(group_class, at: starts + 1.hour)
      assert_equal [ /\ANot charged: the coach didn't show up\z/ ].cycle(3).zip(rows("places").map(&:last)).map { _1.match?(_2) },
                   [ true ] * 3

      group_class.update_columns(weather_stopped_at: starts + 30.minutes, weather_played_minutes: 30)
      assert_equal "Stopped by weather", state.(starts + 1.hour)
    end
  end

  test "a cancelled class says of each place that it isn't charged" do
    with_payments do
      group_class = make_class
      join_all(group_class)
      travel_to(now + 1.hour) do
        GroupClasses::Cancel.new(coach, group_class, now: Time.current, reason: "other", scope: "this_class").call
        ClassPaymentsJob.perform_now
      end
      sign_in_staff
      open_page(group_class, at: now + 2.hours)
      assert_equal [ "Not charged: the class was cancelled" ] * 3, rows("places").map(&:last)
    end
  end

  test "a place given up late says what is taken for it, then what was charged; one given up in time is not listed" do
    with_payments do
      group_class = make_class
      join_all(group_class)
      leave(group_class, :marcus, at: t("2026-12-13 09:00"))
      join(group_class, :alex, at: t("2026-12-13 09:05"))
      travel_to(t("2026-12-13 09:10")) { ClassPaymentsJob.perform_now } # lets Marcus's hold go
      leave(group_class, :priya, at: late)
      sign_in_staff
      open_page(group_class, at: late)
      assert_equal %w[Priya\ Lim Sarah\ Koh Alex\ Tan], rows("places").map(&:first)
      assert_equal [ "Gave the place up late", "Held on the card: S$60; Late cancellation charge: S$50, taken when the class ends" ], rows("places").first.last(2)
      assert_includes response.body, "Priya Lim left (late: S$50 to pay, if nobody takes the place)"

      travel_to(t("2026-12-16 09:01")) { ClassPaymentsJob.perform_now }
      open_page(group_class, at: t("2026-12-16 10:00"))
      earned = Copy.money(group_class.fee.coach_receives_cents(5000))
      assert_equal [ "Gave the place up late", "Charged to the card: S$50; Coach's earning: #{earned}" ], rows("places").first.last(2)
      assert_equal [ "Has a place", "Charged to the card: S$50; Coach's earning: #{earned}" ], rows("places").second.last(2)
    end
  end

  test "once the coach cancels the class, a place given up late has no charge to come" do
    with_payments do
      group_class = make_class
      join_all(group_class)
      leave(group_class, :priya, at: late)
      travel_to(late + 5.minutes) do
        GroupClasses::Cancel.new(coach, group_class.reload, now: Time.current, reason: "other", scope: "this_class").call
        ClassPaymentsJob.perform_now # lets the holds go
      end
      travel_to(t("2026-12-16 09:01")) { ClassPaymentsJob.perform_now }
      assert_equal [ 0, 0 ], [ CardPayment.where(status: "charged").count, UnpaidCharge.count ]
      sign_in_staff
      open_page(group_class, at: t("2026-12-16 10:00"))
      assert_equal [ "Priya Lim", "Gave the place up late", "Not charged: the class was cancelled" ], rows("places").second.values_at(0, 2, 3)
    end
  end

  test "the student who started the class and cancelled it late still has a charge to come, then the charge" do
    with_payments do
      group_class = make_class
      join_all(group_class)
      group_class.update!(started_by: learners(:priya))
      leave(group_class, :priya, at: late)
      assert_equal [ "cancelled", "starter" ], group_class.reload.values_at(:status, :cancelled_reason)
      sign_in_staff
      open_page(group_class, at: late)
      assert_equal "Held on the card: S$60; Late cancellation charge: S$50, not taken yet", rows("places").second.last

      travel_to(late + 5.minutes) { ClassPaymentsJob.perform_now }
      open_page(group_class, at: late + 6.minutes)
      assert_match(/\ACharged to the card: S\$50; Coach's earning: /, rows("places").second.last)
      assert_equal [ "Not charged: the class was cancelled" ] * 2, rows("places").values_at(0, 2).map(&:last)
    end
  end

  test "the history says when a holiday gave up a place, and who did it" do
    with_payments do
      group_class = make_class
      join_all(group_class)
      day = Date.new(2026, 12, 16)
      { marcus: users(:marcus), priya: coach.user }.each_with_index do |(who, by), i|
        travel_to(now + (i + 1).minutes) do
          StudentHolidays::Set.new(by, learners: [ learners(who) ], starts_on: day, ends_on: day, now: Time.current, coach: (coach if by == coach.user)).call
        end
      end
      leave(group_class, :sarah_koh, at: now + 1.hour)
      steps = Admin::LessonTimeline.new(group_class.reload).rows.select { _1.what.include?(" left") }
      assert_equal [ [ "Marcus Tan left for a holiday", "Marcus Tan" ], [ "Priya Lim left for a holiday", coach.user.name ], [ "Sarah Koh left", "Sarah Koh" ] ],
                   steps.map { [ _1.what, _1.who ] }
    end
  end

  test "a place lost because the money couldn't be held stays on the page and says so" do
    group_class = make_class(starts_at: "2026-12-14T08:00:00+08:00")
    group_class.places.create!(learner: learners(:marcus), payer: users(:marcus), status: "confirmed")
    travel_to(now) { GroupClasses::PlaceLost.new(group_class.places.sole, now: now).call }
    sign_in_staff
    open_page(group_class)
    assert_equal [ [ "Marcus Tan", "Marcus Tan", "Lost the place: the money couldn't be held", "Not charged" ] ], rows("places")
  end

  test "a place lost because Airwallex couldn't be reached says that" do
    group_class = make_class(starts_at: "2026-12-14T08:00:00+08:00")
    group_class.places.create!(learner: learners(:marcus), payer: users(:marcus), status: "confirmed")
    travel_to(now) { GroupClasses::PlaceLost.new(group_class.places.sole, now: now, out_of_reach: true).call }
    sign_in_staff
    open_page(group_class)
    assert_equal [ "Lost the place: Airwallex couldn't be reached to hold the money" ], rows("places").map { _1[2] }
  end

  test "a place lost because its payment wasn't approved in time says that" do
    group_class = make_class(starts_at: "2026-12-14T08:00:00+08:00")
    group_class.places.create!(learner: learners(:marcus), payer: users(:marcus), status: "cancelled", cancelled_reason: "not_approved", cancelled_at: now)
    sign_in_staff
    open_page(group_class)
    assert_equal [ "Lost the place: the payment wasn't approved with the bank in time" ], rows("places").map { _1[2] }
    group_class.places.sole.update!(cancelled_reason: "approval_shut")
    open_page(group_class)
    assert_equal [ "Lost the place: the payment couldn't be approved while HiCoach was closed" ], rows("places").map { _1[2] }
  end

  test "a card that said no, and money given back" do
    group_class = make_class(starts_at: "2026-12-14T08:00:00+08:00")
    owing, back = %i[marcus priya].map { |name| group_class.places.create!(learner: learners(name), payer: users(name), status: "confirmed") }
    UnpaidCharge.create!(group_class_place: owing, payer: users(:marcus), amount_cents: 6000, reason: "issuer_declined")
    payment = CardPayment.create!(group_class_place: back, payer: users(:priya), payment_card: users(:priya).payment_cards.first, status: "charged",
                                  amount_cents: 6000, charged_cents: 6000, intent_id: "int_class", settled_at: t("2026-12-14 09:05"))
    CardRefund.create!(card_payment: payment, amount_cents: 6000, status: "done", request_id: "refund-class")
    sign_in_staff
    open_page(group_class, at: t("2026-12-15 08:00"))
    assert_equal [ "Owed: S$60 (the card was declined, Airwallex says: issuer declined)", "Charged to the card: S$60; Given back to the card: S$60, sent to the card" ],
                 rows("places").map(&:last)

    CardDispute.create!(card_payment: payment, airwallex_id: "dst_1", stage: "RFI", status: "REQUIRES_RESPONSE", amount_cents: 6000, opened_at: t("2026-12-15 07:00"))
    open_page(group_class, at: t("2026-12-15 08:00"))
    assert_match(/; Disputed with their bank: S\$60\. The bank is asking for information$/, rows("places").last.last)
  end

  test "a month paid before covers a place, and a class nobody is in says so" do
    weekly = make_class(repeats: true)
    travel_to(now) { give_month(weekly.group_class_series, learner: learners(:chloe), payer: users(:lisa), now: now) }
    sign_in_staff
    open_page(weekly)
    assert_equal [ [ "Chloe", "Lisa Moh", "Has a place", "Paid monthly: S$36 of December's payment" ] ], rows("places")

    open_page(make_class(starts_at: "2026-12-17T07:00:00+08:00"))
    assert_select "#places p", "Nobody has a place in this class."
    assert_select "#waiting-list", 0
  end
end
