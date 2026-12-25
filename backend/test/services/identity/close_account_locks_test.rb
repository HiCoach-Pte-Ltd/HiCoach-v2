require "test_helper"
require "support/own_connections"

# A student closes their account in the same second as a coach answers their request (spec, "A student or parent
# who leaves", point 17). Each has its own database connection, as for real, so this runs outside a transaction and
# clears up after itself.
class CloseAccountLocksTest < ActiveSupport::TestCase
  include OwnConnections

  self.use_transactional_tests = false

  def now = t("2026-12-12 08:45")
  def mei = coach_profiles(:mei)

  setup do
    @user = User.create!(email: "wei.ling@example.sg", name: "Wei Ling", password: "correct-horse", roles: [ "student" ])
    @learner = Learner.create!(name: "Wei Ling", user: @user)
    @lesson = Lesson.create!(coach_profile: mei, sport: sports(:tennis), learner: @learner, payer: @user, starts_at: t("2026-12-20 10:00"),
                             ends_at: t("2026-12-20 11:00"), status: "waiting_for_coach", created_via: "student_booking", rate_cents: 8000,
                             cancellation_window_hours: 24)
  end

  teardown do
    finish_threads
    [ Notification, LessonEvent, Cancellation ].each { _1.where(lesson_id: @lesson.id).delete_all }
    CreditUse.where(lesson_id: @lesson.id).delete_all
    @lesson.delete
    [ GuardianLink, ParentInvite ].each { _1.where(learner_id: @child.id).delete_all } if @child
    @child&.delete
    if @purchase
      batch = @purchase.credit_batch
      CoachEarning.where(package_purchase_id: @purchase.id).delete_all
      batch.delete
      @purchase.delete
      @package.delete
    end
    Notification.where(user_id: [ @user, @other, mei.user ].compact.map(&:id)).delete_all
    @other&.delete
    CoachStudent.where(payer_id: @user.id).delete_all
    @learner.delete
    @user.delete
  end

  def close = Identity::CloseAccount.new(User.find(@user.id), now: now).close!("CLOSE")
  def accept = Requests::AcceptBooking.new(CoachProfile.find(mei.id), Lesson.find(@lesson.id), now: now).call

  test "a closing waits for the coach's Accept, and then can't close: the lesson stays confirmed" do
    accepted = Queue.new
    go = gate
    coach = on_its_own_connection do
      CoachLock.with(mei) do
        accept
        accepted << true
        go.pop
      end
    end
    assert accepted.pop(timeout: 5), "the Accept never got Mei's lock"
    refused = nil
    closing = on_its_own_connection { refused = assert_raises(Requests::Refused) { close } }
    wait_until("the closing waits for Mei's lock") { waiting_for_a_coach == 1 }
    go << true

    assert [ coach, closing ].all? { _1.join(15) }, "something is still waiting for a lock"
    assert_equal "close_outstanding", refused.code
    assert_nil @user.reload.closed_at
    assert_equal "confirmed", @lesson.reload.status
  end

  test "an Accept that comes after the closing is refused, and the request is closed free" do
    close
    refused = assert_raises(Requests::Refused) { accept }
    assert_equal "cancelled", @lesson.reload.status
    assert_equal "account_switched_off", @lesson.cancellation.reason
    assert_equal "That request isn't waiting for an answer any more.", refused.message
  end

  # Wei Ling's daughter Mia, and Mia's other parent Jun.
  def family(linked:)
    @lesson.update!(status: "cancelled")
    @other = User.create!(email: "jun.ling@example.sg", name: "Jun Ling", roles: [ "student" ])
    @child = Learner.create!(name: "Mia", birth_year: 2016)
    [ @user, *(@other if linked) ].each { GuardianLink.create!(parent: _1, learner: @child) }
  end

  def waiting_for_a_row
    ActiveRecord::Base.connection.select_value(
      "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock' AND wait_event <> 'advisory'"
    )
  end

  # Wei Ling has 3 hours of Mei's tennis credit, "Paid per lesson", and nothing asked for.
  def with_credit
    @lesson.update!(status: "cancelled")
    @package = Package.create!(coach_profile: mei, sport: sports(:tennis), hours: 3, price_cents: 24_000, payout: "per_lesson")
    @purchase = PackagePurchase.create!(package: @package, coach_profile: mei, sport: sports(:tennis), payer: @user, hours: 3, price_cents: 24_000,
                                        expiry_weeks: 52, payout: "per_lesson")
    Packages::Buy.grant(@purchase, charged_cents: 24_000, now: now)
    Identity::CloseAccount.new(@user, now: now, ends_credit: true).call.dig(:confirm, :credit)
  end

  def close_with(seen) = Identity::CloseAccount.new(User.find(@user.id), now: now).close!("CLOSE", credit: seen)
  def expired = CoachEarning.where(package_purchase: @purchase, source: "package_credit_expired").count

  test "two phones close at the same moment: the credit is given up once, by the one that closed" do
    seen = with_credit
    at_the_lock = gate
    answers = Queue.new
    holder_ready = Queue.new
    holder = on_its_own_connection { CoachLock.with(mei) { holder_ready << true; at_the_lock.pop } }
    holder_ready.pop(timeout: 5)
    phones = Array.new(2) do
      on_its_own_connection do
        close_with(seen)
        answers << :closed
      rescue Identity::Access::Refused
        answers << :refused
      end
    end
    wait_until("both closings wait for Mei's lock") { waiting_for_a_coach == 2 }
    at_the_lock << true
    assert [ holder, *phones ].all? { _1.join(15) }, "something is still waiting for a lock"

    assert_equal %i[closed refused], Array.new(2) { answers.pop(timeout: 1) }.sort
    assert_equal [ now, 0 ], [ @purchase.credit_batch.reload.given_up_at, expired ]
  end

  test "the coach books on the credit at the same moment: the closing sees the lesson, and no credit ends" do
    seen = with_credit
    booked = Queue.new
    go = gate
    coach = on_its_own_connection do
      CoachLock.with(mei) do
        Lesson.find(@lesson.id).update!(status: "confirmed")
        booked << true
        go.pop
      end
    end
    assert booked.pop(timeout: 5), "the booking never got Mei's lock"
    refused = nil
    closing = on_its_own_connection { refused = assert_raises(Requests::Refused) { close_with(seen) } }
    wait_until("the closing waits for Mei's lock") { waiting_for_a_coach == 1 }
    go << true

    assert [ coach, closing ].all? { _1.join(15) }, "something is still waiting for a lock"
    assert_equal "close_outstanding", refused.code
    assert_equal [ nil, 0 ], [ @purchase.credit_batch.reload.given_up_at, expired ]
    assert_nil @user.reload.closed_at
  end

  test "both parents close in the same second: the second one sees that the first has gone, and the birth year goes" do
    family(linked: true)
    shut = Queue.new
    go = gate
    first = on_its_own_connection do
      ActiveRecord::Base.transaction do
        Identity::CloseAccount.new(User.find(@user.id), now: now).close!("CLOSE")
        shut << true
        go.pop
      end
    end
    assert shut.pop(timeout: 5), "the first closing never came through"
    second = on_its_own_connection { Identity::CloseAccount.new(User.find(@other.id), now: now).close!("CLOSE") }
    wait_until("the second closing waits for the child") { waiting_for_a_row == 1 }
    go << true

    assert_equal %i[done done], [ first, second ].map { _1.join(15)&.value }
    assert_nil @child.reload.birth_year
  end

  test "somebody becomes a parent through a link while its sender closes: neither stops the other, and the birth year stays" do
    family(linked: false)
    invite = ParentLinks.create(@user, @child, now: now)
    joined = Queue.new
    go = gate
    joining = on_its_own_connection do
      ActiveRecord::Base.transaction do
        ParentLinks.accept(ParentInvite.find(invite.id), User.find(@other.id), now: now)
        joined << true
        go.pop
      end
    end
    assert joined.pop(timeout: 5), "the link was never used"
    closing = on_its_own_connection { close }
    wait_until("the closing waits for the child") { waiting_for_a_row == 1 }
    go << true

    assert_equal %i[done done], [ joining, closing ].map { _1.join(15)&.value }
    assert @user.reload.closed_at
    assert_equal 2016, @child.reload.birth_year, "the child has a parent"
  end
end
