require "test_helper"
require "support/own_connections"

# Two bookings of the same student's credit going through at once (spec, "Lessons the coach confirms":
# credits only). Each has its own database connection, as for real, so this test runs outside a
# transaction and clears up after itself.
module Lessons
  class BookConfirmedLocksTest < ActiveSupport::TestCase
    include OwnConnections

    self.use_transactional_tests = false

    def now = t("2026-12-12 08:45")
    def mei = coach_profiles(:mei)
    def tennis = sports(:tennis)

    setup do
      travel_to now
      @user = User.create!(email: "wei.ling@example.sg", name: "Wei Ling", password: "correct-horse", roles: [ "student" ])
      @learner = Learner.create!(name: "Wei Ling", user: @user)
      @sport = CoachSport.find_or_create_by!(coach_profile: mei, sport: tennis) { _1.hourly_rate_cents = 8000 }
      @pair = CoachStudent.create!(coach_profile: mei, payer: @user, learner: @learner, joined_on: Date.new(2026, 9, 1))
      CreditBatch.create!(payer: @user, coach_profile: mei, sport: tennis, source: "package", minutes: 60,
                          added_at: now - 1.day, expires_on: Date.new(2030, 1, 1))
    end

    teardown do
      finish_threads
      lessons = Lesson.where(payer_id: @user.id)
      [ CreditUse, LessonEvent, Notification ].each { _1.where(lesson_id: lessons.select(:id)).delete_all }
      Notification.where(user_id: @user.id).delete_all
      CreditBatch.where(payer_id: @user.id).delete_all
      lessons.delete_all
      RecurringSeries.where(payer_id: @user.id).delete_all
      @pair.delete
      @sport.delete if @sport.previously_new_record?
      @learner.delete
      @user.delete
      travel_back
    end

    def params(starts_at, repeats: false)
      ActionController::Parameters.new(student: { learner_id: @learner.id, payer_id: @user.id }, starts_at: starts_at,
                                       duration_minutes: 60, repeats: repeats, place_chosen_by: "coach",
                                       location_name: "Kallang", court_booker: "student")
    end

    # Both wait for Mei's lock, then go through one after the other.
    def at_once(*starts, repeats: false)
      go = gate
      holder = hold_lock_of(mei, go)
      results = Queue.new
      threads = starts.map do |starts_at|
        on_its_own_connection do
          results << BookConfirmed.new(mei, params(starts_at, repeats: repeats), now: Time.current).call.id
        rescue ::Requests::Refused => e
          results << e.code
        end
      end
      wait_until("both wait for the lock") { waiting_for_a_coach == starts.size }
      go << true
      [ holder, *threads ].each { assert_equal :done, _1.value }
      Array.new(starts.size) { results.pop }
    end

    test "the same lesson sent twice at once is booked once and reserves the credit once" do
      first, second = at_once("2026-12-21T15:00:00+08:00", "2026-12-21T15:00:00+08:00")

      assert_equal first, second
      assert_equal [ 1, 60 ], [ Lesson.where(payer_id: @user.id).count, CreditUse.where(lesson_id: first).sum(:minutes) ]
      assert_equal 1, Notification.where(user_id: @user.id, kind: "lesson_booked_by_coach").count
    end

    test "two lessons at once for credit that covers one: one is booked, the other refused" do
      results = at_once("2026-12-21T15:00:00+08:00", "2026-12-22T15:00:00+08:00")

      assert_equal [ "confirm_credit" ], results.grep("confirm_credit")
      lesson = Lesson.where(payer_id: @user.id).sole
      assert_equal [ lesson.id ], results - [ "confirm_credit" ]
      assert_equal [ 60, 60 ], [ lesson.reserved_credit_minutes, CreditUse.where(status: "reserved", lesson_id: lesson.id).sum(:minutes) ]
    end

    test "the same weekly lesson sent twice at once is booked once: one weekly lesson, its weeks made once, the credit reserved once" do
      first, second = at_once("2026-12-21T15:00:00+08:00", "2026-12-21T15:00:00+08:00", repeats: true)

      assert_equal first, second
      series = RecurringSeries.where(payer_id: @user.id).sole
      weeks = series.lessons.order(:starts_at)
      assert_equal [ "active", weeks.map(&:starts_at).uniq.size, first ], [ series.status, weeks.size, weeks.first.id ]
      assert_equal [ 60, 0 ], weeks.pluck(:reserved_credit_minutes).uniq
      assert_equal 60, CreditUse.where(lesson_id: series.lessons.select(:id), status: "reserved").sum(:minutes)
      assert_equal 1, Notification.where(user_id: @user.id, kind: "lesson_booked_by_coach").count
    end

    test "a weekly lesson and one lesson at once at the same time: one is booked, the other finds the time taken" do
      CreditBatch.where(payer_id: @user.id).update_all(minutes: 300)
      results = at_once("2026-12-21T15:00:00+08:00", "2026-12-28T15:00:00+08:00", repeats: true)

      assert_equal 1, RecurringSeries.where(payer_id: @user.id, status: "active").count
      assert_equal 1, results.count { %w[time_taken held_by_series].include?(_1) }
    end
  end
end
