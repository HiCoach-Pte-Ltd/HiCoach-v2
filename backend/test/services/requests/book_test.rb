require "test_helper"

module Requests
  # A student asks for lessons from the coach's booking page (spec, "Booking a lesson" and "Booking
  # from the coach's booking page", 9 Dec 2026). Sat 12 Dec 2026 8:45 am: Daniel teaches tennis at
  # S$80 an hour; his Sun 13 Dec 7:00 am and 9:00 am, Wed 16 Dec 7:00 am and 8:00 am and Sun 3 Jan
  # 9:00 am are free, Priya has Sun 13 Dec 8:00 am, and 24 to 27 Dec is his holiday.
  class BookTest < ActiveSupport::TestCase
    setup { CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000) }

    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)

    def book(*times, by: :marcus, at: now, **options)
      Book.new(users(by), coach, times: times, now: at, **options).call
    end

    def refusal(*times, **options) = assert_raises(Refused) { book(*times, **options) }

    test "one time: a 1-hour lesson waiting for the coach, at the coach's rate and settings" do
      coach.update!(cancellation_window_hours: 12)
      result = book(t("2026-12-13 09:00"), location_name: "  Condo  court ", court_booker: "student", note: " First lesson ")
      assert_empty result.series
      lesson = result.lessons.sole
      assert_equal [ "waiting_for_coach", "student_booking", 8000, 12 ],
                   [ lesson.status, lesson.created_via, lesson.rate_cents, lesson.cancellation_window_hours ]
      assert_equal [ t("2026-12-13 09:00"), t("2026-12-13 10:00") ], [ lesson.starts_at, lesson.ends_at ]
      assert_equal [ learners(:marcus), users(:marcus), sports(:tennis) ], [ lesson.learner, lesson.payer, lesson.sport ]
      assert_equal [ "Condo court", "student", "First lesson" ], [ lesson.location_name, lesson.court_booker, lesson.student_note_for_coach ]
      assert_equal now, lesson.created_at
      assert_includes Coach::Requests.waiting_bookings(coach), lesson

      n = Notification.find_by!(kind: "booking_requested")
      assert_equal [ users(:daniel), lesson ], [ n.user, n.lesson ]
      assert_equal({ "starts_at" => "2026-12-13T09:00:00+08:00", "ends_at" => "2026-12-13T10:00:00+08:00", "learner_name" => "Marcus Tan" }, n.data)
    end

    test "the coach accepts it like any booking" do
      lesson = book(t("2026-12-13 09:00")).lessons.sole
      AcceptBooking.new(coach, lesson, now: now + 1.hour).call
      assert_equal "confirmed", lesson.reload.status
    end

    test "times next to each other make one longer lesson; others are lessons of their own" do
      result = book(t("2026-12-16 08:00"), t("2026-12-13 09:00"), t("2026-12-16 07:00"))
      assert_equal [ [ t("2026-12-13 09:00"), t("2026-12-13 10:00") ], [ t("2026-12-16 07:00"), t("2026-12-16 09:00") ] ],
                   result.lessons.map { [ _1.starts_at, _1.ends_at ] }
      assert_equal 2, Notification.where(kind: "booking_requested").count
      assert_equal 16_000, result.lessons.last.price_cents
    end

    test "repeat every week: a weekly request with no lesson yet, which the coach accepts once" do
      result = book(t("2026-12-16 07:00"), t("2026-12-16 08:00"), repeat: "1", note: "Every week please")
      assert_empty result.lessons
      series = result.series.sole
      assert_equal [ "waiting_for_coach", 3, 420, 120, Date.new(2026, 12, 16), 8000 ],
                   [ series.status, series.weekday, series.start_minute, series.duration_minutes, series.starts_on, series.rate_cents ]
      assert_equal [ learners(:marcus), users(:marcus), "Every week please" ], [ series.learner, series.payer, series.student_note_for_coach ]
      assert_empty series.lessons
      assert_includes Coach::Requests.waiting_series(coach), series
      n = Notification.find_by!(kind: "series_requested")
      assert_equal [ users(:daniel), series ], [ n.user, n.recurring_series ]
      assert_equal "2026-12-16T07:00:00+08:00", n.data["starts_at"]

      accepted = AcceptSeries.new(coach, series, now: now + 1.hour).call
      assert_equal "active", series.reload.status
      assert_equal [ t("2026-12-16 07:00"), t("2026-12-16 09:00") ], [ accepted.lessons.first.starts_at, accepted.lessons.first.ends_at ]
    end

    test "repeat with times on two days makes two weekly requests" do
      result = book(t("2026-12-13 09:00"), t("2026-12-16 07:00"), repeat: true)
      assert_equal [ [ 7, 540 ], [ 3, 420 ] ], result.series.map { [ _1.weekday, _1.start_minute ] }
      assert_equal 2, Notification.where(kind: "series_requested").count
    end

    test "a time that is taken, in a holiday, off the hour or outside the weekly hours isn't offered" do
      [ t("2026-12-13 08:00"), t("2026-12-24 17:00"), t("2026-12-13 09:30"), t("2026-12-18 09:00"), t("2026-12-12 08:00") ].each do |time|
        assert_equal "slot_not_offered", refusal(time).code, time.to_s
      end
      # One taken hour refuses the whole request.
      assert_equal "slot_not_offered", refusal(t("2026-12-13 09:00"), t("2026-12-13 08:00")).code
      assert_empty Lesson.where(payer: users(:marcus), status: "waiting_for_coach")
    end

    # Sun 13 Dec: Priya has 8:00 to 9:00 am and Alex 10:00 to 11:00 am.
    test "the coach's travel time shortens the hours next to a lesson, priced for their minutes" do
      coach.update!(travel_minutes: 15)
      lesson = book([ t("2026-12-13 07:00"), t("2026-12-13 07:45") ]).lessons.sole
      assert_equal [ t("2026-12-13 07:00"), t("2026-12-13 07:45"), 45, 6000 ],
                   [ lesson.starts_at, lesson.ends_at, lesson.duration_minutes, lesson.price_cents ]
      assert_equal 30, book([ t("2026-12-13 09:15"), t("2026-12-13 09:45") ]).lessons.sole.duration_minutes
    end

    test "a shortened time is refused when the page that offered it is out of date" do
      coach.update!(travel_minutes: 15)
      [ t("2026-12-13 07:00"), [ t("2026-12-13 09:15"), t("2026-12-13 10:00") ], [ t("2026-12-13 07:00"), t("2026-12-13 07:30") ] ].each do |time|
        assert_equal "slot_not_offered", refusal(time).code, time.to_s
      end
      coach.update!(travel_minutes: 30)
      assert_equal "slot_not_offered", refusal([ t("2026-12-13 09:30"), t("2026-12-13 09:30") ]).code
    end

    # Sat 19 Dec: Chloe has 11:00 am, Marcus 7:00 am.
    test "a shortened time joins the hour it touches, and can repeat every week" do
      coach.update!(travel_minutes: 15)
      create_confirmed(learner: :marcus, starts_at: t("2026-12-19 07:00"), ends_at: t("2026-12-19 08:00"))
      times = [ t("2026-12-19 09:00"), [ t("2026-12-19 08:15"), t("2026-12-19 09:00") ] ]
      lesson = book(*times).lessons.sole
      assert_equal [ t("2026-12-19 08:15"), t("2026-12-19 10:00") ], [ lesson.starts_at, lesson.ends_at ]

      series = book(*times, by: :alex, repeat: "1").series.sole
      assert_equal [ 495, 105 ], [ series.start_minute, series.duration_minutes ]
    end

    test "the coach's minimum notice" do
      coach.update!(minimum_notice_hours: 24)
      assert_equal "slot_not_offered", refusal(t("2026-12-13 07:00")).code
      assert_equal 1, book(t("2026-12-13 09:00")).lessons.size
    end

    test "4 weeks ahead and no further" do
      assert_equal Date.new(2027, 1, 9), Book.last_date(now)
      assert_equal 1, book(t("2027-01-03 09:00")).lessons.size
      assert_equal "slot_not_offered", refusal(t("2027-01-10 09:00")).code
    end

    test "no more than 3 hours in a row, and no more than 12 times" do
      error = refusal(*[ 17, 18, 19, 20 ].map { t("2026-12-17 #{_1}:00") })
      assert_equal [ "book_too_long", "A lesson can be up to 3 hours. Pick no more than 3 times in a row." ], [ error.code, error.message ]
      assert_equal "book_times", refusal.code
      assert_equal "book_times", refusal(t("2026-12-13 09:00"), nil).code
      assert_equal "book_times", refusal(*Array.new(13) { t("2026-12-14 07:00") + _1.days }).code
    end

    test "a time already asked for can't be asked for again, one-off or weekly" do
      book(t("2026-12-13 09:00"))
      error = refusal(t("2026-12-13 09:00"))
      assert_equal "book_asked_already", error.code
      assert_equal "You've already asked for that time. It is under \"Waiting for your coach\" on Your lessons.", error.message

      book(t("2026-12-16 07:00"), repeat: true)
      assert_equal "book_asked_already", refusal(t("2026-12-16 07:00"), repeat: true).code
      # Someone else can still ask for it: a request doesn't hold its time.
      assert_equal 1, book(t("2026-12-13 09:00"), by: :alex).lessons.size
    end

    test "a parent books for a child they pay for, or for themself" do
      for_chloe = book(t("2026-12-13 09:00"), by: :lisa, learner_id: learners(:chloe).id).lessons.sole
      assert_equal [ learners(:chloe), users(:lisa) ], [ for_chloe.learner, for_chloe.payer ]
      assert_equal [ learners(:chloe) ], Book.children_of(users(:lisa))

      own = book(t("2026-12-16 07:00"), by: :lisa).lessons.sole
      assert_equal [ users(:lisa), "Lisa Moh" ], [ own.learner.user, own.learner.name ]

      assert_equal "book_who", refusal(t("2026-12-13 07:00"), learner_id: learners(:chloe).id).code
      assert_equal "book_who", refusal(t("2026-12-13 07:00"), by: :lisa, learner_id: learners(:marcus).id).code
    end

    test "a parent books for a new child, named with a birth year" do
      lesson = book(t("2026-12-13 09:00"), by: :lisa, learner_id: "new", child_name: " Ethan ", child_birth_year: "2019").lessons.sole
      ethan = lesson.learner
      assert_equal [ "Ethan", 2019, nil, users(:lisa) ], [ ethan.name, ethan.birth_year, ethan.user, lesson.payer ]
      assert GuardianLink.exists?(parent: users(:lisa), learner: ethan)
      assert_equal "Ethan", Notification.find_by!(kind: "booking_requested").data["learner_name"]

      assert_no_difference([ "Learner.count", "Lesson.count" ]) do
        assert_equal "child_birth_year", refusal(t("2026-12-16 07:00"), by: :lisa, learner_id: "new", child_name: "Mia").code
        assert_equal "child_name", refusal(t("2026-12-16 07:00"), by: :lisa, learner_id: "new", child_birth_year: "2019").code
      end
      # A name she already has is that child, with no birth year asked again.
      again = book(t("2026-12-16 07:00"), by: :lisa, learner_id: "new", child_name: "chloe").lessons.sole
      assert_equal learners(:chloe), again.learner
    end

    test "the sport: the coach's only one, or the one picked when there are several" do
      padel = Sport.create!(name: "Padel")
      CoachSport.create!(coach_profile: coach, sport: padel, hourly_rate_cents: 9000)
      CoachSport.create!(coach_profile: coach, sport: Sport.create!(name: "Squash"))
      assert_equal "book_sport", refusal(t("2026-12-13 09:00")).code
      assert_equal "book_sport", refusal(t("2026-12-13 09:00"), sport_id: Sport.find_by!(name: "Squash").id).code
      lesson = book(t("2026-12-13 09:00"), sport_id: padel.id).lessons.sole
      assert_equal [ padel, 9000 ], [ lesson.sport, lesson.rate_cents ]
    end

    test "the coach can't book their own page, and a coach with no rate or no hours takes no bookings" do
      assert_equal "book_own_page", refusal(t("2026-12-13 09:00"), by: :daniel).code

      coach.coach_sports.update_all(hourly_rate_cents: nil)
      error = refusal(t("2026-12-13 09:00"))
      assert_equal [ "book_closed", "This coach isn't taking bookings here yet." ], [ error.code, error.message ]
      assert_not Book.open?(coach)

      coach.coach_sports.update_all(hourly_rate_cents: 8000)
      coach.weekly_availabilities.delete_all
      assert_equal "book_closed", refusal(t("2026-12-13 09:00")).code
    end

    test "what is typed is checked" do
      assert_equal "book_court", refusal(t("2026-12-13 09:00"), court_booker: "nobody").code
      assert_equal "text_too_long", refusal(t("2026-12-13 09:00"), note: "a" * 301).code
      assert_equal "text_too_long", refusal(t("2026-12-13 09:00"), location_name: "a" * 121).code
    end

    test "a login HiCoach stopped from booking can't book; once lifted it can" do
      stop = BookingStop.create!(user: users(:marcus), stopped_by: users(:lisa), reason: "Card disputes", stopped_at: now - 1.day)
      error = refusal(t("2026-12-13 09:00"))
      assert_equal [ "account_stopped", "Your account can't book right now. Message HiCoach on WhatsApp." ], [ error.code, error.message ]

      stop.update!(lifted_at: now, lifted_by: users(:lisa))
      assert_equal 1, book(t("2026-12-13 09:00")).lessons.size
    end

    test "while payments are on, a card is needed and nothing may be owing" do
      with_payments do
        error = refusal(t("2026-12-13 09:00"))
        assert_equal [ "card_needed", "Add a card before you book." ], [ error.code, error.message ]

        give_card(users(:marcus))
        assert_equal 1, book(t("2026-12-13 09:00")).lessons.size

        UnpaidCharge.create!(lesson: lessons(:marcus_today), payer: users(:marcus), amount_cents: 8000, reason: "issuer_declined")
        error = refusal(t("2026-12-16 07:00"))
        assert_equal [ "payment_owed", "A lesson you've had isn't paid for yet. Pay for it on Your card, then book." ], [ error.code, error.message ]
      end
    end

    test "while payments are on, a lesson within 6 days has its price held when it is asked for" do
      give_card(users(:marcus))
      with_payments do |fake|
        result = book(t("2026-12-13 09:00"), t("2026-12-16 07:00"), t("2026-12-16 08:00"), t("2027-01-03 09:00"))
        near, longer, far = result.lessons
        assert_nil result.approve
        assert_equal [ [ "held", 8000 ], [ "held", 16_000 ] ],
                     [ near, longer ].map { [ _1.card_payments.sole.status, _1.card_payments.sole.amount_cents ] }
        assert_empty far.card_payments
        assert_equal [ 8000, 16_000 ], fake.held.map(&:last).sort
        assert_equal %w[waiting_for_coach] * 3, result.lessons.map(&:status)
        assert_equal 3, Notification.where(kind: "booking_requested").count
      end
    end

    test "a declined card books nothing: every lesson of the request goes, and a hold already placed is let go" do
      give_card(users(:marcus))
      before = Lesson.count
      with_payments do |fake|
        # The first hold goes through; the bank declines the second.
        holds = 0
        fake.define_singleton_method(:confirm_hold) do |intent_id, **options|
          self.decline_with = "card_declined" if (holds += 1) == 2
          super(intent_id, **options)
        end
        error = refusal(t("2026-12-13 09:00"), t("2026-12-16 07:00"))
        assert_equal [ "card_declined", "Your card was declined, so nothing is booked. Change your card, then book again." ],
                     [ error.code, error.message ]
        assert_equal 1, fake.released.size
        assert_empty fake.held
      end
      assert_equal before, Lesson.count
      assert_equal 0, CardPayment.count
      assert_equal 0, Notification.where(kind: "booking_requested").count
    end

    test "a bank that wants to approve the hold leaves the request with the coach and names the lesson to approve" do
      give_card(users(:marcus))
      with_payments do |fake|
        fake.needs_action = true
        result = book(t("2026-12-13 09:00"), t("2027-01-03 09:00"))
        near = result.lessons.first
        assert_equal near, result.approve
        assert_equal [ "waiting_for_coach", "needs_action" ], [ near.status, near.card_payments.sole.status ]
        assert_equal :booking, Payments::Approval.new(near, users(:marcus), now: now).reason
        assert_nil Payments::Approval.new(result.lessons.last, users(:marcus), now: now).reason
        assert_equal 2, Notification.where(kind: "booking_requested").count
      end
    end

    test "when the card can't be checked nothing is booked" do
      give_card(users(:marcus))
      before = Lesson.count
      with_payments do |fake|
        fake.down = true
        assert_equal "card_hold_unavailable", refusal(t("2026-12-13 09:00")).code
      end
      assert_equal before, Lesson.count
      assert_equal 0, CardPayment.count
    end

    test "a weekly request holds nothing when it is asked for" do
      give_card(users(:marcus))
      with_payments do
        result = book(t("2026-12-13 09:00"), repeat: true)
        assert_nil result.approve
        assert_equal 1, result.series.size
      end
      assert_equal 0, CardPayment.count
    end

    # The place (spec, "A place the student gives on the coach's booking page", 9 Dec 2026). Daniel
    # charges S$30 for a place 5 km or more from his home and S$40 from 10 km; the stand-in for
    # Google measures every trip as 7.2 km.
    TIERS = [ { "km" => 5, "cents" => 3000 }, { "km" => 10, "cents" => 4000 } ].freeze
    KALLANG = "ChIJkallang01".freeze

    def charge_for_far_places
      home = Place.create!(google_place_id: "ChIJhome00", address: "1 Home Rd, Singapore")
      coach.update!(surcharge_tiers: TIERS, trips_start_from: "1 Home Rd", trips_start_place: home)
    end

    def ticket = Places::Ticket.for(Places::Suggestion.new(google_place_id: KALLANG, name: "Kallang Tennis Centre", address: nil))

    def with_google
      with_places { |places| with_trips { |trips| yield places, trips } }
    end

    test "a place picked from the suggestions is kept with the coach's distance charge, on every lesson asked for" do
      charge_for_far_places
      with_google do
        lessons = book(t("2026-12-13 09:00"), t("2026-12-16 07:00"), place_ticket: ticket, place_charge_cents: "3000",
                                                                  location_name: "what was typed", location_detail: " Court 3 ").lessons
        assert_equal [ [ "Kallang Tennis Centre", KALLANG, "Court 3", 3000, 5 ] ] * 2,
                     lessons.map { [ _1.location_name, _1.place.google_place_id, _1.location_detail, _1.surcharge_cents, _1.surcharge_km ] }
        assert_equal TIERS, lessons.first.surcharge_tiers
      end
    end

    test "a weekly request keeps the place and the charge, and so do its lessons once the coach accepts" do
      charge_for_far_places
      with_google do
        series = book(t("2026-12-16 07:00"), repeat: true, place_ticket: ticket, place_charge_cents: 3000).series.sole
        assert_equal [ "Kallang Tennis Centre", KALLANG, 3000, 5 ],
                     [ series.location_name, series.place.google_place_id, series.surcharge_cents, series.surcharge_km ]
        AcceptSeries.new(coach, series, now: now + 1.hour).call
        assert_equal [ 3000 ], series.lessons.reload.map(&:surcharge_cents).uniq
      end
    end

    test "a charge that has gone up since the page showed it is refused; a lower one is simply taken" do
      charge_for_far_places
      with_google do
        refused = assert_no_difference(-> { Lesson.count }) { refusal(t("2026-12-13 09:00"), place_ticket: ticket, place_charge_cents: "0") }
        assert_equal [ "book_charge_changed", "Daniel's distance charge for this place is now S$30 a lesson. Pick the place again to see it, then ask." ],
                     [ refused.code, refused.message ]
        assert_equal 3000, book(t("2026-12-13 09:00"), place_ticket: ticket, place_charge_cents: "4000").lessons.sole.surcharge_cents
      end
    end

    test "while place search works a typed place is refused; while it doesn't it is taken with no charge; no place is agreed later" do
      charge_for_far_places
      with_google do |places|
        assert_equal "place_pick", refusal(t("2026-12-13 09:00"), location_name: "Condo court").code
        assert_equal [ nil, nil, 0 ],
                     book(t("2026-12-13 09:00"), location_detail: "Court 3").lessons.sole.then { [ _1.location_name, _1.location_detail, _1.surcharge_cents ] }
        places.down = true
        assert_equal [ "Condo court", nil, 0 ],
                     book(t("2026-12-16 07:00"), location_name: "Condo court").lessons.sole.then { [ _1.location_name, _1.place_id, _1.surcharge_cents ] }
      end
    end

    test "a wrong ticket, a detail line that is too long and a distance that can't be measured book nothing" do
      charge_for_far_places
      lessons = Lesson.count
      with_google do |_places, trips|
        assert_equal "place_pick", refusal(t("2026-12-13 09:00"), place_ticket: "made-up").code
        assert_equal "text_too_long", refusal(t("2026-12-13 09:00"), place_ticket: ticket, place_charge_cents: 3000, location_detail: "x" * 61).code
        trips.down = true
        assert_equal "link_distance_unmeasured", refusal(t("2026-12-13 09:00"), place_ticket: ticket, place_charge_cents: 3000).code
      end
      assert_equal lessons, Lesson.count
    end

    test "what the page says about the charge for a picked place" do
      assert_equal "Daniel adds a S$30 distance charge to each lesson here, because the place is 5 km or more from where " \
                   "Daniel's trips start. It isn't charged if the lesson is cancelled.",
                   Copy.surcharge_booking_line(coach, Surcharges::Quote.new(cents: 3000, km: 5, why: :charged))
      assert_equal "No distance charge for this place.", Copy.surcharge_booking_line(coach, Surcharges.none(:near))
      assert_nil Copy.surcharge_booking_line(coach, Surcharges.none(:no_tiers))
    end
  end
end
