module GroupClasses
  # What a class's link page (hicoach.app/g/CODE) shows, and to whom (spec, "Group classes", answers
  # of 8 Dec 2026). States:
  #   open       there is space and it hasn't started: the class and its prices; sign in, then join
  #   joined     this account has a place: who it is for, and the form again while there is space
  #   full       every place is taken
  #   started    it has started (or ended) and this account isn't in it
  #   taken      another booking took the time before anyone joined: the coach's booking page
  #   cancelled  the coach cancelled it
  # A weekly class's link (spec, "Weekly classes") shows its next class to come: the student joins
  # the class as a whole, with a place every week, so the page says when it runs each week and the
  # prices and the minimum are said per week.
  # Every sentence is written here; the view shows it as given.
  class Page
    # How many children's names the join form asks for at once.
    CHILD_FIELDS = 3

    # The class can still be joined: open and not started. (Space is checked apart: Join, can_join?.)
    def self.open?(group_class, now)
      group_class.status == "open" && group_class.starts_at > now
    end

    attr_reader :group_class, :coach

    def initialize(group_class, user, now:)
      @group_class = group_class
      @user = user
      @now = now
      @coach = group_class.coach_profile
      @series = group_class.group_class_series
      @joined = group_class.joined
    end

    def state
      @state ||= find_state
    end

    def coach_name = @coach.user.name
    def coach_first_name = Copy.first_name(coach_name)
    def coach_photo_url = @coach.photo_link
    def booking_page_url = @coach.booking_page_url
    def booking_page_shown = WebAddress.shown(booking_page_url)

    def title
      {
        open: "#{@group_class.shown_title} with #{coach_name}",
        joined: my_names.one? ? "Your place is booked" : "Your places are booked",
        full: "This class is full",
        started: "This class has started",
        taken: "This time has been taken",
        cancelled: "#{coach_first_name} cancelled this class"
      }.fetch(state)
    end

    # The sentence under the title, or nil.
    def intro
      {
        joined: "#{coach_first_name} has been told. #{my_names.to_sentence} #{my_names.one? ? 'is' : 'are'} in " \
                "#{@group_class.shown_title} #{joined_when}.",
        full: "Every place has been taken. Ask #{coach_first_name} if another class is coming up.",
        started: "It's too late to join this one. Ask #{coach_first_name} if another class is coming up.",
        taken: "Someone booked this time with #{coach_first_name} before anyone joined the class. Ask " \
               "#{coach_first_name} for a new class, or pick a time on their booking page.",
        cancelled: "Ask #{coach_first_name} if another class is coming up."
      }[state]
    end

    def details? = %i[open joined full].include?(state)

    # Label and value pairs for the class.
    def rows
      [
        *when_rows,
        [ "Length", Copy.duration(@group_class.duration_minutes) ],
        [ "Place", @group_class.location_name ],
        [ "Places", "#{@joined} of #{@group_class.capacity} taken" ],
        [ "Price", price_range ]
      ]
    end

    # "2 students: S$90 each (S$60 an hour)", one line per class size.
    def price_lines
      rates.map { "#{_1[:label]}: #{_1[:price]} each (#{_1[:hourly_rate]} an hour)" }
    end

    def price_note
      return "Each week you pay the price for the number of students in that week's class." if @series

      "You pay the price for the number of students in the class when it starts."
    end

    # "This class needs at least 3 students. If fewer have joined by 8 pm the night before, it is
    # cancelled and nobody is charged.", or nil when one student is enough.
    def minimum_line
      minimum = @group_class.min_students
      return if minimum <= 1
      if @series
        return "This class needs at least #{minimum} students each week. A week with fewer by #{Details::MINIMUM_CHECK} " \
               "the night before is cancelled, and nobody is charged for it."
      end

      "This class needs at least #{minimum} students. If fewer have joined by #{Details::MINIMUM_CHECK} the night " \
        "before, it is cancelled and nobody is charged."
    end

    # Under the join button of a weekly class, or nil.
    def weekly_line
      "Joining gives you a place in the class every week." if @series
    end

    def description = @group_class.description.presence
    def prerequisite = @group_class.prerequisite.presence

    # Shown under the join button until payments are built (as a lesson link's page).
    def payment_line
      "Payment comes in a later update: on this test site you join without paying."
    end

    # Whether the join form shows: open, with space, to anyone (signed in or not yet).
    def can_join? = self.class.open?(@group_class, @now) && spaces_left.positive?

    def spaces_left = @group_class.capacity - @joined

    # Ticked to start with, unless the account's own learner is already in.
    def myself_ticked? = my_places.none? { _1.learner.user_id == @user&.id }

    def child_fields = [ spaces_left, CHILD_FIELDS ].min

    def join_button = state == :joined ? "Add to the class" : "Join the class"

    # The learners this account has a place for.
    def my_names = my_places.map { _1.learner.name }

    private

    # "When: Wed 16 Dec, 8:00 am"; for a weekly class "When: Every Wednesday, 8:00 am", "Next class:
    # Wed 16 Dec", and "Until: Wed 31 Mar 2027" when it has an end date.
    def when_rows
      return [ [ "When", Copy.day_time(@group_class.starts_at) ] ] unless @series

      [ [ "When", "Every #{@series.weekday_name}, #{Copy.time(@group_class.starts_at)}" ],
        [ "Next class", Copy.day(@group_class.starts_at) ],
        ([ "Until", "#{Copy.day(@series.ends_on)} #{@series.ends_on.year}" ] if @series.ends_on) ].compact
    end

    # "on Wed 16 Dec, 8:00 am", or "every Wednesday, 8:00 am. The next class is on Wed 16 Dec".
    def joined_when
      return "on #{Copy.day_time(@group_class.starts_at)}" unless @series

      "every #{@series.weekday_name}, #{Copy.time(@group_class.starts_at)}. The next class is on #{Copy.day(@group_class.starts_at)}"
    end

    def find_state
      return :taken if @group_class.status == "taken"
      return :cancelled if @group_class.status == "cancelled"
      return :joined if my_places.any?
      return :started unless @group_class.starts_at > @now

      spaces_left.positive? ? :open : :full
    end

    # The account's own place first, then its children by name.
    def my_places
      return [] unless @user

      @my_places ||= @group_class.places.confirmed.where(payer: @user).includes(:learner)
                                 .sort_by { [ _1.learner.user_id == @user.id ? 0 : 1, _1.learner.name ] }
    end

    def rates
      @rates ||= @group_class.rate_card.rows(from: @group_class.min_students, up_to: @group_class.capacity,
                                             minutes: @group_class.duration_minutes)
    end

    # "S$75 to S$90 each", or "S$90 each" when every size pays the same.
    def price_range
      low, high = rates.map { _1[:price_cents] }.minmax
      low == high ? "#{Copy.money(low)} each" : "#{Copy.money(low)} to #{Copy.money(high)} each"
    end
  end
end
