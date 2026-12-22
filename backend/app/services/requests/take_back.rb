module Requests
  # The person who asked takes back a booking, or a weekly request, the coach hasn't answered (spec,
  # "Student side": taking back a booking, 9 Dec 2026). It leaves the coach's Requests list and
  # costs nothing, however close the lesson is: nothing was booked. A hold placed when it was asked
  # for is let go (CardHoldsJob, within 5 minutes), and reserved credit goes back. The coach isn't
  # sent a notification, as when a request to move a lesson is taken back.
  #
  # A booking is cancelled with the reason request_withdrawn; a weekly request is cancelled whole,
  # with any lesson waiting as part of it.
  # A second call by the same person for a booking (a double tap) answers as the first and changes nothing.
  # Refused: not_waiting (answered, lapsed, or taken back already by someone else).
  class TakeBack
    KIND = "request_withdrawn".freeze

    # Whether the lesson's page offers it: a booking of this login that waits for the coach, or the
    # first lesson of a weekly request that does.
    def self.open?(lesson, user)
      Family.member?(user, lesson) && lesson.status == "waiting_for_coach"
    end

    # record: the Lesson (a booking) or the RecurringSeries (a weekly request).
    def initialize(user, record, now:)
      @user = user
      @record = record
      @now = now
      @coach = record.coach_profile
    end

    # The record, taken back.
    def call
      raise ArgumentError, "only the family that asked takes a request back" unless Family.member?(@user, @record)

      CoachLock.with(@coach) do
        @record.reload
        next @record if taken_back_already?

        @record.is_a?(RecurringSeries) ? take_back_series : take_back_booking
        Family.tell_payer(@record, by: @user, change: "took_back")
        @record
      end
    end

    private

    # A booking this person took back before. A weekly request keeps no record of who did, so its second call is refused.
    def taken_back_already?
      return false if @record.is_a?(RecurringSeries)

      @record.cancellation&.reason == KIND && @record.cancellation.cancelled_by_id == @user.id
    end

    def take_back_booking
      refuse unless Coach::Requests.waiting_bookings(@coach).exists?(id: @record.id)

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
