require "test_helper"
require "support/own_connections"

# Staff decide that a place in a class is charged after all in the moment the job charges that same class
# (Disagreements::ClassChargeAfterAll). Each has its own database connection, as for real, so this test runs outside a
# transaction and clears up after itself. Two students in Mei's class on Wed 16 Dec, 8 to 9 am, S$60 each: Wei Ling
# and Jun Wei each reported that Mei didn't come, and Mei agreed. HiCoach has decided already that Jun Wei's place is charged
# after all.
class GroupClasses::ChargeAfterAllLocksTest < ActiveSupport::TestCase
  include OwnConnections

  self.use_transactional_tests = false

  def now = t("2026-12-16 09:01")
  def mei = coach_profiles(:mei)
  def nina = users(:nina)

  setup do
    travel_to t("2026-12-16 07:00")
    @users = [ "Wei Ling", "Jun Wei" ].map do |name|
      User.create!(email: "#{name.parameterize}@example.sg", name: name, password: "correct-horse", roles: [ "student" ]).tap do |user|
        Learner.create!(name: name, user: user)
        give_card(user)
      end
    end
    @staff = StaffMember.create!(email: "nina@hicoach.app", user: nina, approves_payouts: true)
    @fake = Payments.gateway = Payments::Fake.new
    @class = GroupClass.create!(coach_profile: mei, sport: sports(:tennis), title: "Clinic", starts_at: t("2026-12-16 08:00"), ends_at: t("2026-12-16 09:00"),
                                capacity: 2, min_students: 1, rates: { "1" => 6000, "2" => 6000 }, status: "open", location_name: "Kallang Tennis Centre", cancellation_window_hours: 24)
    @missed, @other = @users.map { |user| @class.places.create!(learner: user.learners.sole, payer: user, status: "confirmed") }
    [ @missed, @other ].each { Payments::ClassHold.new(_1, now: Time.current).call }
    NoShowReport.create!(group_class_place: @missed, status: "accepted", reported_by: @users.first, reported_at: t("2026-12-16 08:12"),
                         answered_at: t("2026-12-16 08:20"), answered_by: mei.user)
    NoShowReport.create!(group_class_place: @other, status: "overruled", reported_by: @users.last, reported_at: t("2026-12-16 08:12"),
                         answered_at: t("2026-12-16 08:20"), answered_by: mei.user)
    @disagreement = Disagreement.create!(group_class_place: @missed, side: "coach", opened_by: mei.user, opened_at: t("2026-12-16 08:30"), reason: "I was there.")
    travel_to now
  end

  teardown do
    finish_threads
    Payments.gateway = nil
    places = GroupClassPlace.where(group_class_id: @class.id).ids
    [ CoachEarning, CardPayment, UnpaidCharge, Disagreement, NoShowReport ].each { _1.where(group_class_place_id: places).delete_all }
    LessonEvent.where(group_class_id: @class.id).delete_all
    Notification.where(user_id: [ *@users.map(&:id), mei.user_id ]).where(created_at: t("2026-12-16 06:00")..).delete_all
    GroupClassPlace.where(id: places).delete_all
    @class.delete
    @staff.delete
    @users.each do |user|
      PaymentCard.where(user_id: user.id).delete_all
      Learner.where(user_id: user.id).delete_all
      user.delete
    end
  end

  def job = on_its_own_connection { charge }

  # The part of ClassPaymentsJob that charges, for this class only: outside a transaction what it did to others would stay.
  def charge
    return GroupClasses::Settle.new(GroupClass.find(@class.id), now: now).call if @class.reload.settled_at.nil?

    GroupClassPlace.to_charge_after_all.where(group_class_id: @class.id).each { |place| GroupClasses::Settle.new(place.group_class, now: now).finish(place) }
  end

  def decide
    on_its_own_connection do
      Disagreements::Decide.new(Disagreement.find(@disagreement.id), choice: "charged", decision: "Mei was there.", by: User.find(nina.id), now: now).call
    end
  end

  def finished(*threads)
    assert threads.all? { _1.join(15) }, "something is still waiting for a lock"
    assert_equal [ :done ] * threads.size, threads.map(&:value)
  end

  # Staff decide in the moment the job takes Jun Wei's money. The job goes through the places in the order they were made.
  def decide_while_charging
    arrived = Queue.new
    go = gate
    real = @fake.method(:capture)
    stopped = lambda do |*args, **options|
      arrived << true
      go.pop
      real.call(*args, **options)
    end
    @fake.stub(:capture, stopped) do
      charging = job
      assert arrived.pop(timeout: 5), "the job never got to taking the money"
      finished(decide)
      2.times { go << true }
      finished(charging)
    end
  end

  def assert_both_paid_once
    assert_equal [ 6000, 6000 ], @fake.captured.map(&:last)
    assert_equal [ [ "class_charge", @class.fee.coach_receives_cents(6000) ] ] * 2,
                 CoachEarning.where(group_class_place_id: [ @missed.id, @other.id ]).pluck(:source, :amount_cents)
    assert_empty GroupClassPlace.to_charge_after_all.where(group_class_id: @class.id)
  end

  test "staff decide while the job charges the class, past that place: the next run charges it, once, and the coach is paid for both" do
    @other.update!(created_at: @missed.created_at + 1.minute)
    decide_while_charging
    assert @class.reload.settled_at, "the class is settled by the run that was on its way"
    assert_equal [ @other.id ], CardPayment.where(status: "charged", group_class_place_id: [ @missed.id, @other.id ]).pluck(:group_class_place_id)
    assert_equal [ @missed ], GroupClassPlace.to_charge_after_all.where(group_class_id: @class.id).to_a
    assert_includes SwitchedOff.not_charged(@users.first, now: now).pluck(:subject), @missed

    2.times { finished(job) }
    assert_both_paid_once
  end

  test "staff decide while the job charges the class, before that place: the same run charges it, once" do
    @missed.update!(created_at: @other.created_at + 1.minute)
    decide_while_charging
    assert @class.reload.settled_at
    2.times { finished(job) }
    assert_both_paid_once
  end
end
