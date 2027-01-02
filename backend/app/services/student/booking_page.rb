module Student
  # A coach's booking page, hicoach.app/daniel-reyes (spec, "Booking a lesson", "Student side, 8 Dec
  # 2026", "The length of a booked lesson" and "Simpler booking screens", 11 Dec 2026): the coach,
  # what a lesson costs, the cancellation rule, then "Length", the days of the next 4 weeks and each
  # day's starts under "Morning", "Afternoon" and "Evening", a taken start shown crossed out. Anyone
  # with the link sees the starts; signing in is needed to ask for one. Every sentence is written
  # here; the view shows it as given.
  class BookingPage
    # A length to pick: "1 h 30 min", the page's address for it, and whether it is the one shown.
    Length = Data.define(:label, :path, :current)
    # id: the day's element id. name and number: "Wed" and "16" for the row of days. parts: the
    # Parts with a start. free: whether any start can be picked.
    Day = Data.define(:id, :label, :name, :number, :parts, :free)
    Part = Data.define(:name, :starts)
    # value: what the form sends (ISO 8601). span: "Wed 16 Dec, 7:30 to 8:30 pm", listed once it is
    # picked. taken_line: what tapping a taken start says. from and to: seconds since 1970, for the
    # page to keep picked lessons from overlapping. busy: it clashes with the signed-in student's own
    # Google Calendar; it can still be picked (Joshua, 10 Dec 2026). asked: they have asked for this start and the
    # coach hasn't answered, so it can't be picked again.
    Start = Data.define(:label, :value, :free, :span, :taken_line, :from, :to, :busy, :asked)
    BUSY_WORDS = BusyTimes::WORDS
    ASKED_WORDS = "You asked for this".freeze

    attr_reader :coach, :length

    # length: the minutes asked for in the address; the page opens on 1 h, and on 1 h for anything
    # that isn't one of the lengths. wanted: the times someone couldn't have (a request the coach declined or
    # didn't answer, or a start taken meanwhile), which the suggested ones are near.
    def initialize(coach_profile, user, now:, length: nil, wanted: [], find_path: nil)
      @coach = coach_profile
      @user = user
      @now = now
      @length = Requests::Book::LENGTHS.find { _1.to_s == length.to_s } || Requests::Book::DEFAULT_LENGTH
      @wanted = wanted
      @find_path = find_path
    end

    # The end of this page's address that suggests times near the one wanted: "length=60&wanted=2026-12-16T19%3A00..."
    # A length that can't be picked here (a custom time's 75 minutes) is left out.
    def self.wanted_query(starts_at, minutes)
      { length: minutes.presence_in(Requests::Book::LENGTHS), wanted: starts_at.in_time_zone.iso8601 }.compact.to_query
    end

    OTHER_TIMES_LABEL = "Pick another time".freeze

    # The end of that address from the page of a request that came to nothing, or nil while the coach takes no bookings.
    def self.other_times_query(coach_profile, starts_at, minutes)
      wanted_query(starts_at, minutes) if Identity::Access.bookable?(coach_profile) && Requests::Book.open?(coach_profile)
    end

    # The way from a lesson, a weekly request or a group class to the coach's page, "Daniel's page"; nil while the
    # coach's account is shut, as the page isn't found then.
    def self.open_path(coach_profile) = ("/#{coach_profile.slug}" if Identity::Access.bookable?(coach_profile))
    def self.link_label(coach_profile) = "#{Copy.first_name(coach_profile.user.name)}'s page"

    def coach_name = @coach.user.name
    def coach_first_name = Copy.first_name(coach_name)
    def coach_photo_url = @coach.photo_link
    def path = "/#{@coach.slug}"
    def book_path = "#{path}/book"
    def chat_path = "/chat/#{@coach.slug}"

    # "65 lessons taught · Usually replies within 1 hour", under the coach's name: either part, both, or nil. A coach with
    # fewer lessons than this isn't shown with a small number (Joshua, 2 Jan 2027).
    LESSONS_SHOWN_FROM = 10

    def coach_line = [ lessons_taught_line, Chat::ResponseTime.new(@coach).line ].compact.join(" · ").presence

    def lessons_taught_line
      count = ::Coach::TaughtTime.counts(@coach.id, now: @now).fetch(@coach.id, 0)
      "#{count.to_fs(:delimited)} lessons taught" if count >= LESSONS_SHOWN_FROM
    end

    def message_label = "Message #{coach_first_name}"

    # The heart (Favourites; slice 11, piece 7): whether the signed-in login keeps this coach in "Your
    # favourites", and whether the page shows the heart: for anyone but the coach, while the coach can be
    # added, or to take away one already kept.
    def favourite?
      return @favourite if defined?(@favourite)

      @favourite = @user.present? && Favourite.exists?(user_id: @user.id, coach_profile_id: @coach.id)
    end

    # Whether nothing was ever booked with this coach, for them or a child of theirs.
    def first_time? = !HasCoach.booked_with?(@user, @coach)

    def heart? = @coach.user_id != @user&.id && (favourite? || Favourites.addable?(@coach, @user))

    # The heading in the band, as the app's booking screen has it; the coach's own page keeps the name.
    def heading = state == :own ? coach_name : "Book #{coach_name}"
    # The way back for someone signed in: Find a coach with its filters when they came from there (find_path),
    # else the Home tab, where the coach's card has "Book".
    def back_path = @find_path || "/home"
    def back_label = @find_path ? "Find a coach" : "Home"
    # For someone signed out: asking needs a sign-in, which comes back to this page.
    def sign_in_label = "Sign in to book"

    # :own (the coach looking at their own page), :closed (not taking bookings here yet), :signed_out
    # (the times, and sign in to ask), :stopped (HiCoach stopped this login booking),
    # :owes (a lesson still unpaid) or :open. Someone with no card picks a time first (card_needed?).
    def state
      return :own if @user && @coach.user_id == @user.id
      return :closed unless Requests::Book.open?(@coach)
      return :signed_out unless @user
      return :stopped if BookingStop.stopped?(@user)
      return :owes if Payments.on? && UnpaidCharge.owing_by?(@user)

      :open
    end

    def no_card? = Payments.on? && !@user.nil? && @user.usable_card(Credits.today(@now)).nil?

    # Whether asking leads to "Your card" before the request goes out (Joshua, 22 Dec 2026: "Pick time first").
    # book: the request as it stands (Requests::Book#card_needed?). Until a time is picked, someone with credit with
    # the coach isn't told so: their credit may pay for all of it.
    def card_needed?(book = nil)
      return false unless no_card?

      book&.asked ? book.card_needed? : credit_lines.empty?
    end

    # "Buy a package" under Message (PackageLinks::Offered; Joshua, 21 Dec 2026): nil when the coach has none on
    # offer that this visitor could buy. Booking a lesson and paying for it stay as they are.
    def packages = @packages ||= PackageLinks::Offered.new(@coach, @user, now: @now)
    def packages_label = (PackageLinks::Offered::BUTTON if packages.button?)
    def packages_path = packages.path

    # The coach's classes anyone can join, the first few open on the page and the rest behind a line.
    CLASSES_SHOWN = 3

    CLASSES_HEADING = "Group classes".freeze

    def classes = @classes ||= GroupClasses::Listed.call(@coach, @user, now: @now)

    # Closes them again.
    FEWER_CLASSES_LABEL = "Show fewer classes".freeze

    # "Show 2 more classes", or nil when they all show.
    def more_classes_label(shown = CLASSES_SHOWN)
      more = classes.size - shown
      "Show #{ActionController::Base.helpers.pluralize(more, 'more class', plural: 'more classes')}" if more.positive?
    end

    def own_line
      closed = ::Coach::SetupProgress.new(@coach).to_book
      "This is your booking page. #{closed ? closed[:line] : 'Students pick a time here; you answer in the HiCoach app.'}"
    end
    def closed_line = "#{coach_first_name} isn't taking bookings here yet. Message #{coach_first_name} to set up a lesson."
    def stopped_line = Copy.refusal("account_stopped")
    def owes_line = Copy.refusal("book_payment_owed")
    CARD_LINE = "You add a card next. Nothing is taken when you add your card.".freeze
    def card_line(book = nil) = (CARD_LINE if card_needed?(book))

    # Before a time asked for weekly: "Every week from Wed 16 Dec, 7:30 to 8:30 pm".
    WEEKLY_FROM = "Every week from ".freeze

    # "Your card" for a request that waits for one: what goes out once it is saved. asked: Requests::Book#asked.
    def asking_line = "Add a card and your booking goes to #{coach_first_name}."
    # For CardPage#none_line under it, which would otherwise contradict "1 h of your credit is used." Credit doesn't pay
    # for a class.
    def credit_with(book) = (coach_first_name if credit_lines.any? && !book.class?)

    def asking_times(asked, weekly:)
      asked.runs.map { |starts_at, ends_at| "#{WEEKLY_FROM if weekly}#{Copy.day(starts_at)}, #{Copy.times(starts_at, ends_at)}" }
    end

    def asking_sending = "Sending your booking"

    # What "Your card" says the card pays, which the booking is then sent with. nil where no line there is sure to name
    # it, and the booking keeps what was sent with it before the card: for a group class (weekly, or with nothing held yet),
    # and for a weekly lesson with a promo code, whose sentence leaves out the distance charge.
    def asking_shown_cents(book) = (book.shown_cents unless book.class? || (book.weekly? && book.promo_line_if_weekly))

    # The steps of a booking, which the page, "Your card" and the page after sending show with how far it has got
    # (Joshua, 23 Dec 2026). card: whether one of them is adding a card.
    CARD_STEP = "Add a card".freeze
    STEPS = [ "Pick a time", CARD_STEP, "Book" ].freeze
    def self.steps(card:) = card ? STEPS : STEPS - [ CARD_STEP ]
    def steps(book = nil) = self.class.steps(card: card_needed?(book))

    def card_page = "/account/card?return_to=#{path}"

    # "Tennis · S$80 an hour" for each sport the coach has a rate for.
    def price_lines = sports.map { |_, label| label }

    # What the signed-in login has left to book with, under the rate: "10 h of credit until 22 Dec 2027", as Home says it.
    def credit_lines = @credit_lines ||= @user && state != :own ? Agenda.new(@user, now: @now).credit_lines(@coach) : []

    # A coach's link opens this page, not Home: someone who signed in with another email than in the old app has a new,
    # empty account, and would pay by card beside the credit they have. In the words of Home::OLD_APP_LINE, to the same people.
    def old_app_line
      return unless state == :open && Home.just_moved?(@now) && !HasCoach.call(@user)

      "Used HiCoach before? If your credit with #{coach_first_name} isn't here, sign out and sign in with the email you used then, " \
        "or write to #{Emails::HELP}."
    end

    def verified? = @coach.verified?

    # nil unless HiCoach staff gave the coach one.
    def badge = Coach::Badge.for(@coach)

    # The coach's rating (Reviews::Rating) under the heading, and the newest reviews that show at the foot of
    # the page, with "Show all reviews" opening hicoach.app/daniel-reyes/reviews when there are more.
    REVIEWS_HEADING = "Reviews".freeze
    ALL_REVIEWS_LABEL = "Show all reviews".freeze

    def rating = @rating ||= Reviews::Rating.for(@coach)
    def reviews = @reviews ||= Reviews::Shown.list(@coach, now: @now, limit: Reviews::Shown::NEWEST)
    def more_reviews? = rating.count > Reviews::Shown::NEWEST
    def reviews_path = "#{path}/reviews"

    # What this visitor can report here: a review, or the coach's profile.
    def reports = @reports ||= Reports.new(@coach, @user)

    # The coach's tags in CoachProfile::TAGS order ("Balls provided", "Kid-friendly"); [] without any.
    def tag_labels = CoachProfile::TAGS.filter_map { |key, label| label if @coach.tags.include?(key) }

    # What the coach wrote about themselves (spec, "About the coach, 23 Dec 2026"), or nil: then nothing shows.
    def about = @coach.bio.presence
    def about_heading = "About #{coach_first_name}"

    # The showcase video (spec, "Photo and showcase video"): a signed link that runs out after
    # Coach::Media::READ_LINK, as the photo's does; nil without a video, or while no link can be signed.
    def video_url = @coach.video_link
    def video_label = "Watch #{coach_first_name}'s video"
    # Said in place of the player when the file doesn't load: mostly a link run out by the time play is
    # pressed (a page left open for hours), which the page read again replaces. The browser can't tell that
    # apart from a file it can't play, so the line names neither.
    def video_gone_line = "This video didn't load. Reload the page to try again."

    # [sport id, label] for the form, when there is more than one to choose from.
    def sports
      @sports ||= Requests::Book.coach_sports(@coach).map { [ _1.sport_id, "#{_1.sport.name} · #{Copy.money(_1.hourly_rate_cents)} an hour" ] }
    end

    def choose_sport? = sports.size > 1

    # The cancellation rule, then rescheduling (unless the coach takes no requests to move a lesson).
    def policy_lines
      [ "Free to cancel until #{window_line} the lesson. After that you pay for the lesson in full.",
        ("Rescheduling is always free, if #{coach_first_name} accepts the new time." if Reschedules::Ask.taken_by?(@coach)), weather_line ].compact
    end

    # The coach's weather rule where they count the whole lesson, which a lesson or class keeps as it was when it was
    # booked; nil for every other coach.
    def weather_line(noun = "lesson") = Weather.booking_line(@coach.weather_step_minutes, "a #{noun}")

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

    def class_label = "How many students?"

    def class_line
      "Once #{coach_first_name} accepts, you get a link to send your friends, and they join without asking #{coach_first_name}. " \
        "Each of you pays for yourself, by how many are in the class when it starts. A class needs a place."
    end

    def class_sports = @class_sports ||= Requests::Book.coach_sports(@coach).select { Requests::Book.class_sizes(_1).any? }
    private :class_sports

    def length_label = "Length"

    # The four lengths, each a link to the page with that length (which clears the starts picked).
    def lengths
      wanted = { wanted: @wanted.map(&:iso8601) } if @wanted.any?
      Requests::Book::LENGTHS.map { Length.new(label: Copy.duration(_1), path: "#{path}?#{{ length: _1, **wanted.to_h }.to_query}", current: _1 == @length) }
    end

    # What one lesson of the length costs: "1 h 30 min, S$120"; with several sports, "Tennis: 1 h 30 min, S$120" for each.
    def length_price_lines
      Requests::Book.coach_sports(@coach).map do |coach_sport|
        line = "#{Copy.duration(@length)}, #{Copy.money(Requests::Book.price_cents(coach_sport, @length))}"
        choose_sport? ? "#{coach_sport.sport.name}: #{line}" : line
      end
    end

    def picked_label = "Picked"

    # "Set a custom time" under the starts (spec, "A custom time, 11 Dec 2026"), for someone who can book
    # now, while the coach takes custom times. It opens on the length picked and the day shown: the first free one
    # here, and the page's script sends the day tapped since.
    def custom_times? = @coach.custom_times && state == :open
    def custom_label = "Set a custom time"
    def custom_base_path = "#{path}/custom?minutes=#{@length}"
    def custom_path = [ custom_base_path, ("day=#{first_free_day.id.delete_prefix('day-')}" if first_free_day) ].compact.join("&")

    # Every day of the next 4 weeks, earliest first, with its starts for the length.
    def days
      @days ||= begin
        today = @now.in_time_zone.to_date
        last = Requests::Book.last_date(@now)
        diary = Coach::FreeSlots::Diary.new(@coach, from: today, to: last)
        (today..last).map { |date| day(date, Requests::Book.starts(@coach, date, length: @length, now: @now, diary: diary)) }
      end
    end

    # Whether any start in the 4 weeks can be picked.
    def any_free? = days.any?(&:free)

    # The days with a start that can be picked, which the page lists, as the move page does.
    def free_days = days.select(&:free)

    SUGGESTED_LABEL = "Suggested".freeze

    # Free starts near the time someone couldn't have, shown before the days (spec, "Suggesting another time",
    # 6 Dec 2026): the nearest on the same day, then the same time on other days, as many as
    # Suggestions::OtherTimes gives for a skipped week. From the page's own starts, so each can be picked, and
    # never the time wanted. Several wanted: near the first that is no longer free. Each says its day.
    def suggested
      return [] if @wanted.empty?

      free = days.flat_map(&:parts).flat_map(&:starts).select(&:free).to_h { [ Time.zone.at(_1.from), _1 ] }
      wanted = (@wanted.find { !free.key?(_1) } || @wanted.first).in_time_zone
      same_day, other_days = free.except(*@wanted).partition { |at, _| at.to_date == wanted.to_date }
      nearest = same_day.sort_by { |at, _| [ (at - wanted).abs, at ] }.first(Suggestions::OtherTimes::SAME_DAY)
      same_time = other_days.select { |at, _| at.seconds_since_midnight == wanted.seconds_since_midnight }
                            .sort_by { |at, _| [ (at.to_date - wanted.to_date).abs, at ] }.first(Suggestions::OtherTimes::SAME_TIME)
      (nearest + same_time).map { |at, start| start.with(label: Copy.day_time(at)) }
    end

    # The switch that asks for a weekly lesson, in the app's words.
    def repeat_label = App::Booking::REPEAT_LABEL

    # The first day with a start that can be picked, which the page opens on.
    def first_free_day = days.find(&:free)

    def day(date, starts)
      parts = DayParts::ALL.filter_map do |part|
        here = starts.select { |starts_at, _, _| part.hours.cover?(starts_at.hour) }
        Part.new(name: part.name, starts: here.map { start(*_1) }) if here.any?
      end
      Day.new(id: "day-#{date.iso8601}", label: Copy.day(date), name: date.strftime("%a"), number: date.day.to_s,
              parts: parts, free: parts.flat_map(&:starts).any?(&:free))
    end
    private :day

    # A start the coach is free for but this login has asked for already is not free to pick: asking again is refused.
    def start(starts_at, ends_at, free)
      mine = free && waiting.overlaps?(starts_at, ends_at)
      Start.new(label: Copy.time(starts_at), value: starts_at.iso8601, free: free && !mine,
                span: "#{Copy.day(starts_at)}, #{Copy.times(starts_at, ends_at)}",
                taken_line: if mine then Copy.refusal("book_asked_already")
                            elsif !free then "#{coach_first_name} isn't free #{Copy.times(starts_at, ends_at)}."
                            end,
                from: starts_at.to_i, to: ends_at.to_i, busy: free && !mine && my_busy.at?(starts_at, ends_at),
                asked: mine && waiting.starts?(starts_at))
    end
    private :start

    def waiting = @waiting ||= Requests::Waiting.new(@coach, @user)
    private :waiting

    def my_calendar? = my_busy.calendar?
    def busy_line = my_busy.line

    def my_busy = @my_busy ||= BusyTimes.new(@user, now: @now)
    private :my_busy

    # With no start free for the length; another length may still have one.
    def none_line
      "#{coach_first_name} has no free #{Copy.duration(@length)} times before #{Copy.day(Requests::Book.last_date(@now) + 1)}. " \
        "Pick another length, or message #{coach_first_name} to find a time."
    end

    # The most starts one request can ask for; the page stops more being picked.
    def max_times = Requests::Book::MAX_TIMES

    # [what the form sends, name]: who the lesson is for. "Me", each of the login's children, and a
    # child named on the form. The first is picked until another is (the app does the same): whoever had the latest
    # lesson, so a parent who never had one doesn't book their own by leaving "Me".
    def people
      @people ||= begin
        children = @user ? Children.acting_for(@user) : []
        first = latest_learner_id(children)
        [ *[ [ "", "Me" ], *children.map { [ _1.id, _1.name ] } ].partition { |id, _| id == first }.flatten(1), [ Requests::Book::NEW_CHILD, "A new child" ] ]
      end
    end

    # The child whose lesson was made last, with this coach before any other; "" when it was the login's own, or none.
    private def latest_learner_id(children)
      return "" if children.empty?

      lessons = Lesson.where(learner_id: [ *children.map(&:id), *@user.learners.map(&:id) ])
      latest = (lessons.where(coach_profile: @coach).order(:created_at).last || lessons.order(:created_at).last)&.learner_id
      children.map(&:id).include?(latest) ? latest : ""
    end

    def who_label = "Who is it for?"

    # For "A new child": the birth years to choose from, and the longest name.
    def birth_years = Children.years(@now)
    def child_name_max = Children::NAME_MAX
    def child_name_label = "New child's name"
    def child_year_label = "New child's birth year"

    def court_question = "Who books the court?"

    # [what the form sends, label] for who books the court.
    def court_choices
      [ [ "", "Not sure yet" ], [ "student", "I book the court" ], [ "coach", "#{coach_first_name} books the court" ] ]
    end

    # The details as three rows that open (spec, "Simpler booking screens", 11 Dec 2026): each row's
    # name, and what it says while nothing is set. The page shows what is set once it is.
    def place_row = "Place"
    def court_row = "Court booking"
    def note_row = "Title and note"
    def place_unset = "Agree with #{coach_first_name}"
    # While a group class is picked: a class needs a place.
    def place_needed = "Needed for a class"
    def court_unset = court_choices.first.last
    def note_unset = "Add"

    # The promo code row, only while the coach has a code running, or HiCoach has one that this coach's
    # students can use (spec, "Promo codes").
    def promo_row?
      PromoCode.where(coach_profile_id: [ @coach.id, nil ]).running(@now.in_time_zone("Asia/Singapore").to_date)
               .any? { _1.only_coach_ids.empty? || _1.only_coach_ids.include?(@coach.id) }
    end
    def promo_row = "Promo code"
    def promo_unset = "Add"
    def promo_label = "Promo code"
    def promo_hint = "What it takes off shows above the button once you pick a time."
    # The most characters the field takes, here and in the app.
    def promo_max = PromoCodes::MAX_TYPED

    def place_label = "Where?"
    def place_hint = "Leave it empty to agree the place with #{coach_first_name}."
    # In its place while a group class is picked.
    def place_class_hint = "A group class needs a place, so your friends know where to go."
    def place_max = Requests::Book::PLACE_MAX
    def detail_max = Requests::Book::DETAIL_MAX
    def detail_label = Places::Choice::DETAIL_LABEL
    def detail_placeholder = "For example, Court 3, or the lobby of Block B"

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
    # The lesson's own title, in place of "Tennis lesson" (spec, "Class title and notes").
    def title_label = "Lesson title (optional)"
    def title_hint = "Shown in place of \"Tennis lesson\" to you and #{coach_first_name}, and in calendars."
    def title_max = LessonLinks::Form::TITLE_MAX
    def note_label = "Note for #{coach_first_name}"
    def note_max = Requests::Book::NOTE_MAX
    def button = "Book now"

    # The field of the form a refusal is about, by its element's id, so the page opens at it with the reason beside
    # it; the reason of any other refusal is at the top.
    REFUSED_FIELDS = { "child_name" => "book-child-name", "child_birth_year" => "book-child-year",
                       **%w[book_times slot_not_offered].index_with("book-times"),
                       **%w[promo_code promo_class promo_no_card].index_with("book-promo"),
                       **%w[book_class_place detail_needs_place place_pick place_not_found places_unavailable link_distance_unmeasured
                            book_charge_changed].index_with("book-place") }.freeze

    # The one line above the button about the money and cancelling (spec, "Simpler booking screens",
    # 11 Dec 2026). held_cents: what asking holds on the card at once (Requests::Book#held_cents),
    # or nil while that isn't known (nothing picked yet, or no JavaScript to ask): then the line
    # says when a price is held. "S$80 is held on your card, not taken. Free to cancel until 24
    # hours before." only when something is held at booking; "S$80 is paid by card." when all of it is held later, and
    # "S$160 is paid by card: S$80 of it is held now, not taken." for some of each (total: what the card pays, now and
    # later; Wording 1); else only the cancelling. credit: credit pays for
    # all of it (Requests::Book#credit_pays?). split: it pays for a part and the card for the rest (Requests::Book#split).
    # free: what it says about cancelling (cancel_line). booked: why the card pays, for someone whose credit is all on
    # lessons they have booked (Agenda#booked_credit_line).
    def money_line(held_cents = nil, credit: false, split: nil, total: nil, free: cancel_line, booked: booked_credit_line)
      return "Paid with your credit. #{free}" if credit
      return [ "#{Copy.duration(split.credit_minutes)} of your credit is used.", rest_line(split.card_cents, held_cents), free ].compact.join(" ") if split
      return free unless Payments.on?

      free = [ free, booked ].compact.join(" ")
      return [ rest_line(total || held_cents, held_cents), free ].compact.join(" ") if held_cents

      price = credit_lines.any? ? "What your credit doesn't cover" : "The price"
      "#{price} of a lesson in the next #{Lessons::Payment::HOLD_DAYS_BEFORE} days is held on your card, not taken. #{free}"
    end

    # What the card pays beside the credit: held now, held later (more than 6 days ahead), or some of each; nil when a
    # promo code left it nothing to pay.
    private def rest_line(card_cents, held_cents)
      return if card_cents.zero?
      return "#{Copy.money(card_cents)} is held on your card, not taken." if held_cents == card_cents
      return "#{Copy.money(card_cents)} is paid by card." if held_cents.zero?

      "#{Copy.money(card_cents)} is paid by card: #{Copy.money(held_cents)} of it is held now, not taken."
    end

    def booked_credit_line = (Agenda.new(@user, now: @now).booked_credit_line(@coach) if @user)

    # The money line for a request (a Requests::Book) as it stands, after what else the student has on then. Credit
    # doesn't pay for a class, so there it isn't named.
    def request_money_line(book)
      late = book.late_to_cancel
      free = cancel_line(late, all: late.positive? && !book.weekly? && late == book.asked.runs.size, noun: book.class? ? "class" : "lesson")
      # The line about a late cancellation says it already: "once Daniel accepts, you pay".
      accept = "#{coach_first_name} has to accept first." if late.zero? && book.asked
      [ other_plans_line(book), accept, (weekly_credit_line(book) if book.weekly?), money_line(book.held_cents, credit: book.credit_pays?, split: book.split, total: total_cents(book), free: free, booked: (booked_credit_line unless book.class?)), renewal_line(book), book.least_line ].compact.join(" ")
    end

    # What the card pays for all the lessons, held now or 6 days before. Not of a weekly request, whose price a lesson is said beside it,
    # nor of a group class, whose price depends on how many join.
    def total_cents(book) = (book.shown_cents unless book.weekly? || book.class?)

    def other_plans_line(book)
      asked = book.asked if @user
      learner = book.known_learner || (Learner.new(user: @user, name: @user.name) if book.for_self?) if asked
      OtherPlans.new(@user, learner, @coach, asked.runs).line if asked
    end

    def renewal_line(book)
      book.weekly? ? weekly_renewal_line(book) : RenewalLine.words(book.renewals, coach_first_name, card_minutes: book.card_minutes)
    end

    def weekly_renewal_line(book)
      cents = book.weekly_renewal_cents or return
      lessons, renewals = book.first_weeks_renewals
      # How often isn't known: the most it can be.
      if !renewals.known? && renewals.most_cents > cents
        return "A package renews each time its credit is used up. For the first #{lessons} weekly lessons, that takes at most " \
               "#{Copy.money(renewals.most_cents)} from your card."
      end

      each = renewals.each_cents
      return "Your package renews each time its credit is used up: #{Copy.money(cents)} is then taken from your card." if each.size < 2

      "Your package renews each time its credit is used up. Booking the first #{lessons} weekly lessons renews it #{RenewalLine.times(each)}: " \
        "#{RenewalLine.sum(each)} is then taken from your card."
    end

    # How a weekly lesson is paid when credit pays for the first; nil otherwise. "If", as a package that renews
    # may never run out.
    def weekly_credit_line(book)
      return unless book.credit_pays_first?

      "Paid with your credit, and by card if the credit runs out: #{Copy.money(book.weekly_lesson_cents)} a lesson."
    end

    # "S$80 a lesson." in front of hicoach.app's money line while the request is weekly, as nothing is held yet to
    # name the price, with the distance charge shown counted in, as the held amount has it; nil for a group class, or
    # when the promo code's sentence or weekly_credit_line has the price. The app's heading says it.
    def weekly_price_line(book)
      return if !book.weekly? || book.class? || book.promo_line_if_weekly || book.credit_pays_first?

      book.weekly_lesson_cents&.then { "#{Copy.money(_1)} a lesson." }
    end

    # What the line says about cancelling. late: how many of the lessons asked for, the earliest ones, are already
    # past the free cancelling (Requests::Book#late_to_cancel); all: whether that is every one of them. noun: "class" for a group class.
    def cancel_line(late = 0, all: false, noun: "lesson")
      CancelLine.words(@coach, late, booked: "once #{coach_first_name} accepts", all: all, noun: noun)
    end

    # Where the form asks for the money line again as it changes.
    def money_path = "#{path}/money"

    # What the next page says once the request is sent. made: lessons or series requests.
    def self.sent_notice(coach_profile, made, weekly:)
      coach = Copy.first_name(coach_profile.user.name)
      what = if made.size > 1 then "your #{made.size} #{weekly ? 'weekly requests' : 'requests'}"
      else weekly ? "your weekly request" : "your request"
      end
      "#{coach} has #{what}. You'll be told when #{coach} answers."
    end

    # The green tick on the page a booking opens (web/shared/_request_sent), which also says the coach must still
    # accept, as the button reads "Book now". card: a card was added on the way. phone, at: AnswerLine.
    def self.sent(coach_profile, made, weekly:, card:, phone: true, at: "here")
      coach = Copy.first_name(coach_profile.user.name)
      what = weekly ? "weekly booking" : "booking"
      lesson = "#{made.many? ? 'each' : 'the'} #{made.first.for_class? ? 'class' : 'lesson'}"
      { "title" => made.many? ? "#{made.size} #{what}s sent" : "#{what.capitalize} sent",
        "line" => "#{coach} has to accept before #{lesson} is confirmed. #{AnswerLine.words(coach, phone: phone, at: at)}",
        "steps" => steps(card: card) }
    end

    # "24 hours before" or "8 pm the night before".
    def window_line = CancelLine.before(@coach)
  end
end
