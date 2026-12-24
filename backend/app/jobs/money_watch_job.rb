# Every hour: asks Airwallex something small. Every job that needs it waits and tries again, so with Airwallex down, or
# its key refused, nobody at HiCoach would hear that no card is charged and no payout sent. Two tries ten minutes apart,
# then an "Error report:" line, which emails staff (docs/deploy/live.md, "Watching it"): once for each time it is down, and
# about once a day while it lasts, not every hour. When it has answered in between, the next time is told of anew.
#
# It also tells them when Airwallex's messages are refused (a wrong secret, above all): the last one of the past hour was,
# and none has been taken in since. Told once, and again only when one was taken in and they are refused anew. Anybody can send that address something, so one refused among good ones says nothing.
#
# And, once for each lesson, when one is still on with no money held after its deadline. CardHoldsJob cancels such a lesson
# then, unless something nobody expected stops it: the lesson would go ahead, and nobody would be told. Not while staff have
# stopped the cards themselves (Paused).
#
# And, once for each, of a lesson that nobody pays for because of such a stop (Payments::WithoutCard).
class MoneyWatchJob < ApplicationJob
  # When Airwallex's messages were last taken in, and last refused, by name (JobRun).
  HEARD = "airwallex_message_taken_in".freeze
  REFUSED = "airwallex_message_refused".freeze
  REFUSED_TOLD = "told_airwallex_message_refused".freeze

  # When staff were last told that Airwallex can't be reached; gone once it has answered.
  DOWN_TOLD = "told_airwallex_down".freeze
  TOLD_AGAIN_AFTER = 23.hours

  # How long after its deadline a lesson can still be with CardHoldsJob, which can wait half an hour for Airwallex.
  NOT_HELD_AFTER = 45.minutes

  class MessagesRefused < StandardError; end
  class LessonNotHeld < StandardError; end
  class LessonNotPaidFor < StandardError; end

  queue_as :default

  retry_on Payments::Unavailable, wait: 10.minutes, attempts: 2 do |_job, error|
    next if JobRun.finished_at(DOWN_TOLD)&.after?(TOLD_AGAIN_AFTER.ago)

    Rails.error.report(error, handled: true, context: { what_it_means: "Airwallex can't be reached: holds, charges and payouts wait until it answers. " \
                                                                       "You are told once, and again each day while it lasts" })
    JobRun.finished!(DOWN_TOLD, at: Time.current)
  end

  def perform
    return unless Payments.on?

    if executions <= 1
      tell_of_refused_messages
      tell_of_lessons_not_held(Time.current)
      tell_of_lessons_not_paid_for(Time.current)
    end
    Payments.gateway.balance_cents
    JobRun.where(name: DOWN_TOLD).delete_all
  end

  private

  def tell_of_lessons_not_held(now)
    return if Paused.cards_stopped_since?(now - NOT_HELD_AFTER)

    soon = Lesson.where(status: "confirmed", starts_at: now..(now + Lessons::Payment::HOLD_DAYS_BEFORE.days)).where.not(payer_id: nil)
                 .where.not(id: CardPayment.where(status: "held").for_lessons.select(:lesson_id))
    JobRun.untold("not_held", soon.includes(:payer).select { not_held?(_1, now) }).each do |lesson|
      Rails.error.report(LessonNotHeld.new("Lesson #{lesson.id} is on and no money is held for it"), handled: true,
                         context: { what_it_means: "Its hold should have been placed, or the lesson cancelled, by now, and something stopped that. " \
                                                   "Open the lesson in the panel and tell the coach and the payer before it starts. Send this line to Claude" })
      JobRun.told!("not_held", [ lesson ])
    end
  end

  def tell_of_lessons_not_paid_for(now)
    JobRun.untold("not_paid_for", Payments::WithoutCard.lessons(now: now)).each do |lesson|
      what = lesson.status == "cancelled" ? "was cancelled late" : "went ahead"
      Rails.error.report(LessonNotPaidFor.new("Lesson #{lesson.id} #{what} while the cards were stopped, and its payer has no card"), handled: true,
                         context: { what_it_means: "Nothing was charged, nothing is owed for it and the coach isn't paid. " \
                                                   "Open the lesson in the panel and decide by hand what to do about it" })
      JobRun.told!("not_paid_for", [ lesson ])
    end
  end

  # Not one that is meant to be on without: its payer never paid by card, it is owed at its end instead (CardGrace), its
  # hold was lost late and the coach decides (LostHold), or its payer's account is switched off.
  # updated_at: one accepted or moved in its last day is past its deadline already.
  # One whose payment is still open may be waiting for Airwallex or the student's bank until the last try.
  def not_held?(lesson, now)
    by = lesson.card_payments.open.exists? ? Payments::PlaceHold.last_try(lesson) : Payments::PlaceHold.deadline(lesson)
    now >= [ by, lesson.updated_at ].max + NOT_HELD_AFTER && Payments::PlaceHold.due?(lesson, now) &&
      (lesson.payer.airwallex_customer_id || lesson.payer.moved_from_v1?) && !Payments::CardGrace.paid_at_once?(lesson) &&
      !LostHold.payment_for(lesson) && !Identity::Access.refused?(lesson.payer)
  end

  def tell_of_refused_messages
    refused, heard, told = [ REFUSED, HEARD, REFUSED_TOLD ].map { JobRun.finished_at(_1) }
    return if refused.nil? || refused < 1.hour.ago || heard&.after?(refused)
    return if told && !heard&.after?(told)

    Rails.error.report(MessagesRefused.new("Airwallex's messages are refused"), handled: true,
                       context: { what_it_means: "The secret of Airwallex's webhook isn't the one HiCoach has: compare them. Until then bank approvals and disputes are found late" })
    JobRun.finished!(REFUSED_TOLD, at: Time.current)
  end
end
