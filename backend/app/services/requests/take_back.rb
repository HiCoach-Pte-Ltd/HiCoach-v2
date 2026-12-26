module Requests
  # The person who asked takes back a booking, or a weekly request, the coach hasn't answered (spec,
  # "Student side": taking back a booking, 9 Dec 2026). It leaves the coach's Requests list and
  # costs nothing, however close the lesson is: nothing was booked. A hold placed when it was asked
  # for is let go (CardHoldsJob, within 5 minutes), and reserved credit goes back. The coach isn't
  # sent a notification, as when a request to move a lesson is taken back.
  #
  # A booking is cancelled with the reason request_withdrawn; a weekly request is cancelled whole,
  # with any lesson waiting as part of it.
  # A second call by the same person (a double tap, or an answer lost) answers as the first and changes nothing.
  # Refused: not_waiting (answered, lapsed, or taken back already by someone else), shown_changed.
  class TakeBack
    KIND = "request_withdrawn".freeze

    # Whether the lesson's page offers it: a booking of this login that waits for the coach, or the
    # first lesson of a weekly request that does.
    def self.open?(lesson, user)
      Family.member?(user, lesson) && lesson.status == "waiting_for_coach"
    end

    # What becomes of the money, as the booking's page says it, to compare and never to show: the cents taken early, which
    # come back as credit.
    def self.shown(lesson) = Payments::TakenEarly.payment(lesson)&.charged_cents.to_i.to_s

    # record: the Lesson (a booking) or the RecurringSeries (a weekly request). shown: the booking's own, sent back; nil
    # from an older app, and for a weekly request, which nothing is taken for.
    def initialize(user, record, now:, shown: nil)
      @shown = shown
      @user = user
      @record = record
      @now = now
      @coach = record.coach_profile
    end

    # The record, taken back.
    def call
      CoachLock.with(@coach) do
        Family.member!(@user, @record.reload)
        next @record if taken_back_already?

        @record.is_a?(RecurringSeries) ? take_back_series : take_back_booking
        Family.tell_payer(@record, by: @user, change: "took_back")
        @record
      end
    end

    private

    # What this person took back before.
    def taken_back_already?
      return series_taken_back_already? if @record.is_a?(RecurringSeries)

      taken_back?(@record)
    end

    def taken_back?(lesson) = lesson.cancellation&.reason == KIND && lesson.cancellation.cancelled_by_id == @user.id

    # A weekly request keeps no record of who took it back, so it is read from what the one who pays was told: of
    # every other way it ends (nobody answered, an account switched off), and of another parent taking it back. Only
    # soon after, while those notices are there (they go after 90 days). Lessons it once had were cancelled another way.
    def series_taken_back_already?
      return false unless @record.status == "cancelled" && @record.updated_at > @now - 1.day && @record.lessons.all? { taken_back?(_1) }

      told = Notification.where(recurring_series: @record, user: @record.payer)
      return told.none? if @record.payer_id == @user.id

      told.where(kind: "lesson_changed_by_parent").exists?([ "data->>'change' = 'took_back' AND data->>'parent_name' = ?", @user.name ])
    end

    def take_back_booking
      refuse unless Coach::Requests.waiting_bookings(@coach).exists?(id: @record.id)

      Shown.check!(@shown, self.class.shown(@record), Copy.refusal("take_back_money_changed"))
      cancel(@record)
    end

    def take_back_series
      refuse unless Coach::Requests.waiting_series(@coach).exists?(id: @record.id)

      @record.update!(status: "cancelled")
      @record.lessons.waiting_for_coach.each { cancel(_1) }
    end

    def cancel(lesson)
      decision = Cancellations::Rules.decide(lesson: lesson, kind: KIND, now: @now)
      Cancellation.create!(lesson: lesson, reason: decision.reason, inside_window: decision.inside_window,
                           cancelled_by: @user, cancelled_at: @now)
      lesson.update!(status: "cancelled")
    end

    def refuse
      raise Refused.new("not_waiting", Copy.refusal("not_waiting"))
    end
  end
end
