module Requests
  # The hold at booking (spec, "Charging and credits", 4): while payments are on, each lesson asked
  # for that starts within 6 days has its price held on the card before the coach is told. A
  # declined card books nothing: every lesson of the request is removed, and any hold already placed
  # for it is let go (card_declined). Book and SkippedWeeks::Ask use it, outside the coach's lock
  # (Airwallex can take seconds).
  #
  # The lessons are there while the card is asked, so the same request sent again (a second press) finds them before
  # anyone knows whether they stay. It waits for that answer and says what became of them (wait_for). It never asks the
  # card itself: before 24 Dec 2026 it said "Daniel has your request" about a lesson that a declined card then removed.
  module BookingHolds
    LOCK = "SELECT 1 FROM pg_advisory_lock(#{CoachLock::KEY_SQL})".freeze
    UNLOCK = "SELECT 1 FROM pg_advisory_unlock(#{CoachLock::KEY_SQL})".freeze
    # Let go as the query ends.
    WAIT = "SELECT 1 FROM pg_advisory_xact_lock(#{CoachLock::KEY_SQL})".freeze

    # Runs a request from making its lessons to its holds. The block is given what to call with the lessons, in the
    # transaction that makes them, so that nobody can find them without a lock on them. The locks belong to the
    # database connection, as a package link's does (Packages::Buy), and are let go however the block ends.
    def self.while_asking
      locked = []
      yield lambda { |lessons|
        lessons.each do |lesson|
          lock_query(LOCK, lesson.id)
          locked << lesson.id
        end
      }
    ensure
      locked.each { lock_query(UNLOCK, _1) }
    end

    # For lessons an earlier press made: waits until their card is answered. Refuses when that press booked nothing
    # after all; why went with its lessons, so the sentence names both reasons. Not to be called under the coach's lock,
    # which removing them needs. A web server's database stops a wait after 30 seconds (config/database.yml), and the
    # bank can take longer: then nobody knows yet what becomes of the request, and that is what it says.
    def self.wait_for(lessons)
      ids = lessons.map(&:id)
      ids.each { lock_query(WAIT, _1) }
      removed = Cancellation.where(lesson_id: ids, reason: "failed_hold").exists?
      raise Refused.new("card_declined", Copy.refusal("book_card_not_held")) if removed || Lesson.where(id: ids).count < ids.size
    rescue ActiveRecord::QueryCanceled
      raise Refused.new("card_still_checked", Copy.refusal("book_card_still_checked"))
    end

    def self.lock_query(sql, id)
      ActiveRecord::Base.connection.exec_query(sql, "BookingHoldsLock", [ "booking_hold:#{id}" ])
    end
    private_class_method :lock_query

    # Holds each lesson that is due (Payments::PlaceHold). Returns the first lesson whose hold the
    # bank wants to approve with the person, or nil. A declined card, no card to hold, or Airwallex
    # out of reach removes the whole request and refuses (card_needed, card_declined,
    # card_hold_unavailable).
    def self.place!(lessons, coach:, now:)
      waiting = nil
      lessons.each do |lesson|
        next unless Payments::PlaceHold.due?(lesson, now)

        payment = Payments::PlaceHold.new(lesson, now: now).call
        code = "card_needed" if payment.nil?
        code = "card_declined" if payment&.status == "failed"
        if code
          undo(lessons, coach: coach, now: now)
          raise Refused.new(code, Copy.refusal("book_#{code}"))
        end
        waiting ||= lesson if payment.status == "needs_action"
      end
      waiting
    rescue Payments::Unavailable
      undo(lessons, coach: coach, now: now)
      raise Refused.new("card_hold_unavailable", Copy.refusal("card_hold_unavailable"))
    end

    # Nothing is booked: holds placed for the request are let go and its lessons removed. A lesson
    # whose hold couldn't be let go just now is cancelled instead (failed_hold), so CardHoldsJob lets
    # it go; one the coach answered in the same moment is left as it is.
    def self.undo(lessons, coach:, now:)
      lessons.each { |lesson| lesson.card_payments.open.each { let_go(_1, now) } }
      CoachLock.with(coach) do
        lessons.each do |lesson|
          lesson.reload
          next unless lesson.status == "waiting_for_coach"
          if lesson.card_payments.open.none?
            lesson.destroy!
            # Credit it had reserved is free again: the payer's other booked lessons take it.
            Credits::TopUp.soon(lesson) if lesson.reserved_credit_minutes.positive?
            next
          end

          Cancellation.create!(lesson: lesson, reason: "failed_hold", inside_window: now > lesson.cancellation_window_closes_at,
                               cancelled_at: now)
          lesson.update!(status: "cancelled")
        end
      end
    end

    def self.let_go(payment, now)
      Payments::ReleaseHold.new(payment, now: now).call
    rescue Payments::Unavailable
      nil
    end
  end
end
