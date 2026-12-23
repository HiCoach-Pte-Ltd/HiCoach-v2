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
    def chat_path = Chat::StudentChat.path(coach, @user)
    def coach_page_path = BookingPage.open_path(coach)
    def coach_page_label = BookingPage.link_label(coach)
    def path = "/home/requests/#{@series.id}"

    def title = "#{Coach::LessonDetailLines.title(@series)} with #{coach_name}"
    def waiting? = @series.status == "waiting_for_coach"

    # The rows the top of the page already says, as on a lesson's page (LessonPage): the weekday and time
    # as the heading ("Wednesdays at 7:00 pm"), and whose it is with its length ("Chloe, 1 h").
    BAND_ROWS = %w[When Length For].freeze

    def heading = rows.assoc("When").last
    def about = App::Words.lesson(@series)
    def who_line = [ App::Words.who(@series.learner, @user), rows.assoc("Length").last ].compact.join(", ")
    def fact_rows = rows.reject { BAND_ROWS.include?(_1.first) }

    # How status_word is shown (LessonPage#status_tone).
    def status_tone
      case @series.status
      when "waiting_for_coach" then :waiting
      when "active", "ended" then :booked
      else :cancelled
      end
    end

    # The word above the title.
    def status_word
      case @series.status
      when "waiting_for_coach" then "Waiting for #{coach_first_name}"
      when "active", "ended" then "Booked"
      else "Not booked"
      end
    end

    # The sentence under the title. `lessons` is what the place that lists lessons is called where this is read.
    def intro(lessons: "Your lessons")
      case @series.status
      when "waiting_for_coach"
        "#{coach_first_name} has until #{Copy.day_time(@series.answer_by)} to answer. " \
          "If someone else is confirmed for this time first, you'll be told and can pick another time."
      when "active", "ended" then "#{coach_first_name} accepted. The lessons are on #{lessons}."
      when "declined" then told == "time_taken" ? LessonPage::TAKEN_LINE : "#{coach_first_name} couldn't take this time."
      when "cancelled" then told == "request_expired" ? "#{coach_first_name} didn't answer in time. Nothing is charged." : "This request is no longer waiting."
      else "This request is no longer waiting."
      end
    end

    # The class a request for a weekly group class became.
    def class_path = ("/g/#{@series.group_class_series.display_code}" if @series.status == "class_made")

    # As LessonPage#other_times_query, for a weekly request that came to nothing.
    def other_times_query
      return unless @series.status == "declined" || (@series.status == "cancelled" && told == "request_expired")

      BookingPage.other_times_query(coach, @series.first_starts_at, @series.duration_minutes)
    end

    # What the person was told when it wasn't booked, for why: a series keeps no reason of its own. nil once the
    # notice is gone (90 days).
    def told = @told ||= Notification.where(recurring_series: @series, kind: Agenda::NOT_BOOKED_KINDS).pick(:kind)
    private :told

    def take_back_path = ("#{path}/take_back" if waiting?)

    # Label and value pairs.
    def rows
      first = @series.first_starts_at
      [
        [ "When", "#{Copy.weekday_plural(@series.weekday)} at #{Copy.time(first)}" ],
        [ @series.for_class? ? "First class" : "First lesson", Copy.day(first) ],
        [ "Length", Copy.duration(@series.duration_minutes) ],
        [ "Place", Places.line(@series) || "Agree with #{coach_first_name}" ],
        ([ "Court", court_line ] if court_line),
        ([ "For", @series.learner.name ] if @series.learner.user_id != @user.id),
        ([ "Paid by", other_payer.name ] if other_payer),
        *price_rows
      ].compact
    end

    def note_for_coach = @series.student_note_for_coach.presence

    # As on a lesson's page (LessonPage#notes).
    def notes = [ [ "From #{other_payer ? Copy.first_name(other_payer.name) : 'you'}", note_for_coach ] ].select(&:last)

    private

    # The parent who asked for it and pays, when it isn't this login (LessonPage#other_payer).
    def other_payer = Family.payer_for(@user, @series)

    def price_rows
      return GroupClasses::AskedFor.student_rows(@series, coach_first_name) if @series.for_class?

      price = Lesson.price_cents_for(@series.rate_cents, @series.duration_minutes)
      [ ([ "Distance charge", "#{Copy.money(@series.surcharge_cents)} a lesson" ] if @series.surcharge_cents.positive?),
        [ "Price", "#{Copy.money(price)} a lesson" ],
        ([ "Promo code", Copy.promo_weekly(@series.promo_code, price, most: @series.promo_most_cents) ] if @series.promo_code) ].compact
    end

    def court_line
      case @series.court_booker
      when "student" then other_payer ? "#{Copy.first_name(other_payer.name)} books it" : "You book it"
      when "coach" then "#{coach_first_name} books it"
      end
    end
  end
end
