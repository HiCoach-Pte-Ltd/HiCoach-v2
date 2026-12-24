require "test_helper"

# A class one student short whose check for too few students never ran, because the server's jobs were off (M164): nobody is charged until staff say what the coach answered. The class is on Wed 16 Dec at 8:00 am
# and needs 2; Marcus alone is in it, with S$60 held. Its check was due on Tue 15 Dec at 8 pm.
class GroupClasses::WasHeldTest < ActiveSupport::TestCase
  def now = t("2026-12-12 08:45")
  def ended = t("2026-12-16 09:00")
  def coach = coach_profiles(:daniel)
  def nina = users(:nina)

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    StaffMember.create!(email: "nina@hicoach.app", user: nina, approves_payouts: true)
  end

  def make_class(**overrides)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 4,
               min_students: 2, title: "Beginners' clinic", rates: [ 2, 3, 4 ].map { { students: _1, hourly_rate_cents: 6000 } } }.merge(overrides)
    travel_to(now) { GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: now).call }
  end

  def join(group_class, user)
    give_card(users(user)) if users(user).payment_cards.active.none?
    travel_to(now) { GroupClasses::Join.new(group_class, users(user), now: now, myself: true).call }
  end

  def run_jobs(at) = travel_to(at) { [ CancelSmallClassesJob, ClassPaymentsJob ].each(&:perform_now) }
  def to_ask(at = ended) = GroupClasses::WasHeld.to_ask(at)
  def answer(group_class, held:, at: ended, by: nina) = travel_to(at) { GroupClasses::WasHeld.answer(group_class, held: held, by: by, now: at) }
  def told(user, kind) = Notification.where(user: users(user), kind: kind)

  # Yields the class with Marcus in it, after the jobs are back once it ended.
  def short_class(**overrides)
    with_payments do |fake|
      group_class = make_class(**overrides)
      join(group_class, :marcus)
      2.times { |n| run_jobs(ended + (n * 5).minutes) }
      yield group_class.reload, fake
    end
  end

  test "nobody is charged and nobody is told, and it waits for staff, also a week later" do
    short_class do |group_class, fake|
      assert_empty fake.captured
      run_jobs(ended + 7.days)
      assert_empty fake.captured
      assert_equal [ group_class ], to_ask(ended + 7.days)
      assert_empty to_ask(ended - 1.minute), "it is still on"
      travel_to(ended + 7.days) { assert_equal 1, StaffWork.unpaid_count }
      assert_equal [ "open", nil ], [ group_class.status, group_class.reload.settled_at ]
      assert_empty told(:marcus, "class_unpaid") + told(:marcus, "class_cancelled")
      assert_equal [ "This class has ended with fewer students than it needs. HiCoach asks you whether it was held before anyone pays." ],
                   GroupClasses::Details.call(group_class, now: ended)[:lines]
    end
  end

  # Marcus may report it while staff still ask the coach (M227): his 48 hours run meanwhile.
  { false => [ "nobody pays, and staff read so", [ "released", nil ], "There is nothing left to give back for this class." ],
    true => [ "he pays, and can get it back", [ "charged", 6000 ], nil ] }.each do |held, (what, paid, problem)|
    test "reported while staff still ask, then #{"not " unless held}held: #{what}" do
      short_class do |group_class|
        place, later = group_class.places.sole, ended + 20.minutes
        travel_to(ended) { Disagreements::Write.new(place, user: users(:marcus), side: "student", text: "Nobody came.", now: ended).call }
        answer(group_class, held: held, at: ended + 10.minutes)
        run_jobs(ended + 15.minutes)
        place = GroupClassPlace.find(place.id)
        assert_equal paid, CardPayment.where(group_class_place: place).pick(:status, :charged_cents)
        given = Disagreements::GiveBack.for(place, now: later).problem
        problem ? assert_equal(problem, given) : assert_nil(given)
        picks = Disagreements::Decide.choices(place.disagreement, now: later).map(&:last)
        assert_equal [ true, held ], [ picks.include?("unchanged"), picks.include?("refunded-60") ]
      end
    end
  end

  test "held: the next run charges the student once and pays the coach" do
    short_class do |group_class, fake|
      answer(group_class, held: true)
      assert_empty to_ask
      2.times { |n| run_jobs(ended + (10 + n * 5).minutes) }
      assert_equal [ 6000 ], fake.captured.map(&:last)
      assert_equal [ 5684 ], CoachEarning.where(group_class_place: group_class.places).pluck(:amount_cents)
      assert_equal [ true, nina ], [ group_class.reload.said_held, group_class.said_held_by ]
    end
  end

  test "not held: it is cancelled as the check would have, the hold is let go, and both are told once" do
    short_class do |group_class, fake|
      answer(group_class, held: false)
      2.times { |n| run_jobs(ended + (10 + n * 5).minutes) }
      assert_equal [ "cancelled", "too_few" ], [ group_class.reload.status, group_class.cancelled_reason ]
      assert_empty fake.captured
      assert_empty fake.held
      assert_equal 1, told(:marcus, "class_cancelled").count
      assert_equal "night_before", told(:daniel, "class_too_few").sole.data["check"]
      assert_empty to_ask
      assert_empty UnpaidCharge.where(group_class_place: group_class.places)
    end
  end

  test "a class whose first check ran and whose second was missed keeps the first one's time" do
    coach.update!(cancellation_window_hours: 6, cancellation_night_before_minute: nil)
    short_class do |group_class, _|
      group_class.update!(night_checked_at: t("2026-12-15 20:00"))
      answer(group_class, held: true)
      assert_equal [ t("2026-12-15 20:00"), ended ], group_class.reload.values_at(:night_checked_at, :window_checked_at)
    end
  end

  test "it is answered once, after it has ended, and by staff who approve payouts" do
    short_class do |group_class, _|
      assert_raises(Admin::Refused) { answer(group_class, held: true, by: users(:daniel)) }
      assert_raises(Admin::Refused) { answer(group_class, held: true, at: ended - 1.minute) }
      answer(group_class, held: true)
      assert_raises(Admin::Refused) { answer(group_class, held: false) }
      assert_equal [ true, "open" ], [ group_class.reload.said_held, group_class.status ]
    end
  end

  test "HiCoach can't pay the coach for a student whose account is off before the coach has answered" do
    short_class do |group_class, _|
      place = group_class.places.sole
      users(:marcus).update_columns(switched_off_at: ended)
      cover = -> { travel_to(ended + 10.minutes) { SwitchedOff.cover(place.reload, by: nina, now: Time.current) } }
      assert_not_includes SwitchedOff.not_charged(users(:marcus), now: ended + 10.minutes).map { _1[:subject] }, place
      assert_raises(Admin::Refused, &cover)

      answer(group_class, held: true)
      assert_equal 6000, cover.call.amount_cents
      assert_equal [ 5684 ], CoachEarning.where(group_class_place: place).pluck(:amount_cents)
    end
  end

  # Marcus gave his place up late and the coach said he doesn't count; the other two have left since, free.
  test "a class with nobody left who counts is asked about too, and the late student isn't charged before the answer" do
    with_payments do |fake|
      group_class = make_class
      %i[marcus priya james_wu].each { join(group_class, _1) }
      group_class.places.find_by!(payer: users(:marcus)).update!(status: "cancelled", cancelled_at: t("2026-12-15 10:00"), late_charge_cents: 6000, still_counts: false)
      group_class.places.confirmed.each { _1.update!(status: "cancelled", cancelled_at: t("2026-12-15 11:00")) }
      run_jobs(ended)
      assert_empty fake.captured
      assert_equal [ group_class ], to_ask

      answer(group_class.reload, held: false)
      run_jobs(ended + 5.minutes)
      assert_equal "cancelled", group_class.reload.status
      assert_empty fake.captured
      assert_empty CoachEarning.where(group_class_place: group_class.places)
    end
  end

  test "a class whose coach already said they didn't come isn't asked about, and costs nobody anything" do
    short_class do |group_class, fake|
      NoShowReport.create!(group_class_place: group_class.places.sole, reported_by: users(:marcus), reported_at: ended, status: "accepted", answered_at: ended)
      assert_empty to_ask
      run_jobs(ended + 10.minutes)
      assert_empty fake.captured
      assert_empty fake.held
      assert group_class.reload.settled_at
    end
  end

  test "with the jobs back a minute before it starts it is cancelled by itself" do
    with_payments do |fake|
      group_class = make_class
      join(group_class, :marcus)
      run_jobs(t("2026-12-16 07:59"))
      assert_equal "cancelled", group_class.reload.status
      run_jobs(ended)
      assert_empty fake.captured
      assert_empty to_ask
    end
  end

  test "a class with enough students, one whose check ran, and one weather stopped are charged with no question" do
    with_payments do |fake|
      enough, checked, stopped = make_class, make_class(starts_at: "2026-12-16T10:00:00+08:00"), make_class(starts_at: "2026-12-16T12:00:00+08:00")
      [ enough, checked, stopped ].each { join(_1, :marcus) }
      join(enough, :priya)
      join(checked, :priya)
      run_jobs(t("2026-12-15 09:00"))
      # Priya's place counted at 8 pm; what becomes of it later doesn't undo the check.
      checked.update!(night_checked_at: t("2026-12-15 20:00"))
      checked.places.find_by!(payer: users(:priya)).update!(status: "cancelled", cancelled_at: t("2026-12-15 21:00"))
      stopped.update!(weather_stopped_at: t("2026-12-16 12:30"), weather_played_minutes: 30)
      late = t("2026-12-16 13:05")
      assert_empty to_ask(late)
      run_jobs(late)
      assert_equal [ 3000, 6000, 6000, 6000 ], fake.captured.map(&:last).sort
    end
  end

  # Left as it is before the answer, Marcus's S$60 would be taken after it, with nothing left to decide.
  test "a disagreement about it isn't decided before the answer, whatever staff pick" do
    short_class do |group_class, _|
      place, later = group_class.places.sole, ended + 10.minutes
      NoShowReport.create!(group_class_place: place, reported_by: users(:marcus), reported_at: ended - 30.minutes, status: "declined", answered_at: ended - 20.minutes)
      disagreement = travel_to(ended) { Disagreements::Write.new(place.reload, user: users(:marcus), side: "student", text: "Nobody came.", now: ended).call }
      decide = lambda do |choice|
        travel_to(later) { Disagreements::Decide.new(disagreement.reload, choice: choice, decision: "Looked into it.", by: nina, now: later).call }
      end
      %w[unchanged refunded-60].each do |choice|
        assert_equal "Nothing is decided yet. #{GroupClasses::WasHeld::ASK_FIRST}", assert_raises(Admin::Refused) { decide.(choice) }.message
      end
      assert_equal GroupClasses::WasHeld::ASK_FIRST, Disagreements::GiveBack.for(place.reload, now: later).problem
      assert_nil disagreement.reload.decided_at

      answer(group_class, held: true)
      run_jobs(ended + 5.minutes)
      decide.("refunded-60")
      assert_equal [ 6000 ], CardRefund.pluck(:amount_cents)
    end
  end
end
