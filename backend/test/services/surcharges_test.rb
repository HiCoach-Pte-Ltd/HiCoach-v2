require "test_helper"

# The distance charge (spec, "Distance surcharges"): which tier a trip falls in, when there is
# nothing to charge, what a lesson keeps at booking, and what the card then pays.
class SurchargesTest < ActiveSupport::TestCase
  TIERS = [ { "km" => 5, "cents" => 3000 }, { "km" => 10, "cents" => 4000 } ].freeze

  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)
  def home = @home ||= Place.create!(google_place_id: "ChIJhome00", address: "1 Home Rd, Singapore")
  def court = @court ||= Place.create!(google_place_id: "ChIJcourt0", address: "Kallang Tennis Centre")

  # Daniel charges S$30 from 5 km and S$40 from 10 km, measured from his home.
  def set_up_charges(when_no_trip: false)
    coach.update!(surcharge_tiers: TIERS, trips_start_from: "1 Home Rd", trips_start_place: home, surcharge_when_no_trip: when_no_trip)
  end

  def link_params(**overrides)
    ActionController::Parameters.new({
      student: { learner_id: learners(:chloe).id, payer_id: users(:lisa).id },
      starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: false,
      place_chosen_by: "coach", location_name: "Kallang Tennis Centre", place_id: court.id, court_booker: "student"
    }.merge(overrides))
  end

  def link_set_up
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: coach, payer: users(:lisa), learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
  end

  def payment(lesson) = Lessons::Payment.new(lesson, now: now)

  test "a tier applies from its distance up to the next tier's" do
    quote = ->(metres) { Surcharges.for_metres(TIERS, metres).then { [ _1.cents, _1.km, _1.why ] } }
    assert_equal [ 0, nil, :near ], quote.(4_999)
    assert_equal [ 3000, 5, :charged ], quote.(5_000)
    assert_equal [ 3000, 5, :charged ], quote.(9_999)
    assert_equal [ 4000, 10, :charged ], quote.(10_000)
    assert_equal [ 4000, 10, :charged ], quote.(80_000)
  end

  test "nothing is measured, and nothing charged, without tiers, a picked start or a picked place" do
    with_trips do |google|
      assert_equal :no_tiers, Surcharges.quote(coach, court).why
      coach.update!(surcharge_tiers: TIERS, trips_start_from: "Typed before place search")
      assert_equal :no_start, Surcharges.quote(coach, court).why
      set_up_charges
      assert_equal :no_place, Surcharges.quote(coach, nil).why
      assert_empty google.asked

      assert_equal 3000, Surcharges.quote(coach, court).cents
      assert_equal [ [ "ChIJhome00", "ChIJcourt0" ] ], google.asked, "from where the trips start to the lesson's place"
    end
  end

  test "when Google can't measure there is no charge, or an error for a caller that must know" do
    set_up_charges
    assert_equal :unmeasured, Surcharges.quote(coach, court).why, "no key"
    with_trips do |google|
      google.distances[[ "ChIJhome00", "ChIJcourt0" ]] = nil
      assert_equal :no_route, Surcharges.quote(coach, court, strict: true).why
      google.down = true
      assert_equal [ 0, :unmeasured ], Surcharges.quote(coach, court).then { [ _1.cents, _1.why ] }
      assert_raises(Trips::Unavailable) { Surcharges.quote(coach, court, strict: true) }
    end
  end

  test "New lesson shows the price with the charge, and the lesson link keeps it with the tiers" do
    link_set_up
    set_up_charges(when_no_trip: true)
    with_trips do
      check = LessonLinks::Check.for_params(coach, link_params, now: now)
      assert_equal "S$110", check[:price]
      assert_equal "Includes your S$30 distance charge: the place is 5 km or more from where your trips start.", check[:price_line]

      lesson = LessonLinks::Create.new(coach, link_params, now: now).call.lesson
      assert_equal [ 3000, 5, TIERS, true ],
                   [ lesson.surcharge_cents, lesson.surcharge_km, lesson.surcharge_tiers, lesson.surcharge_when_no_trip ]
      assert_equal 11_000, payment(lesson).card_cents

      page = LessonLinks::Page.new(lesson.lesson_link, nil, now: now)
      assert_equal "S$110", page.price_line
      assert_equal "The price is S$80 for the lesson and a S$30 distance charge, because the place is 5 km or more from " \
                   "where Daniel's trips start. It is still charged if you cancel late or the lesson is cancelled for bad weather.",
                   page.surcharge_line
    end
  end

  test "the line under the price says why there is no charge" do
    link_set_up
    line = ->(**overrides) { LessonLinks::Check.for_params(coach, link_params(**overrides), now: now)[:price_line] }
    assert_equal "No distance charge.", line.()
    coach.update!(surcharge_tiers: TIERS)
    assert_equal "No distance charge: pick where your trips start in Settings to add one.", line.()
    set_up_charges
    assert_equal "Pick the place to see its distance charge.", line.(place_id: nil)
    assert_equal "Your distance charge is added if the place the student picks is far enough.", line.(place_chosen_by: "student")
    assert_equal "The distance couldn't be measured just now, so no distance charge is added. Try again in a minute to include it.", line.()
    with_trips do |google|
      google.default = 1_200
      assert_equal "No distance charge for this place.", line.()
      google.distances[[ "ChIJhome00", "ChIJcourt0" ]] = nil
      assert_equal "Google Maps finds no route to this place, so no distance charge is added.", line.()
    end
  end

  test "a weekly lesson link gives every week the charge, and so do the weeks made later" do
    link_set_up
    set_up_charges
    series = with_trips do |google|
      google.default = 12_000
      LessonLinks::Create.new(coach, link_params(repeats: true), now: now).call.recurring_series
    end
    assert_equal [ 4000, 10 ], [ series.surcharge_cents, series.surcharge_km ]
    assert_equal [ [ 4000, 10 ] ], series.lessons.map { [ _1.surcharge_cents, _1.surcharge_km ] }.uniq

    # Daniel changes his charges; the series keeps the ones it was booked with.
    coach.update!(surcharge_tiers: [ { "km" => 1, "cents" => 9900 } ])
    series.update!(status: "active")
    series.lessons.update_all(status: "confirmed")
    made = travel_to(now + 14.days) { Series::Extend.new(series.reload, now: Time.current).call }
    later = series.lessons.reload.order(:starts_at).last
    assert_operator later.starts_at, :>, now + 28.days, "a week made later (#{Array(made).size} made)"
    assert_equal [ 4000, 10, TIERS ], [ later.surcharge_cents, later.surcharge_km, later.surcharge_tiers ]
  end

  test "the card pays the charge whatever credit covers, and a lesson without a link has none" do
    marcus = lessons(:marcus_today)
    assert_equal 8000, payment(marcus).card_cents
    marcus.update!(surcharge_cents: 3000, surcharge_km: 5)
    assert_equal 11_000, payment(marcus).card_cents
    # S$110, less 3.4% (S$3.74) and S$1.
    assert_equal "You earn S$105.04", Coach::LessonMoney.for(marcus)[:line]

    chloe = lessons(:chloe_today)
    assert_equal 0, payment(chloe).card_cents, "credit covers the lesson"
    chloe.update!(surcharge_cents: 3000, surcharge_km: 5)
    assert_equal 3000, payment(chloe).card_cents
  end

  test "a cancelled lesson had no trip: the charge is taken only when the coach chose so at booking" do
    priya = lessons(:priya_next_sunday)
    priya.update!(surcharge_cents: 3000, surcharge_km: 5)
    assert_equal [ 11_000, 8000 ], [ payment(priya).card_cents, payment(priya).no_trip_card_cents ]
    preview = ->(reason, at) { Coach::CancellationPreview.new(coach, priya, reason: reason, scope: "this_lesson", now: at).call[:outcome].first }
    assert_equal "Priya is charged S$80: the lesson is inside your 24-hour cancellation window. You can waive some or all of it afterwards.",
                 preview.("student_asked", now)
    assert_equal "Priya isn't charged. The S$110 hold on the card is released.", preview.("other", now)

    priya.update!(surcharge_when_no_trip: true)
    assert_equal 11_000, payment(priya).no_trip_card_cents
    assert_equal "Priya is charged S$110 and gets 1 h of credit for this weather cancellation.", preview.("weather", t("2026-12-13 06:00"))

    priya.update!(status: "cancelled")
    assert_equal 11_000, payment(priya).card_cents
    priya.update!(surcharge_when_no_trip: false)
    assert_equal 8000, payment(priya).card_cents
  end

  # What the coach reads before saving a place, against what saving then does to the charge, who is told, and the card.
  test "before a place is saved the coach reads the charge the payer then pays" do
    set_up_charges
    priya = lessons(:priya_next_sunday)
    priya.update!(surcharge_tiers: TIERS)
    with_payments do
      give_card(users(:priya))
      with_places do
        with_trips do
          asked = lambda do |**params|
            edit = -> { Lessons::EditDetails.new(coach, Lesson.find(priya.id), ActionController::Parameters.new(params), now: now) }
            line = edit.().place_charge[:line]
            before = priya.reload.surcharge_cents
            told = Notification.where(kind: "distance_charge_changed").count
            edit.().call
            assert_equal line.to_s.include?("is told"), Notification.where(kind: "distance_charge_changed").count > told, line.to_s
            [ line, before, priya.reload.surcharge_cents ]
          end
          assert_equal [ "This place has a S$30 distance charge. When you save, Priya is told and pays it by card.", 0, 3000 ],
                       asked.(location_name: "Kallang Tennis Centre", place_id: court.id)
          other = Place.create!(google_place_id: "ChIJother0", address: "Kallang Basin")
          assert_equal [ "The distance charge stays S$30.", 3000, 3000 ], asked.(location_name: "Kallang Basin", place_id: other.id)
          priya.update!(surcharge_cents: 4000)
          assert_equal [ "This place has a S$30 distance charge. It was S$40. When you save, Priya is told and pays it by card.", 4000, 3000 ],
                       asked.(location_name: "Kallang Tennis Centre", place_id: court.id)

          travel_to(priya.ends_at + 6.minutes) { CardChargesJob.perform_now }
          assert_equal priya.price_cents + 3000, CardPayment.where(lesson: priya).sum(:charged_cents)
        end
      end
    end
  end

  test "a place with no charge, a lesson link nobody has claimed, and a weekly lesson read their own words" do
    set_up_charges
    chloe = lessons(:chloe_dec_19)
    [ chloe, *Lesson.where(recurring_series: chloe.recurring_series) ].each { _1.update!(surcharge_tiers: TIERS) }
    line = ->(lesson, **params) { Lessons::EditDetails.new(coach, lesson, ActionController::Parameters.new(params), now: now).place_charge[:line] }
    with_places do
      with_trips do
        assert_equal "This place has a S$30 distance charge a lesson. When you save, Lisa is told and pays it by card.",
                     line.(chloe, location_name: "Kallang", place_id: court.id, scope: "all_later")
        assert_equal 0, chloe.reload.surcharge_cents, "nothing is changed by asking"
        chloe.update!(surcharge_cents: 3000)
        assert_equal "There is no distance charge any more. It was S$30. When you save, Lisa is told.", line.(chloe, location_name: "")
        chloe.payer = nil
        assert_equal "There is no distance charge any more. It was S$30. When you save, the lesson link shows the new price.", Copy.distance_charge_change(chloe, 0)
      end
    end
    chloe.reload.update!(surcharge_cents: 0)
    assert_nil line.(chloe, location_name: "")
  end

  test "a new place means a new charge, from the tiers the lesson was booked with, and the payer is told" do
    set_up_charges
    priya = lessons(:priya_next_sunday)
    priya.update!(surcharge_tiers: TIERS)
    coach.update!(surcharge_tiers: [ { "km" => 1, "cents" => 9900 } ])
    edit = ->(params) { Lessons::EditDetails.new(coach, priya, ActionController::Parameters.new(params), now: now).call }

    with_places do
      with_trips do |google|
        edit.(location_name: "Kallang Tennis Centre", place_id: court.id)
        assert_equal [ 3000, 5 ], [ priya.reload.surcharge_cents, priya.surcharge_km ], "not Daniel's new S$99 charge"
        told = Notification.where(kind: "distance_charge_changed").sole
        assert_equal [ users(:priya), priya ], [ told.user, told.lesson ]
        assert_equal({ "old_cents" => 0, "new_cents" => 3000, "lessons" => 1 }, told.data.slice("old_cents", "new_cents", "lessons"))

        edit.(title: "Serve")
        assert_equal 3000, priya.reload.surcharge_cents, "another field leaves the charge alone"
        assert_equal 1, Notification.where(kind: "distance_charge_changed").count

        google.down = true
        far = Place.create!(google_place_id: "ChIJfar000", address: "Changi")
        error = assert_raises(Requests::Refused) { edit.(location_name: "Changi", place_id: far.id) }
        assert_equal "distance_unmeasured", error.code
        assert_equal [ "Kallang Tennis Centre", 3000 ], [ priya.reload.location_name, priya.surcharge_cents ]

        edit.(location_name: "")
        assert_equal [ nil, 0, nil ], [ priya.reload.location_name, priya.surcharge_cents, priya.surcharge_km ], "no place, no trip to measure"
      end
    end
  end

  # Priya's lesson is paid with an hour of credit, and she has never saved a card.
  test "a lesson credit pays for can't move to a place with a charge while there is no card to pay it" do
    priya = lessons(:priya_next_sunday)
    priya.update!(surcharge_tiers: TIERS, reserved_credit_minutes: priya.duration_minutes)
    coach.update!(trips_start_from: "1 Home Rd", trips_start_place: home)
    edit = -> { Lessons::EditDetails.new(coach, priya, ActionController::Parameters.new(location_name: "Kallang", place_id: court.id), now: now).call }

    with_payments do
      with_places do
        with_trips do
          error = assert_raises(Requests::Refused, &edit)
          assert_equal "distance_needs_card", error.code
          assert_equal "This place has a S$30 distance charge, which is always paid by card, and Priya has no saved card. " \
                       "Ask Priya to add a card in HiCoach, then change the place.", error.message
          assert_equal 0, priya.reload.surcharge_cents
          assert_not_equal "Kallang", priya.location_name
          assert_not Notification.exists?(kind: "distance_charge_changed")

          give_card(users(:priya))
          edit.call
          assert_equal 3000, priya.reload.surcharge_cents
        end
      end
    end
  end

  # Such a week goes to the payer as a lesson link that asks for a card (Series::WeekAsLink).
  test "a week of a weekly lesson booked as confirmed can move there, and then asks for a card" do
    week = lessons(:chloe_dec_19)
    week.update!(surcharge_tiers: TIERS, reserved_credit_minutes: 60)
    week.recurring_series.update!(coach_confirmed_at: now)
    coach.update!(trips_start_from: "1 Home Rd", trips_start_place: home)
    with_payments do
      with_places do
        with_trips do
          params = ActionController::Parameters.new(location_name: "Kallang", place_id: court.id)
          Lessons::EditDetails.new(coach, week, params, now: now).call
          assert_equal 3000, week.reload.surcharge_cents
          travel_to(t("2026-12-14 09:00")) { CardHoldsJob.perform_now }
          assert_equal "waiting_for_student", week.reload.status
          assert_predicate week.lesson_link, :present?
        end
      end
    end
  end

  test "the coach's lesson screen, the student's page, Home and Settings say it" do
    priya = lessons(:priya_next_sunday)
    details = -> { Coach::LessonDetails.new(coach, priya.reload, now: now).call }
    assert_nil details.()[:surcharge]
    priya.update!(surcharge_cents: 3000, surcharge_km: 5)
    assert_equal({ cents: 3000, line: "S$30 · 5 km or more from where your trips start",
                   note: "It isn't charged if the lesson is cancelled." }, details.()[:surcharge])
    assert_includes Student::LessonPage.new(priya, users(:priya), now: now).rows, [ "Distance charge", "S$30" ]

    # Over: the student still reads what is in the card's amount, and nobody reads what cancelling would do.
    row = -> { Student::LessonPage.new(priya.reload, users(:priya), now: priya.ends_at + 1.hour).rows.to_h["Distance charge"] }
    priya.update!(status: "completed")
    assert_equal [ "S$30", nil, 3000 ], [ row.(), details.()[:surcharge][:note], details.()[:surcharge][:cents] ]
    # Cancelled: it is said only where it is still charged.
    Cancellation.create!(lesson: priya, reason: "weather", inside_window: true, cancelled_at: now)
    priya.update!(status: "cancelled")
    assert_equal [ nil, nil ], [ row.(), details.()[:surcharge] ]
    priya.update!(surcharge_when_no_trip: true)
    assert_equal [ "S$30", nil, 3000 ], [ row.(), details.()[:surcharge][:note], details.()[:surcharge][:cents] ]
    priya.cancellation.update!(reason: "coach")
    assert_equal [ nil, nil ], [ row.(), details.()[:surcharge] ]
    priya.cancellation.destroy!
    priya.update!(status: "confirmed", surcharge_when_no_trip: false)

    lines = -> { Coach::Settings.new(coach.reload).call[:lines][:surcharges] }
    assert_equal "You have set none, so no distance charge is added.", lines.()
    coach.update!(surcharge_tiers: TIERS)
    assert_match(/\ANo distance charge is added yet: pick where your trips start/, lines.())
    set_up_charges
    assert_match(/\AAdded to the price of a new lesson, whether you or the student picks the place, by the driving distance on Google Maps/, lines.())
  end
end
