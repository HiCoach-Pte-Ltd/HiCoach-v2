module Reschedules
  # The student, or the parent who pays, asks to move one booked lesson (spec, "Rescheduling" and
  # "Student side, 8 Dec 2026"): a waiting reschedule request the coach answers (Answer) on the
  # Requests tab, and the coach is told (reschedule_requested). The lesson keeps its time until
  # then. The student may offer several times and the coach picks one (decided 7 Dec 2026), up to
  # the coach's limit; a coach who set "no reschedules" takes no requests. A new time follows the
  # booking rules: one of the coach's free times, leaving the coach's travel time around other lessons,
  # and not sooner than the coach's minimum notice.
  #
  # For a lesson of a weekly series the student may instead ask to change the series from this
  # lesson (decided 9 Dec 2026: the coach's three choices): scope until (to until_on, then back to
  # the usual time) or all_later (for good). Such a change offers one new time, within 6 days of the
  # week's usual one (Coach::SeriesChangeOptions). A later week whose new time is taken doesn't stop
  # it: that week is left out (stored as a skipped RescheduleRequestWeek, as when the coach sends a
  # change), and the student sees which before sending.
  #
  # Sent again by the same person with the same times (a double tap, or a lost answer), it answers with the request
  # already waiting, and the coach isn't told again.
  #
  # The page sends back when the lesson was (shown: Student::MovePage#shown). When it was moved since, nothing is asked.
  #
  # Refused (Requests::Refused): shown_changed, invalid_scope, invalid_date (the until date), one_time_for_series, no_reschedules, too_many_times, not_reschedulable (not booked, or
  # started), reschedule_waiting (a request from either side already waits on the lesson, or a
  # series change covers its week), slot_not_offered (no time, a time twice, or a time that isn't
  # free), reason_needed (a note over 300 characters), coach_off (the coach's account is switched off:
  # nobody could answer).
  class Ask
    NOTE_MAX_LENGTH = Lessons::CancelByStudent::NOTE_MAX_LENGTH

    # Whether this coach takes students' requests to move a lesson at all.
    def self.taken_by?(coach_profile) = coach_profile.reschedule_times_limit != 0

    # Whether the payer can ask to move this lesson now.
    def self.open?(lesson, now:)
      check_open!(lesson, now: now)
      true
    rescue ::Requests::Refused
      false
    end

    # Refuses (no_reschedules, not_reschedulable, reschedule_waiting) unless the payer can ask now.
    def self.check_open!(lesson, now:)
      raise ::Requests::Refused.new("no_reschedules", Copy.no_reschedules(lesson.coach_profile)) unless taken_by?(lesson.coach_profile)

      Coach::RescheduleOptions.refuse_unless_reschedulable!(lesson, now)
    end

    # When the lesson is, to compare and never to show (Shown).
    def self.shown(lesson) = lesson.starts_at.to_i.to_s

    # The earliest start a student can ask for: the coach's minimum notice from now.
    def self.earliest(coach_profile, now) = now + coach_profile.minimum_notice_hours.hours

    # Whether the student's picker offers this time for moving the lesson.
    def self.offered?(lesson, starts_at, now:)
      coach = lesson.coach_profile
      starts_at >= earliest(coach, now) &&
        Coach::RescheduleOptions.offered?(coach, lesson, starts_at, now: now, travel_minutes: coach.travel_minutes,
                                                                    step_minutes: Coach::FreeSlots::STUDENT_STEP)
    end

    SERIES_SCOPES = Coach::SeriesChangeOptions::SCOPES

    # Whether the lesson's weekly series can be changed from it: it belongs to a running series.
    def self.series?(lesson) = lesson.recurring_series&.status == "active"

    # user: the login that pays for the lesson, or another parent of the child it is for (Family: the
    # one who pays is then told). times: the new starts offered (Times; nil for any
    # that couldn't be read). scope: this_lesson, until or all_later. until_on: a Date, for until.
    def initialize(user, lesson, times:, now:, note: nil, scope: "this_lesson", until_on: nil, shown: nil)
      @shown = shown
      @user = user
      @lesson = lesson
      @coach = lesson.coach_profile
      @times = Array(times)
      @note = note.to_s.squish.presence
      @scope = scope.to_s.presence || "this_lesson"
      @until_on = @scope == "until" ? until_on : nil
      @now = now
    end

    # The waiting RescheduleRequest.
    def call
      refuse("invalid_scope", Copy.refusal("invalid_scope")) unless RescheduleRequest::SCOPES.include?(@scope)
      refuse("no_reschedules", Copy.no_reschedules(@coach)) unless self.class.taken_by?(@coach)
      refuse("one_time_for_series", Copy.refusal("one_time_for_series")) if series_change? && @times.size > 1
      limit = @coach.reschedule_times_limit
      refuse("too_many_times", Copy.too_many_times(limit)) if limit && @times.size > limit
      refuse("reason_needed", Copy.refusal("reason_too_long")) if @note && @note.length > NOTE_MAX_LENGTH
      BlockedWords.check!(@note, code: "reason_needed")
      refuse("slot_not_offered", Copy.refusal("pick_a_time_first")) if @times.empty?
      Identity::Access.check_coach!(@coach)

      # Before the coach's lock, as a booking does (Requests::Book).
      GoogleCalendar::BusyNow.read(@coach.user, now: @now)
      CoachLock.with(@coach) do
        Family.member!(@user, @lesson.reload)
        sent = sent_already
        next sent if sent

        Shown.check!(@shown, self.class.shown(@lesson), Copy.moved_since(@lesson.starts_at, not_yet: "your request isn't sent yet"))
        skipped = series_change? ? check_series_change : check_one_lesson
        create_request(skipped)
      end
    end

    private

    def series_change? = SERIES_SCOPES.include?(@scope)

    def sent_already
      @lesson.reschedule_requests.where(status: "waiting", requested_by: @user, scope: @scope, until_on: @until_on)
             .find { |request| request.times.map(&:starts_at) == @times.compact.sort }
    end

    # No week is left out when one lesson moves.
    def check_one_lesson
      Coach::RescheduleOptions.refuse_unless_reschedulable!(@lesson, @now)
      offered = @times.any? && @times.none?(&:nil?) && @times.uniq.size == @times.size &&
                @times.all? { self.class.offered?(@lesson, _1, now: @now) }
      refuse("slot_not_offered", Copy.refusal("slot_not_offered")) unless offered
      []
    end

    # The usual starts of the later weeks the change leaves out: those whose new time is taken.
    def check_series_change
      Coach::SeriesChangeOptions.refuse_unless_series_change!(@lesson, @scope, @until_on)
      Coach::RescheduleOptions.refuse_unless_reschedulable!(@lesson, @now)
      Coach::RescheduleOptions.refuse_if_series_change_waiting!(@lesson, covering_only: false)
      starts_at = @times.first
      taken = Series::TakenWeeks.new(@lesson.recurring_series, from_lesson: @lesson, until_on: @until_on, now: @now)
      offered = starts_at && starts_at >= self.class.earliest(@coach, @now) &&
                Coach::SeriesChangeOptions.offered?(@coach, @lesson, starts_at, scope: @scope, until_on: @until_on, now: @now, taken_weeks: taken,
                                                                                         travel_minutes: @coach.travel_minutes,
                                                                                         step_minutes: Coach::FreeSlots::STUDENT_STEP)
      refuse("slot_not_offered", Copy.refusal("slot_not_offered")) unless offered

      dates = taken.for_offset(Coach::SeriesChangeOptions.offset_minutes(@lesson, starts_at))
      taken.weeks.select { dates.include?(_1.usual_starts_at.to_date) }.map(&:usual_starts_at)
    end

    def create_request(skipped)
      times = @times.sort
      length = @lesson.duration_minutes.minutes
      request = RescheduleRequest.create!(lesson: @lesson, requested_by: @user, scope: @scope, status: "waiting", until_on: @until_on,
                                          new_starts_at: times.first, new_ends_at: times.first + length,
                                          student_note_for_coach: @note, created_at: @now)
      skipped.each { request.reschedule_request_weeks.create!(usual_starts_at: _1, choice: "skip") }
      several = times.size > 1
      times.each { request.reschedule_request_times.create!(starts_at: _1, ends_at: _1 + length) } if several
      data = { starts_at: iso(times.first), ends_at: iso(times.first + length) }
      data[:times] = times.map { { starts_at: iso(_1), ends_at: iso(_1 + length) } } if several
      data[:note] = @note if @note
      data.merge!(scope: @scope, until_on: @until_on&.iso8601) if series_change?
      Notify.record(user: @coach.user, kind: "reschedule_requested", lesson: @lesson, series: @lesson.recurring_series, data: data)
      Family.tell_payer(@lesson, by: @user, change: "asked_to_move", data: data.slice(:scope, :until_on, :times).merge(new_starts_at: iso(times.first)))
      request
    end

    def iso(time) = Coach::LessonCard.iso(time)

    def refuse(code, message)
      raise ::Requests::Refused.new(code, message)
    end
  end
end
