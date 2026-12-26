module Reschedules
  # The other side answers a reschedule request (spec, "Rescheduling"): the coach answers a
  # student's request, the student a coach's. Accepting moves the lesson to the new time (a series
  # lesson's week is then recorded as moved, reason coach_choice, so the series' hold follows it)
  # and declines every other request waiting for the new time. Declining leaves the lesson where it
  # is. Either way the side that asked is told. Refused when the request isn't waiting or its lesson
  # isn't confirmed (a second call changes nothing), at or after its answer deadline, and, to accept,
  # when the new time is taken, held by a series or in a holiday.
  #
  # A series change (scope until or all_later) is accepted the same way, on its first new time (this
  # lesson's), and then carried out by ApplySeriesChange; the side that asked is told the weeks it
  # skipped (skipped_dates, usual dates), including any taken since it was sent. A series change
  # answered after its series ended lapses, and the answer is refused (not_waiting).
  #
  # A request offering several times (decided 7 Dec 2026) is accepted at the one picked (starts_at):
  # without one, pick_a_time; one it doesn't offer, pick_a_time; one that can't be taken any more
  # (its own deadline has passed, or the time is taken, held by a series or in a holiday),
  # time_not_free, and the others can still be picked. Declining needs no pick.
  class Answer
    # The learners whose waiting requests an accept declined (DeclineCompeting); [] until then.
    attr_reader :declined_names

    # What accepting this time would do now, to compare and never to show (Shown): whether the card says that cancelling
    # there is paid for, whether it says the login's card must be put right first, and the weeks a change to the weekly
    # lesson leaves out or moves.
    def self.shown(request, starts_at, user, now:)
      ApplySeriesChange.look_again(request, now: now) unless request.scope == "this_lesson"
      weeks = request.reschedule_request_weeks.sort_by(&:usual_starts_at).map { "#{_1.usual_starts_at.to_i}#{_1.choice}" }
      late = Student::LateNewTime.late?(request.lesson, starts_at, now: now) ? "late" : "free"
      card = "card" if Student::CardFirst.line(request.lesson, user, request.times.select { _1.starts_at == starts_at }, accepts: "", now: now)
      [ "#{late}#{card}", *weeks ].join("-")
    end

    # starts_at: the time picked, for a request that offers several; optional for one that offers one. shown: the
    # student's card's own for that time (shown), sent back.
    def initialize(request, by:, accept:, now:, starts_at: nil, shown: nil)
      @shown = shown
      @declined_names = []
      @request = request
      @by = by
      @accept = accept
      @now = now
      @starts_at = starts_at
    end

    # Declines the request (the lesson stays where it is) and tells the side that asked. Without the
    # answer checks: a coach holiday declines the requests into its dates this way. Run it inside the
    # coach's lock.
    def self.decline!(request, by:, now:)
      request.update!(status: "declined", answered_at: now, answered_by: by)
      told(request).each do |user|
        Notify.record(user: user, kind: "reschedule_declined", lesson: request.lesson, series: request.lesson.recurring_series,
                      data: { starts_at: request.new_starts_at.in_time_zone.iso8601, ends_at: request.new_ends_at.in_time_zone.iso8601 })
      end
    end

    # Who is told the answer: the side that asked. When a parent asked for a lesson another parent
    # pays for (Family), the one who pays is told as well; and the one who asked isn't, once they are
    # removed as a parent.
    def self.told(request)
      lesson = request.lesson
      asker = request.requested_by
      asker.id == lesson.coach_profile.user_id ? [ asker ] : [ (asker if Family.member?(asker, lesson)), lesson.payer ].compact.uniq
    end

    # The lesson.
    def call
      lesson = @request.lesson
      coach_user = lesson.coach_profile.user
      raise ArgumentError, "only the other side answers a reschedule request" if (@request.requested_by_id == coach_user.id) == (@by == coach_user)

      ended = false
      answered = CoachLock.with(lesson.coach_profile) do
        @request.reload
        lesson.reload
        # The one who pays, or another parent of the child, answers the coach's request.
        Family.member!(@by, lesson) unless @by == coach_user

        refuse("not_waiting") unless @request.status == "waiting" && lesson.status == "confirmed"
        if @request.scope != "this_lesson" && lesson.recurring_series&.status != "active"
          # The series has ended: the change has nothing left to change. It lapses (kept, not rolled
          # back by the refusal), and the answer is refused below.
          @request.update!(status: "lapsed", updated_at: @now)
          ended = true
          next
        end
        ::Requests::Answering.refuse_if_late!(@request.answer_by, @now)
        if @by == coach_user
          NoticeList.answered(lesson.coach_profile, "reschedule_requested", lesson, since: @request.created_at, now: @now)
        end
        pick_time!(lesson) if @accept
        check_shown if @accept && @shown

        was = lesson.starts_at
        data = { starts_at: @request.new_starts_at.in_time_zone.iso8601, ends_at: @request.new_ends_at.in_time_zone.iso8601 }
        if !@accept then self.class.decline!(@request, by: @by, now: @now)
        elsif @request.scope == "this_lesson" then accept(lesson)
        else data[:skipped_dates] = accept_series_change(lesson).map(&:iso8601)
        end
        if @accept
          self.class.told(@request).each do |user|
            Notify.record(user: user, kind: "reschedule_accepted", lesson: lesson, series: lesson.recurring_series, data: data)
          end
          OtherParents.tell_of("moved", lesson, times: [ was ], by: @by, told: self.class.told(@request), new_starts_at: data[:starts_at],
                                                scope: @request.scope, until_on: @request.until_on&.iso8601, skipped_dates: data[:skipped_dates])
        end
        # A parent answered the coach's request on a lesson the other parent pays for.
        Family.tell_payer(lesson, by: @by, change: @accept ? "accepted_move" : "declined_move",
                                  data: { new_starts_at: data[:starts_at] })
        lesson
      end
      refuse("not_waiting") if ended
      answered
    end

    private

    # Sets the request's new time to the one picked, checked. One time offered: a time sent must be it.
    def pick_time!(lesson)
      times = @request.times
      return if times.size == 1 && (@starts_at.nil? || @starts_at == times.first.starts_at)

      picked = times.find { _1.starts_at == @starts_at } if @starts_at
      refuse("pick_a_time") unless picked
      refuse("time_not_free") unless self.class.free?(@request, picked, lesson, now: @now)

      @request.assign_attributes(new_starts_at: picked.starts_at, new_ends_at: picked.ends_at)
    end

    def check_shown
      now = self.class.shown(@request, @request.new_starts_at, @by, now: @now)
      said, says = [ @shown, now ].map { _1.split("-").first.to_s.end_with?("card") }
      Shown.check!(@shown, now, Copy.refusal("new_time_card")) if says && !said
      Shown.check!(@shown, now, Copy.refusal("new_time_late")) if now.start_with?("late") && !@shown.start_with?("late")
      Shown.check!(@shown.split("-").drop(1), now.split("-").drop(1), Copy.other_weeks("lesson"))
    end

    # Whether one offered time can still be picked: its own deadline hasn't passed and the coach can
    # take it (Requests::TimeCheck). The Requests list shows the others as "No longer free".
    def self.free?(request, time, lesson, now:)
      return false if now >= request.answer_by_for(time.starts_at)

      ::Requests::TimeCheck.refuse_unless_free!(lesson.coach_profile, time.starts_at, time.ends_at, except_lesson: lesson)
      true
    rescue ::Requests::Refused
      false
    end

    def accept(lesson)
      starts_at, ends_at = @request.new_starts_at, @request.new_ends_at
      ::Requests::TimeCheck.refuse_unless_free!(lesson.coach_profile, starts_at, ends_at, except_lesson: lesson)

      lesson.move_to!(starts_at, ends_at, by: @by)
      record_moved_week(lesson) if lesson.recurring_series
      @request.update!(status: "accepted", answered_at: @now, answered_by: @by)
      @declined_names = ::Requests::DeclineCompeting.call(lesson.coach_profile, starts_at: starts_at, ends_at: ends_at, except: [ @request, lesson ], now: @now)
    end

    # The usual dates the change skipped.
    def accept_series_change(lesson)
      ::Requests::TimeCheck.refuse_unless_free!(lesson.coach_profile, @request.new_starts_at, @request.new_ends_at,
                                                except_lesson: lesson, except_series: lesson.recurring_series)
      result = ApplySeriesChange.call(@request, by: @by, now: @now)
      @request.update!(status: "accepted", answered_at: @now, answered_by: @by)
      @declined_names = result.declined_names
      result.skipped_dates
    end

    def record_moved_week(lesson)
      week = SeriesWeek.find_or_initialize_by(recurring_series: lesson.recurring_series, usual_starts_at: lesson.series_usual_starts_at)
      week.update!(status: "moved", reason: "coach_choice", starts_at: lesson.starts_at, ends_at: lesson.ends_at, lesson: lesson)
    end

    def refuse(code)
      raise ::Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
