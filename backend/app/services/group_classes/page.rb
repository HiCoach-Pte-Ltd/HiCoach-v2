module GroupClasses
  # What a class's link page (hicoach.app/g/CODE) shows, and to whom (spec, "Group classes", answers
  # of 8 Dec 2026). States:
  #   open       there is space and it hasn't started: the class and its prices; sign in, then join
  #   joined     this account has a place: who it is for, the form again while there is space, and
  #              a way to cancel each place until the class starts
  #   full       every place is taken
  #   started    it has started (or ended) and this account isn't in it
  #   taken      another booking took the time before anyone joined: the coach's booking page
  #   cancelled  the coach cancelled it (for the weather, or with why they can't make it, which is
  #              shown), the coach's holiday did, or too few students were in it at one of its
  #              two checks
  # A weekly class's link (spec, "Weekly classes") shows its next class to come: the student joins
  # the class as a whole, with a place every week, so the page says when it runs each week and the
  # prices and the minimum are said per week.
  #
  # Cancelling a place (spec, "Leaving and cancelling a class", 8 Dec 2026): a pop-up asks first. For
  # a weekly class it asks whether to cancel just this class or the entire series. A student in a
  # weekly class who cancelled this week's place still shows as joined: they have the later weeks.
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
        cancelled: @group_class.cancelled_reason == "too_few" ? "This class isn't going ahead" : "#{coach_first_name} cancelled this class"
      }.fetch(state)
    end

    # The sentence under the title, or nil.
    def intro
      {
        joined: "#{coach_first_name} has been told. #{my_names.to_sentence} #{my_names.one? ? 'is' : 'are'} in " \
                "#{@group_class.shown_title} #{joined_when}.#{" #{away_line}" if away_line}",
        full: "Every place has been taken. Ask #{coach_first_name} if another class is coming up.",
        started: "It's too late to join this one. Ask #{coach_first_name} if another class is coming up.",
        taken: "Someone booked this time with #{coach_first_name} before anyone joined the class. Ask " \
               "#{coach_first_name} for a new class, or pick a time on their booking page.",
        cancelled: cancelled_intro
      }[state]
    end

    # One of this account's learners in the class, and what cancelling their place asks.
    #   question  "Cancel your place in this class?", or for a weekly class "Do you want to cancel
    #             just this class, or the entire series?"
    #   cost      "It's less than 24 hours before the class, so you pay S$50 for the place.", or nil
    #             while cancelling is free
    #   choices   [[scope, button]]: this_class and, for a weekly class, every_week
    MyLearner = Data.define(:id, :name, :button, :question, :note, :cost, :choices)

    # The learners this account can cancel a place for, its own first: empty once the class has
    # started or isn't open.
    def my_learners
      return [] unless self.class.open?(@group_class, @now)

      learners = (my_places.map(&:learner) + my_members.map(&:learner)).uniq
      learners.map { |learner| my_learner(learner, my_places.find { _1.learner_id == learner.id }) }
    end

    # Under the choices in the pop-up.
    def leave_line(learner)
      "#{"You aren't charged for cancelling. " unless learner.cost}#{coach_first_name} is told."
    end

    # Under the prices while the class can be joined or left: until when cancelling is free, or that
    # it no longer is. Nil while payments are off.
    def cancel_line
      return unless Payments.on? && self.class.open?(@group_class, @now)
      return "You can cancel a week for free until #{window_line} its class. After that you pay for that week's place." if @series

      closes_at = @group_class.cancellation_window_closes_at
      return "Free to cancel until #{Copy.day_time(closes_at)}. After that you pay for your place." if @now <= closes_at

      "#{LateCancel.why(@group_class)}, so if you join and then cancel, you pay for your place."
    end

    # What this account pays for places cancelled late: "You cancelled after free cancellation ended,
    # so you pay S$50 for your place. If someone else takes it, you pay nothing." ("Lisa pays ..."
    # when the other parent pays.)
    def late_lines
      return [] unless @user && @group_class.status == "open"

      late = @group_class.places.late.where(id: Family.places(@user).select(:id)).includes(:learner, :payer, :group_class)
      late.sort_by { _1.learner.name }.map do |place|
        own = place.learner.user_id == @user.id
        pays = place.payer_id == @user.id ? "you pay" : "#{Copy.first_name(place.payer.name)} pays"
        line = "#{own ? 'You' : Copy.first_name(place.learner.name)} cancelled#{" #{Copy.day(@group_class.starts_at)}" if @series} after free " \
               "cancellation ended, so #{pays} #{Copy.money(Price.place_cents(place))} for #{own ? 'your' : 'the'} place."
        @group_class.to_come?(@now) ? "#{line} If someone else takes it, #{pays} nothing." : line
      end
    end

    # What weather stopping the class partway means for this account's places, or nil.
    def weather_line = (WeatherStop.student_line(@group_class, my_places.size) if my_places.any?)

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
      again = Details.second_check(@group_class)
      again = " It is checked again #{again}." if again
      if @series
        return "This class needs at least #{minimum} students each week. A week with fewer by #{Details::MINIMUM_CHECK} " \
               "the night before is cancelled, and nobody is charged for it.#{again}"
      end

      "This class needs at least #{minimum} students. If fewer have joined by #{Details::MINIMUM_CHECK} the night " \
        "before, it is cancelled and nobody is charged.#{again}"
    end

    # Under the join button of a weekly class, or nil.
    def weekly_line
      "Joining gives you a place in the class every week." if @series
    end

    def description = @group_class.description.presence
    def prerequisite = @group_class.prerequisite.presence

    # Under the join button: what happens on the card (spec, "Paying per class, the hold").
    def payment_line
      return "Payment comes in a later update: on this test site you join without paying." unless Payments.on?

      most = Copy.money(Price.most_cents(@group_class))
      held = Payments::ClassHold.due?(@group_class, @now) ? "We hold #{most} on your card for each student now" : "Nothing is taken now. We hold #{most} on your card for each student 6 days before #{@series ? 'each' : 'the'} class"
      "#{held}. When the class ends you pay the price above for the number of students in it, and the rest goes back to your card."
    end

    # Joining needs a saved card while payments are on, as confirming a lesson link does.
    def card = @user&.usable_card(@now.in_time_zone.to_date)
    def card_missing? = Payments.on? && !@user.nil? && card.nil?
    def card_page = "/account/card?return_to=/g/#{@group_class.shared_code}"

    # Someone who owes for something they had can't join until it is paid.
    def owes? = Payments.on? && UnpaidCharge.owing_by?(@user)

    # A place this account has whose payment its bank wants to approve: whose it is, and by when.
    Waiting = Data.define(:place_id, :line)

    def waiting_for_bank
      return [] unless Payments.on?

      my_places.filter_map do |place|
        by = Payments::ClassApproval.new(place, @user, now: @now).approve_by
        next unless by

        whose = place.learner.user_id == @user.id ? "your" : "#{Copy.first_name(place.learner.name)}'s"
        Waiting.new(place_id: place.id, line: "Your bank wants to approve the payment for #{whose} place. Approve it by " \
                                              "#{Copy.day_time(by)}, or the place is given up.")
      end
    end

    # Whether the join form shows: open, with space, to anyone (signed in or not yet).
    def can_join? = self.class.open?(@group_class, @now) && spaces_left.positive?

    def spaces_left = @group_class.capacity - @joined

    # Ticked to start with, unless the account's own learner is already in.
    def myself_ticked? = (my_places + my_members).none? { _1.learner.user_id == @user&.id }

    def child_fields = [ spaces_left, CHILD_FIELDS ].min
    # Beside each child's name: a new child is added with a birth year (Children).
    def birth_years = Children.years(@now)

    def join_button = state == :joined ? "Add to the class" : "Join the class"

    # The learners this account has a place for: in this class, or in a weekly class's other weeks.
    def my_names = (my_places.map(&:learner) + my_members.map(&:learner)).uniq.map(&:name)

    # "Invite a friend" for a student with a place, while a friend could still join (Joshua, 11 Dec
    # 2026). The friend opens the class's own link, so whatever the page says to anyone applies.
    #   line     "2 places are left. Send your friends the link and they can join the class themselves."
    #   message  "I've booked a place in Daniel's tennis group class: Wed 16 Dec, 8:00 am at Kallang Tennis
    #            Centre. 2 places are left. See the details and join here: hicoach.app/g/K7QM4-XP2RD"
    #            (with a title: "...in Daniel's group class, Beginners' clinic: ..."; weekly: "...in
    #            Daniel's weekly tennis group class: every Wednesday, 8:00 am at ...")
    Invite = Data.define(:line, :heading, :summary, :url, :shown, :message, :whatsapp_url)

    def invite
      return unless state == :joined && can_join?

      shown = WebAddress.shown(@group_class.url)
      left = spaces_left == 1 ? "1 place is left" : "#{spaces_left} places are left"
      message = "I've booked a place in #{coach_first_name}'s #{Share.what(@group_class)}: " \
                "#{Share.time_of(@group_class)} at #{@group_class.location_name}. #{left}. See the details and join here: #{shown}"
      Invite.new(line: "#{left}. Send your friends the link and they can join the class themselves.",
                 heading: "#{@group_class.shown_title} with #{coach_name}",
                 summary: "#{Share.time_of(@group_class).upcase_first} · #{@group_class.location_name}",
                 url: @group_class.url, shown: shown, message: message,
                 whatsapp_url: "https://wa.me/?text=#{ERB::Util.url_encode(message)}")
    end

    private

    # place: theirs in this class; nil for a member of a weekly class who cancelled this week.
    def my_learner(learner, place)
      own = learner.user_id == @user.id
      whose = own ? "your" : "#{Copy.first_name(learner.name)}'s"
      day = Copy.day(@group_class.starts_at)
      question, note, choices =
        if @series.nil?
          [ "Cancel #{whose} place in this class?", nil, [ [ "this_class", "Yes, cancel the place" ] ] ]
        elsif place
          [ "Do you want to cancel just this class, or the entire series?",
            "Just this class is #{day}. The entire series is every #{@series.weekday_name} from then on.",
            [ [ "this_class", "Just this class" ], [ "every_week", "The entire series" ] ] ]
        else
          [ "Cancel the entire series?", "#{own ? 'You have' : "#{Copy.first_name(learner.name)} has"} already cancelled #{day}.",
            [ [ "every_week", "Yes, cancel the entire series" ] ] ]
        end
      MyLearner.new(id: learner.id, name: learner.name, button: "Cancel #{whose} place", question: question, note: note, cost: cost(place), choices: choices)
    end

    def cost(place)
      cents = LateCancel.cost_cents(place, now: @now) if place
      LateCancel.cost_line(place, cents, @user) if cents
    end

    # "24 hours before", or "8 pm the night before": when free cancellation ends in a weekly class.
    def window_line
      minute = @series.cancellation_night_before_minute
      return "#{CancellationWindow.clock(minute)} the night before" if minute

      hours = @series.cancellation_window_hours
      "#{hours} #{'hour'.pluralize(hours)} before"
    end

    # For a weekly class: who has cancelled this week's class but keeps the later weeks. "Chloe has
    # cancelled Wed 16 Dec and keeps the weeks after it."
    def away_line
      return unless @series

      in_class = my_places.map(&:learner_id)
      away = my_members.map(&:learner).reject { in_class.include?(_1.id) }.map(&:name)
      return if away.empty?

      "#{away.to_sentence} #{away.one? ? 'has' : 'have'} cancelled #{Copy.day(@group_class.starts_at)} and " \
        "#{away.one? ? 'keeps' : 'keep'} the weeks after it."
    end

    def cancelled_intro
      ask = "Ask #{coach_first_name} if another class is coming up."
      case @group_class.cancelled_reason
      when "too_few"
        "#{too_few_intro}, so it was cancelled. Nobody is charged. #{ask}"
      when "holiday" then "#{coach_first_name} is away then. Nobody is charged. #{ask}"
      when "weather" then "It was cancelled for the weather. Nobody is charged. #{ask}"
      else
        why = "#{coach_first_name}'s reason: #{@group_class.cancelled_why}. " if @group_class.cancelled_why
        "#{why}Nobody is charged. #{ask}"
      end
    end

    # "Fewer than 3 students had joined by 8 pm the night before", or, for the second check, "Fewer
    # than 3 students were in the class when free cancellation closed".
    def too_few_intro
      minimum = @group_class.min_students
      if @group_class.window_checked_at
        return "#{minimum > 1 ? "Fewer than #{minimum} students were" : 'Nobody was'} in the class when free cancellation closed"
      end

      "#{minimum > 1 ? "Fewer than #{minimum} students had joined" : 'Nobody had joined'} by #{Details::MINIMUM_CHECK} the night before"
    end

    # "When: Wed 16 Dec, 8:00 am"; for a weekly class "When: Every Wednesday, 8:00 am", "Next class:
    # Wed 16 Dec", and "Until: Wed 31 Mar 2027" when it has an end date.
    def when_rows
      return [ [ "When", Copy.day_time(@group_class.starts_at) ] ] unless @series

      [ [ "When", "Every #{@series.weekday_name}, #{Copy.time(@group_class.starts_at)}" ],
        [ "Next class", Copy.day(@group_class.starts_at) ],
        ([ "Until", "#{Copy.day(@series.ends_on)} #{@series.ends_on.year}" ] if @series.ends_on) ].compact
    end

    # "on Wed 16 Dec, 8:00 am", or "every Wednesday, 8:00 am. The next class is on Wed 16 Dec" (the
    # next class is left out when none of the account's learners is in it: away_line says so).
    def joined_when
      return "on #{Copy.day_time(@group_class.starts_at)}" unless @series

      every = "every #{@series.weekday_name}, #{Copy.time(@group_class.starts_at)}"
      my_places.any? ? "#{every}. The next class is on #{Copy.day(@group_class.starts_at)}" : every
    end

    def find_state
      return :taken if @group_class.status == "taken"
      return :cancelled if @group_class.status == "cancelled"
      return :joined if my_places.any? || my_members.any?
      return :started unless @group_class.starts_at > @now

      spaces_left.positive? ? :open : :full
    end

    # The account's own place first, then its children by name: the places it pays for, and those
    # of a child it is a parent of, whoever joined them (Family).
    def my_places
      return [] unless @user

      @my_places ||= @group_class.places.confirmed.where(id: Family.places(@user).select(:id)).includes(:learner, :payer)
                                 .sort_by { [ _1.learner.user_id == @user.id ? 0 : 1, _1.learner.name ] }
    end

    # The account's members of a weekly class, its own first: they have a place every week, whether
    # or not they are in this week's class.
    def my_members
      return [] unless @user && @series

      @my_members ||= @series.members.confirmed.where(id: Family.members(@user).select(:id)).includes(:learner)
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
