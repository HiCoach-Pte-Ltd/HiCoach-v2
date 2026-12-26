require "test_helper"

# A lesson the coach books as confirmed, paid with the student's credit (spec, "Lessons the coach
# confirms", Joshua, 11 Dec 2026).
module Lessons
  class BookConfirmedTest < ActiveSupport::TestCase
    # Sat 12 Dec 2026, 8:45 am. Wed 16 Dec 8:00 am is free and 4 days away; Sun 13 Dec 9:00 am is free
    # and just over 24 hours away, inside Daniel's 24-hour cancellation window already.
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)
    def lisa = users(:lisa)
    def chloe = learners(:chloe)
    def tennis = sports(:tennis)
    def tom = @tom ||= User.create!(email: "tom@example.sg", name: "Tom Lee", roles: []).tap { |tom| [ lisa, tom ].each { GuardianLink.create!(parent: _1, learner: chloe) } }

    setup do
      CoachSport.create!(coach_profile: coach, sport: tennis, hourly_rate_cents: 8000)
      CoachStudent.create!(coach_profile: coach, payer: lisa, learner: chloe, joined_on: Date.new(2026, 9, 1))
    end

    def params(**overrides)
      ActionController::Parameters.new({
        student: { learner_id: chloe.id, payer_id: lisa.id },
        starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: false,
        place_chosen_by: "coach", location_name: "Condo court, East Coast", court_booker: "student",
        title: "Chloe's serve", note_for_student: "Chloe brings her own racquet.", private_note: "Unit #12-04"
      }.merge(overrides))
    end

    def book(at: now, **overrides) = travel_to(at) { BookConfirmed.new(coach, params(**overrides), now: at).call }
    def offer(**overrides) = travel_to(now) { BookConfirmed.offer(coach, params(**overrides), now: now) }
    def refusal(**overrides) = assert_raises(::Requests::Refused) { book(**overrides) }

    def credit(minutes, payer: lisa, expires_on: Date.new(2030, 1, 1))
      CreditBatch.create!(payer: payer, coach_profile: coach, sport: tennis, source: "package", minutes: minutes,
                          added_at: t("2026-12-01 10:00"), expires_on: expires_on)
    end

    def left(payer = lisa) = Credits.balance(payer_id: payer.id, coach_profile_id: coach.id, sport_id: tennis.id, now: now).minutes

    test "somebody on the list only for buying a package counts as booked from the first lesson the coach books" do
      credit(600)
      pair = CoachStudent.find_by!(coach_profile: coach, payer: lisa, learner: chloe)
      pair.update!(bought_only: true, joined_on: now.to_date - 5)
      book
      assert_equal [ false, now.to_date ], pair.reload.values_at(:bought_only, :joined_on)
    end

    test "it is confirmed at once, reserves the credit once and holds no card" do
      credit(120)
      lesson = with_payments do |fake|
        book.tap { assert_empty fake.held }
      end

      assert_equal [ "confirmed", "coach_confirmed", chloe, lisa ], [ lesson.status, lesson.created_via, lesson.learner, lesson.payer ]
      assert_equal [ t("2026-12-16 08:00"), t("2026-12-16 09:00"), "Condo court, East Coast", "Chloe's serve" ],
                   [ lesson.starts_at, lesson.ends_at, lesson.location_name, lesson.title ]
      assert_equal [ [ 60, "reserved" ] ], lesson.credit_uses.pluck(:minutes, :status)
      assert_equal 60, lesson.reload.reserved_credit_minutes
      assert_equal 60, left
      assert_empty lesson.card_payments
      assert_equal now + 24.hours, lesson.free_cancel_until
    end

    test "it blocks its time: a second lesson there is refused, and a waiting request for it is declined" do
      credit(180)
      request = Lesson.create!(coach_profile: coach, sport: tennis, learner: learners(:marcus), payer: users(:marcus),
                               starts_at: t("2026-12-16 08:30"), ends_at: t("2026-12-16 09:30"), status: "waiting_for_coach",
                               created_via: "student_booking", rate_cents: 8000, **coach.booked_settings)
      book

      assert_equal [ "declined", "another_booking_accepted" ], [ request.reload.status, request.cancellation.reason ]
      assert_equal "time_taken", refusal(starts_at: "2026-12-16T08:30:00+08:00").code
      assert_equal "time_taken", LessonLinks::Check.for_params(coach, params, now: now)[:refusal][:code]
    end

    test "the one who pays is told at once, with the time it stays free to cancel until" do
      credit(60)
      lesson = book
      notice = Notification.find_by!(kind: "lesson_booked_by_coach")
      assert_equal [ lisa, lesson, "student" ], [ notice.user, notice.lesson, notice.side ]
      message = Push::Words.new(notice).message
      assert_equal [ "Chloe's lesson is booked",
                     "Daniel booked Chloe's lesson on Wed 16 Dec, 8:00 am, paid with your credit. Free to cancel until Tue 15 Dec, 8:00 am.",
                     "/my/lessons/#{lesson.id}" ], [ message.title, message.body, message.address ]
    end

    test "it goes into both Google Calendars, as any confirmed lesson" do
      credit(60)
      calendars = []
      with_google_calendar do
        GoogleCalendar::Events.stub(:changed, ->(coach_id, payers) { calendars << [ coach_id, payers ] }) { book }
      end
      assert_equal [ [ coach.id, [ lisa.id ] ] ], calendars
    end

    test "sent twice it is booked once: the same lesson, one notice, the credit reserved once" do
      credit(120)
      first = book
      again = book(at: now + 5.seconds)

      assert_equal first, again
      assert_equal 1, Lesson.where(created_via: "coach_confirmed").count
      assert_equal 1, Notification.where(kind: "lesson_booked_by_coach").count
      assert_equal [ 60, 60 ], [ CreditUse.where(lesson: first).sum(:minutes), left ]
    end

    test "credit that doesn't cover the whole lesson is refused and nothing is made" do
      credit(30)
      assert_no_difference([ "Lesson.count", "CreditUse.count", "Notification.count" ]) do
        error = refusal
        assert_equal [ "confirm_credit", "Lisa has 30 min of tennis credit left, which doesn't cover this lesson. Send it as a lesson link." ],
                     [ error.code, error.message ]
      end
      assert_equal 30, left

      CreditBatch.delete_all
      assert_equal "Lisa has no tennis credit with you, which doesn't cover this lesson. Send it as a lesson link.", refusal.message
    end

    test "credit the balance counted but the lesson couldn't reserve in full leaves nothing behind" do
      credit(30)
      counted = Credits::Balance.new(minutes: 120, expires_on: Date.new(2030, 1, 1), expiring_minutes: 120)
      Credits.stub(:balance, counted) do
        assert_no_difference([ "Lesson.count", "CreditUse.count", "Notification.count" ]) do
          assert_equal "confirm_credit", refusal.code
        end
      end
      assert_equal 30, left
    end

    test "only credit with this coach in this sport, not yet expired, counts" do
      credit(120, expires_on: Date.new(2026, 12, 11))
      CreditBatch.create!(payer: lisa, coach_profile: coach_profiles(:mei), sport: tennis, source: "package", minutes: 120,
                          added_at: t("2026-12-01 10:00"), expires_on: Date.new(2030, 1, 1))
      assert_equal "confirm_credit", refusal.code
    end

    test "the credit is the login's the coach picked: another parent's credit doesn't pay" do
      CoachStudent.create!(coach_profile: coach, payer: tom, learner: chloe, joined_on: Date.new(2026, 9, 1))
      credit(60, payer: tom)

      assert_equal "confirm_credit", refusal.code
      assert_equal 60, left(tom)

      lesson = book(student: { learner_id: chloe.id, payer_id: tom.id })
      assert_equal [ tom, 0, [ tom ] ], [ lesson.payer, left(tom), Notification.where(kind: "lesson_booked_by_coach").map(&:user) ]
    end

    test "someone who isn't the coach's student, or a new student, can't be booked as confirmed" do
      credit(60, payer: users(:marcus))
      assert_no_difference("Lesson.count") do
        assert_equal "link_student", refusal(student: { learner_id: learners(:marcus).id, payer_id: users(:marcus).id }).code
        assert_equal "link_student", refusal(student: { learner_id: chloe.id, payer_id: users(:marcus).id }).code
        assert_equal "confirm_student", refusal(student: { new: true }).code
      end
    end

    test "a lesson starting in less than 24 hours goes out as a lesson link" do
      credit(120)
      assert_equal "confirm_notice", refusal(starts_at: "2026-12-13T08:30:00+08:00").code
      assert_equal "confirmed", book(at: t("2026-12-15 08:00")).status
    end

    test "a place left to the student or a distance charge can't be booked as confirmed" do
      credit(600)
      assert_equal "confirm_place", refusal(place_chosen_by: "student", location_name: "").code

      # S$30 from 5 km; the fake trip is 7.2 km.
      coach.update!(surcharge_tiers: [ { "km" => 5, "cents" => 3000 } ], trips_start_from: "1 Home Rd",
                    trips_start_place: Place.create!(google_place_id: "ChIJhome00", address: "1 Home Rd, Singapore"))
      with_places do
        with_trips { assert_equal "confirm_distance", refusal(place_id: Places.pick("ChIJkallang01").id, location_name: "Kallang Tennis Centre").code }
      end
      assert_equal 0, Lesson.where(created_via: "coach_confirmed").count
    end

    test "a student who is away then, has a booking stop or owes for a lesson isn't booked" do
      credit(120)
      StudentHoliday.create!(learner: chloe, set_by: lisa, starts_on: Date.new(2026, 12, 16), ends_on: Date.new(2026, 12, 17))
      away = refusal
      assert_equal [ "confirm_unavailable", "This lesson can't be booked as confirmed for Lisa right now. Send it as a lesson link." ], [ away.code, away.message ]
      StudentHoliday.delete_all

      stop = BookingStop.create!(user: lisa, stopped_by: users(:daniel), reason: "Chargeback", stopped_at: now)
      assert_equal "confirm_unavailable", refusal.code
      stop.destroy!

      UnpaidCharge.create!(lesson: lessons(:chloe_today), payer: lisa, amount_cents: 8000, reason: "declined")
      with_payments { assert_equal "confirm_unavailable", refusal.code }
    end

    test "a switched-off student isn't booked, and the offer says nothing about them" do
      credit(120)
      lisa.update_columns(switched_off_at: now)
      assert_no_difference("Lesson.count") { assert_equal "person_switched_off", refusal.code }
      assert_nil offer
    end

    test "the credit is used once at the lesson's end, and the card is never charged" do
      credit(120)
      give_card(lisa)
      lesson = book
      with_payments do |fake|
        travel_to(t("2026-12-16 09:05")) { 2.times { CardChargesJob.perform_now } }
        assert_empty fake.held
        assert_empty fake.captured
      end

      assert_equal [ "completed", [ [ 60, "used" ] ] ], [ lesson.reload.status, lesson.credit_uses.pluck(:minutes, :status) ]
      assert_equal 60, left
      assert_empty lesson.card_payments
    end

    test "the card holds check leaves it alone 6 days before" do
      credit(120)
      give_card(lisa)
      lesson = book
      with_payments do |fake|
        travel_to(t("2026-12-12 09:00")) { CardHoldsJob.perform_now }
        assert_empty fake.held
      end
      assert_equal "confirmed", lesson.reload.status
    end

    test "cancelled in the 24 hours after being told it is free and the credit goes back, even inside the coach's window" do
      credit(60)
      lesson = book(starts_at: "2026-12-13T09:00:00+08:00")
      assert_equal now + 24.hours, lesson.cancellation_window_closes_at

      at = t("2026-12-12 20:00")
      travel_to(at) { CancelByStudent.new(lisa, lesson, scope: "this_lesson", now: at).call }

      assert_equal [ "cancelled", false, false ], [ lesson.reload.status, lesson.cancellation.inside_window, lesson.cancellation.charged? ]
      assert_equal [ [ 60, "returned" ] ], lesson.credit_uses.pluck(:minutes, :status)
      assert_equal 60, left
    end

    test "cancelled after the 24 hours, the coach's usual rules apply: inside the window the credit is used" do
      credit(60)
      lesson = book(starts_at: "2026-12-13T09:00:00+08:00")

      give_card(lisa)

      at = t("2026-12-13 08:50")
      with_payments do |fake|
        travel_to(at) do
          CancelByStudent.new(lisa, lesson, scope: "this_lesson", now: at).call
          2.times { CardChargesJob.perform_now }
        end
        assert_empty fake.held
        assert_empty fake.captured
      end

      assert_equal [ "cancelled", true, true ], [ lesson.reload.status, lesson.cancellation.inside_window, lesson.cancellation.charged? ]
      assert_equal [ [ 60, "used" ] ], lesson.credit_uses.pluck(:minutes, :status)
      assert_equal 0, left
      assert_empty lesson.card_payments
      assert_nil lesson.unpaid_charge
    end

    test "after the 24 hours but before the coach's window closes it is still free" do
      credit(60)
      lesson = book
      assert_equal t("2026-12-15 08:00"), lesson.cancellation_window_closes_at

      at = t("2026-12-14 12:00")
      travel_to(at) { CancelByStudent.new(lisa, lesson, scope: "this_lesson", now: at).call }
      assert_equal [ false, 60 ], [ lesson.reload.cancellation.charged?, left ]
    end

    test "the other parent can cancel it, and the credit goes back to the one who paid" do
      credit(60)
      lesson = book
      tom
      travel_to(now + 1.hour) { CancelByStudent.new(tom, lesson, scope: "this_lesson", now: now + 1.hour).call }
      assert_equal [ "cancelled", 60, 0 ], [ lesson.reload.status, left, left(tom) ]
    end

    test "the coach cancelling it gives the credit back, and so does cancelling because the student asked in the 24 hours" do
      credit(120)
      lesson = book
      travel_to(now + 1.hour) do
        CancelByCoach.new(coach, lesson, reason: "other", scope: "this_lesson", note: "Court closed", now: now + 1.hour).call
      end
      assert_equal [ "cancelled", 120 ], [ lesson.reload.status, left ]

      asked = book(starts_at: "2026-12-13T09:00:00+08:00")
      travel_to(now + 1.hour) do
        CancelByCoach.new(coach, asked, reason: "student_asked", scope: "this_lesson", now: now + 1.hour).call
      end
      assert_equal [ false, 120 ], [ asked.reload.cancellation.charged?, left ]
    end

    test "switching the student's account off cancels it free and the credit goes back" do
      credit(60)
      lesson = book
      travel_to(now + 2.days) do
        lisa.update_columns(switched_off_at: Time.current)
        SwitchedOff::Close.new(lisa, now: Time.current).call
      end
      assert_equal [ "cancelled", "account_switched_off" ], [ lesson.reload.status, lesson.cancellation.reason ]
      assert_equal [ [ 60, "returned" ] ], lesson.credit_uses.pluck(:minutes, :status)
    end

    test "a lesson moved sooner is free to cancel until it starts, not after" do
      credit(60)
      lesson = book(starts_at: "2026-12-13T09:00:00+08:00")
      lesson.update!(starts_at: t("2026-12-12 18:00"), ends_at: t("2026-12-12 19:00"))
      page = ->(at) { Student::LessonPage.new(lesson, lisa, now: at).intro }

      assert_equal "Daniel booked this lesson, paid with your credit. Free to cancel until Sat 12 Dec, 6:00 pm. You book the court.", page.call(now)
      assert_equal "Free to cancel until Sat 12 Dec, 6:00 pm.", Student::CancelPage.new(lesson, scope: nil, now: now, user: lisa).intro_lines.last
      assert_match "cancel in the app by Sat 12 Dec, 6:00 pm.", Reminders::Coming.message(lesson, lisa).body
      assert_nil page.call(t("2026-12-12 18:20"))
    end

    test "the student's lesson page says who booked it and until when it is free, then stops saying so" do
      credit(60)
      lesson = book(starts_at: "2026-12-13T09:00:00+08:00")
      page = ->(user, at) { Student::LessonPage.new(lesson, user, now: at).intro }

      assert_equal "Daniel booked this lesson, paid with your credit. Free to cancel until Sun 13 Dec, 8:45 am. You book the court.", page.call(lisa, now)
      assert_equal "Daniel booked this lesson, paid with Lisa's credit. Free to cancel until Sun 13 Dec, 8:45 am.", page.call(tom, now)
      assert_equal "You book the court.", page.call(lisa, t("2026-12-13 08:46"))
      assert_equal "Free to cancel until Sun 13 Dec, 8:45 am.", Student::CancelPage.new(lesson, scope: nil, now: now, user: lisa).intro_lines.last
    end

    test "the offer: the button's and the sheet's words when the credit covers the lesson" do
      credit(120)
      assert_equal({ allowed: true, button: "Book as confirmed",
                     line: "Has Lisa already agreed to this lesson? Book it as confirmed and Lisa doesn't need to accept. " \
                           "It is paid with 1 h of Lisa's tennis credit.",
                     question: "Book this lesson as confirmed?",
                     heading: "Send a lesson or book it as confirmed",
                     price_note: "If you send it, Lisa sees the price before accepting. " \
                                 "If you book it as confirmed, it is paid with 1 h of Lisa's tennis credit.",
                     lines: [ "Only do this if Lisa has agreed to it. Lisa isn't asked to accept.",
                              "It is paid with 1 h of Lisa's tennis credit. No card is charged for the lesson.",
                              "Lisa is told now and can cancel free for 24 hours. After that, your usual cancellation rules apply." ] },
                   offer)
    end

    # The people the sheet names are the ones told their time is taken once the lesson is booked.
    test "the offer names everyone whose request booking the lesson declines, and nobody else" do
      credit(120)
      create_request(learner: :marcus, starts_at: t("2026-12-16 08:30"), ends_at: t("2026-12-16 09:30"))
      create_request(learner: :priya, starts_at: t("2026-12-16 09:00"), ends_at: t("2026-12-16 10:00"))   # right after it
      assert_declines "Marcus Tan asked for a time this lesson takes. Booking it declines that request and says the time is taken.", [ "Marcus Tan" ]
    end

    test "the offer names a weekly request too, which a single lesson declines whole" do
      credit(120)
      assert_declines "Sarah Koh asked for a time this lesson takes. Booking it declines that request and says the time is taken.", [ "Sarah Koh" ],
                      starts_at: "2026-12-23T19:00:00+08:00"
    end

    def assert_declines(line, names, **overrides)
      assert_equal line, offer(**overrides)[:lines].last
      before = Notification.ids
      book(**overrides)
      assert_equal names, Notification.where.not(id: before).where(kind: "time_taken").includes(:user).map { _1.user.name }
    end

    test "the offer: why it goes out as a lesson link, said only for a student with credit" do
      assert_nil offer
      assert_nil offer(student: { learner_id: learners(:marcus).id, payer_id: users(:marcus).id })
      assert_nil offer(student: nil)

      credit(30)
      assert_equal({ allowed: false, line: "Lisa has 30 min of tennis credit left, which doesn't cover this lesson. Send it as a lesson link.",
                     price_note: "Lisa sees the price before accepting. It is paid with 30 min of Lisa's tennis credit, then by card." }, offer)
      assert_equal({ allowed: false, line: Copy.refusal("confirm_notice"),
                     price_note: "Lisa sees the price before accepting. It is paid with 30 min of Lisa's tennis credit." },
                   offer(starts_at: "2026-12-13T08:30:00+08:00", duration_minutes: 30))
    end

    test "a lesson that can only be sent still says the credit pays for it, and what the card pays" do
      credit(600)
      note = ->(**asked) { offer(**asked)[:price_note] }
      assert_equal "Lisa sees the price before accepting. It is paid with 1 h of Lisa's tennis credit.", note.(place_chosen_by: "student")
      assert_equal "Lisa sees the price before accepting. The lessons are paid with Lisa's tennis credit, 10 h now, then by Lisa's saved card.",
                   note.(place_chosen_by: "student", repeats: true)

      coach.update!(surcharge_tiers: [ { "km" => 5, "cents" => 3000 } ], trips_start_from: "1 Home Rd",
                    trips_start_place: Place.create!(google_place_id: "ChIJhome00", address: "1 Home Rd, Singapore"))
      with_places do
        with_trips do
          assert_equal "Lisa sees the price before accepting. It is paid with 1 h of Lisa's tennis credit, and the distance charge by card.",
                       note.(place_id: Places.pick("ChIJkallang01").id)
          assert_equal "Lisa sees the price before accepting. The lessons are paid with Lisa's tennis credit, 10 h now, then by Lisa's saved card. " \
                       "The card pays each lesson's distance charge.", note.(place_id: Places.pick("ChIJkallang01").id, repeats: true)
          CreditBatch.update_all(minutes: 30)
          assert_equal "Lisa sees the price before accepting. It is paid with 30 min of Lisa's tennis credit, then by card.",
                       note.(place_id: Places.pick("ChIJkallang01").id)
        end
      end

      BookingStop.create!(user: users(:lisa), stopped_by: users(:lisa), reason: "Card disputes", stopped_at: t("2026-12-11 10:00"))
      assert_nil note.()
    end
  end
end
