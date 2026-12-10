require "test_helper"

# The reminders that are also emailed (Emails::Urgent), and who gets them.
class ReminderMailerTest < ActionMailer::TestCase
  include ActiveJob::TestHelper

  def marcus = users(:marcus)
  def lesson = lessons(:marcus_today)

  def record(kind, user: marcus, lesson: self.lesson, **data)
    Notify.record(user: user, kind: kind, lesson: lesson, data: data)
  end

  # The one email that recording the notification sends.
  def email_for(kind, **data)
    assert_emails(1) { perform_enqueued_jobs { record(kind, **data) } }
    ActionMailer::Base.deliveries.last
  end

  def words(mail) = mail.text_part.body.to_s.squish

  test "the bank wants to approve a payment: what to do, by when, and the page to do it on" do
    mail = email_for("lesson_needs_approval", approve_by: "2026-12-11T09:00:00+08:00", amount_cents: 8000)
    assert_equal [ [ "marcus.tan@example.sg" ], "Approve the payment for your lesson on Sat 12 Dec" ], [ mail.to, mail.subject ]
    assert_equal "HiCoach <no-reply@hicoach.app>", mail[:from].value
    text = words(mail)
    assert_includes text, "Hi Marcus,"
    assert_includes text, "Your bank wants to approve the payment for your lesson with Daniel on Sat 12 Dec, 9:00 am."
    assert_includes text, "Approve it by Fri 11 Dec, 9:00 am, or the lesson is cancelled."
    assert_includes text, "Approve the payment: https://hicoach.app/account/pay/#{lesson.id}"
    assert_includes mail.html_part.body.to_s, "https://hicoach.app/account/pay/#{lesson.id}"
  end

  test "every reminder ends with the link that stops them, and tells mail apps where their own button goes" do
    mail = email_for("lesson_unpaid", amount_cents: 8000)
    stop = Emails.stop_url(marcus)
    assert_includes words(mail), "I no longer want to receive reminders: #{stop}"
    assert_includes mail.html_part.body.to_s, "I no longer want to receive reminders"
    assert_equal [ "<#{stop}>", "List-Unsubscribe=One-Click" ], [ mail["List-Unsubscribe"].value, mail["List-Unsubscribe-Post"].value ]
    assert_equal marcus, Emails.user_for(stop.split("/").last)
  end

  test "a lesson that isn't paid for: how much, and that booking waits for it" do
    mail = email_for("lesson_unpaid", amount_cents: 8000)
    assert_equal "Your lesson on Sat 12 Dec isn't paid for yet", mail.subject
    text = words(mail)
    assert_includes text, "S$80 for your lesson with Daniel on Sat 12 Dec, 9:00 am isn't paid for yet."
    assert_includes text, "You can't book another lesson until it's paid."
    assert_includes text, "Pay now: https://hicoach.app/account/card"
  end

  test "a payment that couldn't be held: the lesson is cancelled, and a parent reads the child's name" do
    mail = email_for("lesson_hold_failed", series_ended: false)
    assert_equal "Your lesson on Sat 12 Dec is cancelled", mail.subject
    assert_includes words(mail), "We couldn't hold the payment, so your lesson with Daniel on Sat 12 Dec, 9:00 am " \
                                 "is cancelled. Nothing was charged. Check your card, then book again."
    assert_not_includes words(mail), "weekly lessons"

    lisa = nil
    perform_enqueued_jobs { lisa = record("lesson_hold_failed", user: users(:lisa), lesson: lessons(:chloe_today), series_ended: true) }
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ [ users(:lisa).email ], "Chloe's lesson on Sat 12 Dec is cancelled" ], [ mail.to, mail.subject ]
    assert_includes words(mail), "It was the third time, so the weekly lessons have stopped too."
    assert lisa.reload.emailed_at
  end

  test "a card that failed: the email says so, and to book again with a new card" do
    mail = email_for("lesson_hold_failed", series_ended: false, card_failed: true)
    assert_includes words(mail), "Your card failed, so your lesson with Daniel on Sat 12 Dec, 9:00 am is cancelled. " \
                                 "Nothing was charged. You can book it again with a new card."
    assert_includes words(mail), "Add a new card: https://hicoach.app/account/card"
  end

  test "a hold lost close to the lesson: fix it, or the coach can call the lesson off" do
    mail = email_for("lesson_hold_lost", amount_cents: 8000)
    assert_equal "Fix the payment for your lesson on Sat 12 Dec", mail.subject
    assert_includes words(mail), "We can't hold S$80 on your card any more for your lesson with Daniel on Sat 12 Dec, 9:00 am."
    assert_includes words(mail), "Until it's held, Daniel can call the lesson off."
    assert_includes words(mail), "Fix the payment: https://hicoach.app/account/pay/"
  end

  test "only the person paying is emailed: not the coach, and nothing for other notices" do
    assert_no_enqueued_emails do
      coach = record("lesson_hold_failed", user: users(:daniel), series_ended: false)
      assert_nil coach.emailed_at
      record("booking_accepted")
      record("lesson_credit_given", minutes: 30)
    end
  end

  test "someone who stopped reminder emails gets none, and the notice is still recorded" do
    marcus.update!(reminder_emails_stopped_at: Time.current)
    assert_no_enqueued_emails do
      notice = record("lesson_unpaid", amount_cents: 8000)
      assert notice.persisted?
      assert_nil notice.emailed_at
    end
  end
end
