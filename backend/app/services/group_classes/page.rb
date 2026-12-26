module GroupClasses
  # What a class's link page (hicoach.app/g/CODE) shows, and to whom (spec, "Group classes", answers
  # of 8 Dec 2026). States:
  #   open       there is space and it hasn't started: the class and its prices; sign in, then join
  #   joined     this account has a place: who it is for, the form again while there is space, and
  #              a way to cancel each place until the class starts. Once it has ended, what was paid
  #   waiting    this account is on its waiting list: who, and how many are ahead of them
  #   full       every place is taken, or the next one to open goes to someone on the waiting list:
  #              the way to join the list, until it closes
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
  # Someone with one week's place from the waiting list is in that week only; a later week of theirs
  # has a page of its own (?week=2026-12-30), where they can cancel it.
  # Classes are paid for one at a time (spec, "Paying"). Someone who paid a month before monthly
  # payments were taken out keeps what they paid for, and reads here what happens after it.
  # Every sentence is written here; the view shows it as given.
  class Page
    # How many children's names the join form asks for at once.
    CHILD_FIELDS = 3

    # The class can still be joined: open and not started. (Space is checked apart: Join, can_join?.)
    def self.open?(group_class, now)
      group_class.status == "open" && group_class.starts_at > now
    end

    attr_reader :group_class, :coach

    # The page of one week of a weekly class.
    def self.week_path(group_class) = "/g/#{group_class.shared_code}?week=#{group_class.starts_at.in_time_zone.to_date.iso8601}"

    # What joining the class, or its waiting list, agrees to, to compare and never to show (Shown): when it is, the price
    # at each class size, the place, and what its other weeks cost and where they are when that differs. The court isn't in
    # it: only those with a place read it, and they are told of another one.
    # shortcut: the other weeks are compared by their sentence, so new words for it ask everyone with an open page to
    # press once more; compare the facts if that ever matters.
    def self.shown(group_class, now)
      others = group_class.group_class_series&.then { group_class.change_line(_1.coming_weeks(now), court: false) }
      Digest::SHA256.hexdigest([ group_class.starts_at.to_i, group_class.ends_at.to_i, Price.rows(group_class).map { _1.values_at(:students, :price_cents) },
                                 group_class.location_name, group_class.place_id, others ].to_json)
    end

    # The same for joining now: for a weekly class also whether its next class is late to cancel by now
    # (late_week_line), which the waiting list doesn't say. A one-off class's page names that time itself.
    def self.shown_to_join(group_class, now)
      late = group_class.group_class_series && now > group_class.cancellation_window_closes_at
      [ shown(group_class, now), ("late" if late) ].compact.join("-")
    end

    # one_week: the page shows a week of theirs other than the next class, so nobody joins from it.
    # reads: what it reads of the people in it, for a page in a list of them (Listed.items).
    def initialize(group_class, user, now:, one_week: false, reads: PageReads.new([ group_class ], user))
      @group_class = group_class
      @user = user
      @now = now
      @coach = group_class.coach_profile
      @series = group_class.group_class_series
      @one_week = one_week
      @reads = reads
      @joined = reads.joined(group_class)
    end

    def state
      @state ||= find_state
    end

    def shown = @shown ||= self.class.shown(@group_class, @now)
    def shown_to_join = self.class.shown_to_join(@group_class, @now)

    def coach_name = @coach.user.name
    def coach_first_name = Copy.first_name(coach_name)
    def coach_photo_url = @coach.photo_link
    def booking_page_url = @coach.booking_page_url
    def booking_page_shown = WebAddress.shown(booking_page_url)

    def title
      return "#{coach_first_name} didn't show up" if missed?
      return "This class has ended" if attended?
      return "No place on #{Copy.day(@group_class.starts_at)}" if away?

      {
        open: "#{@group_class.every_week_title} with #{coach_name}",
        joined: (my_places.presence || my_members).one? ? "Your place is booked" : "Your places are booked",
        waiting: waiting_title,
        full: "This class is full",
        started: @group_class.ends_at <= @now ? "This class has ended" : "This class has started",
        taken: "This time has been taken",
        cancelled: cancelled_title
      }.fetch(state)
    end

    # The Ink band at the top of the page (the student pages' look, piece 6b): the class's name while it can be
    # joined, else the page's title, with the coach's photo and name under it and, beside a title, which class.
    def band_title = state == :open ? @group_class.every_week_title : title
    def about = coach_name
    def who_line = (@group_class.shown_title unless state == :open)

    # The tile under the page that opens the chat with the coach, as on a lesson's page.
    def booking_page_button = "Go to #{coach_first_name}'s booking page"
    def message_label = "Message #{coach_first_name}"
    def chat_path = Chat::StudentChat.path(@coach, @user)
    # Left out once the time is taken: the page's own button goes there (booking_page_button).
    def coach_page_path = (Student::BookingPage.open_path(@coach) unless state == :taken)
    def coach_page_label = Student::BookingPage.link_label(@coach)

    # The fields for children in the join and waiting list forms open from this.
    CHILD_BUTTON = "Add a child".freeze

    # The sentence under the title, or nil. told: not when the page says why it shows another week than asked for.
    def intro(told: true)
      return if missed?
      return paid_line if attended?

      {
        joined: [ told_line_once_joined(told), joined_line, guest_line, away_line ].compact.join(" "),
        waiting: waiting_line,
        full: full_intro,
        started: started_intro,
        taken: "Someone booked this time with #{coach_first_name} before anyone joined the class. Ask " \
               "#{coach_first_name} for a new class, or pick a time on their booking page.",
        cancelled: [ cancelled_intro, (Payments::PlaceMoneyBack.line(my_places + given_up, @user) if state == :cancelled && @user) ].compact.join(" ")
      }[state]
    end

    # Not for someone who had a place and cancelled it late: what became of that is said instead (late_lines).
    def started_intro
      return if late_lines.any?

      [ "It's too late to join this one.", ("Ask #{coach_first_name} if another class is coming up." unless @user&.id == @coach.user_id) ].compact.join(" ")
    end
    private :started_intro

    # This account had a place in it, and it is over: it has ended, or the coach never came (missed?).
    def attended? = state == :joined && (@group_class.ends_at <= @now || missed?)

    # Theirs come every week, but none of them to this one, which is still to come: given up, away, or lost to a card.
    def away? = state == :joined && my_places.empty? && @group_class.starts_at > @now

    # Someone of theirs is in this class, so whoever joins now is someone else.
    def in_it? = state == :joined && !away?

    # The coach didn't show up, by this account's report or another student's. Also for a place given up late, which
    # would have been paid for.
    def missed?
      had = state == :joined ? my_places : state == :started ? late_places : []
      had.any? && @group_class.starts_at <= @now && had.all?(&:missed_by_coach?)
    end

    # What each of its places cost, as History says it: "S$50 charged to your card.", or for a child
    # "Mira: S$50 charged to your card." Then why the price is for more students than were in it. Not a place the
    # account still owes for: the box under it says how much (places_owed).
    def paid_line
      lines = my_places.reject { owes_for?(_1) }.filter_map do |place|
        paid = Student::PaymentLine.new(place, @user).call
        "#{"#{Family.first_name(place.learner.name, @user)}: " unless own?(place)}#{paid}." if paid
      end
      [ *lines, *counted_line ].join(" ").presence if lines.any? || my_places.any? { owes_for?(_1) }
    end

    # One of this account's learners in the class, and what cancelling their place asks.
    #   question  "Cancel your place in this class?", or for a weekly class "Do you want to cancel
    #             just this class, or the entire series?"
    #   cost      "It's less than 24 hours before the class, so you pay S$50 for the place.", or nil
    #             while cancelling is free
    #   choices   [[scope, button]]: this_class and, for a weekly class, every_week
    #   monthly   a month they paid covers it, so cancelling says nothing about being charged
    #   starter   they started the class, so cancelling it cancels it for everyone
    #   shown_cost  {scope => what it costs now}, sent back with the scope (Leave)
    MyLearner = Data.define(:id, :name, :button, :question, :note, :cost, :choices, :monthly, :starter, :shown_cost) do
      def initialize(starter: false, shown_cost: {}, **) = super
    end

    # The learners this account can cancel a place for, its own first: empty once the class has
    # started or isn't open.
    def my_learners
      return [] unless self.class.open?(@group_class, @now)

      learners = (my_places.map(&:learner) + my_members.map(&:learner)).uniq
      learners.filter_map do |learner|
        place = my_places.find { _1.learner_id == learner.id }
        my_learner(learner, place)&.with(shown_cost: { "this_class" => [ *place ], "every_week" => [ *earlier_places(learner), *place ] }
                                                       .transform_values { LateCancel.shown_cost(_1, now: @now) })
      end
    end

    # The pop-up's way out, which closes it.
    def keep_button(learner) = learner.starter ? "Keep the class" : "Keep the place"

    # Under the choices in the pop-up.
    def leave_line(learner)
      return "#{learner.cost ? 'Nobody else pays.' : 'Nobody is charged.'} #{coach_first_name} and everyone in the class are told." if learner.starter

      "#{"You aren't charged for cancelling. " unless learner.cost || learner.monthly}#{coach_first_name} is told."
    end

    # Under that: that a class weather stops is paid in full, for a coach who counts it so.
    def weather_rule_line = (Weather.booking_line(@group_class.weather_step_minutes, @series ? "a class" : "the class") if cancel_line)

    # Under the prices while the class can be joined or left: until when cancelling is free, or that
    # it no longer is. Nil while payments are off, and once it is late in a full class for someone not in it:
    # a place from the waiting list is free to cancel for an hour even then (wait_lines).
    def cancel_line
      return unless Payments.on? && self.class.open?(@group_class, @now)
      closes_at = @group_class.cancellation_window_closes_at
      other = other_payer(my_places.presence || my_members.presence || my_waits.select(&:automatic?))
      if @series
        pays = other ? "#{other} pays" : "you pay"
        return "You can cancel a week for free until #{window_line} its class. After that #{pays} for that week's place.#{late_week_line if @now > closes_at}"
      end

      if @now <= closes_at
        pays = other ? "#{other} pays for the place" : "you pay for your place"
        return "Free to cancel until #{Copy.day_time(closes_at)}. After that #{pays}."
      end
      # Someone in the class: whoever booked the place pays, and a place from the waiting list can still be free
      # to cancel (given_lines says so).
      return "#{LateCancel.why(@group_class)}, so a place cancelled now is still paid for." if state == :joined && given_lines.empty?
      return unless can_join?

      "#{LateCancel.why(@group_class)}, so if you join and then cancel, you pay for your place."
    end

    # Added to that once this week's class is late to cancel.
    def late_week_line
      why = " #{LateCancel.why(@group_class)} on #{Copy.day(@group_class.starts_at)}, so"
      return "#{why} a place cancelled now is still paid for." if my_places.any? && given_lines.empty?

      "#{why} if you join and then cancel that one, you pay for it." if can_join?
    end
    private :late_week_line

    # Money taken early that pays for this account's places, until the class ends: also for one cancelled late. Not while
    # the student's bank is dealing with it.
    def taken_early_lines
      return [] unless @user && @group_class.status == "open" && @group_class.ends_at > @now

      mine = [ *my_places, *late_places ].select { _1.payer_id == @user.id && !_1.nothing_to_pay? }
      taken = CardPayment.where(group_class_place_id: mine.map(&:id), payer_id: @user.id, status: "held").where.not(taken_early_at: nil)
                         .includes(:card_disputes).reject(&:with_the_bank?).index_by(&:group_class_place_id)
      return [] if taken.empty?
      return [ Payments::TakenEarly.class_line(taken.values.sum(&:charged_cents)) ] if mine.all? { taken[_1.id] }

      mine.select { taken[_1.id] }.map do |place|
        Payments::TakenEarly.class_line(taken[place.id].charged_cents, "#{own?(place) ? 'your' : "#{Family.first_name(place.learner.name, @user)}'s"} place")
      end
    end

    # Money taken early for a place this account gave up: "The S$80 already taken from your card goes back to it." Once
    # the class is cancelled, intro says it.
    def money_back_line = (Payments::PlaceMoneyBack.line(given_up, @user) if @user && state != :cancelled)

    # What this account pays for places cancelled late: "You cancelled after free cancellation ended,
    # so you pay S$50 for your place. If the class still fills up, you pay nothing." ("Lisa pays ..."
    # when the other parent pays.) Once the class is charged, what happened to the payment, as for someone who came:
    # "You cancelled after free cancellation ended. S$50 charged to your card."
    def late_lines
      @late_lines ||= late_places.map do |place|
        next missed_late_line(place) if @group_class.missed_by_coach?

        own = own?(place)
        line = "#{own ? 'You' : Family.first_name(place.learner.name, @user)} cancelled#{" #{Copy.past_day(@group_class.starts_at, @now)}" if @series} after free cancellation ended"
        paid = Student::PaymentLine.new(place, @user).call if @group_class.settled_at
        next [ "#{line}.", ("#{paid}." unless owes_for?(place)) ].compact.join(" ") if paid

        pays = place.payer_id == @user.id ? "you pay" : "#{Copy.first_name(place.payer.name)} pays"
        line = "#{line}, so #{pays} #{Copy.money(Price.place_cents(place))} for #{own ? 'your' : 'the'} place."
        @group_class.to_come?(@now) ? "#{line} If the class still fills up, #{pays} nothing." : line
      end
    end

    # This account's places in an open class that were cancelled late, by name.
    def late_places
      return [] unless @user && @group_class.status == "open"

      @late_places ||= @group_class.places.late.where(id: Family.places(@user).select(:id))
                                   .includes(:learner, *Student::PaymentLine::PLACE_RECORDS, group_class: { coach_profile: :user }).sort_by { _1.learner.name }
    end

    # The coach didn't show up, so nothing is to be paid for it. That money taken all the same goes back is in
    # money_back_line; while the bank is dealing with it, it doesn't.
    def missed_late_line(place)
      checking = CardPayment.still_checking?(place) && Payments::PlaceMoneyBack.line([ place ], @user).nil?
      [ NoShowWords.about(place).student_line(@user), (CardPayment::STILL_CHECKING if checking) ].compact.join(" ")
    end
    private :late_places, :missed_late_line

    # What weather stopping the class partway means for this account's places, or nil. Not when the coach didn't
    # show up: nothing is paid for it. Before that: a student's report of it waiting for the coach, or the
    # coach's no to this family's.
    def weather_line
      return if my_places.empty? || my_places.all?(&:missed_by_coach?)

      WeatherStop.student_line(@group_class, my_places, @user) || waiting_weather_line || declined_weather_line(my_places)
    end

    # The button that reports the weather, for the whole class: one, however many of this account are in it. A family
    # reports it once.
    def weather_button
      return if my_places.any?(&:student_weather_report)

      place = my_places.find { Weather::StudentReport.open?(_1, now: @now) } or return
      PlaceButton.new(learner_id: place.learner_id, path: "/home/classes/#{place.id}/weather", label: Student::LessonPage::WEATHER_LABEL)
    end

    # How each report that the coach didn't show up stands, one for each of this account's places, and what another
    # student's accepted report means for them.
    def no_show_lines = my_places.filter_map { NoShowWords.about(_1).student_line(@user) }

    # A button about one of this account's places: reporting that the coach didn't show up (from 10 minutes into the
    # class until it ends), and taking that report back while the coach hasn't answered. path: hicoach.app's. While a
    # report this login sent for one child waits there is no button for the other: one report is enough for the whole
    # class. The other parent's report hides nothing, because they can take it back once it is too late to report.
    PlaceButton = Data.define(:learner_id, :label, :path)

    def no_show_buttons
      return [] if my_places.any? { _1.no_show_report&.answerable? && _1.no_show_report.reported_by_id == @user.id }

      my_places.select { NoShows::Report.open?(_1, now: @now) }.map do |place|
        PlaceButton.new(learner_id: place.learner_id, path: "/home/classes/#{place.id}/no-show",
                        label: my_places.one? ? Student::LessonPage::NO_SHOW_LABEL : "My coach didn't show up for #{own?(place) ? 'me' : Family.first_name(place.learner.name, @user)}")
      end
    end

    def no_show_take_backs
      my_places.select { _1.no_show_report&.answerable? }.map do |place|
        came = @group_class.ends_at > @now ? "#{coach_first_name} is here now" : "#{coach_first_name} did come"
        PlaceButton.new(learner_id: place.learner_id, path: "/home/classes/#{place.id}/no-show/take_back",
                        label: my_places.one? ? came : "Take back #{own?(place) ? 'my' : "#{Family.first_name(place.learner.name, @user)}'s"} report")
      end
    end

    # Reporting a problem with one of this account's places (Disagreements::Page), or what
    # was written about it. label: "Report", or "Report for Chloe" for an account with more places. path: hicoach.app's.
    Disagreed = Data.define(:page, :label, :path)

    def disagreements = disagreed.select { _1.page.any? }

    # The places nobody has written about that this account can report.
    def disagree_buttons = disagreed.select { !_1.page.any? && _1.page.writable? }

    def disagreed
      @disagreed ||= my_places.map do |place|
        page = Disagreements::Page.for(place, side: "student", viewer: @user, now: @now)
        whose = " for #{own?(place) ? 'me' : Family.first_name(place.learner.name, @user)}" unless my_places.one?
        Disagreed.new(page: page, label: "#{page.open_label}#{whose}", path: "/home/classes/#{place.id}/disagree")
      end
    end
    private :disagreed

    def details? = %i[open joined waiting full].include?(state)

    # A place this account got from the waiting list late, which can still be given up free.
    def given_lines
      closes_at = @group_class.cancellation_window_closes_at
      my_places.select { (_1.waits_for_notice? || (_1.free_until && _1.free_until >= @now)) && @now > closes_at }.map do |place|
        till = place.waits_for_notice? ? "for an hour after our message about it reaches you" : "until #{Copy.day_time(place.free_until)}"
        "#{own?(place) ? 'Your' : "#{Family.first_name(place.learner.name, @user)}'s"} place came from the waiting list, so you can " \
          "cancel it for free #{till}."
      end
    end

    # The weeks of a weekly class this account has a place in without coming every week, other than
    # the one shown: [line, path] pairs.
    def other_weeks
      return [] unless @user && @series

      weeks = Family.places(@user).confirmed.joins(:group_class).where.not(group_class_id: @group_class.id)
                    .where(group_classes: { group_class_series_id: @series.id, status: "open" })
                    .where("group_classes.starts_at > ?", @now).where.not(learner_id: @series.members.confirmed.select(:learner_id))
                    .includes(:learner, group_class: :group_class_series).order("group_classes.starts_at")
      weeks.map do |place|
        [ "#{own?(place) ? 'You have' : "#{place.learner.name} has"} a place on #{Copy.day(place.group_class.starts_at)}.",
          self.class.week_path(place.group_class) ]
      end
    end

    # One of this account's learners on the waiting list: where they stand, the button that takes
    # them off it, and the other way to wait they can change to (way and its button). The spec lets
    # them change at any time; in the last 3 hours both ways are told.
    MyWait = Data.define(:learner_id, :line, :button, :other_way, :other_button)

    def my_wait_rows
      return [] if my_waits.empty?

      gives = WaitingList.gives?(@group_class, @now)
      line = @reads.line(@group_class)
      automatic = line.select(&:automatic?).map(&:learner_id)
      my_waits.map do |wait|
        other = (GroupClassWait::WAYS - [ wait.way ]).first
        stopped = !gives && wait.automatic?
        words = if away_waiting?(wait) then away_waiting_line(wait)
        elsif place_free_for?(wait) then place_now_line(wait, stopped: stopped)
        elsif !gives then told_line(wait, stopped: stopped)
        elsif wait.automatic? then stands(wait, automatic.index(wait.learner_id).to_i)
        else told_line(wait)
        end
        MyWait.new(learner_id: wait.learner_id, line: words, other_way: other, other_button: other_button(wait, other),
                   button: own?(wait) ? "Leave the waiting list" : "Take #{Family.first_name(wait.learner.name, @user)} off the waiting list")
      end
    end

    # Whether there is a place nobody is given, which this one in line could take now. In the last 3 hours nobody
    # is given one, so only where the class can be joined.
    def place_free_for?(wait)
      return false unless @joined < @group_class.capacity && (WaitingList.gives?(@group_class, @now) || can_join?)

      line = @reads.line(@group_class)
      !WaitingList.ahead?(@group_class, @now, line) && WaitingList.takers(@group_class, line).include?(wait)
    end

    # The two ways to wait, as the form offers them: [way, label, what it means].
    WAY_LABELS = { "automatic" => "Join automatically", "tell" => "Tell me when there's a place" }.freeze
    WAY_QUESTION = "When a place opens".freeze

    def wait_ways
      paid = Payments.on?
      [ [ "automatic", WAY_LABELS.fetch("automatic"),
          "You're in the class as soon as a place opens and you're first in line#{", and it's charged to your card like any class" if paid}.#{' You need a saved card.' if card_missing?}" ],
        [ "tell", WAY_LABELS.fetch("tell"), "We tell you and everyone else who asked. #{'Nothing is held. ' if paid}The first to join the class gets the place." ] ]
    end

    WAIT_BUTTON = "Join the waiting list".freeze
    # The same for someone in the class or in line already.
    WAIT_OTHERS_BUTTON = "Add someone else to the waiting list".freeze

    # Whether the waiting list can be joined: the class is full, and places are still given.
    def can_wait?
      !@one_week && self.class.open?(@group_class, @now) && !can_join? && WaitingList.gives?(@group_class, @now)
    end

    # What joining the list means (spec, "The waiting list"): read before joining it.
    def wait_lines
      hours = WaitingList::AUTOMATIC_UNTIL.in_hours.to_i
      [ "Choose what happens when a place opens. You can change your choice or leave the list at any time.",
        ("This list is for the class on #{Copy.day(@group_class.starts_at)} only. Each week has its own list." if @series),
        "Automatic joining stops #{hours} hours before the class. After that, everyone on the list is told when a place opens.",
        ("A place you get automatically is told to you at once, and you can cancel it for free for at least an hour." if Payments.on?) ].compact
    end

    # Label and value pairs for the class. The court or meeting point is for those with a place in it: anyone with
    # the link can open the page, and a class made from a student's request keeps the words that student typed.
    def rows
      [
        *when_rows,
        [ "Length", Copy.duration(@group_class.duration_minutes) ],
        [ "Place", state == :joined ? Places.line(@group_class) : @group_class.location_name ],
        [ "Places", "#{@joined} of #{@group_class.capacity} taken" ],
        ([ "Price", price ] if price)
      ].compact
    end

    # Nobody can join or leave any more, so what filling it takes (the prices by class size, the fewest students, what
    # to know before joining) goes, and one price is left.
    def started? = @group_class.starts_at <= @now

    # "2 students: S$90 each (S$60 an hour)", one line per class size. In a class of 1 hour the price is the rate, so
    # the rate is only said with the distance charge, which adds to it.
    def price_lines
      rates.map do |row|
        distance = " and #{Copy.money(Price.share(@group_class.surcharge_cents, row[:students]))} for the distance" if @group_class.surcharge_cents.positive?
        rate = " (#{row[:hourly_rate]} an hour#{distance})" if distance || row[:price] != row[:hourly_rate]
        "#{row[:label]}: #{row[:price]}#{' each' if row[:students] > 1}#{rate}"
      end
    end

    # A change of this weekly class's price or place that is still to come, for whoever joins or comes already, or nil.
    # With the court or meeting point only for those rows says it to.
    def change_line = @group_class.group_class_series&.then { @group_class.change_line(_1.coming_weeks(@now), court: state == :joined) }

    # The price by class size in one sentence, for the booking page's list: "Each student pays S$90
    # with 2 in the class, S$75 with 3 or S$82.50 with 4.", or with many sizes "Each student pays
    # S$40 to S$90, by how many are in the class.".
    def price_line = Price.line(rates)

    # "Daniel adds a S$20 distance charge for this place, split among the students.", or nil.
    def distance_line
      return unless @group_class.surcharge_cents.positive?

      "#{coach_first_name} adds a #{Copy.money(@group_class.surcharge_cents)} distance charge for this place, split among the students."
    end

    def price_note
      note = if @series then "Each week you pay the price for the number of students in that week's class."
      else "You pay the price for the number of students in the class when it starts."
      end
      [ note, Price.least_line(@group_class) ].compact.join(" ")
    end

    # "1 student cancelled late and still counted, so the price is the one for 4 students.", beside what this
    # account paid, or nil: the page shows only those who were in the class (LateCancel).
    def counted_line
      counted = @group_class.counted
      late = counted - @joined
      return unless late.positive?

      "#{late} #{'student'.pluralize(late)} cancelled late and still counted, so the price is the one for #{counted} students."
    end
    private :counted_line

    # "This class needs at least 3 students. If fewer have joined by 8 pm the night before, it is
    # cancelled and nobody is charged.", or nil when one student is enough. Once the class has had its last
    # check, what a class that is still too small means (Details.any_number_line), or nil when it has enough.
    def minimum_line
      minimum = @group_class.min_students
      return if minimum <= 1
      again = Details.second_check(@group_class)
      again = " It is checked again #{again}." if again
      too_small = Details.any_number_line(@group_class, now: @now)
      if @series
        return [ "This class needs at least #{minimum} students each week. A week with fewer by #{Details::MINIMUM_CHECK} " \
                 "the night before is cancelled, and nobody is charged for it.#{again}", too_small ].compact.join(" ")
      end
      return too_small if @group_class.runs_with_any?
      return "This class needs at least #{minimum} students. #{Details.second_check_only(@group_class)}" unless @group_class.night_check_ahead?

      "This class needs at least #{minimum} students. If fewer have joined by #{Details::MINIMUM_CHECK} the night " \
        "before, it is cancelled and nobody is charged.#{again}"
    end

    # Under the join button of a weekly class, or nil. For a child the other parent booked every week, who has
    # given up this one, it adds what adding them back means: "Adding Chloe back is for Wed 16 Dec only: you pay
    # for that class, and Lisa still pays for the other weeks." Not when a paid month covers this one already.
    # A one-off class has only the lines about a holiday (away_here_line) and the same time (same_time_lines).
    def weekly_line
      return [ away_here_line, *same_time_lines ].compact.join(" ").presence unless @series

      back = one_week_members.group_by(&:payer).map do |payer, members|
        "Adding #{members.map { |m| Family.first_name(m.learner.name, @user) }.to_sentence} back is for #{Copy.day(@group_class.starts_at)} only: " \
          "you pay for that class, and #{Copy.first_name(payer.name)} still pays for the other weeks."
      end
      [ every_week_line, *back, *away_here_line, *holiday_lines, *same_time_lines ].join(" ")
    end

    # "This class overlaps with Chloe's lesson with Daniel on Sat 16 Jan, 4:00 to 5:00 pm.", for each of the family who isn't in this
    # class and has something then: both would be paid for. They can still join, as at a time that is "Busy for you".
    # A place in this very class, for this week only, is no overlap: joining keeps it.
    def same_time_lines
      learners = @user ? @user.learners.to_a | Children.acting_for(@user) : []
      learners.reject! { Join.in_ids(@group_class).include?(_1.id) }
      return [] if learners.empty?

      at_once = ->(records) { records.where("starts_at < ? AND ends_at > ?", @group_class.ends_at, @group_class.starts_at) }
      lessons = at_once.(Lesson.where(status: "confirmed", learner: learners)).map { [ _1.learner_id, "lesson", _1 ] }
      classes = GroupClassPlace.confirmed.where(learner: learners, group_class: at_once.(GroupClass.where(status: "open").where.not(id: @group_class.id))).includes(:group_class)
                               .map { [ _1.learner_id, "place in #{_1.group_class.shown_title}", _1.group_class ] }
      (lessons + classes).sort_by { _1.last.starts_at }.map do |learner_id, what, booked|
        learner = learners.find { _1.id == learner_id }
        "This class overlaps with #{learner.user_id == @user.id ? 'your' : "#{Family.first_name(learner.name, @user)}'s"} #{what} with " \
          "#{Copy.first_name(booked.coach_profile.user.name)} on #{Copy.day(booked.starts_at)}, #{Copy.times(booked.starts_at, booked.ends_at)}."
      end
    end

    # The learners that line says this week only for. The join form sends them (Join's one_week), so the line
    # still holds if the other parent ends the weekly class before the form is sent.
    def one_week_ids = (one_week_members + waits_this_week).map(&:learner_id)

    def description = @group_class.description.presence
    def prerequisite = @group_class.prerequisite.presence

    # Under the join button: what happens on the card (spec, "Paying per class, the hold"). For someone coming
    # back to a class a paid month covers, that it costs nothing comes first.
    def payment_line
      return "Payment comes in a later update: on this test site you join without paying." unless Payments.on?

      most = Copy.money(Price.most_for(@group_class, nil))
      due = Payments::ClassHold.due?(@group_class, @now)
      # Not for someone added back for this week only (weekly_line).
      later = " For each week after this one, we hold it 6 days before the class." if due && @series && !back_for_this_week?
      held = due ? "we hold #{most} on your card for each student now" : "nothing is taken now. We hold #{most} on your card for each student 6 days before #{@series ? 'each' : 'the'} class"
      free = covered_line
      "#{free ? "#{free} For anyone else you add, #{held}" : held.upcase_first}. When the class ends you pay the price for the number of students in it, and the rest goes back to your card.#{later}#{credit_line}"
    end

    # For someone with credit to book with this coach, who would else expect it to pay.
    private def credit_line
      " Your lesson credit with #{coach_first_name} can't be used for classes." if @user && Student::Agenda.new(@user, now: @now).credit(@coach).any?
    end

    # How each of this account's learners with a month paid before monthly payments were taken out stands:
    # "December is paid for. From 1 January you pay for each class.", or "You have cancelled the entire
    # series. Your place is kept until Thu 31 Dec, which is paid for."
    def month_lines
      month = @now.in_time_zone.to_date.beginning_of_month
      my_members.select(&:pays_monthly).filter_map do |member|
        own = own?(member)
        name = Family.first_name(member.learner.name, @user)
        if member.leaves_on
          next "#{own ? 'You have' : "#{name} has"} cancelled the entire series. #{own ? 'Your' : "#{name}'s"} place is kept until " \
               "#{Copy.day(member.leaves_on)}, which is paid for."
        end
        next unless ClassMonth.paid.exists?(group_class_series: @series, learner_id: member.learner_id, month: month)

        back = ClassMonthShare.waiting_back.where(class_months: { group_class_series_id: @series.id, learner_id: member.learner_id }).to_a
        goes_on = @series.ends_on.nil? || @series.ends_on >= month.next_month
        "#{month.strftime('%B')} is paid for#{" for #{name}" unless own}." \
          "#{" From #{month.next_month.strftime('%-d %B')} you pay for each class." if goes_on}" \
          "#{" #{Copy.money(back.sum(&:cents))} for a class that was cancelled #{back.first.class_month.back_words}." if back.any?}"
      end
    end

    # Joining needs a saved card while payments are on, as confirming a lesson link does.
    def card = @user&.usable_card(@now.in_time_zone.to_date)
    # Which card pays: beside the card page's "Change" on hicoach.app, a line of its own in the app.
    def paying_with = shown_card&.then { "Paying with #{_1}" }
    # Sent back with the press, so that no other card pays (Shown.check_card!).
    def shown_card = (card&.label if Payments.on?)
    def card_missing? = Payments.on? && !@user.nil? && card.nil?
    def card_page = "/account/card?return_to=/g/#{@group_class.shared_code}"

    # With no card saved: what stops this account joining, and the button that adds one. A child the other
    # parent booked has their place, so then it is only for adding someone else.
    def card_line = "#{state == :joined ? 'To add someone else to the class, add a card first' : 'Classes are paid by card'}. Nothing is taken when you add it."
    def card_button = state == :joined ? "Add a card" : "Add a card to join"

    # Someone who owes for something can't join until it is paid.
    OWES_LINE = "#{Copy::OWES} Pay it before you join.".freeze
    def owes? = Payments.on? && UnpaidCharge.owing_by?(@user)

    # A payment for a place this account has that needs them: the bank wants to approve it, or the class is over and
    # it isn't paid. line: whose it is, and by when. path: the page where they approve or pay it.
    Waiting = Data.define(:path, :line, :button)

    def payments_waiting = Payments.on? ? [ *joining_to_approve, *places_to_approve, *places_owed, *card_ask ] : []

    # No card can pay for the account's next place whose money isn't held yet: what is lost, and when. An expired card
    # is still tried when the hold is due, and a bank that says no then gives up the place (PlaceLost); with no card
    # at all it is kept until the deadline (ClassHold).
    def card_ask
      return unless card_missing? && @user.airwallex_customer_id

      expired = @user.payment_cards.active.exists?
      place, by = places_not_held.filter_map do |mine|
        by = expired ? mine.group_class.starts_at - Lessons::Payment::HOLD_DAYS_BEFORE.days : Payments::ClassHold.deadline(mine.group_class)
        [ mine, by ] if by > @now
      end.first
      return unless place

      whose = own?(place) ? "your" : "#{Family.first_name(place.learner.name, @user)}'s"
      what = "#{whose} place on #{Copy.day(place.group_class.starts_at)}"
      line = if expired
        "Your card has expired. Change it by #{Copy.day_time(by)}, or #{what} is given up if your bank says no."
      else
        "You have no card saved. Add one by #{Copy.day_time(by)}, or #{what} is given up."
      end
      Waiting.new(path: "/account/card", button: expired ? "Change your card" : "Add a card",
                  line: "#{line}#{' The weeks after it need a card too.' if @series}")
    end

    def places_not_held
      classes = @series ? @series.group_classes : GroupClass.where(id: @group_class.id)
      GroupClassPlace.confirmed.where(payer: @user, monthly: false, group_class: classes.where(status: "open").where("starts_at > ?", @now))
                     .where.not(id: CardPayment.where(status: %w[held charged]).for_classes.select(:group_class_place_id))
                     .includes(:learner, :group_class).sort_by { _1.group_class.starts_at }
    end

    # Paid on "Your card", as a lesson is, by the one who pays for the place, whether they came or cancelled it late.
    def places_owed
      [ *my_places, *late_places ].select { owes_for?(_1) }.map do |place|
        charge = place.unpaid_charge
        Waiting.new(path: "/#{Student::CardPage::WEB_PATH}", button: Student::CardPage::OWED_BUTTON,
                    line: "#{Copy.money(charge.amount_cents)} for #{own?(place) ? 'your' : "#{Family.first_name(place.learner.name, @user)}'s"} place " \
                          "isn't paid yet: #{charge.why}. Pay it on Your card.")
      end
    end

    def owes_for?(place) = Payments.on? && place.payer_id == @user.id && !place.unpaid_charge.nil? && !place.unpaid_charge.paid?
    private :owes_for?

    # None while staff have stopped the cards (Paused).
    def places_to_approve
      return [] if Paused.stops_paying?(@user)

      my_places.filter_map do |place|
        by = Payments::ClassApproval.new(place, @user, now: @now).approve_by
        next unless by

        whose = place.learner.user_id == @user.id ? "your" : "#{Family.first_name(place.learner.name, @user)}'s"
        Waiting.new(path: "/account/pay/class/#{place.id}", button: "Approve the payment",
                    line: "Your bank wants you to approve the payment for #{whose} place. Approve it by " \
                                              "#{Copy.day_time(by)}, or the place is given up.")
      end
    end

    # Joining, and the bank wants to approve the payment first: they left that page, and may think that they have the place.
    # Only while the class can still be joined, and until they are let go (ClassApproval#deadline_line).
    def joining_to_approve
      return [] if @user.nil? || Paused.stops_paying?(@user) || !can_join?

      places = @group_class.places.paying.where(payer: @user, id: CardPayment.where(status: "needs_action").select(:group_class_place_id))
      return [] unless (place = places.order(:created_at, :id).first)

      Waiting.new(path: "/account/pay/class/#{place.id}", button: "Approve the payment",
                  line: "Your bank wants you to approve the payment. #{Payments::ClassApproval.new(place, @user, now: @now).deadline_line}")
    end

    # The coach opening their own class's link: students join it, so it offers them no form (Join refuses them).
    def own_class? = @user&.id == @coach.user_id
    def own_line = (Copy.refusal("class_own") if own_class? && details?)
    def join_form? = can_join? && !own_class?
    def wait_form? = can_wait? && !own_class?

    # Whether the join form shows: open, with space, to anyone (signed in or not yet). Not while
    # a place that has opened is going to someone on the waiting list.
    def can_join?
      return @can_join if defined?(@can_join)

      @can_join = !@one_week && self.class.open?(@group_class, @now) && spaces_left.positive? &&
                  !WaitingList.ahead?(@group_class, @now, @reads.line(@group_class))
    end

    # In this class; for a weekly class in every week too, unless one of theirs only wants this week.
    def spaces_left = back_for_this_week? ? spaces_here : spaces_for_new

    def spaces_here = @group_class.capacity - @joined
    # For someone who isn't in it yet, who joins a weekly class every week.
    def spaces_for_new = @series ? [ spaces_here, @series.capacity - @reads.every_week(@series) ].min : spaces_here

    # Ticked to start with, unless the login has children or a place already: a parent there for a child would join
    # the class themselves with one press. With children it is ticked only while the login itself waits for a place.
    # Ticked too for someone without children who comes every week and has no place this time: one press gives it back.
    def myself_ticked?
      return Children.acting_for(@user).empty? if away? && my_members.any? { own?(_1) }

      (my_places + my_members).empty? && (my_waits.any? ? my_waits.any? { own?(_1) } : Children.acting_for(@user).empty?)
    end

    # The one child ticked to start with: when another of the family's children has a place or is in line, and only
    # this one hasn't. A place costs money, so with several left the page doesn't guess.
    def child_left(service)
      done = service.in_ids(@group_class) | my_waits.map(&:learner_id)
      placed, left = Children.acting_for(@user).partition { done.include?(_1.id) }
      left.first.name if placed.any? && left.one?
    end

    # The account's own learner has a place already, by the rule of the service its form is sent to (Join or
    # JoinWaitingList), so the form doesn't offer it again.
    def myself_in?(service) = service.in_ids(@group_class).include?(Learner.find_by(user: @user)&.id)

    # The children the account acts for, for the forms: name, and in when they have a place already by the
    # rule of the service the form is sent to.
    def children(service)
      placed = service.in_ids(@group_class)
      Children.acting_for(@user).map { { name: _1.name, in: placed.include?(_1.id) } }
    end

    # The same on the waiting list's form: not with children, or anyone in the family in the class or in line already.
    def myself_waits? = ((@series ? my_members : my_places) + my_waits).empty? && Children.acting_for(@user).empty?

    def child_fields = can_join? ? [ spaces_left, CHILD_FIELDS ].min : CHILD_FIELDS
    # Beside each child's name: a new child is added with a birth year (Children).
    def birth_years = Children.years(@now)

    def join_button = in_it? ? "Add to the class" : "Join the class"

    # The learners this account has a place for: in this class, or in a weekly class's other weeks.
    def my_names = (my_places.map(&:learner) + my_members.map(&:learner)).uniq.map(&:name)

    # "Invite a friend" for a student with a place, while a friend could still join (Joshua, 11 Dec
    # 2026). The friend opens the class's own link, so whatever the page says to anyone applies.
    #   line     "2 places are left. Send your friends the link and they can join the class themselves."
    #   message  "I've booked a place in Daniel's tennis group class: Wed 16 Dec, 8:00 am at Kallang Tennis
    #            Centre. See the details and join here: hicoach.app/g/K7QM4-XP2RD"
    #            (with a title: "...in Daniel's group class, Beginners' clinic: ..."; weekly: "...in
    #            Daniel's weekly tennis group class: every Wednesday, 8:00 am at ...")
    INVITE_TITLE = "Bring a friend".freeze
    INVITE_BUTTON = "Invite a friend".freeze
    Invite = Data.define(:line, :heading, :summary, :url, :shown, :message, :whatsapp_url)

    def invite
      return unless state == :joined && can_join? && spaces_for_new.positive?

      shown = WebAddress.shown(@group_class.url)
      left = spaces_for_new == 1 ? "1 place is left" : "#{spaces_for_new} places are left"
      # The page's "2 of 4 taken" is this week's: a friend joins for every week, which can have fewer places.
      left += " every week" if spaces_for_new < spaces_here
      message = "I've booked a place in #{coach_first_name}'s #{Share.what(@group_class)}: " \
                "#{Share.time_of(@group_class)} at #{@group_class.location_name}. See the details and join here: #{shown}"
      Invite.new(line: "#{left}. Send your friends the link and they can join the class themselves.",
                 heading: "#{@group_class.every_week_title} with #{coach_name}",
                 summary: "#{Share.time_of(@group_class).upcase_first} · #{@group_class.location_name}",
                 url: @group_class.url, shown: shown, message: message,
                 whatsapp_url: "https://wa.me/?text=#{ERB::Util.url_encode(message)}")
    end

    private

    def waiting_weather_line
      report = @group_class.waiting_weather_report
      StudentWeatherWords.new(report, now: @now).waiting_line(@user) if report
    end

    # Once weather can be reported again, by this family or another, their own no is all there is to say.
    def declined_weather_line(places)
      report = places.filter_map(&:student_weather_report).find { _1.status == "declined" } or return
      line = StudentWeatherWords.new(report, now: @now).declined_line
      @now < @group_class.starts_at ? line : "#{line} #{NoShowWords.wrong_line}"
    end

    def own?(record) = record.learner.user_id == @user&.id

    # "1 person is", "2 people are".
    def people(count) = count == 1 ? "1 person is" : "#{count} people are"

    # This account's learners on the waiting list, its own first. Once the class has started, or won't happen,
    # there is no place to wait for, as on Home (Student::Agenda#waits).
    def my_waits
      return [] unless @user && @group_class.to_come?(@now)

      @my_waits ||= @reads.waits(@group_class).sort_by { [ own?(_1) ? 0 : 1, _1.learner.name ] }
    end

    # "You're on the waiting list", or "Chloe Moh and Ethan Moh are on the waiting list".
    def waiting_title
      names = my_waits.map { _1.learner.name }
      who = if my_waits.any? { own?(_1) } then "You're"
      else "#{names.to_sentence} #{names.one? ? 'is' : 'are'}"
      end
      "#{who} on the waiting list"
    end

    # What a place that opens means for them: "Join automatically" books it and charges it, so the page says so.
    # nil for those who are only told, as everyone is once automatic joining has stopped: my_wait_rows says that.
    def waiting_line
      here = my_waits.reject { away_waiting?(_1) }
      booked = WaitingList.gives?(@group_class, @now) ? here.select(&:automatic?) : []
      return if booked.empty?

      mine = booked.one? && own?(booked.first)
      who = mine ? "You're" : "#{booked.map { _1.learner.name }.to_sentence} #{booked.one? ? 'is' : 'are'}"
      other = other_payer(booked)
      card = " to #{other}'s card" if other
      "#{who} in the class as soon as a place opens and it's #{mine ? 'your' : 'their'} turn#{", and it's charged#{card} like any class" if Payments.on?}."
    end

    # The first name of the other parent, when they pay for all of these (places, members or waits); else nil.
    def other_payer(records)
      payers = records.map(&:payer).uniq
      Copy.first_name(payers.first.name) if payers.one? && payers.first != @user
    end

    # Whether they are away on the day (StudentHolidays), so they are passed over for a place (WaitingList.takers).
    def away_waiting?(wait)
      @away_waiting ||= StudentHolidays.away_ids(my_waits.map(&:learner_id), @coach, @group_class.starts_at.in_time_zone.to_date)
      @away_waiting.include?(wait.learner_id)
    end

    def away_waiting_line(wait)
      own = own?(wait)
      "#{own ? "You're" : "#{wait.learner.name} is"} away on #{Copy.day(@group_class.starts_at)}, so a place that opens goes to someone else. " \
        "#{own ? 'You' : 'They'} keep #{own ? 'your' : 'their'} place in line in case the holiday changes."
    end

    # "You're next in line.", or "2 people are ahead of Chloe Moh.": among those who join automatically.
    def stands(wait, ahead)
      name = own?(wait) ? "you" : wait.learner.name
      if ahead.positive? then "#{people(ahead)} ahead of #{name}."
      else "#{own?(wait) ? "You're" : "#{name} is"} next in line."
      end
    end

    # "We'll tell you when there's a place for Chloe Moh." stopped: they had picked to join automatically.
    def told_line(wait, stopped: false)
      "#{STOPPED if stopped}We'll tell you when there's a place#{" for #{wait.learner.name}" unless own?(wait)}."
    end

    STOPPED = "Automatic joining has stopped. ".freeze
    private_constant :STOPPED

    # A place is open and nobody is given it: joining the class takes it, as for anyone. Where the
    # form doesn't show (a weekly class with no place every week), changing to automatic does.
    def place_now_line(wait, stopped: false)
      how = can_join? ? "Join the class" : "Choose \"#{WAY_LABELS.fetch('automatic')}\""
      "#{STOPPED if stopped}There's a place now#{" for #{wait.learner.name}" unless own?(wait)}. #{how} to take it."
    end

    # "Change to "Tell me when there's a place"", with " for Chloe" for a child.
    def other_button(wait, way)
      "Change to \"#{WAY_LABELS.fetch(way)}\"#{" for #{Family.first_name(wait.learner.name, @user)}" unless own?(wait)}"
    end

    # A weekly class: one of theirs comes every week, but not to this one, or is in line for this one.
    def back_for_this_week? = members_away.any? || waits_this_week.any?

    # Theirs in line who can join this week only (WaitingList.join_this_week).
    def waits_this_week
      return [] if my_waits.empty?

      @waits_this_week ||= WaitingList.join_this_week(@group_class, @now, @reads.line(@group_class)) &
                            my_waits.reject { |wait| members_away.any? { _1.learner_id == wait.learner_id } }
    end

    # The form can show when nobody new fits every week: one of theirs gave up this class and can have it back, or
    # is in line for it.
    def every_week_line
      return "#{Copy.day(@group_class.starts_at)} is the last class." if last_class?
      return "Joining gives you a place in the class every week." if !back_for_this_week? || WaitingList.spaces_every_week(@series).positive?

      names = (members_away + waits_this_week).map { own?(_1) ? "you" : Family.first_name(_1.learner.name, @user) }
      "There's no place every week just now. Only #{names.to_sentence} can be added, for #{Copy.day(@group_class.starts_at)}."
    end

    # The class on the page is joined also when they are away that day (Join), and held and paid for: "You're away on
    # Thu 28 Jan. If you join, you still get the place in that class."
    def away_here_line
      return unless @user

      here = my_places.map(&:learner_id)
      away = StudentHolidays.people(@user).reject { here.include?(_1.id) }
      ids = StudentHolidays.away_ids(away.map(&:id), @coach, @group_class.starts_at.in_time_zone.to_date)
      away.select { ids.include?(_1.id) }.map do |learner|
        name = Family.first_name(learner.name, @user)
        mine = learner.user_id == @user.id
        "#{mine ? "You're" : "#{name} is"} away on #{Copy.day(@group_class.starts_at)}. If #{mine ? 'you join, you still get' : "#{name} joins, #{name} still gets"} the place in that class."
      end.join(" ").presence
    end

    # The later weeks someone who can join is away for, which joining gives them no place in (Join):
    # "You're away on Thu 28 Jan, so you get no place that day."
    def holiday_lines
      return [] unless @user

      days = @series.group_classes.where(status: "open").where("starts_at > ?", @group_class.starts_at).order(:starts_at)
                    .map { _1.starts_at.in_time_zone.to_date }
      (StudentHolidays.people(@user) - (my_members + waits_this_week).map(&:learner)).filter_map do |learner|
        away = days.select { StudentHolidays.away_ids([ learner.id ], @coach, _1).any? }
        next if away.empty?

        name = Family.first_name(learner.name, @user)
        mine = learner.user_id == @user.id
        "#{mine ? "You're" : "#{name} is"} away on #{away.map { Copy.day(_1) }.to_sentence}, " \
          "so #{mine ? 'you get' : "#{name} gets"} no place #{away.one? ? 'that day' : 'on those days'}."
      end
    end

    # The account's members of a weekly class who come every week, but gave up this one. Not one who cancelled
    # the entire series and keeps their place until a day before it: they join as anyone does.
    def members_away
      in_class = my_places.map(&:learner_id)
      date = @group_class.starts_at.in_time_zone.to_date
      my_members.select { _1.there_on?(date) && !in_class.include?(_1.learner_id) }
    end

    # Those of them whose paid month covers this class, and those the other parent booked whose doesn't.
    def covered_away = @covered_away ||= members_away.select { month_payers.key?(_1.learner_id) }
    def one_week_members = members_away.reject { _1.payer_id == @user.id || month_payers.key?(_1.learner_id) }

    # { learner id => who paid } for the months paid that cover this class.
    def month_payers
      @month_payers ||= ClassMonthShare.of_paid_months.where(group_class: @group_class).includes(class_month: :payer)
                                       .to_h { [ _1.class_month.learner_id, _1.class_month.payer ] }
    end

    # "Adding Chloe back costs nothing: the month Lisa paid for covers Wed 16 Dec."
    def covered_line
      return if covered_away.empty?

      covered_away.group_by { month_payers[_1.learner_id] }.map do |payer, members|
        names = members.map { own?(_1) ? "yourself" : Family.first_name(_1.learner.name, @user) }.to_sentence
        "Adding #{names} back costs nothing: the month #{payer.id == @user.id ? 'you' : Copy.first_name(payer.name)} paid for " \
          "covers #{Copy.day(@group_class.starts_at)}."
      end.join(" ")
    end

    # "Every place has been taken. 2 people are on the waiting list." A place just given up is on its way to the
    # next in line.
    def full_intro
      return "Every place has been taken. Ask #{coach_first_name} if another class is coming up." unless can_wait?

      waiting = WaitingList.waits(@group_class).count
      start = if @joined >= @group_class.capacity then "Every place has been taken."
      elsif WaitingList.ahead?(@group_class, @now, @reads.line(@group_class)) then "A place has opened, and it goes to the next in line."
      else "There is no place every week just now."
      end
      "#{start} #{waiting.zero? ? 'Nobody is on the waiting list yet.' : "#{people(waiting)} on the waiting list."}"
    end

    # place: theirs in this class; nil for a member of a weekly class who cancelled this week.
    def my_learner(learner, place)
      member = my_members.find { _1.learner_id == learner.id }
      # A class their paid month doesn't cover is cancelled as anyone's, with what a late cancel costs.
      return my_monthly_learner(member, place) if member&.pays_monthly && (place.nil? || place.monthly)
      return my_started_learner(learner, place) if learner.id == @group_class.started_by_id

      own = learner.user_id == @user.id
      name = Family.first_name(learner.name, @user)
      whose = own ? "your" : "#{name}'s"
      day, day_time = Copy.day(@group_class.starts_at), Copy.day_time(@group_class.starts_at)
      question, note, choices =
        if @series && my_members.none? { _1.learner_id == learner.id }
          # One week's place, from the waiting list.
          [ "Cancel #{whose} place on #{day_time}?", nil, [ [ "this_class", "Yes, cancel the place" ] ] ]
        elsif @series.nil?
          [ "Cancel #{whose} place in this class?", nil, [ [ "this_class", "Yes, cancel the place" ] ] ]
        elsif place && last_class? && earlier_places(learner).empty?
          [ "Cancel #{whose} place on #{day_time}?", "It's the last class.", [ [ "this_class", "Yes, cancel the place" ] ] ]
        elsif place
          [ "Do you want to cancel just this class#{" for #{name}" if !own && two_of_theirs?}, or the entire series?",
            "Just this class is #{day_time}. The entire series is every #{@series.weekday_name} from #{series_from(learner)}.",
            [ [ "this_class", "Just this class" ], [ "every_week", "The entire series" ] ] ]
        else
          [ "Cancel the entire series?", "#{own ? 'You have' : "#{name} has"} already cancelled #{day}.#{" The entire series starts on #{series_from(learner)}." if earlier_places(learner).any?}",
            [ [ "every_week", "Yes, cancel the entire series" ] ] ]
        end
      MyLearner.new(id: learner.id, name: learner.name, button: "Cancel #{whose} place", question: question, note: note, cost: cost(place, learner),
                    choices: choices, monthly: false)
    end

    # The question then says whose place it is: each of them has their own "Cancel" button.
    def two_of_theirs? = (my_members + my_places).map(&:learner_id).uniq.many?

    # The same for the one who started the class: what they cancel is cancelled for everyone.
    def my_started_learner(learner, place)
      day, day_time = Copy.day(@group_class.starts_at), Copy.day_time(@group_class.starts_at)
      question, note, choices =
        if @series.nil?
          [ "Cancel this class?", "You started it, so it's cancelled for everyone.", [ [ "this_class", "Yes, cancel the class" ] ] ]
        elsif place
          [ "Do you want to cancel just this class, or the entire series?",
            "You started it, so it's cancelled for everyone. Just this class is #{day_time}. The entire series is every #{@series.weekday_name} from #{series_from(learner)}.",
            [ [ "this_class", "Just this class" ], [ "every_week", "The entire series" ] ] ]
        else
          [ "Cancel the entire series?", "You started it, so it's cancelled for everyone.", [ [ "every_week", "Yes, cancel the entire series" ] ] ]
        end
      MyLearner.new(id: learner.id, name: learner.name, button: "Cancel the class", question: question, note: note, cost: cost(place, learner),
                    choices: choices, monthly: false, starter: true)
    end

    # The same for someone with a month paid before monthly payments were taken out: they give up one
    # class, or the entire series, which keeps their place to the end of what is paid. nil when they
    # have done both.
    def my_monthly_learner(member, place)
      return if place.nil? && member.leaves_on

      own = own?(member)
      name = Family.first_name(member.learner.name, @user)
      whose = own ? "your" : "#{name}'s"
      day, day_time = Copy.day(@group_class.starts_at), Copy.day_time(@group_class.starts_at)
      question, note, choices =
        if member.leaves_on
          [ "Cancel #{whose} place on #{day_time}?", "It isn't refunded.", [ [ "this_class", "Yes, cancel the place" ] ] ]
        elsif place
          [ "Do you want to cancel just this class, or the entire series?",
            "Just this class is #{day_time}. It isn't refunded. #{stop_line(member, whose)}",
            [ [ "this_class", "Just this class" ], [ "every_week", "The entire series" ] ] ]
        else
          [ "Cancel the entire series?", "#{own ? 'You have' : "#{name} has"} already cancelled #{day}. #{stop_line(member, whose)}",
            [ [ "every_week", "Yes, cancel the entire series" ] ] ]
        end
      MyLearner.new(id: member.learner_id, name: member.learner.name, button: "Cancel #{whose} place", question: question, note: note, cost: nil,
                    choices: choices, monthly: true)
    end

    # What cancelling the entire series means: the place is kept to the end of a month that is paid for.
    def stop_line(member, whose)
      month = @now.in_time_zone.to_date.beginning_of_month
      paid = ClassMonth.paid.exists?(group_class_series: @series, learner_id: member.learner_id, month: month)
      return "If you cancel the entire series, #{whose} place is given up now." unless paid

      "If you cancel the entire series, #{whose} place is kept until #{Copy.day(month.end_of_month)}, which is paid for, and you aren't charged again."
    end

    # What cancelling costs, or nil. From a later week's page only the entire series can: it takes a nearer week too.
    def cost(place, learner)
      cents = LateCancel.cost_cents(place, now: @now) if place
      return LateCancel.cost_line(place, cents, @user) if cents

      line = earlier_places(learner).filter_map { |it| LateCancel.cost_cents(it, now: @now)&.then { LateCancel.cost_line(it, _1, @user) } }.first
      return line if line.nil? || place.nil?

      "Cancelling just this class is free. The entire series isn't: #{line.sub(/\A./, &:downcase)}"
    end

    # The learner's places in the weeks before the one on the page, soonest first. The entire series gives them up too,
    # whichever week the page shows (Leave#places_to_give_up).
    def earlier_places(learner)
      return [] unless @series

      (@earlier_places ||= {})[learner.id] ||=
        GroupClassPlace.confirmed.where(id: Family.places(@user).select(:id), learner_id: learner.id)
                       .where(group_class: @series.group_classes.where(status: "open").where("starts_at > ? AND starts_at < ?", @now, @group_class.starts_at))
                       .includes(:payer, :group_class).sort_by { _1.group_class.starts_at }
    end

    # The weekly class ends with this one.
    def last_class? = @series.last_class_on.present? && @group_class.starts_at.in_time_zone.to_date >= @series.last_class_on

    # "then on", or the nearer week the entire series starts with.
    def series_from(learner) = earlier_places(learner).first&.then { Copy.day(_1.group_class.starts_at) } || "then on"

    # "24 hours before", or "8 pm the night before": when free cancellation ends in a weekly class.
    def window_line
      minute = @series.cancellation_night_before_minute
      return "#{CancellationWindow.clock(minute)} the night before" if minute

      hours = @series.cancellation_window_hours
      "#{hours} #{'hour'.pluralize(hours)} before"
    end

    # For a weekly class: who comes every week but not to this one, and why. "Chloe has cancelled Wed 16 Dec
    # and keeps the other weeks.", "You are away on Wed 16 Dec and keep the other weeks.", or for a card that was
    # declined "The payment for your place on Wed 16 Dec couldn't be held, so you don't have that place. You keep
    # the other weeks."
    def away_line
      return unless @series

      in_class = my_places.map(&:learner_id)
      gone = my_members.map(&:learner).reject { in_class.include?(_1.id) }
      return if gone.empty?

      day = Copy.day(@group_class.starts_at)
      unpaid, gone = gone.partition { lost_to_card.include?(_1.id) }
      holiday_ids = StudentHolidays.away_ids(gone.map(&:id), @coach, @group_class.starts_at.in_time_zone.to_date)
      on_holiday, cancelled = gone.partition { holiday_ids.include?(_1.id) }
      lines = unpaid.map do |learner|
        mine = learner.user_id == @user.id
        name = Family.first_name(learner.name, @user)
        "The payment for #{mine ? 'your' : "#{name}'s"} place on #{day} couldn't be held, so #{mine ? "you don't" : "#{name} doesn't"} " \
          "have that place. #{mine ? 'You keep' : "#{name} keeps"} the other weeks."
      end
      lines << "#{names_to_reader(on_holiday)} #{is_or_are(on_holiday)} away on #{day} and #{keeps(on_holiday)} the other weeks." if on_holiday.any?
      lines << "#{names_to_reader(cancelled)} #{has_or_have(cancelled)} cancelled #{day} and #{keeps(cancelled)} the other weeks." if cancelled.any?
      lines.join(" ")
    end

    # The learners whose last place in this class went because the card couldn't be held for it, whatever stopped it.
    def lost_to_card
      places = GroupClassPlace.where(group_class: @group_class, id: Family.places(@user).select(:id)).where.not(cancelled_at: nil)
      places.group_by(&:learner_id).select { |_, mine| GroupClassPlace::LOST.include?(mine.max_by(&:cancelled_at).cancelled_reason) }.keys
    end

    # "Chloe", alone, takes "is", "has" and "keeps"; "You" and several people don't.
    def child_alone?(learners) = learners.one? && learners.first.user_id != @user.id
    def is_or_are(learners) = child_alone?(learners) ? "is" : "are"
    def has_or_have(learners) = child_alone?(learners) ? "has" : "have"
    def keeps(learners) = child_alone?(learners) ? "keeps" : "keep"

    # Whether one of this account's learners started the class.
    def mine? = my_names.any? && (my_places + my_members).any? { _1.learner_id == @group_class.started_by_id }

    def cancelled_title
      case @group_class.cancelled_reason
      when "too_few" then "This class isn't going ahead"
      when "starter", "starter_card", SwitchedOff::REASON then "This class is cancelled"
      else "#{coach_first_name} cancelled this class"
      end
    end

    # "Priya, who started the class, cancelled it. You pay nothing.", or for the one who did: "You cancelled
    # this class on Tue 15 Dec. You pay S$50 for your place, because it was late."
    def starter_cancelled_intro
      place = @user && Family.places(@user).where(group_class: @group_class, learner_id: @group_class.started_by_id).max_by { _1.cancelled_at || _1.created_at }
      said = if place.nil?
        "#{Copy.first_name(@group_class.started_by.name)}, who started the class, cancelled it. You pay nothing."
      elsif place.late?
        "You cancelled this class on #{Copy.past_day(@group_class.cancelled_at, @now)}. It was late, so #{Copy.money(place.late_charge_cents)} is paid " \
          "for the place. Nobody else pays."
      else
        "You cancelled this class on #{Copy.past_day(@group_class.cancelled_at, @now)}. Nobody is charged."
      end
      [ said, next_week_line ].compact.join(" ")
    end

    # all_over: nil where that is said already (Push::Words::Classes#class_cancelled).
    public def cancelled_intro(all_over: all_over_line)
      return starter_cancelled_intro if @group_class.cancelled_reason == "starter"

      ask = "#{month_back_line}#{next_week_line || "#{all_over}Ask #{coach_first_name} if another class is coming up."}"
      case @group_class.cancelled_reason
      when "too_few"
        "#{too_few_intro}. Nobody is charged. #{ask}"
      when "holiday" then "#{coach_first_name} #{coach_away_still? ? 'is away then' : 'had planned to be away'}. Nobody is charged. #{ask}"
      when "starter_card" then "#{starter_card_intro} Nobody is charged."
      when "weather" then "It was cancelled for the weather. Nobody is charged. #{ask}"
      when SwitchedOff::REASON then "#{month_back_line}Nobody is charged."
      else
        why = "#{coach_first_name}'s reason: #{@group_class.cancelled_why}. " if @group_class.cancelled_why
        "#{why}Nobody is charged. #{ask}"
      end
    end

    # The others read only that the one who started it lost their place, not why: a card is nobody else's business.
    def starter_card_intro
      name = Copy.first_name(@group_class.started_by.name)
      mine = @user && Family.places(@user).exists?(group_class: @group_class, learner_id: @group_class.started_by_id)
      return "#{name}, who started the class, lost their place in it." unless mine

      "The payment couldn't be held, and #{@group_class.started_by.user_id == @user.id ? 'you' : name} started the class, so it's cancelled for everyone."
    end

    # A class stays cancelled when the coach removes the holiday that cancelled it, or moves its dates.
    def coach_away_still? = CoachHoliday.overlapping(@group_class.coach_profile_id, @group_class.starts_at, @group_class.ends_at).present?

    # "The class is back on Wed 6 Jan, 9:00 am.", for a cancelled week of a weekly class that goes on.
    def next_week_line
      return unless @series

      later = @series.group_classes.where(status: "open").where("starts_at > ?", [ @now, @group_class.starts_at ].max).minimum(:starts_at) || @series.next_unmade_week(@now)
      "The class is back on #{Copy.day_time(later)}." if later
    end

    # For a weekly class that was stopped: its page is about one week, and nothing else there says the rest is off.
    def all_over_line = ("The weeks after it are cancelled too. " if @series&.status == "cancelled")

    # For someone whose paid month covered a cancelled class: "S$45 of the month you paid goes back to your
    # card. ", "S$45 of the month you paid can't go back to your card while your bank looks at your dispute. ", or for weather "The month you paid isn't refunded for weather. "
    def month_back_line
      return unless @user
      return ("The month you paid isn't refunded for weather. " if my_places.any? { _1.monthly && _1.month_payer == @user }) if @group_class.cancelled_reason == "weather"

      shares = ClassMonthShare.of_paid_months.where(status: "back", group_class: @group_class, class_months: { payer_id: @user.id }).to_a
      "#{Copy.money(shares.sum(&:cents))} of the month you paid #{shares.first.class_month.back_words}. " if shares.any?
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
      return [ [ "When", Copy.past_day_time(@group_class.starts_at, @now) ] ] unless @series

      [ [ "When", "Every #{@series.weekday_name}, #{Copy.time(@group_class.starts_at)}" ],
        [ @one_week || @group_class.starts_at <= @now ? "This class" : "Next class", Copy.past_day(@group_class.starts_at, @now) ],
        ([ "No class on", days_off.map { Copy.day(_1) }.to_sentence ] if days_off.any?),
        ([ "Until", @series.until_words ] if @series.ends_on) ].compact
    end

    # The days after this class, as far as the weeks are made, with no class: skipped (ExtendWeekly) or cancelled.
    # None once it has started: they can be past by then.
    def days_off
      return [] if @group_class.starts_at <= @now

      @days_off ||= begin
        on = @series.group_classes.where(status: "open").where("starts_at > ?", @group_class.starts_at).map { _1.starts_at.in_time_zone.to_date }
        first = @group_class.starts_at.in_time_zone.to_date.next_day
        (first..(@series.weeks_created_until || first)).select { @series.runs_on?(_1) } - on
      end
    end

    # "You're in Beginners' clinic on Wed 16 Dec, 8:00 am.", "You and Chloe are in ..."; for a weekly class,
    # those who come every week. nil when nobody does.
    def joined_line
      learners = (@series ? my_members : my_places).map(&:learner)
      return if learners.empty?

      who = learners.map(&:user_id) == [ @user.id ] ? "You're" : "#{names_to_reader(learners)} #{learners.one? ? 'is' : 'are'}"
      "#{who} in #{@group_class.every_week_title} #{joined_when}."
    end

    # "You and Chloe" for the account and its child, "Chloe" for the child alone.
    def names_to_reader(learners) = learners.map { _1.user_id == @user.id ? "You" : _1.name }.to_sentence

    # Those with this week's place only, from the waiting list.
    def guest_line
      return unless @series

      guests = my_places.map(&:learner) - my_members.map(&:learner)
      return if guests.empty?

      "#{names_to_reader(guests)} #{has_or_have(guests)} a place in #{@group_class.shown_title} on " \
        "#{Copy.day_time(@group_class.starts_at)}, for that week only."
    end

    # "on Wed 16 Dec, 8:00 am", or "every Wednesday, 8:00 am. The next class is on Wed 16 Dec" (the
    # next class is left out when none of the account's learners is in it: away_line says so; and on the
    # page of another week, which isn't the next class: its row says which week it is).
    def joined_when
      return "on #{Copy.day_time(@group_class.starts_at)}" unless @series

      every = "every #{@series.weekday_name}, #{Copy.time(@group_class.starts_at)}"
      !@one_week && (my_places.map(&:learner_id) & my_members.map(&:learner_id)).any? ? "#{every}. The next class is on #{Copy.day(@group_class.starts_at)}" : every
    end

    def find_state
      return :taken if @group_class.status == "taken"
      return :cancelled if @group_class.status == "cancelled"
      return :joined if my_places.any? || my_members.any?
      return :started unless @group_class.starts_at > @now
      return :waiting if my_waits.any?

      can_join? ? :open : :full
    end

    # The account's own place first, then its children by name: the places it pays for, and those
    # of a child it is a parent of, whoever joined them (Family).
    def my_places
      return [] unless @user

      @my_places ||= @reads.places(@group_class).sort_by { [ _1.learner.user_id == @user.id ? 0 : 1, _1.learner.name ] }
    end

    def given_up = GroupClassPlace.where(group_class: @group_class, payer: @user, status: "cancelled").to_a

    # The account's members of a weekly class, its own first: they have a place every week, whether
    # or not they are in this week's class.
    def my_members
      return [] unless @user && @series

      @my_members ||= @reads.members(@series).sort_by { [ _1.learner.user_id == @user.id ? 0 : 1, _1.learner.name ] }
    end

    def rates
      @rates ||= Price.rows(@group_class)
    end

    # While it fills, the prices it can come to; once it has started the one it came to, whatever it was; and nothing
    # once it is over, when paid_line says what was paid, or for someone who has no place in it or whose month
    # covers it.
    def price
      return price_range unless started?

      "#{Copy.money(Price.final_cents(@group_class))} each" unless attended? || my_places.all?(&:monthly)
    end

    # "Daniel has been told." of joining, not of anything that happens once the class is on.
    def told_line_once_joined(told)
      return "You started this class." if mine?

      "#{coach_first_name} has been told." if told && !started?
    end

    # "S$75 to S$90 each", or "S$90 each" when every size pays the same.
    def price_range
      low, high = rates.map { _1[:price_cents] }.minmax
      low == high ? "#{Copy.money(low)} each" : "#{Copy.money(low)} to #{Copy.money(high)} each"
    end
  end
end
