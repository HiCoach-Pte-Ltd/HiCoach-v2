require "test_helper"

# A cancelled lesson's page says who cancelled it, or what did, and whether it was charged (spec, "Details of
# cancelling"). Lisa pays for her daughter Chloe's Saturday 11:00 am lessons with Daniel.
module Student
  class LessonPageTest < ActiveJob::TestCase
    def now = t("2026-12-12 08:45")
    def daniel = coach_profiles(:daniel)
    def lesson = lessons(:chloe_dec_19)
    def said = LessonPage.new(lesson.reload, users(:lisa), now: now).intro

    # The sample lesson has 1 credit reserved. Without it, what is said is only why and what it costs.
    setup { lesson.update_columns(reserved_credit_minutes: 0) }

    def cancel(reason, **attributes)
      Cancellation.create!(lesson: lesson, reason: reason, inside_window: false, cancelled_at: now, **attributes)
      lesson.update!(status: "cancelled")
    end

    test "the place comes with the court or meeting point the coach's app shows" do
      place = -> { LessonPage.new(lesson.reload, users(:lisa), now: now).rows.to_h["Place"] }
      assert_equal lesson.location_name, place.call
      lesson.update!(location_detail: "Court 3")
      assert_equal "#{lesson.location_name} · Court 3", place.call
    end

    # Chloe's lesson of Sat 19 Dec, 1 h at S$80.
    test "a lesson cancelled for the weather says what the card pays, and that the hour comes back as credit" do
      { 60 => "Nothing is charged to your card.", 30 => "S$40 is charged to your card.", 0 => "S$80 is charged to your card." }.each do |credit, card|
        Cancellation.transaction(requires_new: true) do
          lesson.reload.update_columns(reserved_credit_minutes: credit)
          cancel("weather")
          assert_equal "Daniel cancelled this lesson for the weather on Sat 12 Dec. #{card} 1 credit refunded", said[/.*refunded/], "#{credit} min of credit"
          raise ActiveRecord::Rollback
        end
      end
    end

    test "once the card has paid for a lesson cancelled for the weather, it says that it did, and to the other parent whose card" do
      cancel("weather")
      CardPayment.create!(lesson: lesson, payer: users(:lisa), payment_card: give_card(users(:lisa)), amount_cents: 8000, charged_cents: 8000,
                          status: "charged", settled_at: now)
      assert_match "12 Dec. S$80 was charged to your card. 1 credit refunded", said
      tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [])
      GuardianLink.create!(parent: tom, learner: lesson.learner)
      assert_match "12 Dec. S$80 was charged to Lisa's card. 1 of Lisa's credits refunded", LessonPage.new(lesson.reload, tom, now: now).intro
    end

    test "a lesson under way at the move that the old app was paid for says so, not a price" do
      price = -> { LessonPage.new(lesson.reload, users(:lisa), now: now).rows.to_h["Price"] }
      assert_equal "S$80", price.call
      lesson.update!(paid_in_old_app: true)
      assert_equal "Paid in the old app", price.call
    end

    test "a lesson that finished in the old app and has no word of its payment never says that nothing was charged" do
      lesson.update_columns(status: "completed")
      payment = -> { LessonPage.new(lesson.reload, users(:lisa), now: now + 10.days).rows.to_h["Payment"] }
      moved = V1Import.create!(v1_table: "bookings", v1_id: SecureRandom.uuid, v2_table: "lessons", v2_id: lesson.id, created_at: lesson.ends_at + 1.day)
      assert_equal "Handled in the old app", payment.call
      moved.update!(created_at: lesson.starts_at - 1.day)
      assert_not_equal "Handled in the old app", payment.call, "taught here"
    end

    test "a lesson cancelled in the old app says who cancelled and when, and nothing of a charge, which v2 doesn't know" do
      V1Import.create!(v1_table: "bookings", v1_id: SecureRandom.uuid, v2_table: "lessons", v2_id: lesson.id, created_at: now + 1.day)
      payment = -> { LessonPage.new(lesson.reload, users(:lisa), now: now + 10.days).rows.to_h["Payment"] }
      { [ "student", users(:lisa) ] => "You cancelled this lesson on Sat 12 Dec.",
        [ "coach", daniel.user ] => "Daniel cancelled this lesson on Sat 12 Dec.",
        [ "no_answer_from_coach", nil ] => "Daniel didn't answer in time." }.each do |(reason, by), words|
        Cancellation.transaction(requires_new: true) do
          lesson.reload
          cancel(reason, cancelled_by: by)
          assert_equal [ words, nil ], [ said, payment.call ]
          raise ActiveRecord::Rollback
        end
      end

      # Its credit went back in the old app: that is known. One cancelled after the move is v2's own.
      Cancellation.transaction(requires_new: true) do
        lesson.reload.update_columns(reserved_credit_minutes: 60)
        cancel("coach", cancelled_by: daniel.user)
        assert_equal "Daniel cancelled this lesson on Sat 12 Dec. 1 credit refunded.", said
        raise ActiveRecord::Rollback
      end
      lesson.reload
      cancel("student", cancelled_by: users(:lisa))
      lesson.cancellation.update_columns(cancelled_at: now + 25.hours)
      assert_equal [ "You cancelled this lesson on Sun 13 Dec. Nothing is charged.", "Nothing charged" ], [ said, payment.call ]
    end

    test "a request says until when the coach can answer: the last of several times, when it offers several" do
      lesson.update_columns(status: "waiting_for_coach", created_at: now)
      assert_match(/\ADaniel has until Sat 19 Dec, 10:00 am to answer\. If someone else/, said)

      [ "2026-12-19 11:00", "2026-12-20 15:00" ].each { lesson.booking_times.create!(starts_at: t(_1), ends_at: t(_1) + 1.hour) }
      assert_match(/\ADaniel has until Sun 20 Dec, 2:00 pm to answer\. Daniel picks one/, said)
    end

    test "a request made within the hour can be answered until the lesson starts" do
      lesson.update_columns(status: "waiting_for_coach", created_at: lesson.starts_at - 20.minutes)
      assert_match(/\ADaniel has until Sat 19 Dec, 11:00 am to answer\./, said)
    end

    test "a lesson of an earlier year says its year; one still to come doesn't" do
      heading = ->(at) { LessonPage.new(lesson, users(:lisa), now: t(at)).heading }
      assert_equal "Sat 19 Dec, 11:00 am", heading.("2026-12-31 23:30")
      assert_equal "Sat 19 Dec 2026, 11:00 am", heading.("2027-01-01 00:30")
      assert_equal "Sat 2 Jan, 11:00 am", LessonPage.new(lessons(:chloe_jan_2), users(:lisa), now: t("2026-12-31 23:30")).heading
    end

    test "every reason a lesson can be cancelled for is said, with what it costs" do
      Cancellation::REASONS.each do |reason|
        Cancellation.transaction(requires_new: true) do
          cancel(reason)
          assert_match(/charged/, said.to_s, reason)
          raise ActiveRecord::Rollback
        end
        lesson.reload
      end
    end

    test "a lesson in the coach's holiday names the holiday, also when it is a week of weekly lessons" do
      travel_to(now) { Holidays::Set.new(daniel, starts_on: Date.new(2026, 12, 18), ends_on: Date.new(2026, 12, 20), now: now).call }
      assert_equal "coach_holiday", lesson.reload.cancellation.reason
      assert_equal "This lesson was cancelled for Daniel's holiday, Fri 18 – Sun 20 Dec. Nothing is charged.", said
    end

    test "back early, less than 24 hours before the lesson: its page doesn't give dates it isn't in, and the week isn't 'away'" do
      travel_to(now) { Holidays::Set.new(daniel, starts_on: Date.new(2026, 12, 16), ends_on: Date.new(2026, 12, 20), now: now).call }
      back = lesson.reload.starts_at - 20.hours
      travel_to(back) { Holidays::Change.new(daniel.coach_holidays.find_by!(starts_on: "2026-12-16"), now: back).call }
      assert_equal "cancelled", lesson.reload.status
      assert_equal "This lesson was cancelled for Daniel's holiday. Nothing is charged.", said
      week = SkippedWeeks.for_user(lesson.payer, now: back).find { _1.starts_at == lesson.starts_at }
      assert_equal "Daniel had planned to be away.", SkippedWeekPage.reason(week, lesson.payer)
    end

    test "a holiday removed since leaves no dates to say" do
      cancel("coach_holiday")
      assert_equal "This lesson was cancelled for Daniel's holiday. Nothing is charged.", said
    end

    test "a week the coach skipped, or whose time was taken, says so" do
      travel_to(now) { Series::SkipWeek.call(lesson.recurring_series, usual_starts_at: lesson.starts_at, reason: "coach", now: now) }
      assert_equal "Daniel skipped this week. Nothing is charged.", said
      SeriesWeek.find_by!(lesson: lesson).update!(reason: "taken")
      assert_equal "Daniel's time was taken. Nothing is charged.", said
    end

    test "a late cancellation says it is charged, unless a promo code took off the whole price" do
      cancel("student", cancelled_by: users(:lisa))
      lesson.cancellation.update_columns(inside_window: true)
      assert_equal "You cancelled this lesson on Sat 12 Dec. It was a late cancellation, so the lesson is charged.", said
      code = PromoCode.create!(code: "SUMMER10", coach_profile: daniel, percent_off: 50)
      lesson.update_columns(promo_code_id: code.id)
      assert_equal "You cancelled this lesson on Sat 12 Dec. It was a late cancellation, so the lesson is charged.", said
      code.update_columns(percent_off: 100)
      assert_equal "You cancelled this lesson on Sat 12 Dec. It was a late cancellation. SUMMER10 took off the whole price, so nothing is charged.", said
      lesson.update_columns(reserved_credit_minutes: 60)
      assert_equal "You cancelled this lesson on Sat 12 Dec. It was a late cancellation, so the lesson is charged.", said, "its credit is used"
    end

    test "a payment that couldn't be held, and the third one that stops the weekly lessons" do
      CardPayment.create!(payer: users(:lisa), lesson: lesson, payment_card: give_card(users(:lisa)), amount_cents: 8000, status: "failed")
      travel_to(now) { Payments::HoldFailed.new(lesson, now: now).call }
      assert_equal "This lesson was cancelled because the payment for it couldn't be held. Nothing is charged.", said
      lesson.cancellation.update_columns(reason: "series_cancelled")
      assert_equal "This lesson was cancelled because the weekly lessons stopped: the payment couldn't be held 3 times. Nothing is charged.", said
    end

    test "cancelled because no card was saved says so" do
      travel_to(now) { Payments::HoldFailed.new(lesson, now: now).call }
      assert_equal "This lesson was cancelled because no card was saved. Nothing is charged.", said
    end

    # The coach's cancelling and what a coach's holiday does say it as the student's own cancelling does, also in
    # the notice, whose words are this page's.
    test "a lesson paid with credit that someone else cancels says the credit went back" do
      give_credit(users(:lisa), 60)
      booked = create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-17 09:00"), ends_at: t("2026-12-17 10:00"))
      travel_to(now) { Lessons::CancelByCoach.new(daniel, booked, reason: "other", note: "Sick", scope: "this_lesson", now: now).call }

      intro = ->(user) { LessonPage.new(booked.reload, user, now: now).intro }
      assert_equal "Daniel cancelled this lesson on Sat 12 Dec. Nothing is charged. 1 credit refunded, 1 left. Daniel's reason: Sick",
                   intro.(users(:lisa))
      tom = User.create!(name: "Tom Moh", email: "tom.moh@example.sg")
      assert_includes intro.(tom), "Nothing is charged. 1 of Lisa's credits refunded."
      CardPayment.create!(payer: users(:lisa), lesson: booked, payment_card: give_card(users(:lisa)), amount_cents: 8000, status: "failed")
      { "coach_no_show" => "This lesson was cancelled because Daniel didn't show up.",
        "coach_holiday" => "This lesson was cancelled for Daniel's holiday.", "week_skipped" => "This week was skipped.",
        "failed_hold" => "This lesson was cancelled because the payment for it couldn't be held.",
        "series_cancelled" => "This lesson was cancelled because the weekly lessons stopped: the payment couldn't be held 3 times." }.each do |reason, why|
        booked.cancellation.update_columns(reason: reason, note: nil)
        assert_equal "#{why} Nothing is charged. 1 credit refunded, 1 left.", intro.(users(:lisa)), reason
      end
    end

    test "a booked lesson says what is held and when it is charged, only once it is held" do
      with_payments do |fake|
        travel_to now do
          give_card(users(:lisa))
          booked = create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-22 15:00"), ends_at: t("2026-12-22 16:00"))
          intro = ->(user = users(:lisa)) { LessonPage.new(booked.reload, user, now: Time.current).intro }
          free = "Free to cancel until Mon 21 Dec, 3:00 pm."
          CardHoldsJob.perform_now
          assert_empty fake.held
          assert_equal "#{free} S$80 is paid by card.", intro.call, "10 days before, nothing is held"

          travel_to t("2026-12-16 15:05")
          CardHoldsJob.perform_now
          assert_equal "#{free} S$80 is held on your card, not taken. It is charged when the lesson ends.", intro.call
          tom = User.create!(name: "Tom Moh", email: "tom.moh@example.sg")
          GuardianLink.create!(parent: tom, learner: learners(:chloe))
          assert_equal "#{free} S$80 is held on Lisa's card, not taken. It is charged when the lesson ends.", intro.call(tom)

          travel_to t("2026-12-21 15:05")
          assert_equal "S$80 is held on your card, not taken. It is charged when the lesson ends.", intro.call, "too late to cancel free"
          travel_to t("2026-12-16 15:05")

          booked.update!(reserved_credit_minutes: 30)
          assert_equal "#{free} S$80 is held on your card, not taken. S$40 is charged when the lesson ends and the rest goes back to your card.", intro.call
          booked.update!(reserved_credit_minutes: 0, ends_at: t("2026-12-22 16:30"))
          assert_equal free, intro.call, "longer now: the hold for it is still to come"

          # Nothing is charged while a report that the coach didn't show up waits, also once the lesson ended.
          booked.update!(ends_at: t("2026-12-22 16:00"))
          travel_to t("2026-12-22 15:30")
          assert_includes intro.call, "S$80 is held on your card, not taken. It is charged when the lesson ends."
          NoShows::Report.new(users(:lisa), booked, now: Time.current).call
          assert_includes intro.call, "S$80 is held on your card, not taken."
          assert_not_includes intro.call, "charged when the lesson ends"
          travel_to t("2026-12-22 16:10")
          CardChargesJob.perform_now
          assert_equal "confirmed", booked.reload.status
          assert_not_includes intro.call.to_s, "charged when the lesson ends"
        end
      end
    end

    test "a lesson more than 6 days ahead says what the card pays, asked for or booked, and nothing when it pays nothing" do
      booked = create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-22 15:00"), ends_at: t("2026-12-22 16:00"))
      by_card = ->(at = now) { LessonPage.new(booked.reload, users(:lisa), now: at).intro[/\S+ is paid by card\./] }
      assert_nil by_card.call, "payments are off"

      with_payments do
        assert_nil by_card.call, "booked before payments were on: nothing is ever taken for it"
        give_card(users(:lisa))
        assert_equal "S$80 is paid by card.", by_card.call
        assert_nil by_card.call(t("2026-12-16 15:00")), "from 6 days before, it is what the hold says"

        booked.update!(surcharge_cents: 1500)
        assert_equal "S$95 is paid by card.", by_card.call, "with the distance charge"
        booked.update!(reserved_credit_minutes: 60)
        assert_equal "S$15 is paid by card.", by_card.call, "credit never pays the distance charge"
        booked.update!(surcharge_cents: 0)
        assert_nil by_card.call, "credit pays for all of it"
        booked.update!(reserved_credit_minutes: 30)
        assert_equal "S$40 is paid by card.", by_card.call
        booked.update!(reserved_credit_minutes: 0, promo_code: PromoCode.create!(code: "HALF50", percent_off: 50))
        assert_equal "S$40 is paid by card.", by_card.call, "with a promo code"

        booked.update!(status: "waiting_for_coach", promo_code: nil)
        assert_equal "S$80 is paid by card.", by_card.call, "Daniel hasn't answered yet"
        booked.update!(status: "confirmed", paid_in_old_app: true)
        assert_nil by_card.call, "paid in the old app"
        booked.update!(status: "declined", paid_in_old_app: false)
        assert_nil by_card.call
      end
    end

    # Sarah has 1 h left of Daniel's 2 hours for S$160, and asks for 2 h on 21 Dec and 2 h on 23 Dec.
    def asks_with_the_last_hour(renews:)
      with_payments do |fake|
        travel_to now
        sarah = users(:sarah_koh)
        give_card(sarah)
        package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 2, price_cents: 16_000)
        Packages::Buy.new(PackageLink.create!(coach_profile: daniel, package: package), sarah, now: now, auto_renew: renews).call
        create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-20 15:00"), ends_at: t("2026-12-20 16:00"))
        first, second = %w[21 23].map do |day|
          create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-#{day} 15:00"), ends_at: t("2026-12-#{day} 17:00"), status: "waiting_for_coach")
        end
        fake.captured.clear
        yield first, second, ->(lesson) { LessonPage.new(lesson.reload, sarah, now: now).intro[/\S+ is paid by card\./] }, fake
      end
    end

    def accept(lesson) = perform_enqueued_jobs { Requests::AcceptBooking.new(daniel, lesson.reload, now: now).call }

    test "the card isn't named for what a package that renews once Daniel accepts pays, only for what credit never pays" do
      asks_with_the_last_hour(renews: true) do |first, second, by_card, fake|
        assert_equal [ nil, nil ], [ first, second ].map(&by_card), "asked for"
        second.update!(surcharge_cents: 1500, reserved_credit_minutes: 120)
        assert_equal "S$15 is paid by card.", by_card.(second), "credit never pays a distance charge"
        second.update!(surcharge_cents: 0, reserved_credit_minutes: 0)

        accept(second)
        assert_nil by_card.(second), "booked, while the first still holds the last hour"
        accept(first)
        assert_equal [ 16_000, 16_000 ], fake.captured.map(&:last), "the package, twice, and no lesson"
        assert_equal [ 120, 120 ], [ first, second ].map { _1.reload.reserved_credit_minutes }
        assert_equal [ nil, nil ], [ first, second ].map(&by_card), "booked"
      end
    end

    test "the card is named beside a package that doesn't renew, before and after Daniel accepts" do
      asks_with_the_last_hour(renews: false) do |first, second, by_card, fake|
        2.times do
          assert_equal [ "S$80 is paid by card.", "S$160 is paid by card." ], [ first, second ].map(&by_card)
          [ first, second ].each { accept(_1) if _1.reload.status == "waiting_for_coach" }
        end
        assert_empty fake.captured
      end
    end

    test "cancelled free, the money held is said to be let go, before and after, and the other parent reads whose card" do
      with_payments do |fake|
        lisa = users(:lisa)
        tom = User.create!(name: "Tom Moh", email: "tom.moh@example.sg")
        GuardianLink.create!(parent: tom, learner: learners(:chloe))
        travel_to t("2026-12-16 15:05") do
          give_card(lisa)
          booked = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-22 15:00"), ends_at: t("2026-12-22 16:00"))
          cost = ->(user) { CancelPage.new(booked.reload, scope: "this_lesson", now: Time.current, user: user).intro_lines.first }
          intro = ->(user) { LessonPage.new(booked.reload, user, now: Time.current).intro }
          assert_equal "Nothing is charged.", cost.(lisa), "nothing is held yet"
          CardHoldsJob.perform_now
          assert_equal "Nothing is charged. The S$80 held on your card is let go.", cost.(lisa)
          assert_equal "Nothing is charged. The S$80 held on Lisa's card is let go.", cost.(tom)

          Lessons::CancelByStudent.new(lisa, booked.reload, scope: "this_lesson", now: Time.current).call
          assert_equal "You cancelled this lesson on Wed 16 Dec. Nothing is charged. The S$80 held on your card is let go.", intro.(lisa)
          travel 5.minutes
          CardHoldsJob.perform_now
          assert_equal [ booked.card_payments.sole.intent_id ], fake.released
          assert_equal "You cancelled this lesson on Wed 16 Dec. Nothing is charged. The S$80 held on your card was let go.", intro.(lisa)
          assert_equal "Lisa cancelled this lesson on Wed 16 Dec. Nothing is charged. The S$80 held on Lisa's card was let go.", intro.(tom)

          # A hold let go before the cancelling isn't part of it, nor is one Airwallex may have taken.
          hold = booked.card_payments.sole
          hold.update!(settled_at: booked.cancellation.cancelled_at - 1.minute)
          assert_equal "You cancelled this lesson on Wed 16 Dec. Nothing is charged.", intro.(lisa)
          hold.update!(status: "held", settled_at: nil, charged_cents: 8000)
          assert_equal "You cancelled this lesson on Wed 16 Dec. HiCoach is still checking the payment.", intro.(lisa)
        end
      end
    end

    test "a booked lesson says so to the one who must book the court, until it starts" do
      booked = create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-22 15:00"), ends_at: t("2026-12-22 16:00"), court_booker: "student")
      intro = ->(user, at) { LessonPage.new(booked.reload, user, now: at).intro }
      assert_equal "Free to cancel until Mon 21 Dec, 3:00 pm. You book the court.", intro.(users(:lisa), now)
      assert_equal "You book the court.", intro.(users(:lisa), t("2026-12-22 14:59"))
      assert_nil intro.(users(:lisa), t("2026-12-22 15:00"))
      booked.update!(court_booker: "coach")
      assert_equal "Free to cancel until Mon 21 Dec, 3:00 pm.", intro.(users(:lisa), now)
    end

    test "a lesson link nobody answered, or whose time someone else took" do
      cancel("no_answer_from_student")
      assert_equal "Nobody accepted this lesson before it ended. Nothing is charged.", said
      assert_equal "Not booked", LessonPage.new(lesson.reload, users(:lisa), now: now).status_word
      lesson.cancellation.update_columns(reason: "another_booking_accepted")
      assert_equal "This time was taken first. Nothing is charged.", said
    end

    test "a booking turned down because someone else's was accepted says so" do
      asked = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"), status: "waiting_for_coach")
      Requests::DeclineCompeting.call(daniel, starts_at: asked.starts_at, ends_at: asked.ends_at, except: nil, now: now)
      assert_equal "declined", asked.reload.status
      assert_equal "This time was taken first. Nothing is charged.", LessonPage.new(asked, asked.payer, now: now).intro
    end
  end
end
