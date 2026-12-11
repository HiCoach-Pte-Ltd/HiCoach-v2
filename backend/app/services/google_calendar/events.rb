module GoogleCalendar
  # What goes into the coach's "HiCoach" calendar (spec, "Google Calendar sync", 9 Dec 2026):
  # confirmed lessons and open group classes that haven't ended and start in the next WEEKS_AHEAD
  # weeks. Each is a Draft keyed by its record ([type, id]).
  #
  #   "[HiCoach] Tennis Lesson with Bradley"; a lesson with its own title uses it:
  #   "[HiCoach] Backhand clinic with Bradley". A group class names its students, up to three, then
  #   "and 2 more": "[HiCoach] Tennis Group Class with Bradley, Mei and Aisha".
  #
  # The place is the event's location. The description links to the lesson in the coach app and
  # says that deleting the event doesn't cancel the lesson. No price and no notes.
  class Events
    PREFIX = "[HiCoach] ".freeze
    MOST_NAMES = 3

    Draft = Data.define(:key, :summary, :location, :description, :starts_at, :ends_at) do
      def written = { "summary" => summary, "location" => location, "description" => description,
                      "starts_at" => starts_at.utc.iso8601, "ends_at" => ends_at.utc.iso8601 }

      # The title without "[HiCoach] ", as the coach is told it: "Tennis Lesson with Bradley".
      def title = summary.delete_prefix(PREFIX)

      def group_class? = key.first == "GroupClass"
    end

    # After a lesson or class is saved: the coach's calendar, and those of the students who pay for
    # it (student_ids: users), are brought up to date, for each who has one HiCoach can write to.
    def self.changed(coach_profile_id, student_ids = [])
      return unless GoogleCalendar.on?

      user_ids = [ coach_profile_id && CoachProfile.where(id: coach_profile_id).pick(:user_id), *student_ids ].compact.uniq
      return if user_ids.empty?

      CalendarConnection.readable.where(user_id: user_ids).pluck(:id).each { CalendarEventsJob.perform_later(_1) }
    end

    # One lesson or group class as its event, for the calendar file a coach without a connected
    # Google Calendar can add (LessonCalendarFile).
    def self.draft(record)
      events = new(record.coach_profile, from: nil, to: nil)
      record.is_a?(GroupClass) ? events.class_draft(record) : events.lesson_draft(record)
    end

    def initialize(coach_profile, from:, to:)
      @coach = coach_profile
      @from = from
      @to = to
    end

    def call
      (lessons + classes).index_by(&:key)
    end

    def lesson_draft(lesson)
      what = lesson.title.presence || "#{lesson.sport.name} Lesson"
      Draft.new(key: [ "Lesson", lesson.id ], summary: "#{PREFIX}#{what} with #{Copy.first_name(lesson.learner.name)}",
                location: location(lesson), description: about("lesson", "lessons/#{lesson.id}"),
                starts_at: lesson.starts_at, ends_at: lesson.ends_at)
    end

    def class_draft(group_class)
      names = group_class.places.confirmed.includes(:learner).order(:created_at).map { _1.learner.name }
      what = group_class.title.presence || "#{group_class.sport.name} Group Class"
      with = names.empty? ? "" : " with #{name_list(names.map { Copy.first_name(_1) })}"
      about = about("class", "classes/#{group_class.id}")
      about += "\n\nStudents: #{names.join(', ')}" if names.any?
      Draft.new(key: [ "GroupClass", group_class.id ], summary: "#{PREFIX}#{what}#{with}", location: location(group_class),
                description: about, starts_at: group_class.starts_at, ends_at: group_class.ends_at)
    end

    private

    def lessons
      Lesson.where(coach_profile: @coach, status: "confirmed").where("ends_at > ? AND starts_at < ?", @from, @to)
            .includes(:sport, :learner, :place).map { lesson_draft(_1) }
    end

    def classes
      GroupClass.where(coach_profile: @coach, status: "open").where("ends_at > ? AND starts_at < ?", @from, @to)
                .includes(:sport, :place).map { class_draft(_1) }
    end

    # "Bradley", "Bradley and Mei", "Bradley, Mei and Aisha", "Bradley, Mei, Aisha and 2 more".
    def name_list(names)
      return names.to_sentence(words_connector: ", ", last_word_connector: " and ") if names.size <= MOST_NAMES

      "#{names.first(MOST_NAMES).join(', ')} and #{names.size - MOST_NAMES} more"
    end

    # The place's name, and its address from Google Maps when it has one.
    def location(record)
      name = record.location_name.to_s.strip
      address = record.place&.address.to_s.strip
      return name if address.empty? || address.include?(name)
      return address if name.empty?

      "#{name}, #{address}"
    end

    def about(what, path)
      "Booked with HiCoach. To move or cancel this #{what}, open it in HiCoach: #{GoogleCalendar.app_link(path)}\n\n" \
        "Deleting it here doesn't cancel the #{what}."
    end
  end
end
