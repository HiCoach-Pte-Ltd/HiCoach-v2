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
      result = book(t("2026-12-13 09:00"), location_name: "  Condo  court ", court_booker: "student", title: "  Match   play ", note: " First lesson ")
      assert_empty result.series
      lesson = result.lessons.sole
      assert_equal [ "waiting_for_coach", "student_booking", 8000, 12 ],
                   [ lesson.status, lesson.created_via, lesson.rate_cents, lesson.cancellation_window_hours ]
      assert_equal [ t("2026-12-13 09:00"), t("2026-12-13 10:00") ], [ lesson.starts_at, lesson.ends_at ]
      assert_equal [ learners(:marcus), users(:marcus), sports(:tennis) ], [ lesson.learner, lesson.payer, lesson.sport ]
      assert_equal [ "Condo court", "student", "Match play", "First lesson" ],
                   [ lesson.location_name, lesson.court_booker, lesson.title, lesson.student_note_for_coach ]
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

    # Joshua, 11 Dec 2026: this replaced "two slots next to each other make one 2-hour lesson".
    test "each start picked is its own lesson of the length, even when one starts as another ends" do
      result = book(t("2026-12-16 08:00"), t("2026-12-13 09:00"), t("2026-12-16 07:00"))
      assert_equal [ [ t("2026-12-13 09:00"), t("2026-12-13 10:00") ], [ t("2026-12-16 07:00"), t("2026-12-16 08:00") ],
                     [ t("2026-12-16 08:00"), t("2026-12-16 09:00") ] ],
                   result.lessons.map { [ _1.starts_at, _1.ends_at ] }
      assert_equal 3, Notification.where(kind: "booking_requested").count
      assert_equal [ 8000 ] * 3, result.lessons.map(&:price_cents)
    end

    # Wed 16 Dec: Daniel's hours are 7:00 to 10:00 am, all free.
    test "the length picked: 30 min, 1 h, 1 h 30 min or 2 h, each priced at the hourly rate for its minutes" do
      { "30" => 4000, 60 => 8000, "90" => 12_000, 120 => 16_000 }.each do |length, cents|
        lesson = book(t("2026-12-16 07:30"), by: :marcus, length: length).lessons.sole
        assert_equal [ t("2026-12-16 07:30"), length.to_i, cents ], [ lesson.starts_at, lesson.duration_minutes, lesson.price_cents ]
        lesson.destroy!
      end
      assert_equal 60, book(t("2026-12-13 09:00"), length: "").lessons.sole.duration_minutes, "the page opens on 1 h"
      [ 45, "180", "an hour" ].each do |length|
        error = refusal(t("2026-12-16 07:00"), length: length)
        assert_equal [ "book_length", "Pick how long the lesson is: 30 min, 1 h, 1 h 30 min or 2 h." ], [ error.code, error.message ]
      end
    end

    test "the price is what Book.price_cents says the page shows: S$120 for 1 h 30 min at S$80 an hour" do
      coach_sport = Book.coach_sports(coach).sole
      assert_equal [ 4000, 8000, 12_000, 16_000 ], Book::LENGTHS.map { Book.price_cents(coach_sport, _1) }
    end

    test "a start is offered only when the whole lesson fits, on the hour or the half hour" do
      # Wed 16 Dec, 7:00 to 10:00 am: 2 h fits from 8:00, not from 8:30.
      assert_equal 120, book(t("2026-12-16 08:00"), length: 120).lessons.sole.duration_minutes
      assert_equal "slot_not_offered", refusal(t("2026-12-16 08:30"), length: 120, by: :alex).code
      # Sun 13 Dec: Alex has 10:00 am, so 1 h 30 min can't start at 9:00 though 1 h can.
      assert_equal "slot_not_offered", refusal(t("2026-12-13 09:00"), length: 90).code
      assert_equal "slot_not_offered", refusal(t("2026-12-16 07:15"), length: 30).code, "not on the half hour"
    end

    test "picked starts never overlap, and one request asks for up to 12 lessons" do
      error = refusal(t("2026-12-16 07:00"), t("2026-12-16 07:30"), length: 60)
      assert_equal [ "book_overlap", "Two of the times you picked overlap. Pick times that don't." ], [ error.code, error.message ]
      assert_empty Lesson.where(payer: users(:marcus), status: "waiting_for_coach")
      assert_equal 2, book(t("2026-12-16 07:00"), t("2026-12-16 07:00"), t("2026-12-16 08:00")).lessons.size, "the same start twice is one lesson"

      mondays_and_wednesdays = [ 14, 16, 21, 23, 28, 30 ].flat_map { [ t("2026-12-#{_1} 17:00"), t("2026-12-#{_1} 18:00") ] }
      assert_equal "book_times", refusal(*mondays_and_wednesdays, t("2026-12-17 17:00"), by: :alex).code
      assert_equal 12, book(*mondays_and_wednesdays, by: :alex).lessons.size
    end

    test "repeat every week: a weekly request with no lesson yet, which the coach accepts once" do
      result = book(t("2026-12-16 07:00"), length: 120, repeat: "1", title: "Match play", note: "Every week please")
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
      assert_equal [ "Match play" ], accepted.lessons.map(&:title).uniq
    end

    test "repeat with times on two days makes two weekly requests" do
      result = book(t("2026-12-13 09:00"), t("2026-12-16 07:00"), repeat: true)
      assert_equal [ [ 7, 540 ], [ 3, 420 ] ], result.series.map { [ _1.weekday, _1.start_minute ] }
      assert_equal 2, Notification.where(kind: "series_requested").count
    end

    test "two dates at one time of the week make one weekly request from the first, with one lesson on each date" do
      wednesdays = [ t("2026-12-23 07:00"), t("2026-12-16 07:00") ]
      ask = -> { book(*wednesdays, t("2026-12-13 09:00"), repeat: true, again: true).series }
      series = ask.call
      assert_equal [ [ 7, Date.new(2026, 12, 13) ], [ 3, Date.new(2026, 12, 16) ] ], series.map { [ _1.weekday, _1.starts_on ] }
      assert_equal 2, Notification.where(kind: "series_requested").count, "the coach is asked once for each"
      assert_equal series, ask.call, "a second press makes nothing new"
      assert_equal "book_asked_already", refusal(wednesdays.first).code, "the later date is asked for too"

      AcceptSeries.new(coach, series.last, now: now + 1.hour).call
      assert_equal wednesdays.sort, Lesson.where(payer: users(:marcus), starts_at: wednesdays, status: "confirmed").order(:starts_at).map(&:starts_at)

      assert_equal 2, book(t("2026-12-14 17:00"), t("2026-12-21 17:00"), by: :alex).lessons.size, "not weekly: a lesson each"
    end

    test "the week another weekly lesson left free can be booked once, not every week" do
      series = book(t("2026-12-16 07:00"), repeat: true).series.sole
      AcceptSeries.new(coach, series, now: now + 1.hour).call
      series.lessons.find_by!(starts_at: t("2026-12-16 07:00")).update_columns(status: "cancelled")
      later = now + 2.hours

      assert_no_difference -> { RecurringSeries.count + Notification.where(kind: "series_requested").count } do
        assert_equal "book_weekly_taken", refusal(t("2026-12-16 07:00"), repeat: true, at: later).code, "their own weekly lesson"
        assert_equal "book_weekly_taken", refusal(t("2026-12-16 07:30"), repeat: true, at: later, by: :alex).code, "somebody else's, sharing half an hour"
        assert_equal "book_weekly_taken", refusal(t("2026-12-13 09:00"), t("2026-12-16 07:00"), repeat: true, at: later, by: :alex).code, "one of two times"
      end
      assert_equal 1, book(t("2026-12-16 08:00"), repeat: true, at: later, by: :alex).series.size, "beside it"

      once = book(t("2026-12-16 07:00"), at: later).lessons.sole
      AcceptBooking.new(coach, once, now: later).call
      assert_equal "confirmed", once.reload.status
    end

    test "a time that is taken, in a holiday, off the half hour or outside the weekly hours isn't offered" do
      [ t("2026-12-13 08:00"), t("2026-12-24 17:00"), t("2026-12-13 09:15"), t("2026-12-18 09:00"), t("2026-12-12 08:00") ].each do |time|
        assert_equal "slot_not_offered", refusal(time).code, time.to_s
      end
      # One taken start refuses the whole request.
      assert_equal "slot_not_offered", refusal(t("2026-12-13 09:00"), t("2026-12-13 08:00")).code
      assert_empty Lesson.where(payer: users(:marcus), status: "waiting_for_coach")
    end

    # Sat 19 Dec, hours 7:00 am to 12:00 pm: Marcus has 7:00 to 8:00 am, Chloe 11:00 am; 15 minutes of travel.
    # Joshua, 11 Dec 2026: "Yes, keep the length" (this replaced "8:15 am, 45 min" and its pro rata price).
    test "beside a lesson the first start after the travel gap is offered, and the lesson keeps its length and full price" do
      coach.update!(travel_minutes: 15)
      create_confirmed(learner: :marcus, starts_at: t("2026-12-19 07:00"), ends_at: t("2026-12-19 08:00"))
      lesson = book(t("2026-12-19 08:15"), by: :alex).lessons.sole
      assert_equal [ t("2026-12-19 08:15"), t("2026-12-19 09:15"), 8000 ], [ lesson.starts_at, lesson.ends_at, lesson.price_cents ]

      series = book(t("2026-12-19 08:15"), by: :priya, length: 90, repeat: "1").series.sole
      assert_equal [ 495, 90 ], [ series.start_minute, series.duration_minutes ]
    end

    test "a start too close to a lesson for the travel time isn't offered" do
      coach.update!(travel_minutes: 15)
      # Sun 13 Dec: Priya 8:00 to 9:00 am and Alex 10:00 to 11:00 am.
      [ t("2026-12-13 07:00"), t("2026-12-13 09:00") ].each { assert_equal "slot_not_offered", refusal(_1).code, _1.to_s }
      assert_equal "slot_not_offered", refusal(t("2026-12-13 09:15"), length: 60).code
      assert_equal 30, book(t("2026-12-13 09:15"), length: 30).lessons.sole.duration_minutes, "9:15 to 9:45, then 15 minutes to 10:00"
    end

    test "credit pays a lesson of any length by its minutes, and the card the rest" do
      give_credit(users(:marcus), 60)
      give_card(users(:marcus))
      with_payments do |fake|
        lesson = book(t("2026-12-16 07:00"), length: 90).lessons.sole
        assert_equal [ 60, 4000 ], [ lesson.reload.reserved_credit_minutes, lesson.card_payments.sole.amount_cents ]
        assert_equal [ 4000 ], fake.held.map(&:last)
      end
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

    test "at least one start that can be read" do
      assert_equal "book_times", refusal.code
      assert_equal "book_times", refusal(t("2026-12-13 09:00"), nil).code
      assert_equal "Pick at least one time.", refusal.message
      many = refusal(*Array.new(13) { t("2026-12-13 07:00") + _1.hours })
      assert_equal [ "book_times", "Pick no more than 12 times." ], [ many.code, many.message ]
    end

    test "a time already asked for can't be asked for again, one-off or weekly" do
      book(t("2026-12-13 09:00"))
      error = refusal(t("2026-12-13 09:00"))
      assert_equal "book_asked_already", error.code
      assert_equal "You've already asked for that time. It is on Home, under \"Waiting for your coach\".", error.message

      book(t("2026-12-16 07:00"), repeat: true)
      assert_equal "book_asked_already", refusal(t("2026-12-16 07:00"), repeat: true).code
      # Someone else can still ask for it: a request doesn't hold its time.
      assert_equal 1, book(t("2026-12-13 09:00"), by: :alex).lessons.size
    end

    test "two parents can't both ask for one time for their child, one-off or weekly" do
      %i[lisa alex].each { GuardianLink.create!(parent: users(_1), learner: learners(:chloe)) }
      chloe = { learner_id: learners(:chloe).id }
      book(t("2026-12-13 09:00"), by: :lisa, **chloe)
      error = refusal(t("2026-12-13 09:00"), by: :alex, again: true, **chloe)
      assert_equal "book_asked_already", error.code
      assert_equal "Lisa already asked for that time for Chloe. It is on Home, under \"Waiting for your coach\".", error.message

      book(t("2026-12-16 07:00"), by: :alex, repeat: true, **chloe)
      assert_equal "book_asked_already", refusal(t("2026-12-16 07:00"), by: :lisa, **chloe).code
      # Another time for Chloe, or the same time for themself, can still be asked for.
      assert_equal 1, book(t("2026-12-16 08:00"), by: :alex, **chloe).lessons.size
      assert_equal 1, book(t("2026-12-13 09:00"), by: :alex).lessons.size
    end

    test "a parent books for a child they pay for, or for themself" do
      for_chloe = book(t("2026-12-13 09:00"), by: :lisa, learner_id: learners(:chloe).id).lessons.sole
      assert_equal [ learners(:chloe), users(:lisa) ], [ for_chloe.learner, for_chloe.payer ]
      assert_equal [ learners(:chloe) ], Children.of(users(:lisa))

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
      assert_equal "text_too_long", refusal(t("2026-12-13 09:00"), title: "a" * 61).code
      assert_equal "text_too_long", refusal(t("2026-12-13 09:00"), location_name: "a" * 121).code
    end

    test "a login HiCoach stopped from booking can't book; once lifted it can" do
      stop = BookingStop.create!(user: users(:marcus), stopped_by: users(:lisa), reason: "Card disputes", stopped_at: now - 1.day)
      error = refusal(t("2026-12-13 09:00"))
      assert_equal [ "account_stopped", "Your account can't book right now. Message HiCoach on WhatsApp at +65 9737 5966." ], [ error.code, error.message ]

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
        assert_equal [ "payment_owed", "You still have something to pay. Pay it on Your card, then book." ], [ error.code, error.message ]
      end
    end

    test "while payments are on, a lesson within 6 days has its price held when it is asked for" do
      give_card(users(:marcus))
      with_payments do |fake|
        result = book(t("2026-12-14 17:00"), t("2026-12-16 08:00"), t("2027-01-03 09:00"), length: 120)
        near, also_near, far = result.lessons
        assert_nil result.approve
        assert_equal [ [ "held", 16_000 ], [ "held", 16_000 ] ],
                     [ near, also_near ].map { [ _1.card_payments.sole.status, _1.card_payments.sole.amount_cents ] }
        assert_empty far.card_payments
        assert_equal [ 16_000, 16_000 ], fake.held.map(&:last).sort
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

    test "the same request sent again is answered as before, but another court or meeting point isn't the same request" do
      with_google do
        asked = { place_ticket: ticket, location_detail: "Court 3", again: true }
        first = book(t("2026-12-13 09:00"), **asked).lessons
        assert_equal first, book(t("2026-12-13 09:00"), **asked).lessons
        assert_equal "book_asked_already", refusal(t("2026-12-13 09:00"), **asked, location_detail: "Court 5").code
        namesake = Places::Ticket.for(Places::Suggestion.new(google_place_id: "ChIJfarrer02", name: "Kallang Tennis Centre", address: nil))
        assert_equal "book_asked_already", refusal(t("2026-12-13 09:00"), **asked, place_ticket: namesake).code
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
        assert_equal "detail_needs_place", refusal(t("2026-12-13 09:00"), location_detail: "Court 3").code
        assert_equal [ nil, nil, 0 ],
                     book(t("2026-12-13 09:00")).lessons.sole.then { [ _1.location_name, _1.location_detail, _1.surcharge_cents ] }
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
