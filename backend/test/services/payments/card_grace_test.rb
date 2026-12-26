require "test_helper"

# Cards that don't transfer (spec): Sarah was moved from the old app with no card. Her lesson is on
# Tue 15 Dec at 10 am, so its hold is due from Wed 9 Dec and its deadline is Mon 14 Dec at 10 am.
class PaymentsCardGraceTest < ActiveJob::TestCase
  include ActionMailer::TestHelper

  def now = t("2026-12-12 08:45")
  def sarah = users(:sarah_koh)
  def booked = @booked ||= create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))

  def moved(at: now) = V1Import.create!(v1_table: "users", v1_id: SecureRandom.uuid, v2_table: "users", v2_id: sarah.id, created_at: at)

  def run_at(time) = travel_to(time) { CardHoldsJob.perform_now }
  def reminders = Notification.where(lesson: booked, kind: "lesson_card_missing").order(:created_at)
  def card_missing?(at) = Coach::LessonDetails.new(booked.coach_profile, booked.reload, now: at).call[:lesson][:card_missing]

  test "told at once, then each later day at 10 am, until the deadline cancels the lesson" do
    moved
    booked
    with_payments do
      run_at(now)
      assert_equal [ now ], reminders.pluck(:created_at)
      run_at(t("2026-12-12 10:05"))
      run_at(t("2026-12-13 09:55"))
      assert_equal 1, reminders.count

      run_at(t("2026-12-13 10:00"))
      run_at(t("2026-12-13 10:05"))
      assert_equal [ now, t("2026-12-13 10:00") ], reminders.pluck(:created_at)

      run_at(t("2026-12-14 10:00"))
    end
    assert_equal 2, reminders.count
    assert_equal "failed_hold", booked.reload.cancellation.reason
    told = Notification.where(lesson: booked, kind: "lesson_hold_failed").index_by(&:user)
    assert_equal "You have no card saved, so your lesson with Daniel on Tue 15 Dec, 10:00 am is cancelled. Nothing was charged. " \
                 "Add a card, then book again.", told[sarah].body
    assert_equal "Sarah has no card saved, so the lesson with Sarah on Tue 15 Dec, 10:00 am is cancelled. Nothing was charged.",
                 told[users(:daniel)].body
    with_payments do
      note = -> { Coach::LessonDetails.new(booked.coach_profile, booked.reload, now: t("2026-12-14 11:00")).call.dig(:payment, :note) }
      assert_equal "The lesson was cancelled because Sarah had no saved card.", note.call
      give_card(sarah)
      CardPayment.create!(payer: sarah, lesson: booked, payment_card: sarah.payment_cards.sole, amount_cents: 8000, status: "failed")
      assert_equal "The lesson was cancelled because Sarah's payment couldn't be held.", note.call
    end
  end

  test "at night it waits until 8 am, unless the lesson is lost by then" do
    moved(at: t("2026-12-12 05:00"))
    booked
    with_payments do
      run_at(t("2026-12-12 05:10"))
      run_at(t("2026-12-12 07:59"))
      assert_empty reminders
      run_at(t("2026-12-12 08:00"))
      assert_equal [ t("2026-12-12 08:00") ], reminders.pluck(:created_at)

      Notification.delete_all
      booked.update!(starts_at: t("2026-12-14 08:00"), ends_at: t("2026-12-14 09:00"))
      run_at(t("2026-12-12 22:00"))
      assert_equal t("2026-12-12 22:00"), reminders.sole.created_at
    end
  end

  test "at night a lesson of the first day is asked to be paid for at once only when it starts by 8 am" do
    moved(at: t("2026-12-12 05:00"))
    early, later = [ "08:00", "09:00" ].map { create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-12 #{_1}"), ends_at: t("2026-12-12 #{_1}") + 30.minutes) }
    [ early, later ].each { V1Import.create!(v1_table: "lessons", v1_id: SecureRandom.uuid, v2_table: "lessons", v2_id: _1.id, created_at: t("2026-12-12 05:00"), booked_for: _1.starts_at) }
    told = -> { Notification.where(user: sarah, kind: "lesson_card_missing").count }
    with_payments do
      later.update!(status: "cancelled")
      run_at(t("2026-12-12 05:10"))
      assert_equal 1, told.call
      Notification.delete_all
      later.update!(status: "confirmed")
      early.update!(status: "cancelled")
      run_at(t("2026-12-12 05:15"))
      assert_equal 0, told.call
      run_at(t("2026-12-12 08:00"))
      assert_equal 1, told.call
    end
  end

  test "the coach reads by when the card is needed, not that HiCoach won't take the payment" do
    read = ->(at) { Coach::LessonDetails.new(booked.coach_profile, booked.reload, now: at).call[:payment].values_at(:line, :note) }
    moved
    with_payments do
      # Before the hold is due, once it is, and with a customer at Airwallex but still no card.
      without = [ "S$80 to pay", "Sarah has no card saved yet. Without one by Mon 14 Dec, 10:00 am, the lesson is cancelled." ]
      assert_equal without, read.call(t("2026-12-08 09:00"))
      assert_equal without, read.call(now)
      sarah.update!(airwallex_customer_id: "cus_sarah")
      assert_equal without, read.call(now)
      give_card(sarah)
      assert_match(/\AThe card isn't held yet\./, read.call(now).last)
    end
  end

  test "Your card says that a card from the old app didn't move, until they save one here" do
    line = -> { Student::CardPage.new(sarah.reload, now: now).none_line }
    usual = "Lessons are paid by card. Add yours once and it is used for every lesson you book."
    assert_equal usual, line.call
    moved
    assert_equal "If you had a card in the old HiCoach app, it didn't move over. #{usual}", line.call
    card = give_card(sarah)
    assert_nil line.call
    card.update!(status: "disabled")
    assert_equal usual, line.call
  end

  test "their own Home and lesson page say by when the card is needed, before any notice and until nothing is at stake" do
    page = ->(user = sarah, at: now) { Student::LessonPage.new(booked.reload, user, now: at).add_card_line }
    home = ->(at: now) { Student::Home.new(sarah.reload, now: at).expired_card }
    with_payments do
      booked
      # Booked before payments were on, by someone never set up to pay by card: nothing cancels it for that.
      assert_nil page.call
      assert_nil home.call

      moved
      assert_equal "This lesson is cancelled if there is no card by Mon 14 Dec, 10:00 am. Add your card in Account, Your card.", page.call
      one = "Your lesson with Daniel on Tue 15 Dec, 10:00 am is cancelled if there is no card by Mon 14 Dec, 10:00 am."
      assert_equal({ title: "Add your card", line: one, button: "Add a card" }, home.call)
      later = create_confirmed(learner: :sarah_koh, starts_at: t("2027-01-06 10:00"), ends_at: t("2027-01-06 11:00"))
      assert_equal "#{one} Later lessons need it too.", home.call[:line]
      later.destroy!

      # The time has passed: the next run cancels it, and there is nothing left to add a card for.
      assert_nil page.call(at: t("2026-12-14 10:00"))
      assert_nil home.call(at: t("2026-12-14 10:00"))

      booked.update!(reserved_credit_minutes: 60)
      assert_nil page.call
      assert_nil home.call
      booked.update!(reserved_credit_minutes: 0)

      give_card(sarah)
      assert_nil page.call
      assert_nil home.call
    end
  end

  test "someone whose first lesson is months after the move is asked once it is 6 days away, then daily, and keeps it with a card" do
    travel_to(now)
    moved(at: now - 90.days)
    kept, lost = [ 16, 17 ].map { lesson_on(_1) }
    with_payments do
      run_at(t("2026-12-10 09:55"))
      assert_empty told
      run_at(t("2026-12-10 10:00"))
      assert_equal "Add your card to keep your lesson on Wed 16 Dec", told.sole.title
      assert_equal [ kept.id ].to_set, Payments::CardGrace.missing_ids([ kept, lost ], now: t("2026-12-10 10:00"))
      run_at(t("2026-12-11 10:00"))
      assert_equal "Add your card for 2 lessons", told.last.title

      # Airwallex ends the permission of the card they added: the words no longer blame the move.
      run_at(t("2026-12-12 09:00"))
      travel_to(t("2026-12-12 09:30"))
      give_card(sarah).update!(status: "disabled")
      run_at(t("2026-12-12 10:00"))
      assert_match(/\AYour saved card can't be used any more\. These lessons need one:/, told.last.body)

      give_card(sarah)
      run_at(t("2026-12-12 10:05"))
      assert_equal %w[held held], [ kept, lost ].map { _1.card_payments.sole.status }
      run_at(t("2026-12-13 10:00"))
    end
    assert_equal 3, told.count
  end

  test "the notice says what to do and by when, on the phone and by email, even with a phone the push reaches" do
    moved
    booked
    give_phone(sarah)
    with_payments do
      with_push do |fake|
        run_at(now)
        notice = reminders.sole
        assert notice.emailed_at
        assert_enqueued_emails 1
        travel_to(now) { perform_enqueued_jobs(only: PushJob) }
        assert_equal 1, fake.sent.size
        assert_equal "Add your card to keep your lesson on Tue 15 Dec", notice.reload.title
        assert_equal "You have no card saved in the new HiCoach app, so the payment for your lesson with Daniel " \
                     "on Tue 15 Dec, 10:00 am can't be held yet. Add your card by Mon 14 Dec, 10:00 am, or the lesson is cancelled.",
                     notice.body
      end
    end
  end

  test "a card added stops the reminders and the coach's flag, and the hold is placed" do
    moved
    booked
    with_payments do
      run_at(now)
      assert card_missing?(now)

      give_card(sarah)
      run_at(t("2026-12-12 09:00"))
      run_at(t("2026-12-13 10:00"))
    end
    assert_equal 1, reminders.count
    assert_equal "held", CardPayment.find_by!(lesson: booked).status
    assert_not card_missing?(t("2026-12-13 10:00"))
  end

  test "credit that comes to pay for all of the lesson stops the reminders and the coach's flag" do
    moved
    booked
    with_payments do
      run_at(now)
      assert card_missing?(now)

      travel_to(t("2026-12-12 12:00")) do
        Credits::TopUp.call(CreditBatch.create!(payer: sarah, coach_profile: booked.coach_profile, sport: booked.sport, source: "moved", minutes: booked.duration_minutes,
                                                added_at: Time.current, expires_on: Date.new(2027, 12, 1)))
      end
      assert_not card_missing?(t("2026-12-12 12:00"))
      run_at(t("2026-12-13 10:00"))
    end
    assert_equal [ 1, "confirmed" ], [ reminders.count, booked.reload.status ]
  end

  def lesson_on(day, learner: :sarah_koh, at: "10:00")
    create_confirmed(learner: learner, payer: sarah, starts_at: t("2026-12-#{day} #{at}"), ends_at: t("2026-12-#{day} #{at}") + 1.hour)
  end

  def told = Notification.where(user: sarah, kind: "lesson_card_missing").order(:created_at)

  test "several lessons are one notice and one email a day, with the date for each" do
    moved
    near, far = [ 15, 17 ].map { lesson_on(_1) }
    with_payments do
      assert_enqueued_emails(1) { 2.times { run_at(now) } }
      notice = told.sole
      body = "You have no card saved in the new HiCoach app. These lessons need one: " \
             "Your lesson with Daniel on Tue 15 Dec, 10:00 am is cancelled if there is no card by Mon 14 Dec, 10:00 am. " \
             "Your lesson with Daniel on Thu 17 Dec, 10:00 am is cancelled if there is no card by Wed 16 Dec, 10:00 am."
      assert_equal [ "Add your card for 2 lessons", body ], [ notice.title, notice.body ]
      email = travel_to(now) { ReminderMailer.urgent(notice).message }
      assert_equal "Add your card for 2 lessons", email.subject
      assert_match "Thu 17 Dec, 10:00 am is cancelled if there is no card by Wed 16 Dec, 10:00 am.", email.text_part.decoded
      assert_equal [ near.id, far.id ].to_set, Payments::CardGrace.missing_ids([ near, far ], now: now)

      run_at(t("2026-12-13 09:55"))
      assert_equal 1, told.count
      run_at(t("2026-12-13 10:00"))
      assert_equal 2, told.count

      # The first is cancelled at its deadline, and the reminder of that morning names the one that is left.
      run_at(t("2026-12-14 10:00"))
      assert_equal %w[cancelled confirmed], [ near, far ].map { _1.reload.status }
      assert_equal "Add your card to keep your lesson on Thu 17 Dec", told.last.title
    end
  end

  test "a moved card is declined: their own Home and lesson page say so, and by when, until another card is there" do
    moved_card
    booked
    page = -> { Student::LessonPage.new(booked.reload, sarah, now: now).add_card_line }
    home = -> { Student::Home.new(sarah.reload, now: now).expired_card }
    with_payments do |fake|
      assert_nil page.call
      assert_nil home.call

      fake.decline_with = "insufficient_funds"
      run_at(now)
      assert_equal "Your card was declined. This lesson is cancelled if there is no working card by Mon 14 Dec, 10:00 am. " \
                   "Add another card in Account, Your card.", page.call
      assert_equal({ title: "Your card was declined", button: "Change your card",
                     line: "Your lesson with Daniel on Tue 15 Dec, 10:00 am is cancelled if there is no working card by Mon 14 Dec, 10:00 am." }, home.call)

      PaymentCard.where(user: sarah).update_all(status: "replaced")
      give_card(sarah)
      assert_nil page.call
      assert_nil home.call
    end
  end

  test "after a day on which nothing ran, the next reminder still waits for 10 am" do
    moved
    lesson_on(17)
    with_payments do
      run_at(now)
      run_at(t("2026-12-14 03:00"))
      assert_equal 1, told.count
      run_at(t("2026-12-14 10:00"))
      assert_equal 2, told.count
    end
  end

  test "a lesson whose hold falls due later that day waits for the next morning's list, and its coach sees the flag at once" do
    moved
    first, later = lesson_on(15), lesson_on(18, at: "15:00")
    with_payments do
      run_at(now)
      assert_equal "Add your card to keep your lesson on Tue 15 Dec", told.sole.title
      run_at(t("2026-12-12 15:00"))
      assert_equal 1, told.count
      assert_equal [ first.id, later.id ].to_set, Payments::CardGrace.missing_ids([ first, later ], now: t("2026-12-12 15:00"))
      run_at(t("2026-12-13 10:00"))
      assert_equal "Add your card for 2 lessons", told.last.title
    end
  end

  test "a lesson that would be cancelled before the next morning's list, or soon after it, is asked about at once" do
    moved
    lesson_on(15)
    with_payments do
      run_at(now)
      lesson_on(14, at: "09:00")
      run_at(t("2026-12-12 12:00"))
      assert_equal 2, told.count
      lesson_on(15, at: "15:00")
      run_at(t("2026-12-12 12:02"))
      assert_equal 2, told.count, "its card is needed more than a day after the next morning's list, which has it"
      lesson_on(14, at: "15:00")
      run_at(t("2026-12-12 12:05"))
      assert_equal 3, told.count
      run_at(t("2026-12-12 12:10"))
      assert_equal 3, told.count
    end
  end

  test "a lesson that goes ahead is in the list with what is taken for it, and a parent reads whose each is" do
    soon
    lesson_on(15, learner: :chloe)
    with_payments { run_at(now) }
    assert_equal "You have no card saved in the new HiCoach app. These lessons need one: " \
                 "Your lesson with Daniel on Sun 13 Dec, 7:00 am goes ahead, and S$80 is taken when it ends. " \
                 "Chloe's lesson with Daniel on Tue 15 Dec, 10:00 am is cancelled if there is no card by Mon 14 Dec, 10:00 am.", told.sole.body
  end

  test "the coach's lists flag the lesson too" do
    moved
    booked
    with_payments { run_at(now) }
    cards = Coach::LessonCard.for_list([ booked.reload ], now: now)
    assert_equal [ true ], cards.map { _1[:card_missing] }
  end

  # A card that came over from the old app and is declined in the 2 weeks (Joshua, M122).
  def moved_card(at: now)
    moved(at: at)
    give_card(sarah).tap { V1Import.create!(v1_table: "payment_methods", v1_id: SecureRandom.uuid, v2_table: "payment_cards", v2_id: _1.id, created_at: at) }
  end

  test "a moved card that is declined keeps the lesson until its deadline: another is asked for each day, and it is tried once a day" do
    moved_card
    booked
    with_payments do |fake|
      fake.decline_with = "insufficient_funds"
      2.times { |i| run_at(now + (i * 5).minutes) }
      assert_equal [ "confirmed", 1, 1 ], [ booked.reload.status, booked.card_payments.count, reminders.count ]
      assert_equal "Add another card to keep your lesson on Tue 15 Dec", reminders.sole.title
      assert_equal "Your card was declined, so the payment for your lesson with Daniel on Tue 15 Dec, 10:00 am can't be held yet. " \
                   "Add another card by Mon 14 Dec, 10:00 am, or the lesson is cancelled.", reminders.sole.body
      assert_equal "Sarah's card was declined. HiCoach asks Sarah for another every day. If there is no working card by Mon 14 Dec, 10:00 am, " \
                   "the lesson is cancelled.", Coach::LessonDetails.new(booked.coach_profile, Lesson.find(booked.id), now: now).call.dig(:payment, :note)

      # Tried again a day later, which doesn't make it a second notice that day.
      [ "2026-12-13 08:45", "2026-12-13 08:50", "2026-12-13 09:55", "2026-12-13 10:00", "2026-12-13 10:05" ].each { run_at(t(_1)) }
      assert_equal [ 2, 2 ], [ booked.card_payments.count, reminders.count ]

      run_at(t("2026-12-14 10:00"))
      assert_equal [ "cancelled", "failed_hold" ], [ booked.reload.status, booked.cancellation.reason ]
      assert_empty CoachEarning.where(lesson: booked)
    end
  end

  test "Airwallex can't be reached at the deadline: who had a card declined is told to check it, who added a new one waits" do
    moved_card
    booked
    other = lesson_on(16)
    told = ->(lesson, kind) { Notification.find_by!(user: sarah, lesson: lesson, kind: kind).body }
    with_payments do |fake|
      fake.decline_with = "insufficient_funds"
      run_at(now)
      fake.down = true
      run_at(t("2026-12-14 10:00"))
      assert_equal "We couldn't hold the payment, so your lesson with Daniel on Tue 15 Dec, 10:00 am is cancelled. Nothing was charged. " \
                   "Check your card, then book again.", told.(booked, "lesson_hold_failed")

      PaymentCard.where(user: sarah).update_all(status: "replaced")
      give_card(sarah)
      run_at(other.starts_at - 1.day)
      assert_equal [ "confirmed", nil ], [ other.reload.status, other.lost_hold ]
      run_at(other.starts_at - 12.hours)
      assert_equal [ "confirmed", "waiting" ], [ other.reload.status, other.lost_hold.status ]
      assert_match(/can't reach the bank .* Nothing is wrong with your card/, told.(other, "lesson_hold_lost"))
    end
  end

  test "the moved card works the next day, or another is added: the lesson is held once" do
    moved_card
    other = lesson_on(16)
    with_payments do |fake|
      fake.decline_with = "insufficient_funds"
      run_at(now)
      fake.decline_with = nil
      run_at(now + 5.minutes)
      assert_equal %w[failed], other.card_payments.pluck(:status)
      run_at(now + 1.day + 5.minutes)
      run_at(now + 1.day + 10.minutes)
      assert_equal %w[failed held], other.card_payments.order(:created_at).pluck(:status)

      fake.decline_with = "insufficient_funds"
      travel_to(t("2026-12-13 09:00"))
      third = lesson_on(17)
      run_at(t("2026-12-13 09:00"))
      fake.decline_with = nil
      PaymentCard.where(user: sarah).update_all(status: "replaced")
      give_card(sarah)
      run_at(t("2026-12-13 09:05"))
      assert_equal %w[failed held], third.card_payments.order(:created_at).pluck(:status)
    end
  end

  test "a moved card declined for every lesson at once loses none of them" do
    moved_card
    lessons = [ 15, 16, 17 ].map { lesson_on(_1) }
    with_payments do |fake|
      fake.decline_with = "do_not_honor"
      run_at(now)
    end
    assert_equal %w[confirmed], lessons.map { _1.reload.status }.uniq
    assert_equal "Add another card for 3 lessons", told.sole.title
  end

  # Airwallex answers with an error in place of the bank's no: the card's number came over wrong, say.
  def refusing(fake, status: 404, &run)
    fake.stub(:confirm_hold, ->(*, **) { raise Payments::Unavailable.new("refused", status: status, code: "resource_not_found") }, &run)
  end

  test "a moved card that Airwallex itself won't take: another is asked for at once, staff hear of it once, and a new card holds the lesson" do
    moved_card
    booked
    with_payments do |fake|
      told_staff = capture_error_reports(Payments::Unavailable) do
        refusing(fake) { [ now, now + 5.minutes, now + 1.day + 5.minutes ].each { |at| run_at(at) } }
      end
      assert_equal [ "confirmed", %w[failed failed] ], [ booked.reload.status, booked.card_payments.pluck(:status) ]
      assert_equal "Add another card to keep your lesson on Tue 15 Dec", reminders.first.title
      assert_equal now, reminders.first.created_at
      assert_equal 1, told_staff.size

      PaymentCard.where(user: sarah).update_all(status: "replaced")
      give_card(sarah)
      run_at(now + 1.day + 10.minutes)
      assert booked.card_payments.order(:created_at).last.held?
    end
  end

  test "it isn't the card, or the money may be held all the same: nobody is asked for another, and nothing is held twice" do
    moved_card
    booked
    with_payments do |fake|
      refusing(fake, status: 403) { run_at(now) }
      assert_equal [ "starting" ], booked.card_payments.pluck(:status)

      # Airwallex held it, and answered with an error.
      held = ->(id, **) { fake.approve(id) && raise(Payments::Unavailable.new("refused", status: 400, code: "invalid_status_for_operation")) }
      fake.stub(:confirm_hold, held) { run_at(now + 5.minutes) }
      run_at(now + 10.minutes)
      assert_equal [ [ "held" ], 1 ], [ booked.card_payments.pluck(:status), fake.held.size ]
      assert_empty reminders
    end
  end

  test "the coach isn't told to remind them about a lesson that lost its hold: they choose whether to teach it" do
    moved
    give_card(sarah)
    booked
    with_payments do
      later = lesson_on(18)
      run_at(t("2026-12-12 10:00"))
      hold = booked.card_payments.sole
      assert hold.held?
      sarah.payment_cards.sole.update!(status: "disabled")
      later.card_payments.destroy_all
      # Lost after the deadline, so nothing cancels the lesson for the card any more.
      hold.update!(status: "released", settled_at: t("2026-12-14 10:05"))
      [ "2026-12-14 10:10", "2026-12-15 08:00" ].each { run_at(t(_1)) }

      assert_equal [ "confirmed", true ], [ booked.reload.status, booked.lost_hold.waiting? ]
      assert_equal Set[later.id], Payments::CardGrace.missing_ids([ booked, later.reload ], now: t("2026-12-15 08:05"))
      assert_not card_missing?(t("2026-12-15 08:05"))
    end
  end

  test "the usual rule cancels at once: a card added in v2, and a moved one declined after the 2 weeks" do
    moved
    give_card(sarah)
    booked
    with_payments do |fake|
      fake.decline_with = "insufficient_funds"
      run_at(now)
      assert_equal "cancelled", booked.reload.status

      V1Import.delete_all
      PaymentCard.where(user: sarah).update_all(status: "replaced")
      moved_card(at: now - 14.days)
      late = lesson_on(16)
      run_at(now + 5.minutes)
      assert_equal "cancelled", late.reload.status
    end
  end

  test "a payer who was never set up to pay by card, or has a card, is not reminded" do
    booked
    with_payments { run_at(now) }
    assert_empty reminders

    moved
    give_card(sarah)
    with_payments { run_at(now) }
    assert_empty reminders
    assert_equal "held", booked.card_payments.sole.status
  end

  # Joined here: Airwallex knows them, and there is no card (M133's second part).
  def joined = sarah.update!(airwallex_customer_id: "cus_sarah")

  test "somebody who joined here with no card is asked 6 days before the lesson, then daily, once each" do
    joined
    booked
    with_payments do
      [ "2026-12-09 09:55", "2026-12-09 10:00", "2026-12-09 10:05", "2026-12-10 09:55", "2026-12-10 10:00", "2026-12-10 10:05" ].each { run_at(t(_1)) }
      assert_equal [ t("2026-12-09 10:00"), t("2026-12-10 10:00") ], reminders.pluck(:created_at)
      assert_equal [ "Add your card to keep your lesson on Tue 15 Dec",
                     "You have no card saved, so the payment for your lesson with Daniel on Tue 15 Dec, 10:00 am can't be held yet. " \
                     "Add your card by Mon 14 Dec, 10:00 am, or the lesson is cancelled." ], [ reminders.last.title, reminders.last.body ]
      assert card_missing?(t("2026-12-10 10:05"))

      give_card(sarah)
      run_at(t("2026-12-10 10:10"))
      run_at(t("2026-12-11 10:00"))
      assert_equal [ 2, "held" ], [ reminders.count, booked.reload.card_payments.sole.status ]
      assert_not card_missing?(t("2026-12-11 10:00"))
    end
  end

  test "somebody who joined here gets one email for each notice, for all their lessons, and none when they can't be reached" do
    joined
    booked
    with_payments do
      assert_emails(1) { perform_enqueued_jobs { run_at(now) } }
      lesson_on(16)
      assert_emails(1) { perform_enqueued_jobs { run_at(t("2026-12-13 10:00")) } }
      text = ActionMailer::Base.deliveries.last.text_part.body.to_s.squish
      assert_includes text, "You have no card saved. These lessons need one:"

      # From here the lesson on the 15th is lost, and its coach is emailed about that.
      lesson_on(18)
      addresses = [ sarah.email, "ann@app-review.example" ]
      sarah.update_columns(reminder_emails_stopped_at: Time.current)
      perform_enqueued_jobs { run_at(t("2026-12-14 10:00")) }
      sarah.update_columns(reminder_emails_stopped_at: nil, email: "ann@app-review.example")
      perform_enqueued_jobs { run_at(t("2026-12-15 10:00")) }
      assert_equal [ 4, 2 ], [ told.count, ActionMailer::Base.deliveries.count { (_1.to & addresses).any? && _1.subject.start_with?("Add your card") } ]
    end
  end

  test "somebody who joined here reads it on Home and on the lesson's page, and so does their coach" do
    joined
    booked
    with_payments do
      assert_equal "This lesson is cancelled if there is no card by Mon 14 Dec, 10:00 am. Add your card in Account, Your card.",
                   Student::LessonPage.new(booked, sarah, now: now).add_card_line
      assert_equal "Add your card", Student::Home.new(sarah, now: now).expired_card[:title]
      assert_equal "Sarah has no card saved yet. Without one by Mon 14 Dec, 10:00 am, the lesson is cancelled.",
                   Coach::LessonDetails.new(booked.coach_profile, booked, now: now).call.dig(:payment, :note)
    end
  end

  test "the coach isn't told to remind them about a lesson that lost its hold: they choose whether to teach it, for somebody who joined here too" do
    give_card(sarah)
    booked
    with_payments do
      later = lesson_on(18)
      run_at(t("2026-12-12 10:00"))
      hold = booked.card_payments.sole
      assert hold.held?
      sarah.payment_cards.sole.update!(status: "disabled")
      later.card_payments.destroy_all
      # Lost after the deadline, so nothing cancels the lesson for the card any more.
      hold.update!(status: "released", settled_at: t("2026-12-14 10:05"))
      [ "2026-12-14 10:10", "2026-12-15 08:00" ].each { run_at(t(_1)) }

      assert_equal [ "confirmed", true ], [ booked.reload.status, booked.lost_hold.waiting? ]
      lessons = [ booked, later.reload ]
      assert_equal Set[later.id], Payments::CardGrace.missing_ids(lessons, now: t("2026-12-15 08:05"))
      assert_not card_missing?(t("2026-12-15 08:05"))
    end
  end

  test "a card that stopped has its own notice, and the reminders carry on from the next day" do
    give_card(sarah)
    booked
    with_payments do
      card = sarah.payment_cards.sole
      card.update!(status: "disabled")
      travel_to(now) { Payments::CardStopped.tell(card, now: now) }
      run_at(now + 5.minutes)
      assert_empty reminders
      run_at(t("2026-12-13 10:00"))
      assert_match(/\AYour saved card can't be used any more, so the payment for your lesson/, reminders.sole.body)
    end
  end

  test "a lesson they were told about, then moved so that it needs the card sooner, is asked about at once, and once" do
    give_card(sarah)
    with_payments do
      later = lesson_on(29)
      card = sarah.payment_cards.sole
      card.update!(status: "disabled")
      travel_to(now) { Payments::CardStopped.tell(card, now: now) }
      run_at(now + 5.minutes)
      assert_empty told

      # Its card is needed by 13 Dec, 9 am now, before the next reminder at 10 am.
      later.update!(starts_at: t("2026-12-14 09:00"), ends_at: t("2026-12-14 10:00"))
      2.times { run_at(now + 10.minutes + _1.minutes) }
      assert_match(/Add your card by Sun 13 Dec, 9:00 am, or the lesson is cancelled/, told.sole.body)

      # The other way, they have longer than they were told: that waits for the next reminder.
      later.update!(starts_at: t("2026-12-14 09:30"), ends_at: t("2026-12-14 10:30"))
      run_at(now + 20.minutes)
      assert_equal 1, told.count

      later.update!(starts_at: t("2026-12-14 08:30"), ends_at: t("2026-12-14 09:30"))
      run_at(now + 25.minutes)
      assert_equal 2, told.count
      assert_match(/by Sun 13 Dec, 8:30 am/, told.last.body)
    end
  end

  test "a lesson moved later and back again is asked about at once: the last notice counts, not an earlier one with the same time" do
    joined
    lesson = lesson_on(14, at: "09:00")
    with_payments do
      run_at(t("2026-12-11 10:00"))
      assert_match(/by Sun 13 Dec, 9:00 am/, told.sole.body)

      lesson.update!(starts_at: t("2026-12-17 09:00"), ends_at: t("2026-12-17 10:00"))
      run_at(t("2026-12-12 10:00"))
      assert_match(/by Wed 16 Dec, 9:00 am/, told.last.body)

      lesson.update!(starts_at: t("2026-12-14 09:00"), ends_at: t("2026-12-14 10:00"))
      2.times { run_at(t("2026-12-12 12:00") + _1.minutes) }
      assert_equal 3, told.count
      assert_match(/by Sun 13 Dec, 9:00 am/, told.last.body)
    end
  end

  test "credit that pays for all of it, for somebody who joined here: nothing is asked" do
    joined
    give_credit(sarah, 60)
    booked
    with_payments { run_at(now) }
    assert_empty reminders
  end

  # Sarah's place in Daniel's class on Tue 22 Dec, 8 to 9 am: it is held from Wed 16 Dec, 8 am, and its deadline is Mon 21 Dec, 8 am.
  def class_place(starts_at: "2026-12-22 08:00")
    CoachSport.find_or_create_by!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis)) { _1.hourly_rate_cents = 8000 }
    params = { starts_at: t(starts_at).iso8601, duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 4, min_students: 1,
               title: "Beginners' clinic", rates: (1..4).map { { students: _1, hourly_rate_cents: 6000 } } }
    group_class = GroupClasses::Create.new(coach_profiles(:daniel), ActionController::Parameters.new(params), now: now).call
    GroupClassPlace.create!(group_class: group_class, learner: learners(:sarah_koh), payer: sarah)
  end

  def run_both_at(time)
    run_at(time)
    travel_to(time) { ClassPaymentsJob.perform_now }
  end

  test "a place in a class with no card is asked about 6 days before, then daily, and is given up at its deadline" do
    joined
    place = class_place
    with_payments do
      [ "2026-12-16 07:55", "2026-12-16 08:00", "2026-12-16 08:05", "2026-12-17 09:55", "2026-12-17 10:00", "2026-12-17 10:05" ].each { run_both_at(t(_1)) }
      assert_equal [ t("2026-12-16 08:00"), t("2026-12-17 10:00") ], told.order(:created_at).pluck(:created_at)
      assert_equal [ "Add your card to keep your place in the class on Tue 22 Dec",
                     "You have no card saved, so the payment for your place in Beginners' clinic with Daniel on Tue 22 Dec, 8:00 am can't be held yet. " \
                     "Add your card by Mon 21 Dec, 8:00 am, or the place is given up." ], [ told.last.title, told.last.body ]

      run_both_at(t("2026-12-21 07:55"))
      assert_equal "confirmed", place.reload.status
      asked = told.count
      run_both_at(t("2026-12-21 08:00"))
      run_both_at(t("2026-12-21 10:00"))
      assert_equal [ "cancelled", asked ], [ place.reload.status, told.count ]
    end
  end

  test "a card added holds the place and stops the reminders about it" do
    joined
    place = class_place
    with_payments do
      run_both_at(t("2026-12-16 08:00"))
      assert_not Emails::Urgent.settled?(told.sole, t("2026-12-16 08:00"))
      give_card(sarah)
      run_both_at(t("2026-12-16 08:05"))
      run_both_at(t("2026-12-17 10:00"))
      assert_equal [ 1, "held" ], [ told.count, place.card_payments.sole.status ]
      assert Emails::Urgent.settled?(told.sole, t("2026-12-17 10:00"))
    end
  end

  test "lessons and places are one notice and one email a day, the soonest first" do
    joined
    class_place
    with_payments do
      lesson_on(21)
      assert_emails(1) { perform_enqueued_jobs { run_at(t("2026-12-16 10:00")) } }
      assert_equal [ "Add your card for 2 bookings",
                     "You have no card saved. These bookings need one: " \
                     "Your lesson with Daniel on Mon 21 Dec, 10:00 am is cancelled if there is no card by Sun 20 Dec, 10:00 am. " \
                     "Your place in Beginners' clinic with Daniel on Tue 22 Dec, 8:00 am is given up if there is no card by Mon 21 Dec, 8:00 am." ],
                   [ told.sole.title, told.sole.body ]

      # The place is the soonest of the two now, and the email still finds whom to go to.
      lesson_on(21).update!(starts_at: t("2026-12-22 10:00"), ends_at: t("2026-12-22 11:00"))
      assert_emails(1) { perform_enqueued_jobs { run_at(t("2026-12-17 10:00")) } }
      assert_equal 2, told.count
    end
  end

  test "a card that stopped after they joined: told then, and reminded from 6 days before the class" do
    card = give_card(sarah)
    class_place
    with_payments do
      card.update!(status: "disabled")
      travel_to(now) { Payments::CardStopped.tell(card, now: now) }
      run_at(t("2026-12-16 07:55"))
      assert_empty told
      run_at(t("2026-12-16 10:00"))
      assert_match(/\AYour saved card can't be used any more, so the payment for your place in Beginners' clinic/, told.sole.body)
    end
  end

  test "nobody is asked about a place that isn't lost for a card" do
    joined
    place = class_place
    at = t("2026-12-16 10:00")
    with_payments do
      # Paid by a month, given up, no customer at Airwallex (left alone by ClassPaymentsJob), and an account switched off.
      place.update_columns(monthly: true)
      run_at(at)
      place.update_columns(monthly: false, status: "cancelled")
      run_at(at)
      place.update!(status: "confirmed")
      customer = sarah.airwallex_customer_id
      sarah.update!(airwallex_customer_id: nil)
      run_at(at)
      sarah.update!(airwallex_customer_id: customer, switched_off_at: at)
      run_at(at)
      assert_empty told
      sarah.update!(switched_off_at: nil)
      run_at(at)
      assert_equal 1, told.count
    end
  end

  test "no email about a place to somebody who stopped them" do
    joined
    class_place
    sarah.update_columns(reminder_emails_stopped_at: now)
    with_payments { assert_no_emails { perform_enqueued_jobs { run_at(t("2026-12-16 10:00")) } } }
    assert_equal 1, told.count
  end

  # A lesson that came over as booked, starting less than 2 days after the import.
  def soon(starts_at = t("2026-12-13 07:00"))
    @booked ||= create_confirmed(learner: :sarah_koh, starts_at: starts_at, ends_at: starts_at + 1.hour).tap do |lesson|
      moved
      V1Import.create!(v1_table: "bookings", v1_id: SecureRandom.uuid, v2_table: "lessons", v2_id: lesson.id, booked_for: starts_at, created_at: now)
    end
  end

  def charge_at(time) = travel_to(time) { CardChargesJob.perform_now }
  def note(at = now) = Coach::LessonDetails.new(soon.coach_profile, soon.reload, now: at).call
  def student_page(at = now) = Student::LessonPage.new(soon.reload, sarah, now: at)
  def goes_ahead = "The lesson goes ahead, and you're paid once the money arrives."

  test "a card they added here stopped: the words don't blame the move, for a lesson that goes ahead too" do
    soon
    give_card(sarah).update!(status: "disabled")
    with_payments do
      run_at(now)
      assert_equal "Your saved card can't be used any more, so your lesson with Daniel on Sun 13 Dec, 7:00 am isn't paid for yet. " \
                   "The lesson goes ahead. Add your card now, and S$80 is taken when it ends.", reminders.sole.body
    end
  end

  test "the same in one notice for several lessons, when the soonest is one that goes ahead" do
    soon
    lesson_on(16)
    give_card(sarah).update!(status: "disabled")
    with_payments { run_at(now) }
    assert_match(/\AYour saved card can't be used any more\. These lessons need one:/, told.sole.body)
  end

  test "a lesson that starts within 2 days of the import isn't cancelled: its payer is asked to pay at once" do
    soon
    with_payments do
      2.times { run_at(now) }
      assert_equal "confirmed", soon.reload.status
      assert card_missing?(now)
      notice = reminders.sole
      assert_equal "Add your card to pay for your lesson on Sun 13 Dec", notice.title
      assert_equal "You have no card saved in the new HiCoach app, so your lesson with Daniel on Sun 13 Dec, 7:00 am isn't paid for yet. " \
                   "The lesson goes ahead. Add your card now, and S$80 is taken when it ends.", notice.body
      assert_equal [ "S$80 to pay", "Sarah has no card saved yet. #{goes_ahead}" ], note[:payment].values_at(:line, :note)
      assert_equal "Remind Sarah Koh to add a card. #{goes_ahead}", note[:card_missing_line]
      assert_equal "This lesson isn't paid for yet. It goes ahead. Add your card in Account, Your card, and S$80 is taken when it ends.",
                   student_page.add_card_line
      unpaid = "Your lesson with Daniel on Sun 13 Dec, 7:00 am isn't paid for yet. It goes ahead. Add your card, and S$80 is taken when it ends."
      home = -> { Student::Home.new(sarah.reload, now: now).expired_card }
      assert_equal({ title: "Add your card", line: unpaid, button: "Add a card" }, home.call)
      later = lesson_on(16)
      assert_equal "#{unpaid} Your lesson with Daniel on Wed 16 Dec, 10:00 am is cancelled if there is no card by Tue 15 Dec, 10:00 am.", home.call[:line]
      later.destroy!

      charge_at(t("2026-12-13 08:05"))
    end
    assert_equal UnpaidCharge::NO_CARD, soon.reload.unpaid_charge.reason
    assert_equal "completed", soon.status
    assert_empty CoachEarning.where(lesson: soon)
  end

  test "a card added is held at the next run and charged once at the end" do
    soon
    with_payments do
      run_at(now)
      give_card(sarah)
      run_at(t("2026-12-12 09:00"))
      assert_nil student_page.add_card_line
      2.times { charge_at(t("2026-12-13 08:05")) }
    end
    assert_equal [ "charged" ], soon.reload.card_payments.pluck(:status)
    assert_equal 1, CoachEarning.where(lesson: soon).count
    assert_equal 1, reminders.count
  end

  test "Airwallex being down never cancels it, with a card from the start or one added since" do
    give_card(sarah)
    soon
    with_payments do |fake|
      fake.down = true
      3.times { |i| run_at(now + (i * 5).minutes) }
      assert_equal "confirmed", soon.reload.status
      assert_empty reminders
      assert_equal "The card isn't held yet. HiCoach keeps trying. #{goes_ahead}", note.dig(:payment, :note)

      fake.down = false
      run_at(now + 20.minutes)
    end
    assert_equal "held", soon.reload.card_payments.sole.status
  end

  test "a declined card never cancels it: it is tried once, another is asked for, and with none the money is owed" do
    give_card(sarah)
    soon
    with_payments do |fake|
      fake.decline_with = "insufficient_funds"
      3.times { |i| run_at(now + (i * 5).minutes) }
      assert_equal "confirmed", soon.reload.status
      assert_equal 1, soon.card_payments.count
      assert_equal "Your card was declined, so your lesson with Daniel on Sun 13 Dec, 7:00 am isn't paid for yet. " \
                   "The lesson goes ahead. Add another card now, and S$80 is taken when it ends.", reminders.sole.body
      assert_equal "Sarah's card was declined. #{goes_ahead}", note.dig(:payment, :note)
      assert_match "Your card was declined, so this lesson isn't paid for yet. It goes ahead.", student_page.add_card_line
      assert_equal({ title: "Your card was declined", button: "Change your card",
                     line: "Your lesson with Daniel on Sun 13 Dec, 7:00 am isn't paid for yet. It goes ahead. Add another card, and S$80 is taken when it ends." },
                   Student::Home.new(sarah.reload, now: now).expired_card)

      charge_at(t("2026-12-13 08:05"))
      assert_equal "insufficient_funds", soon.reload.unpaid_charge.reason

      fake.decline_with = nil
      travel_to(t("2026-12-13 09:00")) { Payments::Unpaid.pay(sarah, now: Time.current) }
    end
    assert soon.unpaid_charge.reload.paid?
    assert_equal 1, CoachEarning.where(lesson: soon).count
  end

  # Its S$80 was held, her bank dropped it the evening before, and it couldn't be held again: the coach decides (LostHold).
  def hold_lost_for(fake)
    card = give_card(sarah)
    soon
    run_at(now)
    held = soon.card_payments.sole
    fake.intent_becomes(held.intent_id, "CANCELLED")
    Payments::Sync.new(held, now: t("2026-12-12 15:00")).call
    yield card
    run_at(lost_at)
  end

  def lost_at = t("2026-12-12 15:05")

  # What the one who pays reads on the lesson's page in the app and on Home, both of which hicoach.app shows too.
  def assert_only_the_lost_hold(next_step)
    page = student_page(lost_at)
    assert_equal [ "We can't hold the payment for this lesson any more. #{next_step}" ],
                 Student::App::LessonScreen.new(page, sarah, now: lost_at).call[:alerts]
    home = Student::Home.new(sarah.reload, now: lost_at)
    assert_equal "1 payment to fix", home.to_approve_title
    assert_nil home.expired_card
  end

  { "declined" => ->(fake, _) { fake.decline_with = "issuer_declined" },
    "gone" => ->(_, card) { card.update!(status: "disabled") } }.each do |what, happens|
    test "its hold was lost and the card is #{what}: the payer reads that the coach can call it off, not that it goes ahead" do
      with_payments do |fake|
        hold_lost_for(fake) { |card| happens.call(fake, card) }
        assert soon.reload.lost_hold.waiting?
        assert_only_the_lost_hold "Fix it now: until it's held, Daniel can call the lesson off."
        assert_empty reminders

        travel_to(lost_at) { Payments::AnswerLostHold.new(soon, teach: true, by: users(:daniel), now: lost_at).call }
        assert_only_the_lost_hold "Daniel is still teaching it. Fix it now, or your card is tried again when the lesson ends."
      end
    end
  end

  # The card came over with her, and Airwallex itself won't have it (M214).
  def card_from_old_app
    give_card(sarah).tap { V1Import.create!(v1_table: "payment_methods", v1_id: SecureRandom.uuid, v2_table: "payment_cards", v2_id: _1.id, created_at: now) }
  end

  def with_refusal(fake, step: :confirm_hold, error: Payments::Unavailable.new("refused", status: 404, code: "resource_not_found"), &)
    fake.stub(step, ->(*, **) { raise error }, &)
  end

  test "a moved card Airwallex refuses: the lesson taught ends and is owed once, and a card added pays it and the coach once" do
    card_from_old_app
    soon
    with_payments do |fake|
      with_refusal(fake) do
        run_at(now)
        assert_equal "confirmed", soon.reload.status
        assert_difference -> { Notification.where(user: sarah, kind: "lesson_unpaid").count }, 1 do
          [ 5, 10, 15 ].each { charge_at(t("2026-12-13 08:00") + _1.minutes) }
        end
        owed = soon.reload.unpaid_charge
        assert_equal [ "completed", 8000, "resource_not_found", "your card was declined", sarah ], [ soon.status, owed.amount_cents, owed.reason, owed.why, owed.payer ]
        assert_empty CoachEarning.where(lesson: soon)
        # Pay now on the same card takes nothing, and it stays owed.
        travel_to(t("2026-12-13 08:30")) { assert_raises(Payments::Unavailable) { Payments::Unpaid.pay(sarah, now: Time.current) } }
        assert_not owed.reload.paid?
      end

      sarah.payment_cards.update_all(status: "replaced")
      give_card(sarah)
      travel_to(t("2026-12-13 09:00")) { Payments::Unpaid.pay(sarah, now: Time.current) }
      charge_at(t("2026-12-13 09:05"))
      run_at(t("2026-12-13 11:00"))
      assert_empty fake.held
    end
    assert soon.unpaid_charge.reload.paid?
    assert_equal [ 7612 ], CoachEarning.where(lesson: soon).pluck(:amount_cents)
    assert_equal 1, soon.card_payments.where(status: "charged").count
  end

  test "it isn't owed while Airwallex can't be reached, refuses HiCoach's own access or makes no payment, or for a card added here" do
    card = card_from_old_app
    soon
    after = t("2026-12-13 08:05")
    waits = ->(fake, **how) do
      with_refusal(fake, **how) { charge_at(after) }
      assert_equal [ "confirmed", nil ], soon.reload.then { [ _1.status, _1.unpaid_charge ] }
    end
    with_payments do |fake|
      waits.(fake, step: :create_payment)
      # HiCoach's payment is made there, and Airwallex doesn't know it or has closed it: that says nothing about the card.
      waits.(fake, error: Payments::OutOfReach.new("no answer"))
      assert soon.card_payments.sole.intent_id
      waits.(fake, step: :intent)
      waits.(fake, error: Payments::Unavailable.new("refused", status: 400, code: "invalid_status_for_operation"))
      waits.(fake, error: Payments::OutOfReach.new("busy", status: 429))
      waits.(fake, error: Payments::Unavailable.new("refused", status: 403, code: "forbidden"))
      V1Import.where(v2_id: card.id).delete_all
      waits.(fake)
      # It answers again: charged, once.
      2.times { charge_at(after + 5.minutes) }
    end
    assert_equal [ "charged" ], soon.reload.card_payments.pluck(:status)
    assert_nil soon.unpaid_charge
  end

  test "each new card is tried, and its payer told when that one is declined too" do
    soon
    with_payments do |fake|
      run_at(now)
      fake.decline_with = "insufficient_funds"
      [ 10, 20 ].each do |minutes|
        PaymentCard.where(user: sarah).update_all(status: "replaced")
        travel_to(now + minutes.minutes) { give_card(sarah) }
        2.times { run_at(now + (minutes + 5).minutes) }
      end
    end
    assert_equal [ nil, true, true ], reminders.map { _1.data["declined"] || nil }
    assert_equal 2, soon.card_payments.count
  end

  test "a bank that wants to approve it never cancels it: its payer is asked to approve, with no time by which it is lost" do
    give_card(sarah)
    soon
    with_payments do |fake|
      fake.needs_action = true
      2.times { run_at(now) }
      assert_equal "confirmed", soon.reload.status
      asked = Notification.where(lesson: soon, kind: "lesson_needs_approval").sole
      assert_equal "Your bank wants you to approve S$80 for your lesson with Daniel on Sun 13 Dec, 7:00 am. " \
                   "Approve it now, so it's paid for when it ends. The lesson goes ahead.", asked.body
      assert_equal "Your bank wants you to approve the payment for this lesson. Approve it now, so it's paid for when it ends. The lesson goes ahead.",
                   student_page.approve_line
      assert_nil Payments::Approval.new(soon, sarah, now: now).deadline_line
      assert_equal "Sarah's bank wants Sarah to approve the payment. #{goes_ahead}", note.dig(:payment, :note)

      charge_at(t("2026-12-13 08:05"))
    end
    assert_equal "needs_approval", soon.reload.unpaid_charge.reason
  end

  test "exactly 48 hours after the import is within the 2 days; a minute more is not" do
    soon(now + 48.hours)
    with_payments do
      # Its hold's deadline comes and goes a day later, with no card and the free cancellation over.
      [ now, now + 24.hours, now + 25.hours ].each { run_at(_1) }
      assert_equal "confirmed", soon.reload.status
      charge_at(now + 49.hours + 5.minutes)
    end
    assert_equal UnpaidCharge::NO_CARD, soon.reload.unpaid_charge.reason

    @booked = nil
    V1Import.delete_all
    Lesson.where(learner: learners(:sarah_koh), status: "confirmed").destroy_all
    soon(now + 48.hours + 1.minute)
    with_payments do
      run_at(now)
      assert_match "or the lesson is cancelled.", reminders.sole.body
      assert_equal "Remind Sarah Koh to add a card. Without one the lesson is cancelled.", note[:card_missing_line]
      run_at(now + 24.hours + 1.minute)
    end
    assert_equal "failed_hold", soon.reload.cancellation.reason
  end

  test "moved in v2 to another time within the 48 hours, the last included, it still goes ahead" do
    [ t("2026-12-13 08:00"), now + 48.hours ].each do |time|
      soon
      with_payments do
        run_at(now)
        travel_to(now + 1.hour) { soon.move_to!(time, time + 1.hour) }
        2.times { run_at(now + 65.minutes) }
        assert_equal "confirmed", soon.reload.status
        assert_equal "Sarah has no card saved yet. #{goes_ahead}", note(now + 65.minutes).dig(:payment, :note)
        charge_at(time + 65.minutes)
      end
      assert_equal UnpaidCharge::NO_CARD, soon.reload.unpaid_charge.reason
      @booked = nil
      V1Import.delete_all
      Lesson.where(learner: learners(:sarah_koh)).destroy_all
    end
  end

  test "moved in v2 to a minute past the 48 hours it keeps the usual rule" do
    soon
    with_payments do
      travel_to(now) { soon.move_to!(now + 48.hours + 1.minute, now + 49.hours) }
      run_at(now + 24.hours + 2.minutes)
    end
    assert_equal "failed_hold", soon.reload.cancellation.reason
  end

  test "moved in v2 to a later day it keeps the usual rule, before it was asked for and after" do
    soon
    with_payments do
      run_at(now)
      travel_to(now + 1.hour) { soon.move_to!(t("2026-12-31 10:00"), t("2026-12-31 11:00")) }
      run_at(t("2026-12-29 10:00"))
      assert_match "or the lesson is cancelled.", reminders.last.body
      run_at(t("2026-12-30 10:00"))
    end
    assert_equal "failed_hold", soon.reload.cancellation.reason
  end

  test "a later moved lesson rescheduled in v2 to less than a day away is cancelled without its hold" do
    soon(t("2026-12-24 10:00"))
    with_payments do
      travel_to(t("2026-12-17 09:00")) { soon.move_to!(t("2026-12-17 20:00"), t("2026-12-17 21:00")) }
      run_at(t("2026-12-17 09:05"))
    end
    assert_equal "failed_hold", soon.reload.cancellation.reason
  end

  test "a request accepted in v2, a week v2 made and a lesson booked in v2 are cancelled without their hold" do
    soon
    V1Import.where(v2_table: "lessons").update_all(booked_for: nil)   # how a request comes over
    with_payments { run_at(now) }
    assert_equal "failed_hold", soon.reload.cancellation.reason
  end

  test "cancelled late with no card, then a card: it is owed, and paid once" do
    soon
    with_payments do
      run_at(now)
      travel_to(t("2026-12-12 20:00")) { Lessons::CancelByStudent.new(sarah, soon.reload, scope: "this_lesson", now: Time.current).call }
      charge_at(t("2026-12-12 20:05"))
      assert_equal UnpaidCharge::NO_CARD, soon.reload.unpaid_charge.reason

      give_card(sarah)
      travel_to(t("2026-12-12 21:00")) { Payments::Unpaid.pay(sarah, now: Time.current) }
      2.times { charge_at(t("2026-12-12 21:05")) }
    end
    assert soon.unpaid_charge.reload.paid?
    assert_equal 1, soon.card_payments.where(status: "charged").count
    assert_equal 1, CoachEarning.where(lesson: soon).count
  end

  test "cancelled late, and a card added before the next run: charged once and nothing is owed" do
    soon
    with_payments do
      run_at(now)
      travel_to(t("2026-12-12 20:00")) { Lessons::CancelByStudent.new(sarah, soon.reload, scope: "this_lesson", now: Time.current).call }
      give_card(sarah)
      2.times { charge_at(t("2026-12-12 20:05")) }
    end
    assert_equal 1, soon.card_payments.where(status: "charged").count
    assert_nil soon.reload.unpaid_charge
  end

  test "credit that arrives pays for it: nothing more is asked for or owed" do
    soon
    with_payments do
      run_at(now)
      travel_to(now + 1.hour) do
        Credits::TopUp.attempt(give_credit(sarah, 60))
      end
      assert_equal 60, soon.reload.reserved_credit_minutes
      run_at(t("2026-12-12 10:05"))
      assert_nil student_page.add_card_line
      charge_at(t("2026-12-13 08:05"))
    end
    assert_equal 1, reminders.count
    assert_nil soon.reload.unpaid_charge
  end

  test "an account that is switched off, the payer's or the coach's, is asked for nothing and owes nothing" do
    %i[sarah_koh daniel].each do |who|
      Lesson.where(learner: learners(:sarah_koh)).destroy_all
      V1Import.delete_all
      @booked = nil
      soon
      users(who).update!(switched_off_at: now)
      with_payments do
        run_at(now)
        travel_to(now) { SwitchedOff.sweep(now: now) }
        charge_at(t("2026-12-13 08:05"))
      end
      assert_equal "account_switched_off", soon.reload.cancellation.reason, who
      assert_nil soon.unpaid_charge
      users(who).update!(switched_off_at: nil)
    end
  end
end
