require "test_helper"
require "support/own_connections"

# Credit arriving while other things happen to the same coach's lessons (spec, "Charging and
# credits", 6). Each has its own database connection, as for real, so this test runs outside a
# transaction and clears up after itself. Wei Ling has lessons with Mei on her card.
#
# Credits::TopUp and the charge at a lesson's end both settle a lesson's credit under its coach's
# lock, so no credit is reserved twice and a lesson is never charged to the card and to credit.
module Credits
  class TopUpLocksTest < ActiveSupport::TestCase
    include OwnConnections

    self.use_transactional_tests = false

    def now = t("2026-12-12 08:45")
    def mei = coach_profiles(:mei)
    def tennis = sports(:tennis)

    setup do
      travel_to now
      @user = User.create!(email: "wei.ling@example.sg", name: "Wei Ling", password: "correct-horse", roles: [ "student" ])
      @learner = Learner.create!(name: "Wei Ling", user: @user)
    end

    teardown do
      finish_threads
      lessons = Lesson.where(payer_id: @user.id)
      purchases = PackagePurchase.where(payer_id: @user.id)
      CoachEarning.where(lesson_id: lessons.select(:id)).or(CoachEarning.where(package_purchase_id: purchases.select(:id))).delete_all
      [ CreditUse, CardPayment, LessonEvent, Notification ].each { _1.where(lesson_id: lessons.select(:id)).delete_all }
      Notification.where(user_id: @user.id).or(Notification.where(kind: "package_bought").where("data->>'payer_name' = 'Wei Ling'")).delete_all
      CreditBatch.where(payer_id: @user.id).delete_all
      lessons.delete_all
      purchases.delete_all
      PackageLink.where(coach_profile_id: mei.id).delete_all
      Package.where(coach_profile_id: mei.id).delete_all
      PaymentCard.where(user_id: @user.id).delete_all
      JobRun.delete_all # the job's own record of its run
      CoachStudent.where(payer_id: @user.id).delete_all
      @learner.delete
      @user.delete
    end

    def book(from, **more)
      Lesson.create!({ coach_profile: mei, sport: tennis, learner: @learner, payer: @user, starts_at: t(from), ends_at: t(from) + 1.hour,
                       status: "confirmed", created_via: "student_booking", rate_cents: 8000, cancellation_window_hours: 24 }.merge(more))
    end

    def credit(minutes)
      CreditBatch.create!(payer: @user, coach_profile: mei, sport: tennis, source: "package", minutes: minutes, added_at: Time.current,
                          expires_on: Date.new(2027, 12, 11))
    end

    def reserved(lessons) = lessons.map { _1.reload.reserved_credit_minutes }
    def taken(batch) = CreditUse.where(credit_batch_id: batch.id).where.not(status: "returned").sum(:minutes)

    # Mei's lock is busy (a booking of hers is going through) when credit arrives.
    test "credit that arrives waits for the coach's lock before it touches her lessons" do
      lesson = book("2026-12-14 16:00")
      batch = credit(60)
      go = gate
      busy = hold_lock_of(mei, go)

      arriving = on_its_own_connection { TopUp.call(CreditBatch.find(batch.id)) }
      wait_until("the credit waits for Mei's lock") { waiting_for_a_coach == 1 }
      assert_equal [ 0 ], reserved([ lesson ])

      go << true
      assert [ busy, arriving ].all? { _1.join(15) }, "something is still waiting for a lock"
      assert_equal [ :done, :done ], [ busy.value, arriving.value ]
      assert_equal [ 60 ], reserved([ lesson ])
    end

    # The first purchase has given its credit and not saved yet when the second one comes, as two
    # taps on "Buy" do. Each gives its credit under Mei's lock (Packages::Buy.settle).
    test "two purchases at the same moment reserve no credit twice, and neither waits for ever" do
      lessons = %w[14 15 16].map { book("2026-12-#{_1} 16:00") }
      package = Package.create!(coach_profile: mei, sport: tennis, hours: 2, price_cents: 15_000)
      links = 2.times.map { PackageLink.create!(coach_profile: mei, package: package) }
      given = Queue.new
      go = gate
      first = on_its_own_connection do
        CoachLock.with(mei) do
          Packages::Buy.new(links.first, User.find(@user.id), now: Time.current).call
          given << true
          go.pop
        end
      end
      assert given.pop(timeout: 5), "the first purchase never gave its credit"
      second = on_its_own_connection { Packages::Buy.new(links.last, User.find(@user.id), now: Time.current).call }
      wait_until("the second purchase waits for Mei's lock") { waiting_for_a_coach == 1 }
      go << true

      assert [ first, second ].all? { _1.join(15) }, "something is still waiting for a lock"
      assert_equal [ :done, :done ], [ first.value, second.value ]
      batches = CreditBatch.where(payer_id: @user.id).order(:added_at, :id).to_a
      assert_equal [ 120, 120 ], batches.map(&:minutes)
      # 3 hours of lessons, 4 hours of credit: each lesson has its hour once, and 1 hour is left.
      assert_equal [ 60, 60, 60 ], reserved(lessons)
      assert_equal [ 60, 60, 60 ], lessons.map { CreditUse.where(lesson_id: _1.id).sum(:minutes) }
      assert_equal 180, batches.sum { taken(_1) }
      assert batches.all? { taken(_1) <= _1.minutes }
    end

    # The lesson ends while the credit is being given: the top-up read it as still to come, and the
    # charge that runs every 5 minutes finds it ended. Without one lock for both, the charge would
    # take S$80 from the card and the lesson would use the hour of credit as well.
    test "a lesson that ends while credit is arriving is charged to the credit or to the card, never both" do
      give_card(@user)
      lesson = book("2026-12-12 08:00")   # ends at 9:00 am, 15 minutes from now
      with_payments do |fake|
        Payments::PlaceHold.new(lesson, now: Time.current).call
        assert_empty Lesson.where(status: "confirmed", ends_at: ..t("2026-12-12 09:00")).where.not(id: lesson.id),
                     "the charge would touch a lesson that isn't this test's"
        given = Queue.new
        go = gate
        arriving = on_its_own_connection do
          CoachLock.with(mei) do
            TopUp.call(credit(60))
            given << true
            go.pop
          end
        end
        assert given.pop(timeout: 5), "the credit never arrived"

        travel_to t("2026-12-12 09:00")
        charging = on_its_own_connection { CardChargesJob.perform_now }
        wait_until("the charge waits for Mei's lock") { waiting_for_a_coach == 1 }
        assert_empty fake.captured
        go << true

        assert [ arriving, charging ].all? { _1.join(15) }, "something is still waiting for a lock"
        assert_equal [ :done, :done ], [ arriving.value, charging.value ]
        assert_equal [ "completed", 60 ], [ lesson.reload.status, lesson.reserved_credit_minutes ]
        assert_equal [ [ 60, "used" ] ], CreditUse.where(lesson_id: lesson.id).pluck(:minutes, :status)
        assert_empty fake.captured
      end
    end
  end
end
