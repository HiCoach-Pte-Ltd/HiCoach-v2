require "test_helper"

# The credit a student has (spec, "Charging and credits", "What happens to the held amount" and
# "Lesson packages"): booking reserves it, a free cancellation puts it back, a charge uses it, and
# weather and waivers add to it.
module Credits
  class SettleTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def daniel = coach_profiles(:daniel)
    def sarah = users(:sarah_koh)
    def tennis = sports(:tennis)

    setup { travel_to now }

    def credit(minutes, payer: sarah, expires_on: Date.new(2027, 6, 30), added_at: t("2026-12-01 10:00"), **more)
      CreditBatch.create!({ payer: payer, coach_profile: daniel, sport: tennis, source: "package", minutes: minutes,
                            added_at: added_at, expires_on: expires_on }.merge(more))
    end

    def left(payer = sarah, at: Time.current)
      Credits.balance(payer_id: payer.id, coach_profile_id: daniel.id, sport_id: tennis.id, now: at).minutes
    end

    def book(from = "2026-12-16 10:00", minutes: 60, **more)
      create_confirmed(learner: :sarah_koh, starts_at: t(from), ends_at: t(from) + minutes.minutes, **more)
    end

    def card_cents(lesson) = Lessons::Payment.new(lesson.reload, now: now).card_cents
    # Soonest expiry first.
    def uses(lesson)
      lesson.credit_uses.reload.sort_by { _1.credit_batch.expires_on }.map { [ _1.credit_batch, _1.minutes, _1.status ] }
    end

    test "booking reserves the lesson's length, from the batch that expires soonest" do
      later = credit(120, expires_on: Date.new(2027, 6, 30))
      sooner = credit(30, expires_on: Date.new(2027, 3, 1))
      lesson = book

      assert_equal 60, lesson.reload.reserved_credit_minutes
      assert_equal [ [ sooner, 30, "reserved" ], [ later, 30, "reserved" ] ], uses(lesson)
      assert_equal 90, left
      assert_equal 0, card_cents(lesson)
    end

    test "credit that doesn't cover the lesson leaves the rest for the card, and never goes below 0" do
      credit(30)
      first = book
      second = book("2026-12-17 10:00")

      assert_equal [ 30, 0 ], [ first, second ].map { _1.reload.reserved_credit_minutes }
      assert_equal [ 4000, 8000 ], [ first, second ].map { card_cents(_1) }
      assert_equal 0, left
    end

    test "credit of another login, or with another coach, is not used" do
      credit(60, payer: users(:marcus))
      credit(60, coach_profile: coach_profiles(:mei))
      lesson = book

      assert_equal 0, lesson.reload.reserved_credit_minutes
      assert_empty lesson.credit_uses
      assert_equal 60, left(users(:marcus))
    end

    test "credit can be booked with until the end of its last day, and a lesson booked by then keeps it" do
      credit(120, expires_on: Date.new(2026, 12, 12))
      lesson = book("2026-12-20 10:00")
      assert_equal 60, lesson.reload.reserved_credit_minutes

      travel_to t("2026-12-13 00:05")
      late = book("2026-12-21 10:00")
      assert_equal 0, late.reload.reserved_credit_minutes
      assert_equal 0, left

      lesson.update!(status: "completed")
      assert_equal [ "used" ], lesson.credit_uses.pluck(:status)
      assert_equal 60, lesson.reload.reserved_credit_minutes
    end

    test "a request reserves at once, and a declined one gives the credit back" do
      batch = credit(60)
      request = create_request(learner: :sarah_koh, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"))
      assert_equal 0, left

      request.update!(status: "declined")
      assert_equal 60, left
      assert_equal [ [ batch, 60, "returned" ] ], uses(request)
      assert_equal Date.new(2027, 6, 30), batch.reload.expires_on
    end

    test "a free cancellation puts the credit back with the expiry it had, and gives no new credit" do
      batch = credit(60)
      lesson = book
      Lessons::CancelByCoach.new(daniel, lesson, reason: "other", scope: "this_lesson", now: now, note: "Court closed").call

      assert_equal "cancelled", lesson.reload.status
      assert_equal [ [ batch, 60, "returned" ] ], uses(lesson)
      assert_equal 60, left
      assert_equal [ batch ], CreditBatch.where(payer: sarah).to_a
      # What had been reserved stays on the lesson, for the sentence that says it went back.
      assert_equal 60, lesson.reserved_credit_minutes
    end

    test "a cancellation that is charged uses the credit" do
      credit(60)
      lesson = book("2026-12-12 20:00")   # inside the 24-hour window
      Lessons::CancelByCoach.new(daniel, lesson, reason: "student_asked", scope: "this_lesson", now: now).call

      assert lesson.reload.cancellation.charged?
      assert_equal [ "used" ], lesson.credit_uses.pluck(:status)
      assert_equal 0, left
    end

    test "a cancelled lesson that is booked again reserves afresh" do
      batch = credit(60)
      lesson = book
      Lessons::CancelByCoach.new(daniel, lesson, reason: "other", scope: "this_lesson", now: now, note: "Court closed").call
      lesson.reload.cancellation.destroy!
      lesson.update!(status: "confirmed")

      assert_equal [ [ batch, 60, "reserved" ] ], uses(lesson)
      assert_equal [ 60, 0 ], [ lesson.reload.reserved_credit_minutes, left ]
    end

    test "a weather cancellation uses the credit and gives the lesson's length as new credit, for 52 weeks" do
      bought = credit(60)
      lesson = book("2026-12-12 10:00")   # weather can be given from 2 hours before
      Lessons::CancelByCoach.new(daniel, lesson, reason: "weather", scope: "this_lesson", now: now).call

      assert_equal [ [ bought, 60, "used" ] ], uses(lesson.reload)
      given = CreditBatch.find_by!(lesson: lesson)
      assert_equal [ "weather", 60, sarah, daniel, tennis ], [ given.source, given.minutes, given.payer, given.coach_profile, given.sport ]
      assert_equal Date.new(2027, 12, 11), given.expires_on
      assert_equal 60, left
    end

    test "weather that stops a lesson gives the time not played, which doesn't pay for that same lesson" do
      lesson = book("2026-12-12 09:00")
      travel_to t("2026-12-12 09:25")
      Weather::Report.new(daniel, lesson, stopped_at: t("2026-12-12 09:20"), now: Time.current).call

      given = CreditBatch.find_by!(lesson: lesson, source: "weather")
      assert_equal 30, given.minutes
      # The lesson's end looks for credit added since booking: this credit is for another lesson.
      Settle.new(lesson.reload, now: t("2026-12-12 10:00")).call
      assert_equal [ 0, 8000 ], [ lesson.reload.reserved_credit_minutes, card_cents(lesson) ]
      assert_equal 30, left
    end

    test "a waiver adds its own credit, and changing it changes that credit but never what was booked with it" do
      lesson = book("2026-12-12 09:00")
      travel_to t("2026-12-12 09:25")
      Weather::Report.new(daniel, lesson, stopped_at: t("2026-12-12 09:20"), now: Time.current).call
      travel_to t("2026-12-12 09:30")
      Waivers::Set.new(daniel, lesson, minutes: 30, now: Time.current).call

      waived = CreditBatch.find_by!(lesson: lesson, source: "waiver")
      assert_equal [ 30, Date.new(2027, 12, 11) ], [ waived.minutes, waived.expires_on ]
      assert_equal 60, left

      Waivers::Set.new(daniel, lesson, minutes: 15, now: Time.current).call
      assert_equal [ 15, 45 ], [ waived.reload.minutes, left ]

      # A lesson booked with all of it: the waiver can't take back what that lesson reserved.
      book("2026-12-18 10:00", minutes: 45)
      assert_raises(Requests::Refused) { Waivers::Set.new(daniel, lesson, minutes: 5, now: Time.current).call }
      assert_equal [ 15, 0 ], [ waived.reload.minutes, left ]
    end

    test "a lesson made longer reserves more, and one made shorter gives the rest back" do
      credit(90)
      lesson = book
      lesson.move_to!(t("2026-12-16 10:00"), t("2026-12-16 11:30"))
      assert_equal [ 90, 0 ], [ lesson.reload.reserved_credit_minutes, left ]

      lesson.move_to!(t("2026-12-16 10:00"), t("2026-12-16 10:30"))
      assert_equal [ 30, 60 ], [ lesson.reload.reserved_credit_minutes, left ]
    end

    test "made shorter, a lesson keeps the credit that expires soonest and gives back what lasts longer" do
      soon, later = credit(60, expires_on: Date.new(2027, 1, 31)), credit(60, expires_on: Date.new(2027, 6, 30))
      lesson = book(minutes: 90)
      assert_equal [ [ soon, 60, "reserved" ], [ later, 30, "reserved" ] ], uses(lesson)

      lesson.move_to!(t("2026-12-16 10:00"), t("2026-12-16 11:00"))
      assert_equal [ [ soon, 60, "reserved" ] ], uses(lesson)
    end

    test "run again, it reserves credit added since the lesson was booked" do
      lesson = book
      credit(45)
      Settle.new(lesson, now: Time.current).call

      assert_equal [ 45, 0 ], [ lesson.reload.reserved_credit_minutes, left ]
      assert_equal 2000, card_cents(lesson)
    end

    # Spec, "Charging and credits", 6 (Joshua, 12 Dec 2026): credit that comes free goes at once to
    # a lesson already booked on the card (Credits::TopUp).
    test "credit a free cancellation puts back goes to her next lesson booked on the card" do
      batch = credit(60)
      first = book
      second = book("2026-12-17 10:00")
      assert_equal [ 60, 0 ], [ first, second ].map { _1.reload.reserved_credit_minutes }

      Lessons::CancelByCoach.new(daniel, first, reason: "other", scope: "this_lesson", now: now, note: "Court closed").call

      assert_equal [ [ batch, 60, "returned" ] ], uses(first)
      assert_equal [ [ batch, 60, "reserved" ] ], uses(second)
      assert_equal [ 60, 0, 0 ], [ second.reload.reserved_credit_minutes, card_cents(second), left ]
    end

    test "a lesson made shorter gives the rest to her next lesson booked on the card" do
      credit(60)
      long = book
      short_of_credit = book("2026-12-17 10:00")

      long.move_to!(t("2026-12-16 10:00"), t("2026-12-16 10:30"))

      assert_equal [ 30, 30 ], [ long, short_of_credit ].map { _1.reload.reserved_credit_minutes }
      assert_equal [ 0, 4000, 0 ], [ card_cents(long), card_cents(short_of_credit), left ]
    end

    test "a waiver made larger gives the new minutes to her next lesson booked on the card" do
      cancelled = book("2026-12-12 20:00")   # inside the 24-hour window
      booked = book("2026-12-17 10:00")
      Lessons::CancelByCoach.new(daniel, cancelled, reason: "student_asked", scope: "this_lesson", now: now).call

      Waivers::Set.new(daniel, cancelled, minutes: 15, now: now).call
      assert_equal 15, booked.reload.reserved_credit_minutes
      Waivers::Set.new(daniel, cancelled, minutes: 45, now: now).call
      assert_equal [ 45, 2000, 0 ], [ booked.reload.reserved_credit_minutes, card_cents(booked), left ]
    end

    test "a free lesson reserves nothing" do
      credit(60)
      lesson = book(rate_cents: 0)
      assert_equal [ 0, 60 ], [ lesson.reload.reserved_credit_minutes, left ]
    end

    test "a number written straight on a lesson is left as it is" do
      credit(120)
      lesson = book(reserved_credit_minutes: 60)
      assert_empty lesson.credit_uses
      assert_equal [ 60, 120 ], [ lesson.reload.reserved_credit_minutes, left ]
    end

    test "a new week of a weekly lesson reserves from the payer's credit" do
      credit(60, payer: users(:ravi_nair))
      made = Series::Extend.new(recurring_series(:ravi_mondays), now: now).call
      assert_equal [ 60 ], made.map { _1.reload.reserved_credit_minutes }
      assert_equal 0, left(users(:ravi_nair))
    end

    test "a lesson link nobody has claimed is left alone" do
      lesson = Lesson.create!(coach_profile: daniel, sport: tennis, learner: learners(:sarah_koh), payer: nil,
                              starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"), status: "waiting_for_student",
                              created_via: "payment_link", rate_cents: 8000, cancellation_window_hours: 24)
      assert_nil Settle.new(lesson, now: now).call
    end
  end
end
