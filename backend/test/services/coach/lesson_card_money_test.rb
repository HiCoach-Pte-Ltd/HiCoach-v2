require "test_helper"

# The coach's lesson screen says what has really happened on the card while payments are on (spec,
# "The coach's lesson screen and the card", 9 Dec 2026).
class Coach::LessonCardMoneyTest < ActiveSupport::TestCase
  # Sat 12 Dec 2026, 8:45 am Singapore time: the sample world's "now".
  def now = t("2026-12-12 08:45")
  def ended_at = t("2026-12-15 11:02")

  # P56: S$80 less 3.6% and S$1.
  EARNED = "You earned S$76.12 after HiCoach's S$3.88 fee.".freeze

  def sarah = users(:sarah_koh)
  def daniel = coach_profiles(:daniel)

  # Sarah Koh's own one-hour lesson with Daniel at S$80, Tue 15 Dec 10:00 to 11:00: three days away,
  # so its hold is due, by Mon 14 Dec 10:00 am.
  def lesson(**attributes)
    create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"), **attributes)
  end

  # The payment line and the note under it.
  def money(lesson, at: now) = Coach::LessonDetails.new(daniel, lesson.reload, now: at).call[:payment].values_at(:line, :note)

  def hold(lesson, at: now) = Payments::PlaceHold.new(lesson, now: at).call

  test "payments off: the projection, and no note" do
    give_card(sarah)
    assert_equal [ "S$80 on Sarah's card", nil ], money(lesson)
  end

  test "more than 6 days away: the day the card is held" do
    give_card(sarah)
    far = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-22 10:00"), ends_at: t("2026-12-22 11:00"))
    with_payments do
      assert_equal [ "S$80 on Sarah's card", "The card is held from Wed 16 Dec, 6 days before the lesson." ], money(far)
    end
  end

  test "due and not held yet: when it must be held by" do
    give_card(sarah)
    booked = lesson
    with_payments do
      assert_equal [ "S$80 on Sarah's card",
                     "The card isn't held yet. HiCoach keeps trying, and if it still isn't held by Mon 14 Dec, 10:00 am, " \
                     "the lesson is cancelled." ], money(booked)
    end
  end

  test "held: the amount held, with any credit beside it" do
    give_card(sarah)
    booked = lesson
    part = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"), reserved_credit_minutes: 30)
    with_payments do
      hold(booked)
      hold(part)
      assert_equal [ "S$80 held on Sarah's card", nil ], money(booked)
      assert_equal [ "30 min of credit reserved, S$40 held on Sarah's card", nil ], money(part)

      # A hold for less than the lesson now costs says what is held (it is replaced within minutes).
      booked.card_payments.sole.update!(amount_cents: 6000)
      assert_equal "S$60 held on Sarah's card", money(booked).first
    end
  end

  test "the bank wants the student's approval: who must approve, and by when" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      fake.needs_action = true
      hold(booked)
      assert_equal [ "S$80 on Sarah's card",
                     "Sarah's bank wants Sarah to approve the payment. If it isn't approved by Mon 14 Dec, 10:00 am, " \
                     "the lesson is cancelled." ], money(booked)
    end
  end

  test "a student who never saved a card: HiCoach won't take the payment" do
    booked = lesson
    with_payments do
      assert_equal [ "S$80 to pay", "Sarah hasn't saved a card with HiCoach, so HiCoach won't take this payment." ], money(booked)
      booked.update!(status: "completed")
      assert_equal [ "Nothing charged to Sarah's card", nil ], money(booked, at: ended_at)
    end
  end

  test "no saved card, with credit for half of the lesson: the credit, and the rest to pay" do
    part = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"), reserved_credit_minutes: 30)
    with_payments { assert_equal "30 min of credit reserved, S$40 to pay", money(part).first }
  end

  test "after the lesson: held until it is charged, then charged" do
    give_card(sarah)
    booked = lesson
    with_payments do
      hold(booked)
      booked.update!(status: "completed")
      assert_equal [ "S$80 held on Sarah's card", "It's charged within a few minutes." ], money(booked, at: ended_at)

      Payments::Charge.new(booked, now: ended_at).call
      assert_equal [ "S$80 charged to Sarah's card", EARNED ], money(booked, at: ended_at)
    end
  end

  test "cancelled late, and no trip was made: all that is held, and the part that is charged" do
    give_card(sarah)
    booked = lesson(surcharge_cents: 1000, surcharge_when_no_trip: false)
    late = t("2026-12-15 08:00")
    with_payments do
      hold(booked)
      Lessons::CancelByStudent.new(sarah, booked, scope: "this_lesson", now: late).call
      assert_equal [ "S$90 held on Sarah's card", "S$80 of it is charged within a few minutes. The rest goes back to Sarah's card." ],
                   money(booked, at: late)

      Payments::Charge.new(booked, now: late).call
      assert_equal [ "S$80 charged to Sarah's card", EARNED ], money(booked, at: late)
    end
  end

  test "unpaid: why, and what happens until it is paid" do
    give_card(sarah)
    declined = lesson
    with_payments do |fake|
      fake.decline_with = "issuer_declined"
      payment = Payments::Charge.new(declined, now: ended_at).call
      fake.decline_with = nil
      declined.update!(status: "completed")
      Payments::Unpaid.record(declined, payment, now: ended_at)
      assert_equal [ "S$80 not paid yet",
                     "Sarah's card was declined when the lesson ended. Sarah can't book again until it's paid, " \
                     "and you're paid once the money arrives." ], money(declined, at: ended_at)

      Payments::Unpaid.pay(sarah, now: t("2026-12-18 09:00"))
      assert_equal [ "S$80 charged to Sarah's card", EARNED ], money(declined, at: t("2026-12-18 09:00"))
    end
  end

  test "unpaid for a late cancellation: the card was declined after the cancelling, not when a lesson ended" do
    give_card(sarah)
    with_payments do |fake|
      fake.decline_with = "issuer_declined"
      late = lesson
      Cancellation.create!(lesson: late, reason: "student", inside_window: true, cancelled_by: sarah, cancelled_at: t("2026-12-15 08:00"))
      late.update!(status: "cancelled")
      Payments::Unpaid.record(late, Payments::Charge.new(late, now: t("2026-12-15 08:05")).call, now: t("2026-12-15 08:05"))
      assert_equal [ "S$80 not paid yet",
                     "Sarah's card was declined after the lesson was cancelled. Sarah can't book again until it's paid, " \
                     "and you're paid once the money arrives." ], money(late, at: t("2026-12-15 08:06"))
    end
  end

  test "unpaid, then HiCoach pays the coach, then the payer pays HiCoach or the coach outside the app" do
    give_card(sarah)
    staff = users(:lisa)
    StaffMember.create!(email: "lisa@hicoach.app", user: staff, approves_payouts: true)
    with_payments do |fake|
      fake.decline_with = "issuer_declined"
      lessons = [ lesson, create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 12:00"), ends_at: t("2026-12-15 13:00")) ]
      to_hicoach, to_coach = lessons.map do |ended|
        payment = Payments::Charge.new(ended, now: ended_at).call
        ended.update!(status: "completed")
        Payments::Unpaid.record(ended, payment, now: ended_at)
      end

      Payments::Unpaid.cover(to_hicoach, by: staff, now: ended_at)
      assert_equal [ "S$80 not paid yet", "Sarah hasn't paid for this lesson yet. HiCoach has paid you for it." ],
                   money(to_hicoach.lesson, at: ended_at)
      Payments::Unpaid.mark_paid(to_hicoach, to: "hicoach", by: staff, now: ended_at)
      assert_equal [ "S$80 paid to HiCoach", nil ], money(to_hicoach.lesson, at: ended_at)

      Payments::Unpaid.mark_paid(to_coach, to: "coach", by: staff, now: ended_at)
      assert_equal [ "S$80 paid to you directly", nil ], money(to_coach.lesson, at: ended_at)
    end
  end

  test "unpaid because the bank wanted an approval, with part paid by credit" do
    give_card(sarah)
    waiting = lesson(reserved_credit_minutes: 30)
    with_payments do |fake|
      fake.needs_action = true
      payment = Payments::Charge.new(waiting, now: ended_at).call
      waiting.update!(status: "completed")
      Payments::Unpaid.record(waiting, payment, now: ended_at)
      assert_equal [ "0.5 credits used, S$40 not paid yet",
                     "Sarah's bank wanted Sarah to approve the payment. Sarah can't book again until it's paid, " \
                     "and you're paid once the money arrives." ], money(waiting, at: ended_at)

      # Settled with nobody paying the card's part: the credit was still used.
      waiting.unpaid_charge.update!(paid_at: ended_at, paid_to: UnpaidCharge::NOBODY)
      assert_equal [ "0.5 credits used, nothing charged to the card", nil ], money(waiting, at: ended_at)
    end
  end

  test "cancelled because the payment couldn't be held" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      fake.decline_with = "issuer_declined"
      hold(booked)
      Payments::HoldFailed.new(booked, now: now).call
      assert_equal [ "Nothing charged to Sarah's card", "The lesson was cancelled because Sarah's payment couldn't be held." ], money(booked)
    end
  end

  test "cancelled while Airwallex can't say whether the bank approved the payment, with part paid by credit" do
    give_card(sarah)
    booked = lesson(reserved_credit_minutes: 30)
    with_payments do |fake|
      fake.needs_action = true
      hold(booked)
      Payments::HoldFailed.new(booked, now: now, unsure: true).call
      assert_match(/\A0\.5 credits refunded.*, HiCoach is still checking the payment\z/, money(booked).first)
    end
  end

  test "cancelled because Airwallex couldn't be reached: the card isn't blamed" do
    give_card(sarah)
    booked = lesson
    with_payments do
      Payments::HoldFailed.new(booked, now: now, out_of_reach: true).call
      assert_equal [ "Nothing charged to Sarah's card", "The lesson was cancelled because HiCoach couldn't reach the bank to hold the payment. " \
                                                        "Nothing is wrong with Sarah's card." ], money(booked)
    end
  end

  test "a cancellation that is charged: held, then charged, on both lines" do
    give_card(sarah)
    booked = lesson
    with_payments do
      hold(booked)
      booked.update!(status: "cancelled")
      Cancellation.create!(lesson: booked, reason: "student", inside_window: true, cancelled_by: sarah)
      details = Coach::LessonDetails.new(daniel, booked.reload, now: t("2026-12-14 20:00")).call
      assert_equal [ "S$80 held on Sarah's card", "It's charged within a few minutes." ], details[:payment].values_at(:line, :note)
      assert_equal "S$80 held on Sarah's card", details.dig(:cancellation, :charged_line)

      Payments::Charge.new(booked, now: t("2026-12-14 20:05")).call
      details = Coach::LessonDetails.new(daniel, booked.reload, now: t("2026-12-14 20:06")).call
      assert_equal [ "S$80 charged to Sarah's card", EARNED ], details[:payment].values_at(:line, :note)
      assert_equal "S$80 charged to Sarah's card", details.dig(:cancellation, :charged_line)
    end
  end

  test "a disputed charge: asked about, taken back, lost, or given back" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      hold(booked)
      payment = Payments::Charge.new(booked, now: ended_at).call
      booked.update!(status: "completed")
      later = t("2026-12-20 09:00")
      disputed = lambda do |stage, status|
        fake.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: stage, status: status, amount_cents: 8000)
        Payments::Chargeback.new("dst_1", now: later).call
        money(booked, at: later)
      end

      assert_equal [ "S$80 charged to Sarah's card",
                     "Sarah's bank is asking about this payment. HiCoach is answering, and nothing has come off your wallet for it." ],
                   disputed.call("RFI", "REQUIRES_RESPONSE")
      assert_equal [ "S$80 charged to Sarah's card",
                     "Sarah disputed this payment and the bank took it back. S$80 is off your wallet, and goes back if the dispute is won." ],
                   disputed.call("CHARGEBACK", "REQUIRES_RESPONSE")
      assert_equal "Sarah disputed this payment and the bank gave it back. S$80 is back in your wallet.",
                   disputed.call("CHARGEBACK", "WON").last
      assert_equal "Sarah disputed this payment and the bank took it back. S$80 is off your wallet.",
                   disputed.call("PRE_ARBITRATION", "LOST").last
    end
  end

  test "what the coach earned is said with their own code, and not beside credit or when the wallet has another sum" do
    give_card(sarah)
    code = daniel.promo_codes.create!(code: "SUMMER10", percent_off: 50)
    with_code = lesson(promo_code: code)
    part = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 12:00"), ends_at: t("2026-12-15 13:00"), reserved_credit_minutes: 30)
    with_payments do
      [ with_code, part ].each do |one|
        Payments::Charge.new(one, now: ended_at).call
        one.update!(status: "completed")
      end
      assert_equal [ "S$40 charged to Sarah's card", "Sarah used your code SUMMER10: S$40 off. You earned S$37.56 after HiCoach's S$2.44 fee." ],
                   money(with_code, at: ended_at)
      assert_nil money(part, at: ended_at).last

      CoachEarning.create!(coach_profile: daniel, lesson: with_code, source: "refund", amount_cents: -100, earned_at: ended_at)
      assert_equal "Sarah used your code SUMMER10: S$40 off.", money(with_code, at: ended_at).last
    end
  end

  test "a cancellation that isn't charged, and a lesson paid by credit alone" do
    give_card(sarah)
    freed = lesson
    credit = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"), reserved_credit_minutes: 60)
    with_payments do
      hold(freed)
      freed.update!(status: "cancelled")
      Cancellation.create!(lesson: freed, reason: "coach", inside_window: false)
      assert_equal [ "Nothing charged to Sarah's card", nil ], money(freed)
      assert_equal [ "1 h of Sarah's credit reserved", nil ], money(credit)
    end
  end
end
