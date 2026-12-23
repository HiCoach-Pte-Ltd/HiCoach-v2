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
  #
  # only: { kind => [record ids] } reads just those, when a reminder's push goes (ReminderPushJob): a
  # thing answered since the run is no longer among them. A record that can't be read is reported by
  # its class and id and left out, so it holds up nobody else's reminders.
  class Waiting
    FAMILIES = %i[bookings series reschedules weather no_shows lost_holds late_cancels links].freeze

    def initialize(now:, only: nil)
      @now = now
      @only = only
    end

    # Those that can still be reminded: a request whose lesson has started but which the lapse job
    # hasn't closed yet is left out.
    def things
      FAMILIES.flat_map { family(_1) }.select { _1.stop_at > @now }
    end

    private

    def family(name)
      send(name)
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { reminders_skipped: name.to_s })
      []
    end

    # The records of relation, narrowed to those asked for when only is given.
    def asked(relation, *kinds)
      return relation unless @only

      ids = kinds.flat_map { @only.fetch(_1, []) }
      ids.empty? ? relation.none : relation.where(id: ids)
    end

    def each_thing(records)
      records.filter_map do |record|
        yield record
      rescue StandardError => e
        Rails.error.report(e, handled: true, context: { not_reminded: "#{record.class.name} #{record.id}" })
        nil
      end
    end

    def all_coaches = CoachProfile.all

    def bookings
      found = asked(Coach::Requests.waiting_bookings(all_coaches), "booking").includes(:coach_profile, :booking_times)
      each_thing(found) do |lesson|
        thing("booking", lesson, lesson.coach_profile.user_id, lesson.created_at, soonest(lesson.times) || lesson.starts_at)
      end
    end

    def series
      each_thing(asked(Coach::Requests.waiting_series(all_coaches), "series").includes(:coach_profile)) do |series|
        thing("series", series, series.coach_profile.user_id, series.created_at, series.first_starts_at)
      end
    end

    # The student's requests to move a lesson go to the coach; the coach's go to the payer. The lesson
    # they are about starts at the lesson's own time or at the soonest new time, whichever comes first:
    # either way the request can't be answered after it.
    def reschedules
      found = asked(Coach::Requests.waiting_reschedules_all_sides(all_coaches), "reschedule", "move")
              .includes(:reschedule_request_times, lesson: :coach_profile)
      each_thing(found) do |request|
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
      each_thing(asked(StudentWeatherReport.answerable, "weather").includes(lesson: :coach_profile, group_class_place: { group_class: :coach_profile })) do |report|
        it = report.occasion
        thing("weather", report, it.coach_profile.user_id, report.reported_at, it.starts_at, it.ends_at)
      end
    end

    # No lesson ahead: only the 4-hourly reminders, until the coach can't answer any more.
    def no_shows
      found = asked(NoShowReport.answerable, "no_show").includes(lesson: :coach_profile, group_class_place: { group_class: :coach_profile })
      each_thing(found) do |report|
        thing("no_show", report, report.occasion.coach_profile.user_id, report.reported_at, nil, report.answer_by)
      end
    end

    # Asked when the hold was lost (Payments::AskCoach sets the row then).
    def lost_holds
      each_thing(asked(LostHold.answerable, "lost_hold").includes(lesson: :coach_profile)) do |record|
        lesson = record.lesson
        thing("lost_hold", record, lesson.coach_profile.user_id, record.updated_at, lesson.starts_at)
      end
    end

    def late_cancels
      classes = GroupClass.includes(:coach_profile)
      classes = classes.where(id: GroupClassPlace.where(id: @only.fetch("late_cancel", [])).select(:group_class_id)) if @only
      places = GroupClasses::LateCancel.waiting_in(classes, now: @now)
      places = places.select { @only.fetch("late_cancel", []).include?(_1.id) } if @only
      each_thing(places) do |place|
        group_class = place.group_class
        thing("late_cancel", place, group_class.coach_profile.user_id, place.cancelled_at, group_class.starts_at)
      end
    end

    # A weekly link's lesson is its series' first: read for all of them in one query.
    def links
      open = LessonLink.where(lesson_id: Lesson.where(status: "waiting_for_student").where("ends_at > ?", @now))
                       .or(LessonLink.where(recurring_series_id: RecurringSeries.where(status: LessonLinks::Page::OPEN_SERIES)))
      found = asked(open, "link").includes(:lesson, :recurring_series, coach_profile: :user).to_a
      firsts = first_lessons(found.filter_map(&:recurring_series_id))
      each_thing(found) do |link|
        lesson = link.lesson || firsts[link.recurring_series_id]
        next unless LessonLinks::Page.open?(link, lesson, @now)

        user_id = link.claimed_by_id || lesson.payer_id or next
        next if user_id == link.coach_profile.user_id
        thing("link", link, user_id, link.created_at, lesson.starts_at)
      end
    end

    # { series id => its first lesson } (LessonLink#first_lesson for each).
    def first_lessons(series_ids)
      return {} if series_ids.empty?

      Lesson.where(recurring_series_id: series_ids).select("DISTINCT ON (lessons.recurring_series_id) lessons.*")
            .order(:recurring_series_id, :starts_at).index_by(&:recurring_series_id)
    end

    def thing(kind, record, user_id, made_at, lesson_at, stop_at = lesson_at)
      Thing.new(kind: kind, record: record, user_id: user_id, made_at: made_at, lesson_at: lesson_at, stop_at: stop_at)
    end

    # The first of several offered times that hasn't started.
    def soonest(times) = times.map(&:starts_at).select { _1 > @now }.min
  end
end
