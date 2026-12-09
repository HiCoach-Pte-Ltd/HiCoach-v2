module Student
  # A weekly request made on the coach's booking page, hicoach.app/home/requests/<id> (spec,
  # "Student side": taking back a booking, 9 Dec 2026). It has no lesson until the coach accepts, so
  # it has this page of its own: what was asked for, and "Take back request" while it waits. Every
  # sentence is written here; the view shows it as given.
  class WeeklyRequestPage
    attr_reader :series

    # The weekly request, if this login asked for it or is a parent of the child it is for; else nil.
    def self.find(user, id)
      Family.series(user).includes(:sport, :learner, coach_profile: :user).find_by(id: id)
    end

    def initialize(series, user)
      @series = series
      @user = user
    end

    def coach = @series.coach_profile
    def coach_name = coach.user.name
    def coach_first_name = Copy.first_name(coach_name)
    def coach_photo_url = coach.photo_link
    def chat_path = "/chat/#{coach.slug}"
    def path = "/home/requests/#{@series.id}"

    def title = "#{Coach::LessonDetailLines.title(@series)} with #{coach_name}"
    def waiting? = @series.status == "waiting_for_coach"

    # The word above the title.
    def status_word
      case @series.status
      when "waiting_for_coach" then "Waiting for #{coach_first_name}"
      when "active", "ended" then "Booked"
      else "Not booked"
      end
    end

    # The sentence under the title.
    def intro
      case @series.status
      when "waiting_for_coach"
        "#{coach_first_name} hasn't confirmed yet. If someone else is confirmed for this time first, " \
        "you'll be told and can pick another time."
      when "active", "ended" then "#{coach_first_name} accepted. The lessons are on Your lessons."
      when "declined" then "#{coach_first_name} couldn't take this time."
      else "This request is no longer waiting."
      end
    end

    def take_back_path = ("#{path}/take_back" if waiting?)

    # Label and value pairs.
    def rows
      first = @series.first_starts_at
      [
        [ "When", "#{Copy.weekday_plural(@series.weekday)} at #{Copy.time(first)}" ],
        [ "First lesson", Copy.day(first) ],
        [ "Length", Copy.duration(@series.duration_minutes) ],
        [ "Place", @series.location_name || "To be agreed with #{coach_first_name}" ],
        ([ "Court", court_line ] if court_line),
        ([ "For", @series.learner.name ] if @series.learner.user_id != @user.id),
        [ "Price", "#{Copy.money(Lesson.price_cents_for(@series.rate_cents, @series.duration_minutes))} a lesson" ]
      ].compact
    end

    def note_for_coach = @series.student_note_for_coach.presence

    private

    def court_line
      case @series.court_booker
      when "student" then "You book the court"
      when "coach" then "#{coach_first_name} books the court"
      end
    end
  end
end
