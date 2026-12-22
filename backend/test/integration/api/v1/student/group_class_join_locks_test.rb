require "test_helper"
require "support/own_connections"

# Two joins in flight at once in the app (a double tap, or a retry while the first is still going): each request has
# its own database connection, as for real, so this test runs outside a transaction and clears up after itself.
# Sat 12 Dec 2026, 8:45 am. Wei Ling has a place in Daniel's class on Wed 16 Dec and adds her daughter Mia.
class StudentGroupClassJoinLocksTest < ActionDispatch::IntegrationTest
  include OwnConnections

  self.use_transactional_tests = false

  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)

  setup do
    travel_to now
    @user = User.create!(email: "wei.ling@example.sg", name: "Wei Ling", password: "correct-horse", roles: [], whatsapp_number: "+6591239998")
    @sport = CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 4,
               min_students: 2, rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 },
                                        { students: 4, hourly_rate_cents: 5500 } ] }
    @class = GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: now).call
    GroupClasses::Join.new(@class, @user, now: now, myself: true).call
  end

  teardown do
    finish_threads
    if @class
      places = GroupClassPlace.where(group_class_id: @class.id)
      CardPayment.where(group_class_place_id: places.select(:id)).delete_all
      places.delete_all
      Notification.where("data->>'group_class_id' = ?", @class.id).delete_all
      LessonEvent.where(group_class_id: @class.id).delete_all
      @class.delete
    end
    learners = Learner.where(user_id: @user.id).or(Learner.where(id: GuardianLink.where(parent_id: @user.id).select(:learner_id)))
    ids = learners.ids
    CoachStudent.where(payer_id: @user.id).delete_all
    GuardianLink.where(parent_id: @user.id).delete_all
    Learner.where(id: ids).delete_all
    AllowlistedJwt.where(user_id: @user.id).delete_all
    PaymentCard.where(user_id: @user.id).delete_all
    SecurityEvent.where(user_id: @user.id).delete_all
    @user.delete
    @sport.delete
  end

  test "two joins at the same moment give Mia one place and hold the card once" do
    give_card(@user)
    post "/api/v1/sessions", params: { email: @user.email, password: "correct-horse" }, as: :json
    headers = bearer(response.parsed_body.fetch("token"))
    with_payments do |fake|
      # The bank takes a moment, so the second join gets to the hold while the first is still asking for it.
      asked = 0
      ask = fake.method(:confirm_hold)
      fake.define_singleton_method(:confirm_hold) do |*args, **more|
        asked += 1
        sleep 0.3
        ask.call(*args, **more)
      end
      go = gate
      busy = hold_lock_of(coach, go)
      answers = Queue.new
      taps = Array.new(2) do
        on_its_own_connection do
          session = open_session
          session.post "/api/v1/student/group_classes/#{@class.id}/join", params: { child_names: [ "Mia" ], child_birth_years: [ "2018" ] },
                                                                          headers: headers, as: :json
          answers << session.response.status
        end
      end
      wait_until("both joins wait for Daniel's lock") { waiting_for_a_coach == 2 }
      go << true

      assert [ busy, *taps ].all? { _1.join(15) }, "something is still waiting for a lock"
      assert_equal [ :done, :done, :done ], [ busy.value, *taps.map(&:value) ]
      assert_equal [ 200, 200 ], Array.new(2) { answers.pop }
      mia = Learner.where(id: GuardianLink.where(parent_id: @user.id).select(:learner_id)).sole
      assert_equal 1, GroupClassPlace.confirmed.where(group_class_id: @class.id, learner_id: mia.id).count
      assert_equal 1, CardPayment.where(group_class_place_id: GroupClassPlace.where(learner_id: mia.id).select(:id)).count
      assert_equal [ 1, 1 ], [ fake.held.size, asked ]
      assert_equal 1, Notification.where("data->>'group_class_id' = ?", @class.id).where(kind: "class_joined").where("data->'learner_names' ? 'Mia'").count
    end
  end
end
