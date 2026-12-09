require "test_helper"

# A place the student chooses on a lesson link (spec, "Distance surcharges" and "Lesson places from
# Google Maps, 8 Dec 2026"): picked from Google's suggestions before confirming, so it carries the
# coach's distance charge.
module LessonLinks
  class ChoosePlaceTest < ActiveSupport::TestCase
    TIERS = [ { "km" => 5, "cents" => 3000 }, { "km" => 10, "cents" => 4000 } ].freeze
    KALLANG = "ChIJkallang01".freeze
    FARRER = "ChIJfarrer02".freeze

    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)
    def home = @home ||= Place.create!(google_place_id: "ChIJhome00", address: "1 Home Rd, Singapore")
    def tom = @tom ||= User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [])

    # Daniel charges S$30 from 5 km and S$40 from 10 km, measured from his home.
    setup do
      CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
      CoachStudent.create!(coach_profile: coach, payer: users(:lisa), learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
      coach.update!(surcharge_tiers: TIERS, trips_start_from: "1 Home Rd", trips_start_place: home)
    end

    def link_params(**overrides)
      ActionController::Parameters.new({
        student: { learner_id: learners(:chloe).id, payer_id: users(:lisa).id },
        starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: false,
        place_chosen_by: "student", location_name: "", court_booker: "student"
      }.merge(overrides))
    end

    def make_link(**overrides) = Create.new(coach, link_params(**overrides), now: now).call

    def ticket(id = KALLANG, name = "Kallang Tennis Centre")
      Places::Ticket.for(Places::Suggestion.new(google_place_id: id, name: name, address: nil))
    end

    def choose(link, user, ticket: self.ticket, at: now) = ChoosePlace.new(link, user, now: at, ticket: ticket).call
    def confirm(link, user, **inputs) = Confirm.new(link, user, now: now, **inputs).call
    def page(link, user) = Page.new(link.reload, user, now: now)

    def refusal_code
      yield
      nil
    rescue Requests::Refused => e
      e.code
    end

    # Place search and distances both work, with the fakes standing in for Google.
    def with_google
      with_places { |places| with_trips { |trips| yield places, trips } }
    end

    test "a ticket carries the place's id and name, and one that was changed or has run out carries nothing" do
      made = ticket
      assert_equal [ KALLANG, "Kallang Tennis Centre" ], Places::Ticket.read(made).then { [ _1.google_place_id, _1.name ] }
      assert_nil Places::Ticket.read("#{made}x")
      assert_nil Places::Ticket.read(nil)
      travel_to(Time.current + 61.minutes) { assert_nil Places::Ticket.read(made) }
    end

    test "Lisa picks the place: the lesson gets it with Daniel's distance charge, and the page shows the price" do
      link = make_link
      with_google do |_places, trips|
        assert page(link, users(:lisa)).place_search?
        assert_equal "Daniel adds a distance charge for a place 5 km or more away. You'll see the price before you confirm.",
                     page(link, users(:lisa)).place_hint
        assert_equal "S$80", page(link, users(:lisa)).price_line

        assert_equal 3000, choose(link, users(:lisa)).cents
        lesson = link.lesson.reload
        assert_equal [ "Kallang Tennis Centre", KALLANG, 3000, 5 ],
                     [ lesson.location_name, lesson.place.google_place_id, lesson.surcharge_cents, lesson.surcharge_km ]
        assert_equal [ [ "ChIJhome00", KALLANG ] ], trips.asked
        shown = page(link, users(:lisa))
        assert_equal [ "S$110", "Kallang Tennis Centre" ], [ shown.price_line, shown.place_line ]
        assert_equal "The price is S$80 for the lesson and a S$30 distance charge, because the place is 5 km or more from " \
                     "where Daniel's trips start. It isn't charged if the lesson is cancelled.", shown.surcharge_line
        assert_equal lesson.place, shown.picked_place
        assert_equal "waiting_for_student", lesson.status, "picking confirms nothing"

        assert_equal :confirmed, confirm(link, users(:lisa), location_detail: " Court 3 ").status
        assert_equal [ "confirmed", "Kallang Tennis Centre", "Court 3", 3000 ],
                     link.lesson.reload.then { [ _1.status, _1.location_name, _1.location_detail, _1.surcharge_cents ] }
      end
    end

    test "picking again replaces the place and its charge" do
      link = make_link
      with_google do |_places, trips|
        trips.distances[[ "ChIJhome00", FARRER ]] = 1_200
        choose(link, users(:lisa))
        assert_equal 0, choose(link, users(:lisa), ticket: ticket(FARRER, "Farrer Park Tennis Centre")).cents
        lesson = link.lesson.reload
        assert_equal [ "Farrer Park Tennis Centre", FARRER, 0, nil ],
                     [ lesson.location_name, lesson.place.google_place_id, lesson.surcharge_cents, lesson.surcharge_km ]
        assert_nil page(link, users(:lisa)).surcharge_line
      end
    end

    test "a weekly link: the series and every waiting lesson get the place and the charge" do
      link = make_link(starts_at: "2026-12-17T09:00:00+08:00", repeats: true)
      with_google do
        choose(link, users(:lisa))
        series = link.recurring_series.reload
        assert_equal [ "Kallang Tennis Centre", 3000, 5 ], [ series.location_name, series.surcharge_cents, series.surcharge_km ]
        assert_equal [ [ "Kallang Tennis Centre", series.place_id, 3000 ] ],
                     series.lessons.map { [ _1.location_name, _1.place_id, _1.surcharge_cents ] }.uniq
        assert_equal "S$110 a lesson", page(link, users(:lisa)).price_line
      end
    end

    test "the charge uses the distances the link was made with, not Daniel's later ones" do
      link = make_link
      coach.update!(surcharge_tiers: [ { "km" => 1, "cents" => 9900 } ])
      with_google { assert_equal 3000, choose(link, users(:lisa)).cents }
    end

    test "while place search works a typed place isn't enough to confirm; while it doesn't, it is, with no charge" do
      link = make_link
      with_google do |places|
        assert_equal "place_pick", refusal_code { confirm(link, users(:lisa), location_name: "Bishan ActiveSG courts") }
        places.down = true
        assert page(link, users(:lisa)).types_place?
        assert_equal :confirmed, confirm(link, users(:lisa), location_name: "Bishan ActiveSG courts").status
      end
      assert_equal [ "Bishan ActiveSG courts", nil, 0 ], link.lesson.reload.then { [ _1.location_name, _1.place_id, _1.surcharge_cents ] }
    end

    test "a place whose distance can't be measured isn't taken" do
      link = make_link
      with_google do |_places, trips|
        trips.down = true
        assert_equal "link_distance_unmeasured", refusal_code { choose(link, users(:lisa)) }
      end
      assert_nil link.lesson.reload.place_id
    end

    test "Google not answering, a place it doesn't know and a wrong ticket are refused" do
      link = make_link
      with_google do |places|
        assert_equal "place_pick", refusal_code { choose(link, users(:lisa), ticket: "made-up") }
        assert_equal "place_not_found", refusal_code { choose(link, users(:lisa), ticket: ticket("ChIJnowhere", "Nowhere")) }
        places.down = true
        assert_equal "places_unavailable", refusal_code { choose(link, users(:lisa)) }
      end
      assert_nil link.lesson.reload.place_id
    end

    test "only the account the link is for picks, only while it is open, and only when the place was left to them" do
      link = make_link
      fixed = make_link(starts_at: "2026-12-16T10:00:00+08:00", place_chosen_by: "coach", location_name: "Condo court, East Coast")
      with_google do
        assert_equal "link_other_account", refusal_code { choose(link, tom) }
        assert_equal "link_place_fixed", refusal_code { choose(fixed, users(:lisa)) }
        assert_equal "link_closed", refusal_code { choose(link, users(:lisa), at: t("2026-12-16 09:30")) }
      end
      assert_nil link.lesson.reload.place_id
    end

    test "the court or meeting point line is at most 60 characters" do
      link = make_link
      with_google do
        choose(link, users(:lisa))
        assert_equal "text_too_long", refusal_code { confirm(link, users(:lisa), location_detail: "x" * 61) }
      end
    end

    test "New lesson tells the coach the charge comes with the student's pick" do
      assert_equal "Your distance charge is added if the place the student picks is far enough.",
                   Check.for_params(coach, link_params, now: now)[:price_line]
    end
  end
end
