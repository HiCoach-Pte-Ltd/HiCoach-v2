require "test_helper"

# Waits for Joshua, M145: credit for weather comes once the lesson it is for is paid. Sarah's lesson with Daniel is
# on Tue 15 Dec, 10 to 11 am, for S$80. Her bank drops the hold the afternoon before and the card is declined.
module Credits
  class AfterPaymentTest < ActiveJob::TestCase
    def sarah = users(:sarah_koh)
    def daniel = coach_profiles(:daniel)
    def booked = @booked ||= create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
    def holds_at(time) = travel_to(t(time)) { CardHoldsJob.perform_now }
    def charges_at(time) = travel_to(t(time)) { CardChargesJob.perform_now }

    def drop_hold(fake, at)
      payment = booked.card_payments.find_by!(status: "held")
      fake.intent_becomes(payment.intent_id, "CANCELLED")
      Payments::Sync.new(payment, now: t(at)).call
      fake.decline_with = "issuer_declined"
    end

    def held
      give_card(sarah)
      booked
      holds_at("2026-12-12 08:45")
    end

    def lose_hold(fake)
      held
      drop_hold(fake, "2026-12-14 15:00")
      holds_at("2026-12-14 15:05")
      assert booked.reload.lost_hold
    end

    def rained_off(lesson = booked, at: "2026-12-15 08:30")
      travel_to(t(at)) { Lessons::CancelByCoach.new(daniel, Lesson.find(lesson.id), reason: "weather", scope: "this_lesson", now: Time.current).call }
    end

    def stopped_at(time)
      travel_to(t(time)) { Weather::Report.new(daniel, Lesson.find(booked.id), stopped_at: Time.current, now: Time.current).call }
    end

    # Sarah's card is declined for the weather cancellation: S$80 is owed.
    def owed_after_rain(fake)
      lose_hold(fake)
      rained_off
      charges_at("2026-12-15 08:35")
      assert_equal 8000, owed.amount_cents
    end

    def owed = UnpaidCharge.find_by!(lesson: booked)
    def credit(at) = Credits.balance(payer_id: sarah.id, coach_profile_id: daniel.id, sport_id: booked.sport_id, now: t(at)).minutes
    def batches = CreditBatch.where(lesson: booked).pluck(:source, :minutes)
    def pay_at(time) = travel_to(t(time)) { Payments::Unpaid.pay(sarah, now: Time.current) }

    def says(at, user: sarah)
      travel_to(t(at)) do
        page = Student::LessonPage.new(Lesson.find(booked.id), user, now: Time.current)
        [ page.weather_line, page.intro ].compact.join(" ")
      end
    end

    def approver
      users(:lisa).tap { |staff| StaffMember.create!(email: "lisa@hicoach.app", user: staff, approves_payouts: true) unless StaffMember.approves_payouts?(staff) }
    end

    test "nothing comes while the card's money is lost or owed, and it comes once when the card is fixed" do
      with_payments do |fake|
        lose_hold(fake)
        rained_off
        assert_equal 0, credit("2026-12-15 08:31")
        assert_includes says("2026-12-15 08:31"), "S$80 isn't paid yet. Once it is, you get 1 credit for booked or new lessons with Daniel."

        charges_at("2026-12-15 08:35")
        assert_equal [ 8000, [] ], [ owed.amount_cents, batches ]
        assert_includes says("2026-12-15 09:00"), "It is charged. S$80 isn't paid yet. Once it is, you get 1 credit for booked or new lessons with Daniel."

        fake.decline_with = nil
        pay_at("2026-12-20 09:00")
        assert owed.paid?
        assert_equal [ [ "weather", 60 ] ], batches
        assert_equal 60, credit("2026-12-20 09:01")
        assert_equal Credits.given_back_expires_on(t("2026-12-20 09:00")), CreditBatch.find_by!(lesson: booked).expires_on
        assert_includes says("2026-12-20 09:01"), "S$80 was charged to your card. 1 credit refunded, 1 left for booked or new lessons with Daniel."

        pay_at("2026-12-20 09:05")
        travel_to(t("2026-12-20 09:06")) { Settle.new(Lesson.find(booked.id), now: Time.current).call }
        assert_equal [ [ "weather", 60 ] ], batches
      end
    end

    test "what she owes for another lesson isn't the sum she reads this credit waits for" do
      with_payments do |fake|
        other = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-08 10:00"), ends_at: t("2026-12-08 11:00"), status: "completed")
        UnpaidCharge.create!(lesson: other, payer: sarah, amount_cents: 6500, reason: "declined")
        owed_after_rain(fake)
        assert_includes says("2026-12-15 09:00"), "S$80 isn't paid yet. Once it is, you get 1 credit"
      end
    end

    test "a card that says no again brings nothing" do
      with_payments do |fake|
        owed_after_rain(fake)
        pay_at("2026-12-20 09:00")
        assert_not owed.paid?
        assert_empty batches
      end
    end

    test "a card that works again at the charge pays, and the credit comes with it" do
      with_payments do |fake|
        lose_hold(fake)
        rained_off
        assert_empty batches
        fake.decline_with = nil
        charges_at("2026-12-15 08:35")
        assert_nil UnpaidCharge.find_by(lesson: booked)
        assert_equal [ [ "weather", 60 ] ], batches
      end
    end

    test "a lesson whose money is held gives the credit at once, as before" do
      with_payments do
        held
        rained_off
        assert_equal 60, credit("2026-12-15 08:31")
        charges_at("2026-12-15 08:35")
        assert_equal [ [ "weather", 60 ] ], batches
      end
    end

    { "hicoach" => [ 7612 ], "coach" => [] }.each do |to, earned|
      test "staff marking it paid to the #{to} brings the credit once" do
        with_payments do |fake|
          owed_after_rain(fake)
          travel_to(t("2026-12-16 09:00")) { Payments::Unpaid.mark_paid(owed, to: to, by: approver, now: Time.current) }
          assert_equal [ [ [ "weather", 60 ] ], earned ], [ batches, daniel.coach_earnings.where(lesson: booked).pluck(:amount_cents) ]
        end
      end
    end

    test "a debt HiCoach lets go brings no credit: nothing was paid" do
      with_payments do |fake|
        owed_after_rain(fake)
        disagreement = travel_to(t("2026-12-15 12:00")) do
          Disagreements::Write.new(Lesson.find(booked.id), user: sarah, side: "student", text: "It didn't rain.", now: Time.current).call
        end
        travel_to(t("2026-12-15 15:00")) do
          Disagreements::Decide.new(disagreement, choice: "refunded-60", decision: "The photos show it.", by: approver, now: Time.current).call
        end
        assert_equal [ UnpaidCharge::NOBODY, [], 0 ], [ owed.paid_to, batches, credit("2026-12-15 15:01") ]
        assert_no_match(/isn't paid yet/, says("2026-12-15 15:01"))
      end
    end

    test "HiCoach paying the coach doesn't bring it: the student still owes" do
      with_payments do |fake|
        owed_after_rain(fake)
        travel_to(t("2026-12-16 09:00")) { Payments::Unpaid.cover(owed, by: approver, now: Time.current) }
        assert_empty batches
      end
    end

    test "a lesson stopped halfway gives the time not played once it is paid" do
      with_payments do |fake|
        lose_hold(fake)
        stopped_at("2026-12-15 10:30")
        assert_empty batches
        assert_includes says("2026-12-15 10:31"), "30 min played. S$80 isn't paid yet. Once it is, you get 0.5 credits for booked or new lessons with Daniel."
        report = WeatherReport.find_by!(lesson: booked)
        assert_equal "Weather stopped play at 10:30 am: 30 min played. Sarah gets 0.5 credits once the lesson is paid.",
                     Coach::LessonDetailLines.weather(report, payer: "Sarah")

        charges_at("2026-12-15 11:01")
        assert_equal [ 8000, [] ], [ owed.amount_cents, batches ]
        fake.decline_with = nil
        pay_at("2026-12-16 09:00")
        assert_equal [ [ "weather", 30 ] ], batches
      end
    end

    # The money was held when it rained, so the credit was given, and went to Sarah's next lesson. Then the hold was gone.
    test "credit a booked lesson has taken stays with it, and only the rest waits" do
      with_payments do |fake|
        held
        soon = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 10:30"))
        rained_off
        assert_equal 30, soon.reload.reserved_credit_minutes
        fake.intent_becomes(booked.card_payments.find_by!(status: "held").intent_id, "CANCELLED")
        fake.decline_with = "issuer_declined"
        charges_at("2026-12-15 08:35")

        assert_equal 8000, owed.amount_cents
        assert_equal [ [ [ "weather", 30 ] ], 30, 0 ], [ batches, soon.reload.reserved_credit_minutes, credit("2026-12-15 08:36") ]
        assert_match(/0\.5 credits refunded.* for booked or new lessons with Daniel\. S\$80 isn't paid yet\. Once it is, you get 0\.5 credits more for booked or new lessons with Daniel\./,
                     says("2026-12-15 08:36"))

        fake.decline_with = nil
        pay_at("2026-12-15 09:00")
        assert_equal [ [ [ "weather", 60 ] ], 30 ], [ batches, credit("2026-12-15 09:01") ]
      end
    end

    # The money was held when it rained, so the credit went to Sarah's next lesson with Daniel. Then the card failed.
    def lent(fake, *starts, minutes: 60)
      held
      lessons = starts.map { |at| create_confirmed(learner: :sarah_koh, starts_at: t(at), ends_at: t(at) + minutes.minutes) }
      rained_off
      fails(fake) if fake
      lessons.each { assert_equal minutes, _1.reload.reserved_credit_minutes }
      lessons
    end

    def fails(fake, at: "2026-12-15 08:35")
      fake.intent_becomes(booked.card_payments.find_by!(status: "held").intent_id, "CANCELLED")
      fake.decline_with = "issuer_declined"
      2.times { charges_at(at) }
      assert_equal 8000, owed.amount_cents
    end

    def cancel_by_student(lesson)
      Lessons::CancelByStudent.new(sarah, Lesson.find(lesson.id), scope: "this_lesson", now: Time.current).call
    end

    def cancel_by_coach(lesson)
      Lessons::CancelByCoach.new(daniel, Lesson.find(lesson.id), reason: "other", note: "The court is closed", scope: "this_lesson", now: Time.current).call
    end

    def coach_sets_a_holiday(lesson)
      Holidays::Set.new(daniel, starts_on: lesson.starts_at.to_date, ends_on: lesson.starts_at.to_date, now: Time.current).call
    end

    def coach_is_removed(_lesson)
      Admin::CoachRemovals.remove(daniel, reason: "Stopped answering students", by: approver, now: Time.current)
    end

    def paid_later(fake, at)
      fake.decline_with = nil
      2.times { pay_at(at) }
      assert owed.paid?
    end

    def page_of(lesson, at) = travel_to(t(at)) { Student::LessonPage.new(Lesson.find(lesson.id), sarah, now: Time.current) }

    %i[cancel_by_student cancel_by_coach coach_sets_a_holiday coach_is_removed].each do |cancel|
      test "#{cancel}: a lesson paid with that credit gives it up, so it is taken back, and comes once when the S$80 is paid" do
        with_payments do |fake|
          soon = lent(fake, "2026-12-23 10:00").sole
          travel_to(t("2026-12-15 12:00")) do
            assert_equal "Nothing is charged.", Student::CancelPage.new(soon, scope: "this_lesson", now: Time.current).send(:cost_line, soon) if cancel == :cancel_by_student
            send(cancel, soon)
          end
          travel_to(t("2026-12-15 12:01")) do
            2.times { [ CardHoldsJob, CardChargesJob ].each(&:perform_now) }
            2.times { WeatherCreditJob.perform_now(booked.id) }
          end
          assert_equal [ 0, [], 0 ], [ credit("2026-12-15 12:02"), batches, soon.reload.reserved_credit_minutes ]
          assert_no_match(/refunded/, page_of(soon, "2026-12-15 12:02").intro.to_s)

          paid_later(fake, "2026-12-16 09:00")
          assert_equal [ [ [ "weather", 60 ] ], 60 ], [ batches, credit("2026-12-16 09:01") ]
        end
      end
    end

    test "half of it was used: that half stays used, and the other is taken back" do
      with_payments do |fake|
        taught, later = lent(fake, "2026-12-16 10:00", "2026-12-23 10:00", minutes: 30)
        charges_at("2026-12-16 10:31")
        assert_equal "completed", taught.reload.status
        travel_to(t("2026-12-16 12:00")) { cancel_by_student(later) }
        assert_equal [ [ [ "weather", 30 ] ], 0, 0 ], [ batches, credit("2026-12-16 12:01"), later.reload.reserved_credit_minutes ]

        paid_later(fake, "2026-12-17 09:00")
        assert_equal [ [ [ "weather", 60 ] ], 30 ], [ batches, credit("2026-12-17 09:01") ]
      end
    end

    test "the next lesson is made shorter: the part it gives up is taken back" do
      with_payments do |fake|
        soon = lent(fake, "2026-12-23 10:00").sole
        travel_to(t("2026-12-15 12:00")) { soon.reload.move_to!(soon.starts_at, soon.starts_at + 30.minutes) }
        assert_equal [ 30, [ [ "weather", 30 ] ], 0 ], [ soon.reload.reserved_credit_minutes, batches, credit("2026-12-15 12:01") ]
        paid_later(fake, "2026-12-16 09:00")
        assert_equal 30, credit("2026-12-16 09:01")
      end
    end

    test "30 min of credit and S$40 by card: the whole 1 credit waits for the S$40" do
      with_payments do |fake|
        travel_to(t("2026-12-11 09:00")) { give_credit(sarah, 30) }
        travel_to(t("2026-12-11 09:01")) { Settle.new(booked, now: Time.current).call }
        lose_hold(fake)
        rained_off
        charges_at("2026-12-15 08:35")
        assert_equal [ 4000, 0 ], [ owed.amount_cents, credit("2026-12-15 08:36") ]
        assert_includes says("2026-12-15 08:36"), "S$40 isn't paid yet. Once it is, you get 1 credit for booked or new lessons with Daniel."
        paid_later(fake, "2026-12-16 09:00")
        assert_equal 60, credit("2026-12-16 09:01")
      end
    end

    test "1 hour of credit and a S$15 distance charge, stopped halfway: 0.5 credits wait for the S$15" do
      with_payments do |fake|
        travel_to(t("2026-12-11 09:00")) { give_credit(sarah, 60) }
        booked.update!(surcharge_cents: 1500)
        travel_to(t("2026-12-11 09:01")) { Settle.new(booked, now: Time.current).call }
        lose_hold(fake)
        stopped_at("2026-12-15 10:30")
        charges_at("2026-12-15 11:01")
        assert_equal [ 1500, 0 ], [ owed.amount_cents, credit("2026-12-15 11:02") ]
        assert_includes says("2026-12-15 11:02"), "S$15 isn't paid yet. Once it is, you get 0.5 credits for booked or new lessons with Daniel."
        paid_later(fake, "2026-12-16 09:00")
        assert_equal 30, credit("2026-12-16 09:01")
      end
    end

    test "paid before the next lesson is cancelled: the credit comes back as any does" do
      with_payments do |fake|
        soon = lent(fake, "2026-12-23 10:00").sole
        paid_later(fake, "2026-12-15 11:00")
        travel_to(t("2026-12-15 12:00")) { cancel_by_student(soon) }
        assert_equal [ [ [ "weather", 60 ] ], 60 ], [ batches, credit("2026-12-15 12:01") ]
      end
    end

    test "the next lesson was cancelled before the card failed, and is booked again after: no credit pays for it" do
      with_payments do |fake|
        soon = lent(nil, "2026-12-23 10:00").sole
        travel_to(t("2026-12-15 08:32")) { cancel_by_student(soon) }
        assert_equal 60, credit("2026-12-15 08:33")
        fails(fake)
        assert_equal [ 0, [], 0 ], [ credit("2026-12-15 08:36"), batches, soon.reload.reserved_credit_minutes ]
        # As when a holiday is removed (StudentHolidays::Change).
        travel_to(t("2026-12-15 09:00")) do
          soon.cancellation.destroy!
          soon.reload.update!(status: "confirmed")
        end
        assert_equal 8000, Lessons::Payment.new(soon.reload, now: t("2026-12-15 09:01")).card_cents
      end
    end

    test "rain again: the credit for the lesson that credit paid for waits for the same S$80" do
      with_payments do |fake|
        soon = lent(fake, "2026-12-16 10:00").sole
        travel_to(t("2026-12-16 08:29")) do
          said = Cancellations::OutcomeLines.for(lesson: soon, decision: Cancellations::Rules.decide(lesson: soon, kind: "coach_weather", now: Time.current),
                                                 payment: Lessons::Payment.new(soon, now: Time.current), coach_connected: false, student_connected: false, google: false).join(" ")
          assert_includes said, "Sarah gets 1 h of credit back for this weather cancellation once the lesson on Tue 15 Dec is paid."
          assert_includes Student::WeatherPage.new(soon, now: Time.current).intro_lines.join(" "), "comes back as credit for booked or new lessons with Daniel once the lesson on Tue 15 Dec is paid."
        end
        rained_off(soon, at: "2026-12-16 08:30")
        charges_at("2026-12-16 08:35")
        assert_equal [ 60, 0 ], [ CreditBatch.where(payer: sarah).sum(:minutes), credit("2026-12-16 08:36") ]
        assert_includes page_of(soon, "2026-12-16 08:36").intro, "It is charged. S$80 for the lesson on Tue 15 Dec isn't paid yet. Once it is, you get 1 credit for booked or new lessons with Daniel."

        paid_later(fake, "2026-12-20 09:00")
        assert_equal 60, credit("2026-12-20 09:01")
        assert_equal Credits.given_back_expires_on(t("2026-12-20 09:00")), CreditBatch.find_by!(lesson: soon).expires_on
      end
    end

    test "rain again before the card failed: the second credit is taken back too" do
      with_payments do |fake|
        soon = lent(nil, "2026-12-15 11:00").sole
        rained_off(soon, at: "2026-12-15 09:01")
        assert_equal 60, credit("2026-12-15 09:02")
        fails(fake, at: "2026-12-15 09:05")
        assert_equal 0, credit("2026-12-15 09:06")
        paid_later(fake, "2026-12-16 09:00")
        assert_equal 60, credit("2026-12-16 09:01")
      end
    end

    # Weather stops the 10 am lesson at 10:30. Its 30 min go to the 12 noon one, which is called off at 10:40, and that one's
    # hour goes to the 10 am lesson, still running. Each is paid with the other's credit, and S$40 by card.
    def each_pays_the_other
      give_card(sarah)
      noon = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 12:00"), ends_at: t("2026-12-15 13:00"))
      booked
      holds_at("2026-12-14 09:05")
      stopped_at("2026-12-15 10:30")
      rained_off(noon, at: "2026-12-15 10:40")
      assert_equal [ 60, 30 ], [ booked, noon ].map { _1.reload.reserved_credit_minutes }
      noon
    end

    test "two lessons that pay for each other with their weather credit: S$40 is charged, and both credits are used once" do
      with_payments do |fake|
        noon = each_pays_the_other
        2.times { charges_at("2026-12-15 11:05") }
        assert_equal [ %w[completed cancelled], [ 4000 ] ], [ [ booked, noon ].map { _1.reload.status }, fake.captured.map(&:last) ]
        assert_equal [ [ 30, 60 ], 0, 0 ], [ CreditBatch.where(lesson: [ booked, noon ]).pluck(:minutes).sort, credit("2026-12-15 11:06"), UnpaidCharge.count ]
      end
    end

    test "two lessons that pay for each other, and the card says no to the S$40: only that is owed, and paid once" do
      with_payments do |fake|
        noon = each_pays_the_other
        fake.intent_becomes(noon.card_payments.find_by!(status: "held").intent_id, "CANCELLED")
        fake.decline_with = "issuer_declined"
        2.times { charges_at("2026-12-15 11:05") }
        assert_equal [ [ noon.id, 4000 ] ], UnpaidCharge.owing.pluck(:lesson_id, :amount_cents)
        assert_match "0.5 credits refunded, 0 left", page_of(booked, "2026-12-15 11:10").weather_line
        assert_match "1 credit refunded, 0 left", page_of(noon, "2026-12-15 11:10").intro

        fake.decline_with = nil
        2.times { pay_at("2026-12-15 12:00") }
        assert_equal [ [ 4000 ], 0 ], [ fake.captured.map(&:last), UnpaidCharge.owing.count ]
        assert_equal [ [ 30, 60 ], 0 ], [ CreditBatch.where(lesson: [ booked, noon ]).pluck(:minutes).sort, credit("2026-12-15 12:01") ]
      end
    end

    def give_back(minutes, at) = travel_to(t(at)) { Waivers::Set.new(daniel, Lesson.find(booked.id), minutes: minutes, now: Time.current).call }

    def can_give_back?(at)
      travel_to(t(at)) { Coach::LessonDetails.new(daniel, Lesson.find(booked.id), now: Time.current).call.to_json.include?('"waive"') }
    end

    test "Daniel can't give more back while the lesson isn't paid, and can once it is; what he gave before stays" do
      with_payments do |fake|
        held
        stopped_at("2026-12-15 10:30")
        give_back(10, "2026-12-15 10:31")
        drop_hold(fake, "2026-12-15 10:40")
        charges_at("2026-12-15 11:01")
        assert_equal [ 8000, [ [ "waiver", 10 ] ] ], [ owed.amount_cents, batches ]

        assert_not can_give_back?("2026-12-15 11:05")
        assert_equal Copy.refusal("not_waivable"), assert_raises(Requests::Refused) { give_back(30, "2026-12-15 11:05") }.message
        fake.decline_with = nil
        pay_at("2026-12-16 09:00")
        assert can_give_back?("2026-12-16 09:01")
        give_back(30, "2026-12-16 09:01")
        assert_equal [ [ "waiver", 30 ], [ "weather", 30 ] ], batches.sort
      end
    end

    test "nor for a late cancellation that isn't paid" do
      with_payments do |fake|
        lose_hold(fake)
        travel_to(t("2026-12-15 08:30")) { Lessons::CancelByStudent.new(sarah, Lesson.find(booked.id), scope: "this_lesson", now: Time.current).call }
        assert_not can_give_back?("2026-12-15 08:31")
        charges_at("2026-12-15 08:35")
        assert_raises(Requests::Refused) { give_back(60, "2026-12-15 08:40") }
        fake.decline_with = nil
        pay_at("2026-12-16 09:00")
        give_back(60, "2026-12-16 09:01")
        assert_equal [ [ "waiver", 60 ] ], batches
      end
    end

    test "a renewed package's credit that pays the lesson brings it too" do
      with_payments do |fake|
        owed_after_rain(fake)
        fake.decline_with = nil
        travel_to(t("2026-12-16 09:00")) do
          package = Package.create!(coach_profile: daniel, sport: booked.sport, hours: 10, price_cents: 95_500)
          owed.update_columns(paid_at: Time.current)   # a package can't be bought while something is owed; a renewal can
          purchase = Packages::Buy.new(PackageLink.create!(coach_profile: daniel, package: package), sarah, now: Time.current).call
          owed.update_columns(paid_at: nil)
          Packages::PayOwed.call(purchase, now: Time.current)
        end
        assert_equal [ UnpaidCharge::CREDIT, [ [ "weather", 60 ] ] ], [ owed.paid_to, batches ]
        assert_equal 600, credit("2026-12-16 09:01")
      end
    end

    test "the email about what is owed says the credit comes with it" do
      with_payments do |fake|
        owed_after_rain(fake)
        note = Notification.where(user: sarah, kind: "lesson_unpaid").sole
        travel_to(t("2026-12-15 08:36")) do
          assert_includes Emails::Urgent.message(note).lines, "Once it's paid, you get 1 h of credit for the weather, for booked or new lessons with Daniel."
        end
      end
    end

    test "credit that can't be given never undoes the payment, and is tried again" do
      with_payments do |fake|
        owed_after_rain(fake)
        fake.decline_with = nil
        AfterPayment.stub(:settle, ->(_) { raise "no" }) { assert_enqueued_with(job: WeatherCreditJob) { pay_at("2026-12-20 09:00") } }
        assert_equal [ true, [] ], [ owed.paid?, batches ]
        perform_enqueued_jobs(only: WeatherCreditJob)
        assert_equal [ [ "weather", 60 ] ], batches
      end
    end
  end
end
