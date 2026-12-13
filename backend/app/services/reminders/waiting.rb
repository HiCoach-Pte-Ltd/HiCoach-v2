module Reminders
  # Everything waiting on someone's answer now, for every person, as Reminders::Thing. The coach's
  # side is what the alarm-style pop-up lists (Coach::Requests without its disagreements, which get no
  # reminders: nothing runs out); the student's is the lesson links to accept and the coach's requests
  # to move a lesson ("Waiting for you" on Home, without its disagreements). Each comes from the same
  # selection the coach's Requests or the student's Home uses, for all coaches at once.
  #
  # A student's reminder goes to whoever the coach's request is for: whoever claimed a lesson link, else
  # the payer the coach picked (an unclaimed link for a new student has nobody to remind yet); the
  # payer of a lesson the coach asks to move, who was told of the request.
  class Waiting
    def initialize(now:)
      @now = now
    end

    # Those that can still be reminded: a request whose lesson has started but which the lapse job
    # hasn't closed yet is left out.
    def things
      (bookings + series + reschedules + weather + no_shows + lost_holds + late_cancels + links).select { _1.stop_at > @now }
    end

    private

    def all_coaches = CoachProfile.all

    def bookings
      Coach::Requests.waiting_bookings(all_coaches).includes(:coach_profile, :booking_times).map do |lesson|
        thing("booking", lesson, lesson.coach_profile.user_id, lesson.created_at, soonest(lesson.times) || lesson.starts_at)
      end
    end

    def series
      Coach::Requests.waiting_series(all_coaches).includes(:coach_profile).map do |series|
        thing("series", series, series.coach_profile.user_id, series.created_at, series.first_starts_at)
      end
    end

    # The student's requests to move a lesson go to the coach; the coach's go to the payer. The lesson
    # they are about starts at the lesson's own time or at the soonest new time, whichever comes first:
    # either way the request can't be answered after it.
    def reschedules
      found = Coach::Requests.waiting_reschedules_all_sides(all_coaches)
                             .includes(:reschedule_request_times, lesson: :coach_profile)
      found.map do |request|
        lesson = request.lesson
        lesson_at = [ lesson.starts_at, soonest(request.times) ].compact.min
        if request.requested_by_id == lesson.coach_profile.user_id
          thing("move", request, lesson.payer_id, request.created_at, lesson_at)
        else
          thing("reschedule", request, lesson.coach_profile.user_id, request.created_at, lesson_at)
        end
      end
    end

    def weather
      StudentWeatherReport.answerable.includes(lesson: :coach_profile).map do |report|
        lesson = report.lesson
        thing("weather", report, lesson.coach_profile.user_id, report.reported_at, lesson.starts_at, lesson.ends_at)
      end
    end

    # No lesson ahead: only the 4-hourly reminders, until the coach can't answer any more.
    def no_shows
      NoShowReport.answerable.includes(lesson: :coach_profile).map do |report|
        thing("no_show", report, report.lesson.coach_profile.user_id, report.reported_at, nil, report.answer_by)
      end
    end

    # Asked when the hold was lost (Payments::AskCoach sets the row then).
    def lost_holds
      LostHold.answerable.includes(lesson: :coach_profile).map do |record|
        lesson = record.lesson
        thing("lost_hold", record, lesson.coach_profile.user_id, record.updated_at, lesson.starts_at)
      end
    end

    def late_cancels
      GroupClasses::LateCancel.waiting_in(GroupClass.includes(:coach_profile), now: @now).map do |place|
        group_class = place.group_class
        thing("late_cancel", place, group_class.coach_profile.user_id, place.cancelled_at, group_class.starts_at)
      end
    end

    def links
      open = LessonLink.where(lesson_id: Lesson.where(status: "waiting_for_student").where("ends_at > ?", @now))
                       .or(LessonLink.where(recurring_series_id: RecurringSeries.where(status: LessonLinks::Page::OPEN_SERIES)))
      open.includes(:lesson, :recurring_series).filter_map do |link|
        lesson = link.first_lesson
        next unless LessonLinks::Page.open?(link, lesson, @now)

        user_id = link.claimed_by_id || lesson.payer_id or next
        thing("link", link, user_id, link.created_at, lesson.starts_at)
      end
    end

    def thing(kind, record, user_id, made_at, lesson_at, stop_at = lesson_at)
      Thing.new(kind: kind, record: record, user_id: user_id, made_at: made_at, lesson_at: lesson_at, stop_at: stop_at)
    end

    # The first of several offered times that hasn't started.
    def soonest(times) = times.map(&:starts_at).select { _1 > @now }.min
  end
end
