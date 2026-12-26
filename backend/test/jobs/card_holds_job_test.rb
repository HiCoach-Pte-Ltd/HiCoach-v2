require "test_helper"
require "fugit"

class CardHoldsJobTest < ActiveJob::TestCase
  def now = t("2026-12-12 08:45")
  def sarah = users(:sarah_koh)

  def lesson(starts_at: t("2026-12-15 10:00"), **attributes)
    create_confirmed(learner: :sarah_koh, starts_at: starts_at, ends_at: starts_at + 1.hour, **attributes)
  end

  def run_job = travel_to(now) { CardHoldsJob.perform_now }

  # 24 hours before the lesson of Tue 15 Dec, 10 am.
  def day_before = t("2026-12-14 10:00")

  test "with payments off it does nothing" do
    give_card(sarah)
    lesson
    run_job
    assert_equal 0, CardPayment.count
  end

  test "a finished run is recorded for the admin panel's warning; with payments off nothing is" do
    run_job
    assert_nil JobRun.finished_at(CardHoldsJob::RUN_NAME)
    with_payments do
      run_job
      assert_equal now, JobRun.finished_at(CardHoldsJob::RUN_NAME)
      travel_to(now + 5.minutes) { CardHoldsJob.perform_now }
      assert_equal [ now + 5.minutes ], JobRun.where(name: CardHoldsJob::RUN_NAME).pluck(:finished_at)
    end
  end

  test "lessons within 6 days get their hold; later ones and those paid with credits don't" do
    give_card(sarah)
    near = lesson
    far = lesson(starts_at: t("2026-12-19 10:00"))
    credits = lesson(starts_at: t("2026-12-16 10:00"), reserved_credit_minutes: 60)
    with_payments do |fake|
      run_job
      assert_equal [ near ], CardPayment.all.map(&:lesson)
      assert_equal [ "held", 8000 ], [ near.card_payments.sole.status, near.card_payments.sole.amount_cents ]
      assert_equal 1, fake.held.size

      # A second run holds nothing twice.
      run_job
      assert_equal 1, fake.held.size
    end
    assert_equal %w[confirmed confirmed confirmed], [ near, far, credits ].map { _1.reload.status }
  end

  test "while staff have stopped the cards a cancelled lesson's hold is let go, and no other is placed" do
    give_card(sarah)
    kept, called_off = lesson, lesson(starts_at: t("2026-12-16 10:00"))
    with_payments do |fake|
      run_job
      Pause.create!(reason: "Wrong amounts", cards_stopped: true, started_at: now)
      travel_to(now) { Lessons::CancelByStudent.new(sarah, called_off, scope: "this_lesson", now: now).call }
      assert_equal "held", called_off.card_payments.sole.status
      new_one = lesson(starts_at: t("2026-12-17 10:00"))
      run_job
      assert_equal %w[held released], [ kept, called_off ].map { _1.reload.card_payments.sole.status }
      assert_empty new_one.card_payments
      assert_empty fake.captured
    end
  end

  test "a lesson whose hold fails for no known reason is reported and left for the next run, and the next lesson is held" do
    give_card(sarah)
    bad, good = [ lesson, lesson(starts_at: t("2026-12-16 10:00")) ].sort_by(&:id)
    with_payments do |fake|
      place = Payments::PlaceHold.method(:new)
      failing = ->(about, **with) { about == bad ? raise(KeyError) : place.call(about, **with) }
      reports = Payments::PlaceHold.stub(:new, failing) { capture_error_reports(KeyError) { run_job } }
      assert_equal [ "Lesson #{bad.id}" ], reports.map { _1.context[:lesson_not_held] }
      assert_equal [ %w[confirmed confirmed], [ good ] ], [ [ bad, good ].map { _1.reload.status }, CardPayment.all.map(&:lesson) ]

      run_job
      assert_equal [ "held", 2 ], [ bad.card_payments.sole.status, fake.held.size ], "the next run holds it, and nothing twice"
    end
  end

  test "a hold that can't be let go for no known reason is reported, and the next one is let go" do
    give_card(sarah)
    booked = [ lesson, lesson(starts_at: t("2026-12-16 10:00")) ]
    with_payments do |fake|
      run_job
      booked.each { _1.update_columns(status: "declined") }
      bad, good = CardPayment.all.sort_by(&:id)
      release = Payments::ReleaseHold.method(:new)
      failing = ->(payment, **with) { payment == bad ? raise(KeyError) : release.call(payment, **with) }
      reports = Payments::ReleaseHold.stub(:new, failing) { capture_error_reports(KeyError) { run_job } }
      assert_equal [ "Payment #{bad.id}" ], reports.map { _1.context[:hold_not_released] }
      assert_equal %w[held released], [ bad, good ].map { _1.reload.status }
      assert_equal 1, fake.held.size
    end
  end

  test "a declined card cancels the lesson" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      fake.decline_with = "issuer_declined"
      run_job
    end
    assert_equal "cancelled", booked.reload.status
    assert_equal "failed_hold", booked.cancellation.reason
    assert_equal "failed", booked.card_payments.sole.status
  end

  test "a lesson whose payer was never set up to pay by card is left as it is, even a day before" do
    booked = lesson
    with_payments do
      run_job
      travel_to(day_before) { CardHoldsJob.perform_now }
    end
    assert_equal "confirmed", booked.reload.status
    assert_empty booked.card_payments
  end

  test "a payer moved from the old app with no Airwallex customer has no card: kept until 24 hours before, then cancelled" do
    V1Import.create!(v1_table: "users", v1_id: SecureRandom.uuid, v2_table: "users", v2_id: sarah.id, created_at: now)
    booked = lesson
    with_payments do
      run_job
      assert_equal "confirmed", booked.reload.status
      travel_to(day_before) { CardHoldsJob.perform_now }
    end
    assert_equal "cancelled", booked.reload.status
    assert_equal "failed_hold", booked.cancellation.reason
    assert_empty booked.card_payments
  end

  # M155: nobody is at fault when Airwallex can't be reached.
  def unreached(at: day_before)
    give_card(sarah)
    lesson.tap do |booked|
      with_payments do |fake|
        fake.down = true
        run_job
        travel_to(at) { CardHoldsJob.perform_now }
        yield booked, fake
      end
    end
  end

  test "Airwallex out of reach at the deadline: the lesson waits, and is held once it answers, with nobody told" do
    unreached do |booked, fake|
      assert_equal "confirmed", booked.reload.status
      assert_empty Notification.where(lesson: booked)
      assert_equal "HiCoach can't reach the bank to hold it, and keeps trying. If it still isn't held by Mon 14 Dec, 10:00 pm, you choose whether to teach the lesson.",
                   Coach::LessonDetails.new(booked.coach_profile, booked, now: day_before + 1.minute).call.dig(:payment, :note)

      fake.down = false
      travel_to(day_before + 5.hours) { CardHoldsJob.perform_now }
      assert_equal [ "confirmed", "held" ], [ booked.reload.status, booked.card_payments.sole.status ]
      assert_empty Notification.where(lesson: booked)
    end
  end

  test "Airwallex back after the deadline, and the card is declined: the lesson is cancelled as for any declined card" do
    unreached do |booked, fake|
      fake.down = false
      fake.decline_with = "issuer_declined"
      travel_to(day_before + 5.hours) { CardHoldsJob.perform_now }
      assert_equal [ "cancelled", nil ], [ booked.reload.status, booked.cancellation.detail ]
      assert_match "Your card failed", Notification.find_by!(lesson: booked, user: sarah).body
    end
  end

  test "Airwallex back after the deadline, and the bank wants to approve: the student has until 12 hours before" do
    unreached do |booked, fake|
      fake.down = false
      fake.needs_action = true
      [ 5.hours, 5.hours + 5.minutes ].each { |later| travel_to(day_before + later) { CardHoldsJob.perform_now } }
      assert_equal "confirmed", booked.reload.status
      assert_match "Approve it by Mon 14 Dec, 10:00 pm", Notification.where(lesson: booked, kind: "lesson_needs_approval").sole.body
      assert_equal t("2026-12-14 22:00"), Payments::Approval.new(booked, sarah, now: day_before + 6.hours).approve_by

      travel_to(day_before + 12.hours) { CardHoldsJob.perform_now }
      assert_equal [ "cancelled", "not_approved" ], [ booked.reload.status, booked.cancellation.detail ]
    end
  end

  # Whether her bank had asked before staff stopped the cards, or could only be asked after.
  { "asked before it" => true, "not asked yet" => false }.each do |name, asked|
    test "staff had stopped the cards as the time to approve ended, #{name}: she has until 12 hours before" do
      give_card(sarah)
      booked = lesson
      with_payments do |fake|
        fake.needs_action = true
        run_job if asked
        told = -> { Notification.where(lesson: booked, kind: "lesson_needs_approval").order(:created_at).map { Time.zone.parse(_1.data["approve_by"]) } }
        by = -> { Payments::Approval.new(booked.reload, sarah, now: Time.current).approve_by }
        pause = Pause.create!(reason: "Wrong amounts", cards_stopped: true, started_at: now + 1.minute)
        travel_to(day_before - 1.hour) { assert_equal day_before, by.call, "the stop may still end in time" } if asked
        travel_to(day_before + 5.minutes) { CardHoldsJob.perform_now }
        pause.update!(ended_at: day_before + 10.minutes)
        [ 15, 20 ].each { |later| travel_to(day_before + later.minutes) { CardHoldsJob.perform_now } }
        assert_equal "confirmed", booked.reload.status
        assert_equal [ (day_before if asked), day_before + 12.hours ].compact, told.call
        travel_to(day_before + 1.hour) do
          assert_equal day_before + 12.hours, by.call
          assert_match "If it isn't approved by Mon 14 Dec, 10:00 pm, the lesson is cancelled.",
                       Coach::LessonDetails.new(booked.coach_profile, booked, now: Time.current).call.dig(:payment, :note)
        end

        travel_to(day_before + 12.hours) { CardHoldsJob.perform_now }
        assert_equal [ "cancelled", "not_approved", false ], [ booked.reload.status, booked.cancellation.detail, booked.cancellation.charged? ]
        assert_empty fake.captured
      end
    end
  end

  test "she approves in the time she got after the stop: the lesson is held and goes on" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      fake.needs_action = true
      run_job
      Pause.create!(reason: "Wrong amounts", cards_stopped: true, started_at: now + 1.hour, ended_at: day_before + 10.minutes)
      travel_to(day_before + 11.hours) do
        fake.approve(Payments::Approval.new(booked, sarah, now: Time.current).start[:intent_id])
        CardHoldsJob.perform_now
      end
      travel_to(day_before + 12.hours) { CardHoldsJob.perform_now }
      assert_equal [ "confirmed", true ], [ booked.reload.status, booked.card_payments.exists?(status: "held") ]
    end
  end

  test "the cards were still stopped 12 hours before, and her bank had asked: cancelled, and nobody reads that she was late" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      fake.needs_action = true
      run_job
      Pause.create!(reason: "Wrong amounts", cards_stopped: true, started_at: now + 1.minute, ended_at: day_before + 12.hours + 10.minutes)
      travel_to(day_before + 12.hours + 15.minutes) { CardHoldsJob.perform_now }
      assert_equal [ "cancelled", "approval_shut" ], [ booked.reload.status, booked.cancellation.detail ]

      about = "Tue 15 Dec, 10:00 am is cancelled. Nothing was charged."
      said = ->(user) { Notification.find_by!(lesson: booked, user: user, kind: "lesson_hold_failed").body }
      assert_includes said.(sarah), "The payment couldn't be approved while HiCoach was closed, so your lesson with Daniel on #{about}"
      assert_includes said.(users(:daniel)), "Sarah's payment couldn't be approved while HiCoach was closed, so the lesson with Sarah on #{about}"
      assert_equal "This lesson was cancelled because the payment couldn't be approved while HiCoach was closed. Nothing is charged.",
                   Student::LessonPage.new(booked, sarah, now: day_before + 13.hours).intro
      assert_equal "The lesson was cancelled because the payment couldn't be approved while HiCoach was closed.",
                   Coach::LessonDetails.new(booked.coach_profile, booked, now: day_before + 13.hours).call.dig(:payment, :note)
      assert_equal "Cancelled. The payment couldn't be approved while HiCoach was closed", Student::PaymentLine.new(booked, sarah).short
      assert_equal "the money couldn't be held on the card: the payment couldn't be approved while HiCoach was closed",
                   Admin::Reasons.cancelled("failed_hold", booked.cancellation.detail)
    end
  end

  test "the cards were still stopped 12 hours before, and her bank couldn't be asked: the coach decides, as when Airwallex was out of reach" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      fake.needs_action = true
      Pause.create!(reason: "Wrong amounts", cards_stopped: true, started_at: now, ended_at: day_before + 12.hours + 10.minutes)
      travel_to(day_before + 12.hours + 15.minutes) { CardHoldsJob.perform_now }
      assert_equal [ "confirmed", "waiting" ], [ booked.reload.status, booked.lost_hold&.status ]
    end
  end

  test "the cards were let go on again before the time to approve ended: she was late" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      fake.needs_action = true
      run_job
      Pause.create!(reason: "Wrong amounts", cards_stopped: true, started_at: now + 1.hour, ended_at: day_before - 1.hour)
      # Closed for new bookings only: approving was open.
      Pause.create!(reason: "Moving", cards_stopped: false, started_at: day_before - 1.hour)
      travel_to(day_before) { CardHoldsJob.perform_now }
      assert_equal "not_approved", booked.reload.cancellation.detail
    end
  end

  # Opening the approval starts a new payment, after the deadline, in the minutes before the lesson is cancelled.
  [ false, true ].each do |new_card|
    test "asked before the deadline, and the approval is opened again just after it#{', with a new card' if new_card}: the old time stays" do
      give_card(sarah)
      booked = lesson
      with_payments do |fake|
        fake.needs_action = true
        run_job
        travel_to(day_before + 2.minutes) do
          if new_card
            sarah.payment_cards.active.update_all(status: "replaced", replaced_at: Time.current)
            give_card(sarah)
          end
          Payments::Approval.new(booked.reload, sarah, now: Time.current).start
          assert_equal day_before, Payments::Approval.new(booked.reload, sarah, now: Time.current).approve_by
        end
        travel_to(day_before + 5.minutes) { CardHoldsJob.perform_now }
        assert_equal [ "cancelled", "not_approved" ], [ booked.reload.status, booked.cancellation.detail ]
        assert_equal 1, Notification.where(lesson: booked, kind: "lesson_needs_approval").count
      end
    end
  end

  test "asked about one card, and the next one couldn't be asked about before the deadline: until 12 hours before" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      fake.needs_action = true
      run_job
      travel_to(day_before - 1.hour) do
        sarah.payment_cards.active.update_all(status: "replaced", replaced_at: Time.current)
        give_card(sarah)
        CardHoldsJob.perform_now
      end
      new_one = booked.card_payments.order(:created_at).last
      # As an outage leaves it: started, with no answer until after the deadline, so nobody was told.
      new_one.update!(status: "starting")
      Notification.where(lesson: booked, created_at: new_one.created_at..).delete_all
      2.times { |n| travel_to(day_before + 1.hour + (n * 5).minutes) { CardHoldsJob.perform_now } }
      assert_equal "confirmed", booked.reload.status
      assert_equal [ day_before.iso8601, (day_before + 12.hours).iso8601 ],
                   Notification.where(lesson: booked, kind: "lesson_needs_approval").order(:created_at).map { _1.data["approve_by"] }
    end
  end

  test "and an approval given in that time, but not heard of, is asked about for 30 minutes more" do
    unreached do |booked, fake|
      fake.down = false
      fake.needs_action = true
      travel_to(day_before + 5.hours) { CardHoldsJob.perform_now }
      fake.needs_action = false
      travel_to(day_before + 11.hours) { fake.approve(Payments::Approval.new(booked.reload, sarah, now: Time.current).start.fetch(:intent_id)) }

      fake.down = true
      travel_to(day_before + 12.hours + 5.minutes) { CardHoldsJob.perform_now }
      assert_equal "confirmed", booked.reload.status
      fake.down = false
      travel_to(day_before + 12.hours + 25.minutes) { CardHoldsJob.perform_now }
      assert_equal [ "confirmed", 1 ], [ booked.reload.status, fake.held.size ]
    end
  end

  test "Airwallex still out of reach 12 hours before: the coach decides, both are told once, and nobody reads that it was the card" do
    unreached(at: day_before + 12.hours - 5.minutes) do |booked, fake|
      assert_nil booked.reload.lost_hold
      [ 12.hours, 12.hours + 5.minutes ].each { |later| travel_to(day_before + later) { CardHoldsJob.perform_now } }
      now = day_before + 12.hours + 6.minutes
      assert booked.reload.lost_hold.waiting?
      told = Notification.where(lesson: booked).index_by(&:user)
      assert_equal [ 2, %w[lesson_hold_lost] ], [ Notification.where(lesson: booked).count, told.values.map(&:kind).uniq ]
      assert_equal "HiCoach can't reach the bank to hold S$80 for your lesson with Daniel on Tue 15 Dec, 10:00 am. Nothing is wrong with your card, and there is nothing " \
                   "you need to do. HiCoach keeps trying. Until it's held, Daniel can call the lesson off.", told[sarah].body
      assert_equal "HiCoach can't reach the bank to hold Sarah's payment for the lesson on Tue 15 Dec, 10:00 am. Nothing is wrong with Sarah's card. " \
                   "Answer by Tue 15 Dec, 10:00 am. If you don't, the lesson stays on.", told[booked.coach_profile.user].body
      page = Student::LessonPage.new(booked, sarah, now: now)
      assert_nil page.lost_hold_line
      assert_match "Nothing is wrong with your card, and HiCoach keeps trying. Until it's held, Daniel can call the lesson off.", page.out_of_reach_alert
      assert_empty Payments::Approval.to_fix(sarah, now: now)
      coach = Coach::LessonDetails.new(booked.coach_profile, booked, now: now).call
      assert_match "HiCoach can't reach the bank to hold Sarah's payment for this lesson (S$80). Nothing is wrong with Sarah's card. If you teach it", coach.dig(:lost_hold, :line)

      # Airwallex is back: the money is held, and there is nothing left to choose.
      fake.down = false
      travel_to(now) { CardHoldsJob.perform_now }
      assert_equal "held", booked.reload.card_payments.sole.status
      assert_nil booked.lost_hold
    end
  end

  test "the coach calls off a lesson Airwallex couldn't be reached for: free, no penalty point, and it says why" do
    unreached(at: day_before + 12.hours) do |booked, fake|
      assert_no_difference(-> { PenaltyPoint.count }) do
        travel_to(day_before + 13.hours) { Payments::AnswerLostHold.new(booked, teach: false, by: booked.coach_profile.user, now: Time.current).call }
      end
      assert booked.reload.cancellation.out_of_reach?
      assert_not booked.cancellation.charged?
      ours = "Nothing was charged, and nothing is wrong with"
      assert_equal "HiCoach couldn't reach the bank to hold the payment for your lesson with Daniel on Tue 15 Dec, 10:00 am, so it's cancelled. " \
                   "#{ours} your card. You can book it again.", Notification.find_by!(lesson: booked, user: sarah, kind: "lesson_hold_failed").body

      # There is a card: neither page says that none was saved.
      said = [ Student::LessonPage.new(booked, sarah, now: Time.current).intro,
               Coach::LessonDetails.new(booked.coach_profile, booked, now: Time.current).call.dig(:payment, :note) ]
      assert_equal [ "HiCoach couldn't reach the bank to hold the payment for this lesson, so it's cancelled. #{ours} your card.",
                     "The lesson was cancelled because HiCoach couldn't reach the bank to hold the payment. Nothing is wrong with Sarah's card." ], said

      # The payment that never got its hold is closed, not left waiting.
      fake.down = false
      travel_to(day_before + 13.hours + 5.minutes) { CardHoldsJob.perform_now }
      assert_equal "released", booked.reload.card_payments.sole.status
      assert_empty fake.held
    end
  end

  test "the coach teaches it: it is charged when it ends, or owed when the card says no" do
    unreached(at: day_before + 12.hours) do |booked, fake|
      travel_to(day_before + 13.hours) { Payments::AnswerLostHold.new(booked, teach: true, by: booked.coach_profile.user, now: Time.current).call }
      travel_to(booked.ends_at + 1.minute) { CardChargesJob.perform_now }
      assert_equal "confirmed", booked.reload.status, "left for the next run while Airwallex is out of reach"
      fake.down = false
      travel_to(booked.ends_at + 6.minutes) { CardChargesJob.perform_now }
      assert_equal [ "completed", 1 ], [ booked.reload.status, fake.captured.size ]
    end
  end

  { nil => "Approve it now: until it's held, Daniel can call the lesson off.",
    true => "Daniel is still teaching it. Approve it now, or your card is tried again when the lesson ends." }.each do |teach, line|
    test "the bank wants to approve it once the coach #{teach ? 'said they teach it' : 'was asked'}: the student is told once, and it is held when they do" do
      unreached(at: day_before + 12.hours) do |booked, fake|
        travel_to(day_before + 12.hours + 30.minutes) { Payments::AnswerLostHold.new(booked, teach: true, by: booked.coach_profile.user, now: Time.current).call } if teach
        fake.down = false
        fake.needs_action = true
        now = day_before + 13.hours
        3.times { |i| travel_to(now + (i * 5).minutes) { CardHoldsJob.perform_now } }
        assert_equal "confirmed", booked.reload.status
        told = Notification.where(lesson: booked, kind: "lesson_needs_approval").sole
        assert_equal [ sarah, nil, "Your bank wants you to approve S$80 for your lesson with Daniel on Tue 15 Dec, 10:00 am. #{line}" ],
                     [ told.user, told.data["approve_by"], told.body ]

        travel_to(now + 20.minutes) do
          approval = Payments::Approval.new(booked.reload, sarah, now: Time.current)
          intent = approval.start.fetch(:intent_id)
          CardHoldsJob.perform_now
          assert_equal 1, Notification.where(lesson: booked, kind: "lesson_needs_approval").count
          fake.approve(intent)
          approval.finish(intent)
          CardHoldsJob.perform_now
        end
        assert_equal [ 1, "confirmed" ], [ booked.reload.card_payments.count(&:held?), booked.status ]
      end
    end
  end

  test "Airwallex back only after the last try, and the bank wants to approve: the student was never asked, so the coach decides" do
    unreached(at: day_before + 12.hours - 5.minutes) do |booked, fake|
      fake.down = false
      fake.needs_action = true
      3.times { |i| travel_to(day_before + 12.hours + (i * 5).minutes) { CardHoldsJob.perform_now } }
      assert_equal [ "confirmed", "waiting" ], [ booked.reload.status, booked.lost_hold.status ]
      told = Notification.where(lesson: booked)
      assert_equal %w[lesson_hold_lost lesson_hold_lost], told.map(&:kind)
      assert_equal "We can't hold S$80 on your card any more for your lesson with Daniel on Tue 15 Dec, 10:00 am. Fix it now. Until it's held, " \
                   "Daniel can call the lesson off.", told.find_by!(user: sarah).body

      travel_to(day_before + 13.hours) do
        fake.approve(Payments::Approval.new(booked, sarah, now: Time.current).start.fetch(:intent_id))
        CardHoldsJob.perform_now
      end
      assert_equal [ "confirmed", 1 ], [ booked.reload.status, fake.held.size ]
    end
  end

  { "before the coach was asked" => 5.minutes, "after the coach was asked" => 0.minutes }.each do |when_, early|
    test "Airwallex answers #{when_} and the bank wants an approval: a week the coach calls off isn't one of the 3 that end the weekly lesson" do
      unreached(at: day_before + 12.hours - early) do |booked, fake|
        weekly = failed_twice(booked)
        fake.down = false
        fake.needs_action = true
        travel_to(day_before + 12.hours + 5.minutes) { CardHoldsJob.perform_now }
        assert_equal [ "needs_action", nil ], [ booked.reload.card_payments.sole.status, booked.cancellation ]
        call_off(booked)
        assert_equal [ "cancelled", "active" ], [ booked.reload.status, weekly.reload.status ]
      end
    end
  end

  test "Airwallex answers late and the card is refused: a week the coach calls off is one of the 3" do
    unreached(at: day_before + 12.hours) do |booked, fake|
      weekly = failed_twice(booked)
      fake.down = false
      fake.decline_with = "issuer_declined"
      travel_to(day_before + 12.hours + 5.minutes) { CardHoldsJob.perform_now }
      call_off(booked)
      assert_equal [ "cancelled", "cancelled" ], [ booked.reload.status, weekly.reload.status ]
    end
  end

  def call_off(booked)
    travel_to(day_before + 13.hours) { Payments::AnswerLostHold.new(booked.reload, teach: false, by: booked.coach_profile.user, now: Time.current).call }
  end

  # The weekly lesson it is a week of, whose card failed twice before.
  def failed_twice(booked)
    weekly = recurring_series(:ravi_mondays)
    2.times do |i|
      starts_at = t("2027-02-01 19:00") + (i * 7).days
      week = create_confirmed(learner: :ravi_nair, starts_at: starts_at, ends_at: starts_at + 1.hour, recurring_series: weekly, series_usual_starts_at: starts_at)
      Payments::HoldFailed.new(week, now: day_before).call
    end
    booked.update!(recurring_series: weekly, series_usual_starts_at: booked.starts_at)
    weekly
  end

  test "the card is declined once the coach was asked: it isn't tried every run, and the student can fix it" do
    unreached(at: day_before + 12.hours) do |booked, fake|
      fake.down = false
      fake.decline_with = "issuer_declined"
      now = day_before + 13.hours
      3.times { |i| travel_to(now + (i * 5).minutes) { CardHoldsJob.perform_now } }
      assert_equal [ "confirmed", %w[failed] ], [ booked.reload.status, booked.card_payments.pluck(:status) ]
      assert_equal 1, Payments::Approval.to_fix(sarah, now: now).size
    end
  end

  test "a hold Airwallex answered and refused isn't called Airwallex's fault" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      fake.stub(:confirm_hold, ->(*, **) { raise Payments::Unavailable.new("Airwallex answered 400", code: "validation_error", status: 400) }) do
        travel_to(day_before) { CardHoldsJob.perform_now }
      end
      assert_not booked.reload.cancellation.out_of_reach?
      assert_match "Check your card", Notification.find_by!(lesson: booked, user: sarah).body
    end
  end

  test "a hold the bank wants approved waits for the student until the day before, then the lesson is cancelled" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      fake.needs_action = true
      run_job
      assert_equal [ "confirmed", "needs_action" ], [ booked.reload.status, booked.card_payments.sole.status ]

      travel_to(day_before) { CardHoldsJob.perform_now }
      assert_equal [ "cancelled", "released" ], [ booked.reload.status, booked.card_payments.sole.status ]
      assert_equal "failed_hold", booked.cancellation.reason
    end
  end

  test "a payer with no card to hold loses the lesson the day before, not sooner" do
    give_card(sarah, status: "replaced")
    booked = lesson
    with_payments do
      run_job
      assert_equal "confirmed", booked.reload.status

      travel_to(day_before) { CardHoldsJob.perform_now }
      assert_equal "cancelled", booked.reload.status
      assert_empty booked.card_payments
    end
  end

  test "with a 72-hour cancellation window the hold must be there when the window closes" do
    give_card(sarah)
    booked = lesson(cancellation_window_hours: 72)
    with_payments do |fake|
      fake.needs_action = true
      travel_to(booked.starts_at - 73.hours) { CardHoldsJob.perform_now }
      assert_equal "confirmed", booked.reload.status

      travel_to(booked.starts_at - 72.hours) { CardHoldsJob.perform_now }
      assert_equal "cancelled", booked.reload.status
    end
  end

  test "a lesson that gets its hold in time goes ahead" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      fake.down = true
      run_job
      fake.down = false
      travel_to(day_before - 5.minutes) { CardHoldsJob.perform_now }
      travel_to(day_before + 5.minutes) { CardHoldsJob.perform_now }
      assert_equal [ "confirmed", "held" ], [ booked.reload.status, booked.card_payments.sole.status ]
    end
  end

  test "a lesson moved to more than 6 days after its hold gets a new hold when its new time is 6 days away" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      run_job
      first = booked.card_payments.sole
      booked.move_to!(t("2026-12-22 10:00"), t("2026-12-22 11:00"))

      run_job
      assert_equal "released", first.reload.status
      assert_empty fake.held
      assert_equal "confirmed", booked.reload.status

      travel_to(t("2026-12-16 10:05")) { CardHoldsJob.perform_now }
      assert_equal %w[held released], booked.card_payments.pluck(:status).sort
      assert_equal 1, fake.held.size
    end
  end

  test "a lesson moved a little later keeps its hold" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      run_job
      booked.move_to!(t("2026-12-17 10:00"), t("2026-12-17 11:00"))
      run_job
      assert_equal "held", booked.card_payments.sole.status
      assert_empty fake.released
    end
  end

  def asked_to_approve(booked) = Notification.where(user: sarah, lesson: booked, kind: "lesson_needs_approval").count

  test "a new card whose bank wants an approval too: the student is told again, once, and not for opening the approval page" do
    travel_to(now - 1.hour) { give_card(sarah) }
    booked = lesson
    with_payments do |fake|
      fake.needs_action = true
      2.times { run_job }
      assert_equal 1, asked_to_approve(booked)

      travel_to(now + 1.hour) do
        sarah.payment_cards.active.update_all(status: "replaced", replaced_at: Time.current)
        give_card(sarah)
        2.times { CardHoldsJob.perform_now }
      end
      assert_equal 2, asked_to_approve(booked)

      # The page starts a payment of its own on the same card.
      travel_to(now + 2.hours) do
        Payments::Approval.new(booked, sarah, now: Time.current).start
        CardHoldsJob.perform_now
      end
      assert_equal [ 2, 3 ], [ asked_to_approve(booked), booked.card_payments.count ]
    end
  end

  test "two servers, one's clock 30 seconds behind the other's: the student is told once, and at once about a new card" do
    travel_to(now - 1.hour) { give_card(sarah) }
    booked = lesson
    with_payments do |fake|
      fake.needs_action = true
      travel_to(now + 30.seconds) { Payments::PlaceHold.new(booked, now: Time.current).call }
      3.times { run_job }
      assert_equal 1, asked_to_approve(booked)

      travel_to(now + 40.seconds) do
        sarah.payment_cards.active.update_all(status: "replaced", replaced_at: Time.current)
        give_card(sarah)
        2.times { CardHoldsJob.perform_now }
      end
      assert_equal 2, asked_to_approve(booked)
    end
  end

  test "a hold that was approved and is needed again, for more: the student is told again" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      fake.needs_action = true
      run_job
      travel_to(now + 1.hour) do
        approval = Payments::Approval.new(booked, sarah, now: Time.current)
        intent_id = approval.start[:intent_id]
        fake.approve(intent_id)
        assert_equal "held", approval.finish(intent_id).status
        CardHoldsJob.perform_now
      end
      assert_equal 1, asked_to_approve(booked)

      booked.update!(surcharge_cents: 1500)
      travel_to(now + 2.hours) { 2.times { CardHoldsJob.perform_now } }
      assert_equal [ 2, "needs_action" ], [ asked_to_approve(booked), booked.card_payments.open.sole.status ]
    end
  end

  test "a hold needed again, asked for by a server whose clock is behind the one that held it: the student is told once" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      travel_to(now + 30.seconds) { Payments::PlaceHold.new(booked, now: Time.current).call }
      assert_equal "held", booked.card_payments.sole.status
      booked.update!(surcharge_cents: 1500)
      fake.needs_action = true
      3.times { run_job }
      assert_equal [ 1, "needs_action" ], [ asked_to_approve(booked), booked.card_payments.open.order(:amount_cents).last.status ]
    end
  end

  test "a hold for less than the lesson now costs is replaced by one for the whole amount" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      run_job
      booked.update!(rate_cents: 9000)
      run_job
      assert_equal [ [ "held", 9000 ], [ "released", 8000 ] ], booked.card_payments.pluck(:status, :amount_cents).sort
      assert_equal [ 9000 ], fake.held.map(&:last)
    end
  end

  test "when Airwallex can't be reached the lesson stays, and the next run holds it" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      fake.down = true
      run_job
      assert_equal [ "confirmed", "starting" ], [ booked.reload.status, booked.card_payments.sole.status ]

      fake.down = false
      run_job
      assert_equal "held", booked.card_payments.sole.status
    end
  end

  test "a hold is released when its lesson is cancelled without a charge" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      run_job
      Cancellation.create!(lesson: booked, reason: "coach", inside_window: false, cancelled_at: now)
      booked.update!(status: "cancelled")
      run_job
      assert_equal "released", booked.card_payments.sole.status
      assert_empty fake.held
    end
  end

  test "a hold is kept for a cancellation that is charged" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      run_job
      Cancellation.create!(lesson: booked, reason: "student", inside_window: true, cancelled_at: now)
      booked.update!(status: "cancelled")
      run_job
      assert_equal "held", booked.card_payments.sole.status
      assert_equal 1, fake.held.size
    end
  end

  # Staging, 12 Dec 2026: credit added after the hold paid for the whole lesson, then the coach
  # cancelled late because the student asked. Nothing was left to charge, so the hold stayed on the card.
  test "a hold is released for a charged cancellation that credit pays for in full" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      run_job
      give_credit(sarah, 60)
      travel_to(now) { Credits::Settle.new(booked.reload, now: now).call }
      Cancellation.create!(lesson: booked, reason: "student", inside_window: true, cancelled_at: now)
      booked.update!(status: "cancelled")
      run_job
      assert_equal "released", booked.card_payments.sole.status
      assert_empty fake.held
    end
  end

  # Spec, "Charging and credits", 6 (Joshua, 12 Dec 2026): credit Sarah gets after the hold is
  # reserved for the lesson at once (Credits::TopUp).
  test "a hold is released once credit that came after it pays for all of the lesson, and kept when it pays for part" do
    give_card(sarah)
    part = lesson
    whole = lesson(starts_at: t("2026-12-14 10:00"))
    with_payments do |fake|
      run_job
      assert_equal %w[held held], [ part, whole ].map { _1.card_payments.reload.sole.status }
      travel_to(now) { Credits::TopUp.call(give_credit(sarah, 90)) }
      assert_equal [ 30, 60 ], [ part, whole ].map { _1.reload.reserved_credit_minutes }

      travel_to(now + 5.minutes) { CardHoldsJob.perform_now }
      kept = part.card_payments.reload.sole
      assert_equal [ "held", 8000 ], [ kept.status, kept.amount_cents ]
      assert_equal "released", whole.card_payments.reload.sole.status
      assert_equal [ whole.card_payments.sole.intent_id ], fake.released
      # Neither is held again: one needs no card, the other keeps the hold it has.
      assert_equal 2, CardPayment.count
      assert_equal %w[confirmed confirmed], [ part, whole ].map { _1.reload.status }
    end
  end

  test "an old hold that can't be renewed is reported to staff, and the next lesson's is renewed all the same" do
    give_card(sarah)
    booked = [ lesson, lesson(starts_at: t("2026-12-14 10:00")) ]
    with_payments do |fake|
      run_job
      old = booked.map { _1.card_payments.reload.sole }
      # Both lessons came to cost more than what is held.
      booked.each { _1.update!(rate_cents: 9000) }
      first = old.min_by(&:id)
      let_go = Payments::ReleaseHold.method(:new)
      failing = ->(payment, **with) { payment == first ? raise(KeyError) : let_go.call(payment, **with) }

      reports = Payments::ReleaseHold.stub(:new, failing) { capture_error_reports(KeyError) { travel_to(now + 5.minutes) { CardHoldsJob.perform_now } } }
      assert_equal [ "Payment #{first.id}" ], reports.filter_map { _1.context[:outdated_hold_not_released] }
      assert_equal [ 8000, 9000 ], fake.held.map(&:last).sort
    end
  end

  test "a hold the bank still wants approved is let go once credit pays for all of the lesson, and the lesson stays" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      fake.needs_action = true
      run_job
      assert_equal "needs_action", booked.card_payments.sole.status
      travel_to(now) { Credits::TopUp.call(give_credit(sarah, 60)) }

      travel_to(day_before) { CardHoldsJob.perform_now }
      assert_equal "released", booked.card_payments.reload.sole.status
      assert_equal "confirmed", booked.reload.status
    end
  end

  test "a booking waiting for the coach keeps the hold placed when it was asked for, until it is answered" do
    card = give_card(sarah)
    waiting = lesson(status: "waiting_for_coach")
    with_payments do |fake|
      id = fake.create_payment(customer_id: sarah.airwallex_customer_id, amount_cents: 8000, order_id: "lesson-x")
      fake.confirm_hold(id, customer_id: sarah.airwallex_customer_id, consent_id: card.consent_id)
      payment = CardPayment.create!(lesson: waiting, payer: sarah, payment_card: card, amount_cents: 8000, status: "held",
                                    intent_id: id, held_at: now, created_at: now, updated_at: now)

      travel_to(now + 16.minutes) { CardHoldsJob.perform_now }
      assert_equal "held", payment.reload.status
      assert_empty fake.released

      waiting.update!(status: "declined")
      travel_to(now + 17.minutes) { CardHoldsJob.perform_now }
      assert_equal "released", payment.reload.status
      assert_equal [ id ], fake.released
    end
  end

  test "a hold left by a lesson link that never confirmed is released after 15 minutes" do
    card = give_card(sarah)
    waiting = lesson(status: "waiting_for_student")
    with_payments do |fake|
      id = fake.create_payment(customer_id: sarah.airwallex_customer_id, amount_cents: 8000, order_id: "lesson-x")
      fake.confirm_hold(id, customer_id: sarah.airwallex_customer_id, consent_id: card.consent_id)
      payment = CardPayment.create!(lesson: waiting, payer: sarah, payment_card: card, amount_cents: 8000, status: "held",
                                    intent_id: id, held_at: now, created_at: now, updated_at: now)

      travel_to(now + 14.minutes) { CardHoldsJob.perform_now }
      assert_equal "held", payment.reload.status

      travel_to(now + 16.minutes) { CardHoldsJob.perform_now }
      assert_equal "released", payment.reload.status
      assert_equal [ id ], fake.released
    end
  end

  test "runs every 5 minutes in development and production" do
    config = YAML.load_file(Rails.root.join("config/recurring.yml"))
    %w[development production].each do |env|
      task = config.fetch(env).fetch("card_holds")
      assert_equal "CardHoldsJob", task["class"]
      runs = Fugit.parse(task["schedule"]).then { |cron| [ cron.next_time(t("2026-12-15 16:57:30")), cron.next_time(t("2026-12-15 17:02")) ] }
      assert_equal [ t("2026-12-15 17:02"), t("2026-12-15 17:07") ], runs.map { _1.to_t.in_time_zone }
    end
  end
end
