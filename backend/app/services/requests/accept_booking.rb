module Requests
  # The coach accepts a booking (spec, "Booking a lesson"): it is confirmed, the student is told,
  # and every other request waiting for that time is declined (DeclineCompeting). Refused when the
  # booking isn't waiting (a second call changes nothing), at or after its answer deadline, or when
  # the time is taken, held by a series or in a holiday (TimeCheck).
  #
  # A booking offering several times (another time for a skipped week) is accepted at the one picked
  # (starts_at), as a request to move a lesson is: without one, or one it doesn't offer, pick_a_time;
  # one that can't be taken any more (its own deadline has passed, or the time is taken, held by a
  # series or in a holiday), time_not_free, and the others can still be picked. The lesson moves to
  # the time picked before it is confirmed.
  #
  # A booking that asks for a group class becomes that class (GroupClasses::FromRequest).
  class AcceptBooking
    Result = Data.define(:lesson, :declined_names)

    # starts_at: the time picked, for a booking that offers several; optional for one that offers one.
    def initialize(coach_profile, lesson, now:, starts_at: nil)
      @coach = coach_profile
      @lesson = lesson
      @now = now
      @starts_at = starts_at
    end

    # Whether one offered time can still be picked: its own deadline hasn't passed and the coach can
    # take it. The Requests list shows the others as "No longer free".
    def self.free?(lesson, time, now:)
      return false if now >= Lesson.answer_by_for(time.starts_at, asked_at: lesson.created_at)

      TimeCheck.refuse_unless_free!(lesson.coach_profile, time.starts_at, time.ends_at, except_lesson: lesson)
      true
    rescue Refused
      false
    end

    def call
      CoachLock.with(@coach) do
        @lesson.reload
        Answering.refuse_unless_waiting_booking!(@coach, @lesson, @now)
        NoticeList.answered(@coach, "booking_requested", @lesson, now: @now)
        # Nor a request from someone whose account has since been switched off (declining still works).
        Identity::Access.check_people!(@lesson.payer, @lesson.learner&.user)
        pick_time! if @lesson.several_times?
        TimeCheck.refuse_unless_free!(@coach, @lesson.starts_at, @lesson.ends_at, except_lesson: @lesson)

        made = GroupClasses::FromRequest.one_off(@lesson, now: @now) if @lesson.for_class?
        unless made
          @lesson.update!(status: "confirmed")
          # A class made from the request adds the student itself (GroupClasses::TakePlaces).
          CoachStudent.join!(@coach, payer: @lesson.payer, learner: @lesson.learner, on: @now.in_time_zone.to_date)
        end
        data = { starts_at: @lesson.starts_at.in_time_zone.iso8601, ends_at: @lesson.ends_at.in_time_zone.iso8601,
                 group_class_id: made&.made&.id }.compact
        Family.told_of_answer(@lesson).each { Notify.record(user: _1, kind: "booking_accepted", lesson: @lesson, data: data) }
        tell_other_parents(made&.made)
        next Result.new(lesson: @lesson, declined_names: made.declined_names) if made

        declined = DeclineCompeting.call(@coach, starts_at: @lesson.starts_at, ends_at: @lesson.ends_at, except: @lesson, now: @now)
        Result.new(lesson: @lesson, declined_names: declined)
      end
    end

    private

    # group_class: the class the request became, if any.
    def tell_other_parents(group_class)
      told = Family.told_of_answer(@lesson)
      return OtherParents.tell_of("booked", @lesson, told: told) unless group_class

      OtherParents.tell_of_class("booked", group_class, [ OtherParents.place(group_class, learner: @lesson.learner, payer: @lesson.payer) ], told: told)
    end

    def pick_time!
      picked = @lesson.times.find { _1.starts_at == @starts_at } if @starts_at
      refuse("pick_a_time") unless picked
      refuse("time_not_free") unless self.class.free?(@lesson, picked, now: @now)

      @lesson.update!(starts_at: picked.starts_at, ends_at: picked.ends_at)
    end

    def refuse(code)
      raise Refused.new(code, Copy.refusal(code))
    end
  end
end
