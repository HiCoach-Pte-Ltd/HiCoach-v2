require "test_helper"

# A coach is switched off while the money for a lesson link of his was already taken from a student's card (spec, "Money
# taken early" and "Accounts that are switched off"). The money becomes credit, and the one who paid is told so once.
class SwitchedOffLinkMoneyTest < ActiveSupport::TestCase
  CAME_BACK = "The S$80 already taken from your card came back as 1 h of credit for booked or new lessons with Daniel.".freeze
  NOT_BOOKED = [ "link_money_back", "Lesson on Thu 17 Dec not booked", "Your lesson with Daniel on Thu 17 Dec, 10:00 am isn't booked. #{CAME_BACK}" ].freeze

  setup do
    travel_to t("2026-12-12 08:45")
    @bank = Payments.gateway = Payments::Fake.new
    CoachSport.find_or_create_by!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.find_or_create_by!(coach_profile: daniel, payer: sarah, learner: learners(:sarah_koh)) { _1.joined_on = Date.new(2026, 9, 1) }
    [ sarah, marcus ].each { give_card(_1) }
    # Only what the link makes: Sarah and Marcus have other lessons with Daniel.
    Lesson.where(payer: [ sarah, marcus ], status: Lesson::OPEN_STATUSES).update_all(status: "completed")
    RecurringSeries.where(payer: [ sarah, marcus ]).update_all(status: "cancelled")
  end
  teardown { Payments.gateway = nil }

  def daniel = coach_profiles(:daniel)
  def sarah = users(:sarah_koh)
  def marcus = users(:marcus)
  def now = Time.current

  def link(for_sarah: false, repeats: false)
    student = for_sarah ? { learner_id: learners(:sarah_koh).id, payer_id: sarah.id } : { new: true }
    params = { student: student, starts_at: t("2026-12-17 10:00").iso8601, duration_minutes: 60, repeats: repeats, place_chosen_by: "coach",
               location_name: "Condo court, East Coast", court_booker: "student", title: "First lesson" }
    LessonLinks::Create.new(daniel, ActionController::Parameters.new(params), now: now).call
  end

  def paid_early(made, by: sarah)
    intent = Payments::Approval.new(made.first_lesson, by, now: now).start.fetch(:intent_id)
    @bank.approve(intent, issuer_country: "SG")
    @bank.intent_becomes(intent, "SUCCEEDED")
    Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: now).call
    made
  end

  def switch_off(user = daniel.user)
    @before ||= Notification.ids
    Admin::AccountSwitches.off(user, reason: "Asked to be shut out", by: users(:nina), now: now)
  end

  def sweep(times = 2) = times.times { LapseRequestsJob.perform_now }
  # Every notice they have had since the coach was switched off or removed, as their list says it.
  def told(user = sarah) = Notification.where(user: user).where.not(id: @before).order(:id).map { [ _1.kind, _1.title || words(_1).first, _1.body || words(_1).last ] }
  def words(notice) = Push::Words.new(notice).message.then { [ _1.title, _1.body ] }
  def credit(user = sarah) = CreditBatch.where(payer: user, source: "taken_early").sum(:minutes)

  test "a new student's link: the one who paid is told once, however often the closing runs, and the page says the same" do
    made = paid_early(link)
    switch_off
    sweep
    assert_equal [ 60, [ NOT_BOOKED ] ], [ credit, told ]
    assert_includes LessonLinks::Page.new(LessonLink.find(made.id), sarah, now: now).intro, CAME_BACK
  end

  test "a new student's weekly link: the same one notice, with the weekly lesson's words" do
    paid_early(link(repeats: true))
    switch_off
    sweep
    assert_equal [ [ "link_money_back", "Weekly lesson not booked", "Your weekly lesson with Daniel, Thursdays at 10:00 am, isn't booked. #{CAME_BACK}" ] ], told
  end

  test "a link sent to Sarah: the notice that HiCoach cancelled it says it already, so there is no second one" do
    paid_early(link(for_sarah: true))
    switch_off
    sweep
    assert_equal [ [ SwitchedOff::NOTICE, "Lesson cancelled", "HiCoach cancelled your lesson with Daniel on Thu 17 Dec, 10:00 am. #{CAME_BACK}" ] ], told
  end

  test "a weekly link sent to Sarah: that notice says it too, in place of Nothing is charged" do
    paid_early(link(for_sarah: true, repeats: true))
    switch_off
    sweep
    assert_equal [ [ SwitchedOff::NOTICE, "Weekly lessons cancelled", "HiCoach cancelled your weekly lessons with Daniel from Thu 17 Dec. #{CAME_BACK}" ] ], told
  end

  test "nobody paid: nobody is told of a new student's link, and Sarah's notice says that nothing is charged" do
    link
    link(for_sarah: true)
    switch_off
    sweep
    assert_equal [ [ SwitchedOff::NOTICE, "Lesson cancelled", "HiCoach cancelled your lesson with Daniel on Thu 17 Dec, 10:00 am. Nothing is charged." ] ], told
    assert_equal 0, Notification.where(kind: "link_money_back").count
  end

  test "Sarah's own account is off as well: the money is credit, and she is told nothing" do
    paid_early(link)
    switch_off(sarah)
    switch_off
    sweep
    assert_equal [ 60, [] ], [ credit, told ]
  end

  test "the lesson couldn't be closed in the usual way and is closed as a last resort: told once all the same" do
    made = paid_early(link)
    travel_to t("2026-12-16 11:00")
    Cancellation.stub(:create!, ->(**) { raise "can't be cancelled" }) { switch_off }
    assert_equal "cancelled", made.first_lesson.reload.status
    assert_equal [ 60, [ NOT_BOOKED ] ], [ credit, told ]
  end

  test "HiCoach removes Daniel: she is told that the money became credit, and that what it is worth goes back to her card" do
    paid_early(link)
    @before = Notification.ids
    StaffMember.stub(:approves_payouts?, true) { Admin::CoachRemovals.remove(daniel, reason: "Left", by: users(:nina), now: now) }
    sweep
    assert_equal %w[link_money_back package_paid_back], told.map(&:first).sort
    assert_includes told, NOT_BOOKED
  end
end
