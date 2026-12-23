require "test_helper"

# Who may rate a coach (the plan's gap choice 11): the login who paid, once a lesson with the coach has been
# taught or a group class place has ended. Lisa pays for Chloe's lesson with Daniel today, 11:00 am to noon.
class Reviews::AllowedTest < ActiveSupport::TestCase
  def lisa = users(:lisa)
  def daniel = coach_profiles(:daniel)
  def chloe_today = lessons(:chloe_today)
  def allowed?(author = lisa, coach = daniel, at: "2026-12-12 12:30") = Reviews::Allowed.call(author: author, coach: coach, now: t(at))

  # Lisa's earlier lessons of the sample month are taken out, so Chloe's lesson today is the only one of
  # hers that can have been taught.
  setup { Lesson.where(payer_id: lisa.id).where.not(id: chloe_today.id).update_all(status: "cancelled") }

  test "not before the lesson has ended, and once it has, the parent who paid can rate for the child's lesson" do
    refute allowed?(at: "2026-12-12 11:59")
    assert allowed?(at: "2026-12-12 12:00")
    chloe_today.update_columns(status: "completed")
    assert allowed?
  end

  test "a lesson that was cancelled or declined was never taught" do
    %w[cancelled declined].each do |status|
      chloe_today.update_columns(status: status)
      refute allowed?, status
    end
  end

  test "a lesson weather stopped before anything was played was never taught; one played in part was" do
    report = WeatherReport.create!(lesson: chloe_today, reported_by: daniel.user, stopped_at: chloe_today.starts_at, reported_at: chloe_today.starts_at,
                                   step_minutes: 15, played_minutes: 0, unplayed_minutes: 60)
    page = -> { Student::LessonPage.new(Lesson.find(chloe_today.id), lisa, now: t("2026-12-12 12:30")).review_link }
    refute allowed?
    assert_nil page.call
    refused = assert_raises(Requests::Refused) { Reviews::Write.call(author: lisa, coach: daniel, stars: 5, words: nil, now: t("2026-12-12 12:30")) }
    assert_equal "review_not_allowed", refused.code
    report.update_columns(played_minutes: 15, unplayed_minutes: 45)
    assert allowed?
    assert_equal "Rate Daniel", page.call.label
  end

  test "a lesson someone else paid for doesn't count: another parent of the child, or another coach's lesson" do
    tom = User.create!(name: "Tom Moh", email: "tom.moh@example.sg", roles: %w[parent])
    GuardianLink.create!(parent: tom, learner: learners(:chloe))
    assert Family.member?(tom, chloe_today)
    refute allowed?(tom)
    refute allowed?(lisa, coach_profiles(:mei))
  end

  test "a group class place the login paid for, once the class has ended" do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    # Nina has had lessons with Mei only.
    nina = users(:nina)
    give_card(nina)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre",
               capacity: 2, min_students: 1, title: "Beginners' clinic",
               rates: [ { students: 1, hourly_rate_cents: 6000 }, { students: 2, hourly_rate_cents: 5000 } ] }
    group_class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: Time.current).call
    GroupClasses::Join.new(group_class, nina, now: Time.current, myself: true).call
    place = group_class.places.sole
    assert_equal [ "confirmed", nina.id ], [ place.status, place.payer_id ]

    refute allowed?(nina, at: "2026-12-16 08:59")
    assert allowed?(nina, at: "2026-12-16 09:00")
    place.update_columns(status: "cancelled")
    refute allowed?(nina, at: "2026-12-16 09:00"), "a place given up"
    place.update_columns(status: "confirmed")
    group_class.update_columns(status: "cancelled")
    refute allowed?(nina, at: "2026-12-16 09:00"), "a class cancelled"
  end

  test "a switched-off login never may, nor anyone while the coach is switched off, nor a coach about themself" do
    assert allowed?
    lisa.update_columns(switched_off_at: t("2026-12-12 12:10"))
    refute allowed?

    lisa.update_columns(switched_off_at: nil)
    daniel.user.update_columns(switched_off_at: t("2026-12-12 12:10"))
    refute allowed?

    daniel.user.update_columns(switched_off_at: nil)
    create_confirmed(learner: :marcus, starts_at: t("2026-12-10 09:00"), ends_at: t("2026-12-10 10:00"), payer: daniel.user)
    refute allowed?(daniel.user)
  end
end
