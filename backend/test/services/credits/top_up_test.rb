require "test_helper"

# Credit that arrives after booking pays for the lessons already booked (spec, "Charging and
# credits", 6; Joshua, 12 Dec 2026). Lisa pays for Chloe's 1-hour tennis lessons with Daniel, S$80
# each, booked on her card. It is Sat 12 Dec 2026, 8:45 am, so a lesson up to Fri 18 Dec is held.
module Credits
  class TopUpTest < ActiveJob::TestCase
    def now = t("2026-12-12 08:45")
    def daniel = coach_profiles(:daniel)
    def lisa = users(:lisa)
    def sarah = users(:sarah_koh)
    def tennis = sports(:tennis)

    setup { travel_to now }

    def book(from, minutes: 60, **more)
      create_confirmed(learner: :chloe, payer: lisa, starts_at: t(from), ends_at: t(from) + minutes.minutes, **more)
    end

    # Four lessons on her card, Mon to Thu, each with its hold.
    def four_held
      give_card(lisa)
      %w[14 15 16 17].map { book("2026-12-#{_1} 16:00") }.each { hold(_1) }
    end

    def hold(lesson) = Payments::PlaceHold.new(lesson, now: Time.current).call

    # Credit that turns up for Lisa, as a package she buys, weather or a waiver adds it.
    def credit_arrives(minutes, payer: lisa, **more)
      batch = CreditBatch.create!({ payer: payer, coach_profile: daniel, sport: tennis, source: "package", minutes: minutes,
                                    added_at: Time.current, expires_on: Date.new(2027, 12, 11) }.merge(more))
      TopUp.call(batch)
      batch
    end

    test "a pass that fails is reported and tried again by a job, which gives the lesson its credit" do
      lesson = book("2026-12-14 16:00")
      batch = CreditBatch.create!(payer: lisa, coach_profile: daniel, sport: tennis, source: "package", minutes: 60,
                                  added_at: Time.current, expires_on: Date.new(2027, 12, 11))
      reports = Settle.stub(:new, ->(*, **) { raise "a fault" }) do
        capture_error_reports(RuntimeError) { TopUp.attempt(batch) }
      end
      assert_equal 1, reports.size
      assert_equal 0, lesson.reload.reserved_credit_minutes

      assert_enqueued_with(job: TopUpCreditJob, args: [ batch ])
      2.times { TopUpCreditJob.perform_now(batch) }
      assert_equal [ 60, 0 ], [ lesson.reload.reserved_credit_minutes, batch.reload.left_minutes ]
    end

    def buy(hours:, price_cents:, auto_renew: false)
      package = Package.create!(coach_profile: daniel, sport: tennis, hours: hours, price_cents: price_cents)
      Packages::Buy.new(PackageLink.create!(coach_profile: daniel, package: package), lisa, now: Time.current, auto_renew: auto_renew).call
    end

    def left(payer = lisa) = Credits.balance(payer_id: payer.id, coach_profile_id: daniel.id, sport_id: tennis.id, now: Time.current).minutes
    def reserved(lessons) = lessons.map { _1.reload.reserved_credit_minutes }
    def card_cents(lessons) = lessons.map { Lessons::Payment.new(_1.reload, now: Time.current).card_cents }
    def holds(lessons) = lessons.map { _1.card_payments.reload.sole.status }
    def coach_reads(lesson) = Coach::LessonDetails.new(daniel, lesson.reload, now: Time.current).call[:payment].values_at(:line, :note)
    def page(lesson, user = lisa) = Student::LessonPage.new(Lesson.find(lesson.id), user, now: Time.current)
    def app_price(lesson) = Student::App::LessonScreen.new(page(lesson), lisa, now: Time.current).call[:rows].find { _1[:label] == "Price" }[:value]
    def earned(lesson) = CoachEarning.where(lesson: lesson).sum(:amount_cents)

    test "Lisa books four weekly lessons on her card, then buys 5 hours: all four use the credit at once" do
      with_payments do |fake|
        give_card(lisa)
        weekly = %w[2026-12-14 2026-12-21 2026-12-28 2027-01-04].map { book("#{_1} 16:00") }
        monday = hold(weekly.first)
        assert_equal [ "S$80 held on Lisa's card", nil ], coach_reads(weekly.first)
        assert_equal "S$80", app_price(weekly.first)

        buy(hours: 5, price_cents: 37_500)

        assert_equal [ 60, 60, 60, 60 ], reserved(weekly)
        assert_equal [ 0, 0, 0, 0 ], card_cents(weekly)
        assert_equal 60, left
        assert_equal [ [ "1 h of Lisa's credit reserved", nil ] ] * 4, weekly.map { coach_reads(_1) }
        assert_equal [ "1 h of credit" ] * 4, weekly.map { app_price(_1) }
        assert_includes page(weekly.first).rows, [ "Price", "1 h of credit" ]

        # The hold on Monday's lesson is let go by the 5-minute check, and none is placed again.
        CardHoldsJob.perform_now
        assert_equal "released", monday.reload.status
        assert_equal [ monday.intent_id ], fake.released
        assert_equal 1, CardPayment.where(lesson: weekly).count

        # Monday's lesson ends: nothing comes off the card, and Daniel is paid for an hour of the
        # package (S$375 less the fee of 3.6% + S$0.50 + S$0.50 an hour, S$16.50, over 5 hours).
        travel_to t("2026-12-14 17:00")
        CardChargesJob.perform_now
        assert_equal [ "completed", 7170 ], [ weekly.first.reload.status, earned(weekly.first) ]
        assert_equal [ 37_500 ], fake.captured.map(&:last)
      end
    end

    test "credit for two and a half lessons: the soonest two in full, half of the third, and the third keeps its hold" do
      with_payments do |fake|
        lessons = four_held
        credit_arrives(150)

        assert_equal [ 60, 60, 30, 0 ], reserved(lessons)
        assert_equal [ 0, 0, 4000, 8000 ], card_cents(lessons)
        assert_equal 0, left
        assert_equal [ "30 min of credit reserved, S$80 held on Lisa's card",
                       "S$40 of it is charged when the lesson ends. The rest goes back to Lisa's card." ], coach_reads(lessons[2])
        assert_equal "30 min of credit, S$40", app_price(lessons[2])
        assert_equal [ "S$80 held on Lisa's card", nil ], coach_reads(lessons[3])
        # Nor while a report that the coach didn't show up waits: nothing is charged until it is answered.
        travel_to t("2026-12-16 16:30") do
          report = NoShows::Report.new(users(:lisa), lessons[2].reload, now: Time.current).call && lessons[2].reload.no_show_report
          assert_equal [ "30 min of credit reserved, S$80 held on Lisa's card", nil ], coach_reads(lessons[2])
          report.destroy!
          lessons[2].reload
        end
        # Once the lesson has ended the note no longer says "when the lesson ends".
        travel_to(t("2026-12-16 17:01")) { assert_equal [ "30 min of credit reserved, S$80 held on Lisa's card", nil ], coach_reads(lessons[2]) }

        CardHoldsJob.perform_now
        assert_equal %w[released released held held], holds(lessons)
        # The same hold, for the same S$80: no smaller one is asked of the card.
        assert_equal 8000, lessons[2].card_payments.sole.amount_cents
        assert_equal 4, CardPayment.where(lesson: lessons).count

        # A lesson Sarah booked with half an hour of credit, for what Daniel earns from that split.
        give_card(sarah)
        give_credit(sarah, 30)
        booked_split = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-16 18:00"), ends_at: t("2026-12-16 19:00"))
        hold(booked_split)

        travel_to t("2026-12-16 19:00")
        CardChargesJob.perform_now
        third = lessons[2].card_payments.reload.sole
        assert_equal [ "charged", 4000 ], [ third.status, third.charged_cents ]
        assert_includes fake.captured, [ third.intent_id, 4000 ]
        # S$40 less 3.6% + S$1.
        assert_equal [ 3756, 3756 ], [ earned(lessons[2]), earned(booked_split) ]
        assert_equal [ 0, 0 ], [ earned(lessons[0]), earned(lessons[1]) ]
      end
    end

    test "cancelling a lesson whose hold is for more than the card now pays names the hold's own amount" do
      with_payments do
        lessons = four_held
        credit_arrives(150)
        third, fourth = lessons[2].reload, lessons[3].reload
        payment = ->(lesson) { Lessons::Payment.new(lesson, now: Time.current) }

        assert_equal "Lisa isn't charged. The S$80 hold on the card is released. 30 min of credit goes back to Lisa's credits.",
                     Coach::CancellationPreview.new(daniel, third, reason: "other", scope: "this_lesson", now: Time.current).call[:outcome].first
        assert_equal "Lisa isn't charged. The S$80 hold on the card is released. 30 min of credit goes back to Lisa's credits.",
                     Coach::HolidayLines.money(payment.(third), within_24_hours: false)
        both = [ third, fourth ].map { [ _1, Cancellations::Rules.decide(lesson: _1, kind: "coach_other", now: Time.current), payment.(_1) ] }
        assert_equal "2 lessons are cancelled. Lisa isn't charged; the S$160 hold on the card is released and 30 min of credit goes back to Lisa's credits.",
                     Cancellations::SeriesOutcomeLines.for(both, coach_connected: false, student_connected: false, google: true).first
      end
    end

    test "the distance charge stays on the card when credit pays the lesson" do
      with_payments do |fake|
        give_card(lisa)
        lesson = book("2026-12-14 16:00", surcharge_cents: 3000)
        held = hold(lesson)
        assert_equal 11_000, held.amount_cents

        credit_arrives(60)
        CardHoldsJob.perform_now

        assert_equal [ [ 60 ], [ 3000 ] ], [ reserved([ lesson ]), card_cents([ lesson ]) ]
        assert_equal "held", held.reload.status
        assert_equal [ "1 h of credit reserved, S$110 held on Lisa's card",
                       "S$30 of it is charged when the lesson ends. The rest goes back to Lisa's card." ], coach_reads(lesson)

        travel_to t("2026-12-14 17:00")
        CardChargesJob.perform_now
        assert_equal [ [ held.intent_id, 3000 ] ], fake.captured
      end
    end

    test "credit with another coach, or another payer's credit, pays for none of them" do
      lesson = book("2026-12-14 16:00")
      sarahs = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))

      credit_arrives(60, coach_profile: coach_profiles(:mei))
      assert_equal [ 0, 0 ], reserved([ lesson, sarahs ])

      credit_arrives(60, payer: sarah)
      assert_equal [ 0, 60 ], reserved([ lesson, sarahs ])

      credit_arrives(60)
      assert_equal [ 60, 60 ], reserved([ lesson, sarahs ])
      assert_equal [ 0, 0 ], [ left, left(sarah) ]
    end

    test "credit in another sport pays for none of them" do
      padel = Sport.create!(name: "Padel")
      lesson = book("2026-12-14 16:00")

      credit_arrives(60, sport: padel)

      assert_equal [ 0 ], reserved([ lesson ])
    end

    test "running it again reserves nothing twice" do
      lessons = [ book("2026-12-14 16:00"), book("2026-12-21 16:00") ]
      batch = credit_arrives(180)

      assert_no_difference -> { CreditUse.count } do
        2.times { TopUp.call(batch) }
      end
      assert_equal [ [ 60, 60 ], 60 ], [ reserved(lessons), left ]
      assert_equal [ 60, 60 ], batch.credit_uses.order(:created_at).pluck(:minutes)
    end

    test "weather that stops a lesson gives credit to the next lesson, never to the lesson it was given for" do
      playing = book("2026-12-12 08:00")
      later = book("2026-12-14 16:00")

      Weather::Report.new(daniel, playing, stopped_at: t("2026-12-12 08:30"), now: Time.current).call

      assert_equal 30, CreditBatch.find_by!(lesson: playing, source: "weather").minutes
      assert_equal [ 0, 30 ], reserved([ playing, later ])
      assert_equal 0, left
    end

    test "credit Daniel gives back for a lesson he taught goes to the next lesson" do
      taught = book("2026-12-11 16:00", status: "completed")
      later = book("2026-12-14 16:00")

      Waivers::Set.new(daniel, taught, minutes: 30, now: Time.current).call

      assert_equal [ 30 ], reserved([ later ])
      assert_equal "30 min of credit, S$40", app_price(later)
    end

    test "when staff extend credit, a lesson booked before the credit takes it" do
      lesson = book("2026-12-14 16:00")
      batch = CreditBatch.create!(payer: lisa, coach_profile: daniel, sport: tennis, source: "package", minutes: 60,
                                  added_at: Time.current, expires_on: Date.new(2026, 12, 31))
      staff = User.create!(email: "sam@hicoach.app", name: "Sam Staff", roles: [])

      Admin::ExtendCredit.call(batch, to: Date.new(2027, 3, 31), reason: "Away in January", by: staff, now: Time.current)

      assert_equal [ 60 ], reserved([ lesson ])
      assert_equal 0, Notification.find_by!(user: lisa, kind: "credit_extended").data["minutes_left"]
    end

    test "a late cancellation after the credit came uses it, and a free one gives it back with its last day" do
      late = book("2026-12-12 16:00")
      free = book("2026-12-21 16:00")
      batch = credit_arrives(120)
      assert_equal [ [ 60, 60 ], 0 ], [ reserved([ late, free ]), left ]

      Lessons::CancelByStudent.new(lisa, late, scope: "this_lesson", now: Time.current).call
      assert late.reload.cancellation.charged?
      assert_equal [ "used" ], late.credit_uses.pluck(:status)
      assert_equal 0, Lessons::Payment.new(late, now: Time.current).card_cents

      Lessons::CancelByStudent.new(lisa, free, scope: "this_lesson", now: Time.current).call
      assert_not free.reload.cancellation.charged?
      assert_equal [ "returned" ], free.credit_uses.pluck(:status)
      assert_equal [ 60, Date.new(2027, 12, 11) ], [ left, batch.reload.expires_on ]
    end

    test "a cancellation is saved even when handing its credit to the next lesson fails, and that lesson uses it at its end" do
      with_payments do |fake|
        give_credit(lisa, 60)
        give_card(lisa)
        first, second = %w[14 15].map { book("2026-12-#{_1} 16:00") }
        assert_equal [ 60, 0 ], reserved([ first, second ])

        TopUp.stub(:call, ->(_) { raise "the pass is down" }) do
          assert_error_reported(RuntimeError) { Lessons::CancelByStudent.new(lisa, first, scope: "this_lesson", now: Time.current).call }
        end

        assert_equal [ "cancelled", 0 ], [ first.reload.status, second.reload.reserved_credit_minutes ]
        travel_to t("2026-12-15 17:05")
        CardChargesJob.perform_now
        assert_equal [ "completed", [ [ 60, "used" ] ] ], [ second.reload.status, second.credit_uses.pluck(:minutes, :status) ]
        assert_empty fake.captured
      end
    end

    test "a lesson moved after the credit came keeps it" do
      lesson = book("2026-12-14 16:00")
      credit_arrives(60)
      assert_equal [ "reserved" ], lesson.credit_uses.pluck(:status)

      lesson.reload.update!(starts_at: t("2026-12-18 16:00"), ends_at: t("2026-12-18 17:00"))

      assert_equal [ [ 60 ], 0 ], [ reserved([ lesson ]), left ]
      assert_equal [ [ 60, "reserved" ] ], lesson.credit_uses.pluck(:minutes, :status)
    end

    test "a lesson that ended before the credit came is left to its charge, which uses the credit once" do
      with_payments do |fake|
        give_card(lisa)
        ended = book("2026-12-12 07:00")
        held = hold(ended)
        coming = book("2026-12-14 16:00")

        batch = credit_arrives(180)
        assert_equal [ 0, 60 ], reserved([ ended, coming ])

        CardChargesJob.perform_now
        assert_equal [ "completed", 60 ], [ ended.reload.status, ended.reserved_credit_minutes ]
        assert_empty fake.captured
        assert_equal [ [ 60, "used" ] ], ended.credit_uses.pluck(:minutes, :status)
        assert_equal [ 120, 60 ], [ batch.reload.taken_minutes, left ]

        CardHoldsJob.perform_now
        assert_equal "released", held.reload.status
      end
    end

    test "a booking still waiting for Daniel takes the credit too, and gives it back if he declines" do
      with_payments do |fake|
        give_card(lisa)
        request = create_request(learner: :chloe, payer: lisa, starts_at: t("2026-12-14 16:00"), ends_at: t("2026-12-14 17:00"),
                                 created_at: Time.current)
        held = hold(request)
        assert_includes page(request).intro, "S$80 is held on your card, not taken."

        credit_arrives(30)
        assert_equal [ 30 ], reserved([ request ])
        assert_includes page(request).intro, "S$80 is held on your card, not taken. It is let go if the lesson isn't booked. " \
                                             "If it is, S$40 is charged when the lesson ends and the rest goes back to your card."

        credit_arrives(30)
        assert_equal [ [ 60 ], 0 ], [ reserved([ request ]), left ]
        assert_not_includes page(request).intro, "held"
        CardHoldsJob.perform_now
        assert_equal [ "released", [ held.intent_id ] ], [ held.reload.status, fake.released ]

        Requests::DeclineBooking.new(daniel, request.reload, now: Time.current).call
        assert_equal 60, left
      end
    end

    test "a request removed because its payment couldn't be held hands its credit to the next booked lesson" do
      give_credit(lisa, 30)
      request = create_request(learner: :chloe, payer: lisa, starts_at: t("2026-12-14 16:00"), ends_at: t("2026-12-14 17:00"), created_at: Time.current)
      later = book("2026-12-20 16:00")
      assert_equal [ 30, 0 ], reserved([ request, later ])

      Requests::BookingHolds.undo([ request ], coach: daniel, now: Time.current)

      assert_not Lesson.exists?(request.id)
      assert_equal [ 30, 0 ], [ later.reload.reserved_credit_minutes, left ]
    end

    test "nothing is reserved while the payer's account, or the coach's, is switched off" do
      lesson = book("2026-12-14 16:00")
      [ lisa, daniel.user ].each do |account|
        account.update_columns(switched_off_at: Time.current)
        credit_arrives(60)
        assert_equal [ 0 ], reserved([ lesson ]), "#{account.name}'s account is off"
        account.update_columns(switched_off_at: nil)
      end

      TopUp.call(lesson)
      assert_equal [ [ 60 ], 60 ], [ reserved([ lesson ]), left ]
    end
  end
end
