module Student
  # A coach's booking page, hicoach.app/daniel-reyes (spec, "Booking a lesson" and "Student side,
  # 8 Dec 2026"): the coach, what a lesson costs, the cancellation rule, and the coach's free 1-hour
  # times for the next 4 weeks. Anyone with the link sees the times; signing in is needed to ask for
  # one. Every sentence is written here; the view shows it as given.
  class BookingPage
    Day = Data.define(:label, :slots)
    # value: what the form sends (ISO 8601: the start, or "start/end" for a time under an hour). length:
    # "45 min" for a time the coach's travel time makes shorter than an hour, else nil. busy: the hour clashes with the signed-in student's own
    # Google Calendar; it can still be picked (Joshua, 10 Dec 2026).
    Slot = Data.define(:label, :value, :length, :busy) do
      def initialize(label:, value:, length: nil, busy: false) = super
    end
    BUSY_WORDS = "Busy for you".freeze

    attr_reader :coach

    def initialize(coach_profile, user, now:)
      @coach = coach_profile
      @user = user
      @now = now
    end

    def coach_name = @coach.user.name
    def coach_first_name = Copy.first_name(coach_name)
    def coach_photo_url = @coach.photo_link
    def path = "/#{@coach.slug}"
    def book_path = "#{path}/book"
    def chat_path = "/chat/#{@coach.slug}"
    def reply_time_line = Chat::ResponseTime.new(@coach).line

    # :own (the coach looking at their own page), :closed (not taking bookings here yet), :signed_out
    # (the times, and sign in to ask), :stopped (HiCoach stopped this login booking),
    # :owes (a lesson still unpaid), :card (a card is needed first)
    # or :open.
    def state
      return :own if @user && @coach.user_id == @user.id
      return :closed unless Requests::Book.open?(@coach)
      return :signed_out unless @user
      return :stopped if BookingStop.stopped?(@user)
      return :owes if Payments.on? && UnpaidCharge.owing_by?(@user)
      return :card if Payments.on? && @user.usable_card(@now.in_time_zone("Asia/Singapore").to_date).nil?

      :open
    end

    # The coach's classes anyone can join, the first few open on the page and the rest behind a line.
    CLASSES_SHOWN = 3

    def classes = @classes ||= GroupClasses::Listed.call(@coach, @user, now: @now)

    def own_line = "This is your booking page. Students pick a time here; you answer in the coach app."
    def closed_line = "#{coach_first_name} isn't taking bookings here yet. Message #{coach_first_name} to set up a lesson."
    def stopped_line = Copy.refusal("account_stopped")
    def owes_line = "A lesson you've had isn't paid for yet. Pay for it on Your card, then book."
    def card_line = "Lessons are paid by card. Nothing is taken when you add it."
    def card_page = "/account/card?return_to=#{path}"

    # "Tennis · S$80 an hour" for each sport the coach has a rate for.
    def price_lines = sports.map { |_, label| label }

    # [sport id, label] for the form, when there is more than one to choose from.
    def sports
      @sports ||= Requests::Book.coach_sports(@coach).map { [ _1.sport_id, "#{_1.sport.name} · #{Copy.money(_1.hourly_rate_cents)} an hour" ] }
    end

    def choose_sport? = sports.size > 1

    # The cancellation rule, then rescheduling (unless the coach takes no requests to move a lesson).
    def policy_lines
      [ "Free to cancel until #{window_line} the lesson. After that you pay for the lesson in full.",
        ("Rescheduling is always free, if #{coach_first_name} accepts the new time." if Reschedules::Ask.taken_by?(@coach)) ].compact
    end

    # Whether a student can start a group class with the coach (spec, "A student starts a class"): the coach
    # has usual rates for one in a sport.
    def self.classes?(coach_profile) = Requests::Book.coach_sports(coach_profile).any? { Requests::Book.class_sizes(_1).any? }

    # [what the form sends, label] for "How many students?"; empty when the coach has no rates for
    # classes. With several sports, every size any of them has.
    def class_choices
      sizes = class_sports.flat_map { Requests::Book.class_sizes(_1) }.uniq.sort
      return [] if sizes.empty?

      [ [ "", "Just one student" ], *sizes.map { [ _1.to_s, "A group class of up to #{_1}" ] } ]
    end

    # What each student pays in a class, for each sport with rates: "An hour of Tennis: S$80 alone, S$60
    # each with 2, S$50 each with 3.", with "S$40 to S$80 each, by how many join" for many sizes.
    def class_price_lines
      class_sports.map do |coach_sport|
        rates = GroupClasses::UsualRates.for(coach_sport).typed
        cents = rates.map { _1[:hourly_rate_cents] }
        each = if rates.size > 5 then "#{Copy.money(cents.min)} to #{Copy.money(cents.max)} each, by how many join"
        else
          rates.map { |rate| rate[:students] == 1 ? "#{Copy.money(rate[:hourly_rate_cents])} alone" : "#{Copy.money(rate[:hourly_rate_cents])} each with #{rate[:students]}" }.join(", ")
        end
        "An hour of #{coach_sport.sport.name}: #{each}."
      end
    end

    def class_line
      "Once #{coach_first_name} accepts, you get a link to send your friends, and they join without asking #{coach_first_name}. " \
        "Each of you pays for yourself, by how many are in the class when it starts. A class needs a place."
    end

    def class_sports = @class_sports ||= Requests::Book.coach_sports(@coach).select { Requests::Book.class_sizes(_1).any? }
    private :class_sports

    def pick_line = "Pick one or more times. Times next to each other make one longer lesson."

    # The days with a free time, earliest first.
    def days
      @days ||= begin
        today = @now.in_time_zone.to_date
        last = Requests::Book.last_date(@now)
        diary = Coach::FreeSlots::Diary.new(@coach, from: today, to: last)
        (today..last).filter_map do |date|
          hours = Requests::Book.open_hours(@coach, date, now: @now, diary: diary)
          Day.new(label: Copy.day(date), slots: hours.map { |from, to| slot(from, to) }) if hours.any?
        end
      end
    end

    def slot(from, to)
      minutes = ((to - from) / 60).round
      short = minutes < 60
      Slot.new(label: Copy.time(from), value: short ? "#{from.iso8601}/#{to.iso8601}" : from.iso8601,
               length: ("#{minutes} min" if short), busy: busy_for_me?(from, to))
    end
    private :slot

    # Said when a time under an hour is shown.
    def short_line
      return unless days.any? { |day| day.slots.any?(&:length) }

      "Times marked in minutes are shorter, because #{coach_first_name} travels between lessons. You pay only for the minutes."
    end

    # Whether the student has connected Google Calendar: the page then says what "Busy for you" means.
    def my_calendar? = @user.present? && @user.calendar_connections.readable.exists?

    def busy_line = "#{BUSY_WORDS}: your Google Calendar has something then. You can still book it."

    # The student's own busy times (their Google Calendar), over the weeks the page shows.
    def busy_for_me?(starts_at, ends_at)
      @my_busy ||= my_calendar? ? @user.calendar_busy_blocks.where("ends_at > ?", @now).to_a : []
      @my_busy.any? { _1.starts_at < ends_at && _1.ends_at > starts_at }
    end
    private :busy_for_me?

    def none_line
      "#{coach_first_name} has no free times before #{Copy.day(Requests::Book.last_date(@now) + 1)}. Message #{coach_first_name} to find a time."
    end

    # [what the form sends, name]: who the lesson is for. "Me", each of the login's children, and a
    # child named on the form.
    def people
      @people ||= begin
        children = @user ? Children.of(@user) : []
        [ [ "", "Me" ], *children.map { [ _1.id, _1.name ] }, [ Requests::Book::NEW_CHILD, "A new child" ] ]
      end
    end

    # For "A new child": the birth years to choose from, and the longest name.
    def birth_years = Children.years(@now)
    def child_name_max = Children::NAME_MAX

    # [what the form sends, label] for who books the court.
    def court_choices
      [ [ "", "Not sure yet" ], [ "student", "I book the court" ], [ "coach", "#{coach_first_name} books the court" ] ]
    end

    def place_label = "Where? (optional)"
    def place_hint = "Leave it empty to agree the place with #{coach_first_name}."
    def place_max = Requests::Book::PLACE_MAX
    def detail_max = Requests::Book::DETAIL_MAX

    # The place (spec, "A place the student gives on the coach's booking page", 9 Dec 2026): searched
    # for and picked from Google's suggestions while place search works, typed while it doesn't.
    def place_search?
      return @place_search if defined?(@place_search)

      @place_search = Places.working?
    end

    def place_placeholder = place_search? ? "Search for a court, condo or address" : "For example, your condo court"
    # Where the form asks what the coach's distance charge for a picked place is.
    def place_path = "#{path}/place"

    # Under the search box when the coach charges for far places: "Daniel adds a distance charge for
    # a place 5 km or more away. It shows here when you pick the place." nil when there is none.
    def place_charge_hint
      nearest = @coach.surcharge_tiers.map { _1["km"] }.min
      return if nearest.nil? || @coach.trips_start_place.nil?

      "#{coach_first_name} adds a distance charge for a place #{nearest} km or more away. It shows here when you pick the place."
    end
    def note_label = "Note for #{coach_first_name} (optional)"
    def note_max = Requests::Book::NOTE_MAX
    def button = "Ask #{coach_first_name}"

    def waiting_line
      "Your lesson is booked once #{coach_first_name} accepts. If someone else is booked for a time first, " \
        "we'll tell you and you can pick another time."
    end

    # While payments are on: what asking does to the card for a lesson that is near. Else nil.
    def hold_line
      return unless Payments.on?

      "For a lesson in the next #{Lessons::Payment::HOLD_DAYS_BEFORE} days, the price is held on your card when you ask, " \
        "not taken. It is let go if the lesson isn't booked.#{' For a group class, the most your place can cost is held.' if class_choices.any?}"
    end

    # What the next page says once the request is sent. made: lessons or series requests.
    def self.sent_notice(coach_profile, made, weekly:)
      coach = Copy.first_name(coach_profile.user.name)
      what = if made.size > 1 then "your #{made.size} #{weekly ? 'weekly requests' : 'requests'}"
      else weekly ? "your weekly request" : "your request"
      end
      "#{coach} has #{what}. You'll be told when #{coach} answers."
    end

    private

    # "24 hours before" or "8 pm the night before".
    def window_line
      if @coach.cancellation_night_before_minute
        "#{CancellationWindow.clock(@coach.cancellation_night_before_minute)} the night before"
      else
        hours = @coach.cancellation_window_hours
        "#{hours} #{'hour'.pluralize(hours)} before"
      end
    end
  end
end
