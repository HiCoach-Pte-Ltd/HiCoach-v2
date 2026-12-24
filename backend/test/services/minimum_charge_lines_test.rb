require "test_helper"

# Telling people about the minimum charge (spec, "Telling people about the minimum charge", decided 6 Dec 2026),
# only when it applies. Sat 12 Dec 2026, 8:45 am: Daniel teaches tennis at S$1.10 an hour, so 30 minutes cost
# S$0.55 and a card pays the lowest payment, S$1.04.
class MinimumChargeLinesTest < ActiveSupport::TestCase
  LEAST = "HiCoach doesn't allow a payment below S$1.04".freeze

  setup { CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 110) }

  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)
  def marcus = users(:marcus)

  def link_params(**overrides)
    ActionController::Parameters.new({ student: { learner_id: learners(:marcus).id, payer_id: marcus.id }, starts_at: "2026-12-16T08:00:00+08:00",
                                       duration_minutes: 30, repeats: false, place_chosen_by: "coach",
                                       location_name: "Condo court, East Coast", court_booker: "student" }.merge(overrides))
  end

  def price_line(**overrides) = LessonLinks::Check.for_params(coach, link_params(**overrides), now: now)[:price_line]

  test "New lesson tells the coach what the student is charged, only for a price under the minimum" do
    assert_equal "No distance charge. #{LEAST}, so a student who pays by card is charged S$1.04.", price_line
    assert_equal "No distance charge.", price_line(duration_minutes: 60)
  end

  test "a lesson link says why the card holds more than its price" do
    CoachStudent.create!(coach_profile: coach, payer: marcus, learner: learners(:marcus), joined_on: Date.new(2026, 9, 1))
    with_payments do
      link = LessonLinks::Create.new(coach, link_params, now: now).call
      line = LessonLinks::Page.new(link, marcus, now: now).payment_line
      assert_includes line, "S$1.04 is held on your card when you accept. It is charged when the lesson ends. #{LEAST}."
      link = LessonLinks::Create.new(coach, link_params(starts_at: "2026-12-16T07:00:00+08:00", duration_minutes: 60), now: now).call
      assert_not_includes LessonLinks::Page.new(link, marcus, now: now).payment_line, LEAST
    end
  end

  test "booking says it when credit leaves less than the minimum to pay, and the lesson's page after" do
    give_credit(marcus, 30)
    with_payments do
      ask = ->(**options) { Requests::Book.new(marcus, coach, times: [ t("2026-12-13 09:00") ], now: now, **options) }
      page = Student::BookingPage.new(coach, marcus, now: now)
      assert_equal "Daniel has to accept first. 30 min of your credit is used. S$1.04 is held on your card, not taken. Free to cancel until 24 hours before. " \
                   "#{LEAST}, so a lesson that costs less takes S$1.04 from your card.", page.request_money_line(ask.call)
      assert_not_includes page.request_money_line(ask.call(length: 120)), LEAST
    end
    off = Requests::Book.new(marcus, coach, times: [ t("2026-12-13 09:00") ], now: now)
    assert_not_includes Student::BookingPage.new(coach, marcus, now: now).request_money_line(off), LEAST, "payments are off: no card pays"
    lesson = create_confirmed(learner: :marcus, starts_at: t("2026-12-13 09:00"), ends_at: t("2026-12-13 10:00"), rate_cents: 110,
                              reserved_credit_minutes: 30)
    assert_equal "30 min of credit, S$0.55. #{LEAST}, so your card pays S$1.04", Student::LessonPage.new(lesson, marcus, now: now).price_line
  end

  test "a lesson's page tells the child's other parent whose card pays it" do
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: %w[student])
    GuardianLink.create!(parent: tom, learner: learners(:chloe))
    lesson = create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-13 09:00"), ends_at: t("2026-12-13 10:00"), rate_cents: 110,
                              reserved_credit_minutes: 30)
    line = ->(user) { Student::LessonPage.new(lesson, user, now: now).price_line }
    assert_equal [ "30 min of credit, S$0.55. #{LEAST}, so your card pays S$1.04", "30 min of credit, S$0.55. #{LEAST}, so Lisa's card pays S$1.04" ],
                 [ line.call(users(:lisa)), line.call(tom) ]
  end

  test "a class says it to the students and to the coach, only when a price is under the minimum" do
    make = lambda do |hour, minutes|
      params = { starts_at: "2026-12-16T0#{hour}:00:00+08:00", duration_minutes: minutes, location_name: "Kallang Tennis Centre", capacity: 2,
                 min_students: 1, rates: [ { students: 1, hourly_rate_cents: 300 }, { students: 2, hourly_rate_cents: 110 } ] }
      GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: now).call
    end
    said = "#{LEAST}, so a price under that is charged as S$1.04."
    low, usual = make.call(7, 30), make.call(8, 60)
    assert_equal "You pay the price for the number of students in the class when it starts. #{said}",
                 GroupClasses::Page.new(low, marcus, now: now).price_note
    assert_includes GroupClasses::Details.call(low, now: now)[:lines], said
    assert_not_includes GroupClasses::Page.new(usual, marcus, now: now).price_note, LEAST
    assert_not_includes GroupClasses::Details.call(usual, now: now)[:lines], said
  end
end
