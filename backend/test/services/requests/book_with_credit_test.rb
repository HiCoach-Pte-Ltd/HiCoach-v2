require "test_helper"

module Requests
  # A lesson that credit pays for in full needs no saved card to be asked for (spec, "Pick a time first, then add a
  # card"; M159). Sat 12 Dec 2026, 8:45 am: Daniel teaches at S$80 an hour. Ravi came from the old app with 2 hours
  # of credit with Daniel and no card. Each test after the first three is something a card was protecting against.
  class BookWithCreditTest < ActiveJob::TestCase
    SUNDAY = "2026-12-13 09:00".freeze
    WEDNESDAY = "2026-12-16 07:00".freeze
    JANUARY = "2027-01-03 09:00".freeze
    TIERS = [ { "km" => 5, "cents" => 3000 } ].freeze

    setup do
      travel_to t("2026-12-12 08:45")
      CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
      V1Import.create!(v1_table: "users", v1_id: SecureRandom.uuid, v2_table: "users", v2_id: ravi.id, created_at: 3.weeks.ago)
      @fake = Payments.gateway = Payments::Fake.new
    end
    teardown { Payments.gateway = nil }

    def coach = coach_profiles(:daniel)
    def ravi = users(:ravi_nair)
    def lisa = users(:lisa)

    def credit(minutes, payer: ravi, until_on: Date.new(2027, 12, 22))
      CreditBatch.create!(payer: payer, coach_profile: coach, sport: sports(:tennis), source: "moved", minutes: minutes,
                          added_at: 3.weeks.ago, expires_on: until_on)
    end

    def request(*times, by: ravi, **options) = Book.new(by, CoachProfile.find(coach.id), times: times.map { t(_1) }, now: Time.current, **options)
    def ask(*times, **options) = request(*times, **options).call.lessons

    def asks_for_a_card(*times, **options)
      refused = assert_no_difference([ "Lesson.count", "RecurringSeries.count", "Notification.count", "CreditUse.count" ]) do
        assert_raises(Refused) { request(*times, **options).call }
      end
      assert_equal [ "card_needed", "Add a card before you book." ], [ refused.code, refused.message ]
    end

    def accept(lesson) = AcceptBooking.new(coach, lesson.reload, now: Time.current).call
    def booked(from = WEDNESDAY, **options) = ask(from, **options).sole.tap { accept(_1) }
    def run_checks(at) = travel_to(t(at)) { [ CardHoldsJob, CardChargesJob ].each(&:perform_now) }

    # Nothing asked of a card, and nothing owed.
    def assert_no_card_touched
      assert_empty CardPayment.where(payer: ravi)
      assert_empty UnpaidCharge.where(payer: ravi)
      assert_empty @fake.held
    end

    test "credit pays for all of it: no card, soon or later, and the hour is kept, used and nothing is owed" do
      batch = credit(120)
      soon, later = ask(SUNDAY, JANUARY)
      assert_equal [ [ "waiting_for_coach", 60 ] ] * 2, [ soon, later ].map { [ _1.reload.status, _1.reserved_credit_minutes ] }
      assert_equal 0, batch.reload.left_minutes
      assert_equal 2, Notification.where(user: users(:daniel), kind: "booking_requested").count

      [ soon, later ].each { accept(_1) }
      run_checks("2026-12-13 08:00")
      assert_equal "confirmed", soon.reload.status, "the check a day before doesn't cancel it"
      run_checks("2026-12-13 10:05")
      run_checks("2027-01-03 10:05")
      assert_equal [ [ "completed", [ "used" ] ] ] * 2, [ soon, later ].map { [ _1.reload.status, _1.credit_uses.map(&:status) ] }
      assert_no_card_touched
    end

    test "a card is still asked for when credit pays for a part, a distance charge is added, it is weekly or it is a class" do
      credit(60)
      asks_for_a_card(WEDNESDAY, length: 90)
      asks_for_a_card(SUNDAY, WEDNESDAY)
      asks_for_a_card(WEDNESDAY, repeat: true)
      GroupClasses::UsualRates.stub(:for, GroupClasses::Rates.new({ "1" => 8000, "2" => 5000 })) do
        asks_for_a_card(WEDNESDAY, class_size: 2, location_name: "Condo court")
      end

      home = Place.create!(google_place_id: "ChIJhome00", address: "1 Home Rd, Singapore")
      coach.update!(surcharge_tiers: TIERS, trips_start_from: "1 Home Rd", trips_start_place: home)
      with_places do
        with_trips do
          place = { place_ticket: Places::Ticket.for(Places.suggest("kallang tennis").first), place_charge_cents: 3000 }
          assert_equal 3000, request(WEDNESDAY, **place).shown_cents
          asks_for_a_card(WEDNESDAY, **place)
        end
      end
    end

    test "with no credit, credit that has expired or credit with another coach, a card is asked for; an expired card is no card" do
      credit(120, until_on: Date.new(2026, 12, 11))
      CreditBatch.create!(payer: ravi, coach_profile: coach_profiles(:mei), sport: sports(:tennis), source: "moved", minutes: 120,
                          added_at: 3.weeks.ago, expires_on: Date.new(2027, 12, 22))
      asks_for_a_card(WEDNESDAY)
      give_card(ravi, expiry_month: 11, expiry_year: 2026)
      asks_for_a_card(WEDNESDAY)
      credit(60)
      assert_equal 60, ask(WEDNESDAY).sole.reload.reserved_credit_minutes
    end

    test "the credit's last day passes before Daniel answers: the lesson keeps its hour" do
      credit(60, until_on: Date.new(2026, 12, 13))
      lesson = ask(JANUARY).sole
      travel_to t("2026-12-20 09:00")
      accept(lesson)
      run_checks("2027-01-03 10:05")
      assert_equal [ "completed", 60 ], [ lesson.reload.status, lesson.reserved_credit_minutes ]
      assert_no_card_touched
    end

    test "the credit's last day ends while the request is being sent: nothing is booked, and a card is asked for with the new amount" do
      batch = credit(60, until_on: Date.new(2026, 12, 13))
      travel_to t("2026-12-13 23:59:59")
      asked = request(WEDNESDAY, shown_cents: "0")
      assert_equal [ false, 0, true ], [ asked.card_needed?, asked.shown_cents, asked.credit_pays? ]
      travel_to t("2026-12-14 00:00:01")
      refused = assert_no_difference([ "Lesson.count", "Notification.count", "CreditUse.count" ]) { assert_raises(Refused) { asked.call } }
      assert_equal "card_needed", refused.code
      assert_equal [ true, 8000, false ], [ asked.card_needed?, asked.shown_cents, asked.credit_pays? ], "Your card says what is held"
      assert_equal 60, batch.reload.left_minutes
      assert_no_card_touched
    end

    test "the last hour asked for twice: the first has it, and the second asks for a card and says what it holds" do
      credit(60)
      first, second = request(SUNDAY), request(WEDNESDAY, shown_cents: "0")
      assert_equal [ false, false ], [ first, second ].map(&:card_needed?)
      lesson = first.call.lessons.sole
      refused = assert_raises(Refused) { second.call }
      assert_equal [ "card_needed", 8000 ], [ refused.code, second.shown_cents ]

      # Daniel says no to the first: the hour is free again, and pays for the second.
      DeclineBooking.new(coach, lesson.reload, now: Time.current).call
      assert_equal 60, ask(WEDNESDAY).sole.reload.reserved_credit_minutes
    end

    test "staff make it longer: more credit pays when there is some; with none left it follows the rule for a lesson with no card" do
      credit(120)
      lesson = booked
      change = ->(minutes) { Admin::ChangeLesson.call(lesson.reload, by: users(:nina), now: Time.current, reason: "Both agreed", minutes: minutes) }
      change.(120)
      assert_equal [ 120, 0 ], [ lesson.reload.reserved_credit_minutes, Lessons::Payment.new(lesson, now: Time.current).card_cents ]

      change.(150)
      assert_equal 4000, Lessons::Payment.new(lesson.reload, now: Time.current).card_cents
      run_checks("2026-12-14 09:00")
      assert_equal "confirmed", lesson.reload.status
      run_checks("2026-12-15 07:00")
      assert_equal [ "cancelled", "failed_hold", false ], [ lesson.reload.status, lesson.cancellation.reason, lesson.cancellation.charged? ]
      assert_equal 120, Credits.balance(payer_id: ravi.id, coach_profile_id: coach.id, sport_id: lesson.sport_id, now: Time.current).minutes
      assert_no_card_touched
    end

    test "it can't move to a place with a distance charge until Ravi has a card" do
      credit(60)
      lesson = booked
      home, court = %w[home00 court0].map { Place.create!(google_place_id: "ChIJ#{_1}", address: _1) }
      coach.update!(trips_start_from: "1 Home Rd", trips_start_place: home)
      lesson.update!(surcharge_tiers: TIERS)
      move = lambda do
        Lessons::EditDetails.new(coach, lesson, ActionController::Parameters.new(location_name: "Kallang", place_id: court.id), now: Time.current).call
      end
      with_places do
        with_trips do
          assert_equal "distance_needs_card", assert_raises(Refused, &move).code
          assert_equal [ 0, nil ], [ lesson.reload.surcharge_cents, lesson.location_name ]
          give_card(ravi)
          move.call
          assert_equal 3000, Lessons::Payment.new(lesson.reload, now: Time.current).card_cents
        end
      end
    end

    test "cancelled late, the hour is used; cancelled in time, or when Daniel doesn't show up, it comes back. No card for any" do
      batch = credit(120)
      late, early = booked(SUNDAY), booked(WEDNESDAY)
      travel_to t("2026-12-12 10:00")
      [ late, early ].each { Lessons::CancelByStudent.new(ravi, _1.reload, scope: nil, now: Time.current).call }
      run_checks("2026-12-12 10:05")
      assert_equal [ [ true, [ "used" ] ], [ false, [ "returned" ] ] ],
                   [ late, early ].map { [ _1.reload.cancellation.charged?, _1.credit_uses.map(&:status) ] }
      assert_equal 60, batch.reload.left_minutes

      missed = booked(WEDNESDAY)
      travel_to t("2026-12-16 07:20")
      NoShows::Report.new(ravi, missed.reload, now: Time.current).call
      NoShows::Answer.new(missed.reload, agree: true, now: Time.current, by: users(:daniel)).call
      run_checks("2026-12-16 08:05")
      assert_equal [ "cancelled", 60 ], [ missed.reload.status, batch.reload.left_minutes ]
      assert_no_card_touched
    end

    test "HiCoach removes Daniel: the lesson is cancelled, nothing is charged and the hour is no longer kept for it" do
      StaffMember.create!(email: "nina@hicoach.app", user: users(:nina), approves_payouts: true)
      batch = credit(60)
      lesson = booked
      Admin::CoachRemovals.remove(coach, reason: "Stopped answering students", by: users(:nina), now: Time.current)
      assert_equal [ "cancelled", false, 60 ], [ lesson.reload.status, lesson.cancellation.charged?, batch.reload.left_minutes ]
      assert_no_card_touched
    end

    test "Chloe's other parent asks: Lisa's credit isn't Tom's, so he is asked for a card and she isn't" do
      credit(60, payer: lisa)
      tom = User.create!(name: "Tom Lee", email: "tom@example.sg", password: "correct-horse", roles: [])
      ParentLinks.accept(ParentLinks.create(lisa, learners(:chloe), now: Time.current), tom, now: Time.current)
      asks_for_a_card(WEDNESDAY, by: tom, learner_id: learners(:chloe).id)
      assert_equal [ lisa, 60 ], ask(WEDNESDAY, by: lisa, learner_id: learners(:chloe).id).sole.reload.then { [ _1.payer, _1.reserved_credit_minutes ] }
    end
  end
end
