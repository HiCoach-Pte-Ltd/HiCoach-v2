require "test_helper"

# Buying a package puts the buyer on the coach's Students list, and changes nothing else until a lesson is booked.
class CoachStudentTest < ActiveSupport::TestCase
  def coach = coach_profiles(:mei)
  def lisa = users(:lisa)
  def now = t("2026-12-12 09:00")

  setup { CoachStudent.where(coach_profile: coach).delete_all }

  def buy(payout: "per_lesson")
    deal = { coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 75_000, payout: payout, expiry_weeks: 52 }
    Packages::Buy.grant(PackagePurchase.create!(package: Package.create!(deal), payer: lisa, **deal), charged_cents: 75_000, now: now)
  end

  def listed = Coach::StudentsOverview.new(coach, now: now).call[:students].map { [ _1[:name], _1[:lessons_taught] ] }

  test "a buyer is on the list at once, by their own name, with the credit" do
    buy
    row = Coach::StudentsOverview.new(coach, now: now).call[:students].sole
    assert_equal [ lisa.name, 0 ], row.values_at(:name, :lessons_taught)
    assert_match(/10 h/, row[:credit].to_s)
    assert_no_difference("CoachStudent.count") { buy }
  end

  test "until they book they stay new to the coach's codes, and don't get the coach's number" do
    buy
    code = PromoCode.create!(code: "WELCOME", coach_profile: coach, percent_off: 20, new_students_only: true)
    find = -> { PromoCodes::Find.call(typed: "WELCOME", coach: coach, sport: sports(:tennis), payer: lisa, starts_at: t("2026-12-20 09:00"), now: now) }
    assert_equal code, find.call
    assert_not Chat::People.new(coach).booked?(lisa)

    CoachStudent.join!(coach, payer: lisa, learner: learners(:chloe), on: now.to_date)
    assert_raises(PromoCodes::Refused) { find.call }
    assert Chat::People.new(coach).booked?(lisa)
  end

  test "the first booking says who the lessons are for: a child takes the buyer's place, or it is the buyer" do
    buy
    own = Learner.find_by!(user: lisa)
    coach.student_notes.create!(learner: own, body: "Wants Saturdays")
    CoachStudent.join!(coach, payer: lisa, learner: learners(:chloe), on: now.to_date)
    assert_equal [ [ "Chloe", 0 ] ], listed
    assert_equal [ "Wants Saturdays", learners(:chloe) ], coach.student_notes.sole.then { [ _1.body, _1.learner ] }
    assert_not_includes StudentHolidays.people(lisa), own, "nobody asks whether the parent is away"

    CoachStudent.where(coach_profile: coach).delete_all
    buy
    own = CoachStudent.find_by!(coach_profile: coach, payer: lisa)
    CoachStudent.join!(coach, payer: lisa, learner: own.learner, on: now.to_date + 3)
    assert_equal [ false, now.to_date + 3 ], own.reload.values_at(:bought_only, :joined_on)
    # A child who books after that comes beside them.
    CoachStudent.join!(coach, payer: lisa, learner: learners(:chloe), on: now.to_date + 4)
    assert_equal [ "Chloe", lisa.name ], listed.map(&:first).sort
  end

  test "a buyer the coach books straight away stays on the list with their note when a child books later" do
    buy
    own = Learner.find_by!(user: lisa)
    coach.student_notes.create!(learner: own, body: "Wants Saturdays")
    CoachSport.find_or_create_by!(coach_profile: coach, sport: sports(:tennis)) { _1.hourly_rate_cents = 8000 }
    params = { sport_id: sports(:tennis).id, student: { learner_id: own.id, payer_id: lisa.id },
               starts_at: "2026-12-21T08:00:00+08:00", duration_minutes: 60, repeats: false,
               place_chosen_by: "coach", location_name: "Kallang Tennis Hub", court_booker: "student" }
    travel_to(now) { Lessons::BookConfirmed.new(coach, ActionController::Parameters.new(params), now: now).call }

    CoachStudent.join!(coach, payer: lisa, learner: learners(:chloe), on: now.to_date)
    assert_equal [ "Chloe", lisa.name ], listed.map(&:first).sort
    assert_equal own, coach.student_notes.sole.learner
  end

  test "a child with a note already keeps it, and the buyer's comes after it" do
    buy
    own = Learner.find_by!(user: lisa)
    { own => "Wants Saturdays", learners(:chloe) => "Left-handed" }.each { |who, body| coach.student_notes.create!(learner: who, body: body) }
    CoachStudent.join!(coach, payer: lisa, learner: learners(:chloe), on: now.to_date)
    assert_equal [ "Left-handed\n\nWants Saturdays", learners(:chloe) ], coach.student_notes.sole.then { [ _1.body, _1.learner ] }
  end

  test "a buyer who can't be listed still has the credit they paid for" do
    lisa.update_columns(name: "")
    assert_error_reported { buy }
    assert_equal 600, CreditBatch.where(payer: lisa, coach_profile: coach).sole.minutes
    assert_empty CoachStudent.where(coach_profile: coach)
  end

  test "somebody who is the coach's student already isn't added again by buying" do
    CoachStudent.join!(coach, payer: lisa, learner: learners(:chloe), on: now.to_date)
    buy
    assert_equal [ "Chloe" ], listed.map(&:first)
  end

  test "the notice opens Students, or the wallet for a package paid upfront" do
    address = -> { Push::Words.for(Notification.where(kind: "package_bought", user: coach.user).order(:created_at).last).address }
    buy
    assert_equal "/students", address.call
    travel 1.minute
    buy(payout: "upfront")
    assert_equal "/wallet", address.call
  end
end
