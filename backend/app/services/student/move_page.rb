module Student
  # The page where a student asks to move one lesson, hicoach.app/home/lessons/<id>/move (spec,
  # "Rescheduling" and "Student side, 8 Dec 2026"): the coach's free times, as long as the lesson,
  # from the coach's minimum notice to the last day the coach's own picker shows. The student ticks
  # one or more and the coach accepts one. Every sentence is written here; the view shows it as given.
  class MovePage
    Day = Data.define(:label, :slots)
    # value: what the form sends (ISO 8601).
    Slot = Data.define(:label, :value)

    attr_reader :lesson

    def initialize(lesson, now:)
      @lesson = lesson
      @coach = lesson.coach_profile
      @now = now
    end

    def coach_first_name = Copy.first_name(@coach.user.name)
    def lesson_path = "/home/lessons/#{@lesson.id}"
    def move_path = "#{lesson_path}/move"

    def title = "Move #{Copy.day_time(@lesson.starts_at)}"

    # The sentences under the title.
    def intro_lines
      [ pick_line,
        "Until #{coach_first_name} accepts, the lesson stays at #{Copy.day_time(@lesson.starts_at)}. Moving a lesson is free." ]
    end

    # One time only: the form shows round buttons instead of tick boxes.
    def one_time? = limit == 1

    # The days with a free time, earliest first.
    def days
      @days ||= begin
        today = @now.in_time_zone.to_date
        last = Coach::RescheduleOptions.last_date(@now)
        diary = Coach::FreeSlots::Diary.new(@coach, from: today, to: last)
        earliest = Reschedules::Ask.earliest(@coach, @now)
        (today..last).filter_map do |date|
          slots = Coach::FreeSlots.new(@coach, date: date, length_minutes: @lesson.duration_minutes, now: @now,
                                               ignore_lesson: @lesson, diary: diary).call[:slots]
          free = slots.select { _1[:state] == "free" }.map { Time.iso8601(_1[:starts_at]) }.select { _1 >= earliest }
          Day.new(label: Copy.day(date), slots: free.map { Slot.new(label: Copy.time(_1), value: _1.in_time_zone.iso8601) }) if free.any?
        end
      end
    end

    def none_line
      "#{coach_first_name} has no free times before #{Copy.day(Coach::RescheduleOptions.last_date(@now) + 1)}. " \
        "Message #{coach_first_name} to find a time."
    end

    def chat_path = "/chat/#{@coach.slug}"
    def note_label = "Note for #{coach_first_name} (optional)"
    def note_max = Reschedules::Ask::NOTE_MAX_LENGTH
    def button = "Ask #{coach_first_name}"

    # What the lesson's page says once the request is sent.
    def self.sent_notice(lesson)
      coach = Copy.first_name(lesson.coach_profile.user.name)
      "#{coach} has your request. Until #{coach} accepts, the lesson stays at #{Copy.day_time(lesson.starts_at)}."
    end

    private

    def limit = @coach.reschedule_times_limit

    def pick_line
      if one_time? then "Pick a time that suits you. #{coach_first_name} accepts it, or declines."
      elsif limit then "Pick up to #{limit} times that suit you. #{coach_first_name} accepts one of them, or declines."
      else "Pick one or more times that suit you. #{coach_first_name} accepts one of them, or declines."
      end
    end
  end
end
