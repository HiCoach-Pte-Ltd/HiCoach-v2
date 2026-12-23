require "test_helper"
require "support/own_connections"

module Requests
  # Two requests at the same moment for the one hour of credit there is (M159), each on its own database connection, as
  # for real: this runs outside a transaction and clears up after itself. Wei Ling has 1 h with Mei and no card.
  class BookWithCreditLocksTest < ActiveSupport::TestCase
    include OwnConnections

    self.use_transactional_tests = false

    def mei = coach_profiles(:mei)

    setup do
      travel_to t("2026-12-12 08:45")
      @user = User.create!(email: "wei.ling@example.sg", name: "Wei Ling", password: "correct-horse", roles: [ "student" ])
      @learner = Learner.create!(name: "Wei Ling", user: @user)
      @sport = CoachSport.create!(coach_profile: mei, sport: sports(:tennis), hourly_rate_cents: 8000)
      @hours = WeeklyAvailability.create!(coach_profile: mei, weekday: 3, start_minute: 7 * 60, end_minute: 12 * 60)
      CreditBatch.create!(payer: @user, coach_profile: mei, sport: sports(:tennis), source: "moved", minutes: 60, added_at: 3.weeks.ago,
                          expires_on: Date.new(2027, 12, 22))
    end

    teardown do
      finish_threads
      lessons = Lesson.where(payer_id: @user.id)
      [ CreditUse, LessonEvent, Notification ].each { _1.where(lesson_id: lessons.select(:id)).delete_all }
      CreditBatch.where(payer_id: @user.id).delete_all
      [ lessons, @sport, @hours, @learner, @user ].each { _1.respond_to?(:delete_all) ? _1.delete_all : _1.delete }
    end

    test "one lesson has the hour, and the other request is asked for a card: none is left with nothing to pay it" do
      with_payments do
        go = gate
        busy = hold_lock_of(mei, go)
        answers = Queue.new
        both = %w[07:00 09:00].map do |at|
          on_its_own_connection do
            answers << Book.new(User.find(@user.id), CoachProfile.find(mei.id), times: [ t("2026-12-23 #{at}") ], now: Time.current).call.lessons.size
          rescue Refused => e
            answers << e.code
          end
        end
        wait_until("both requests wait for Mei's lock") { waiting_for_a_coach == 2 }
        go << true
        assert [ busy, *both ].all? { _1.join(15) }, "something is still waiting for a lock"
        assert_equal [ "1", "card_needed" ], 2.times.map { answers.pop.to_s }.sort
      end
      assert_equal [ 60 ], Lesson.where(payer_id: @user.id).pluck(:reserved_credit_minutes)
    end
  end
end
