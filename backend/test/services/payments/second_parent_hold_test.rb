require "test_helper"

# Chloe's place in Daniel's class on Wed 16 Dec, 8 am, was Sarah Koh's to pay and is Lisa Moh's now. Airwallex took
# Sarah's S$60 where it was only to hold it. Lisa's own card is held all the same (Payments::ClassHold).
class SecondParentHoldTest < ActiveJob::TestCase
  def sarah = users(:sarah_koh)
  def lisa = users(:lisa)
  def deadline = t("2026-12-15 08:00")
  def jobs(at) = travel_to(at) { ClassPaymentsJob.perform_now }

  setup do
    [ sarah, lisa ].each { give_card(_1) }
    CoachSport.find_or_create_by!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis)) { _1.hourly_rate_cents = 8000 }
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 4,
               min_students: 1, title: "Clinic", rates: (1..4).map { { students: _1, hourly_rate_cents: 6000 } } }
    @bank = Payments.gateway = Payments::Fake.new
    @class = travel_to(t("2026-12-12 08:45")) { GroupClasses::Create.new(coach_profiles(:daniel), ActionController::Parameters.new(params), now: Time.current).call }
    @place = @class.places.create!(learner: learners(:chloe), payer: sarah, status: "confirmed")
    @bank.needs_action = true
    jobs(t("2026-12-12 10:00"))
    @bank.needs_action = false
    @intent = travel_to(t("2026-12-12 10:01")) { Payments::ClassApproval.new(@place.reload, sarah, now: Time.current).start.fetch(:intent_id) }
  end
  teardown { Payments.gateway = nil }

  def sarahs = CardPayment.find_by!(intent_id: @intent)

  # told: whether Airwallex's message about Sarah's money arrived before the place became Lisa's.
  [ true, false ].each do |told|
    test "Lisa's card is held and charged once, she keeps the place, and staff have Sarah's money (message arrived: #{told})" do
      @bank.intent_becomes(@intent, "SUCCEEDED")
      Payments::Sync.new(sarahs, now: t("2026-12-12 10:02")).call if told
      @place.update!(payer: lisa)
      2.times { jobs(t("2026-12-12 10:10")) }
      jobs(deadline)
      assert_equal "confirmed", @place.reload.status
      assert_equal [ [ lisa, 6000 ] ], CardPayment.where(status: "held").map { [ _1.payer, _1.amount_cents ] }

      2.times { jobs(@class.ends_at + 1.minute) }
      assert_equal [ [ lisa, 6000 ] ], CardPayment.where(status: "charged").map { [ _1.payer, _1.charged_cents ] }
      # S$60 less 3.6% rounded up (S$2.16) and S$1, from Lisa's payment alone.
      assert_equal [ 5684 ], CoachEarning.where(group_class_place: @place).pluck(:amount_cents)
      assert_equal [ [ sarahs, 6000, nil ] ], LeftOverPayment.all.map { [ _1.card_payment, _1.amount_cents, _1.settled_at ] }
      assert_empty Notification.where(user: [ sarah, lisa ], kind: "class_place_lost")
    end
  end

  test "while Airwallex can't say what became of Sarah's payment, nothing new is held" do
    @place.update!(payer: lisa)
    @bank.stub(:release, ->(*) { raise Payments::Unavailable, "not now" }) { jobs(t("2026-12-12 10:10")) }
    assert_equal [ [ sarah, "needs_action" ] ], @place.card_payments.where.not(status: "released").map { [ _1.payer, _1.status ] }
    assert_empty @bank.held
  end

  test "Sarah's own place isn't changed by this: her taken money still waits for what is decided about it" do
    @bank.intent_becomes(@intent, "SUCCEEDED")
    Payments::Sync.new(sarahs, now: t("2026-12-12 10:02")).call
    jobs(t("2026-12-12 10:10"))
    assert_equal "needs_action", sarahs.status
    assert_empty @bank.held
  end
end
