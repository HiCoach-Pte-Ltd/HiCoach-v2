module LessonLinks
  # What the student's link page (hicoach.app/l/CODE) shows, and to whom (spec, "Payment links",
  # "New students" and "Lesson links and Invite: answers of 7 Dec 2026"). States:
  #   waiting        open: the lesson and its price; sign in, then accept (Confirm) or decline (Decline)
  #   yours          open, seen by the coach who sent it (who can't confirm it: issue #250)
  #   other_account  open, but for another account (the coach picked another student, or someone
  #                  else claimed it); sign out to switch. Without the child's name and the place, but for a
  #                  parent of the child (whose?)
  #   confirmed      booked: the booking details, for the account it's for
  #   booked         booked, seen by anyone else (no details)
  #   taken          another booking took the time: the coach's booking page, to pick a new time
  #   declined       the student declined it: Message for another time
  #   expired        nobody confirmed it by the end of the lesson
  #   cancelled      the coach withdrew or cancelled it, or it was booked and has been cancelled since, by whoever;
  #                  or a weekly lesson booked through it has ended
  # Every sentence is written here; the view shows it as given.
  class Page
    OPEN_SERIES = "waiting_for_student".freeze
    BOOKED = %w[confirmed completed].freeze

    # The link can still be confirmed: waiting for the student, and its (first) lesson hasn't ended.
    def self.open?(link, lesson, now)
      return false unless lesson&.status == "waiting_for_student" && lesson.ends_at > now

      link.recurring_series.nil? || link.recurring_series.status == OPEN_SERIES
    end

    # Whether this account may confirm the link, or see it once booked: whoever claimed it, else the
    # payer the coach picked, else (a new student, unclaimed) anyone signed in.
    # Never the coach who sent it, even when they are on their own Students list: a coach can't be
    # their own student, so the link isn't "waiting for" them anywhere.
    def self.for_user?(link, lesson, user)
      return false unless user
      return false if user.id == link.coach_profile.user_id
      return link.claimed_by_id == user.id if link.claimed_by_id
      return lesson.payer_id == user.id if lesson.payer_id

      true
    end

    # The one who pays, when the link is for a child of this login's and waits for the child's other parent; else nil.
    def self.other_parent(link, lesson, user)
      return if user.nil? || user.id == link.coach_profile.user_id || for_user?(link, lesson, user)

      lesson.payer if lesson.payer_id && Family.child_ids(user).include?(lesson.learner_id)
    end

    attr_reader :link, :lesson, :coach

    def initialize(link, user, now:)
      @link = link
      @user = user
      @now = now
      @lesson = link.first_lesson
      @coach = link.coach_profile
    end

    def state
      @state ||= find_state
    end

    def coach_name = @coach.user.name
    def coach_first_name = Copy.first_name(coach_name)
    def coach_photo_url = @coach.photo_link
    def booking_page_url = @coach.booking_page_url
    # The coach's page isn't there while their account is switched off.
    def booking_page? = Identity::Access.bookable?(@coach)
    # For a taken time: the booking page, with times near the lost one suggested.
    def other_times_url
      query = Student::BookingPage.other_times_query(@coach, @lesson.starts_at, @lesson.duration_minutes)
      query ? "#{booking_page_url}?#{query}" : booking_page_url
    end

    def booking_page_shown = WebAddress.shown(booking_page_url)

    def heading
      "#{Coach::LessonDetailLines.title(@lesson)} with #{coach_name}"
    end

    def title
      {
        waiting: heading,
        yours: "Your lesson link",
        other_account: other_parent ? "Waiting for #{other_parent}" : "This link is for another account",
        confirmed: confirmed_title,
        booked: "This lesson is booked",
        taken: "This time has been taken",
        declined: declined_title,
        expired: "This link has closed",
        cancelled: cancelled_title
      }.fetch(state)
    end

    # The band's heading: the time while the link waits for an answer (design/student, Lesson-offer, as the app's
    # screen has it), else the title.
    def band_title = state == :waiting ? when_line : title

    # Under the heading, beside the coach's photo: the coach, and which lesson while its details show.
    def about = coach_name
    # The coach's own title can hold the child's name ("Chloe's serve"), so a stranger reads the sport.
    def who_line
      return unless details?

      whose? ? Coach::LessonDetailLines.title(@lesson) : "#{@lesson.sport.name} lesson"
    end

    # The lesson's details show while it is open, or booked for this login.
    def details? = %i[waiting yours other_account confirmed].include?(state)

    # The sentence under the title, or nil. Someone whose card was charged early for the lesson reads what became of it.
    def intro = with_money_back(state_line)

    def state_line
      {
        yours: "This is what your student sees. They sign in and accept or decline it here.",
        other_account: other_account_line,
        booked: by_coach? ? "Your student accepted it. The lesson is in your coach app." : "Sign in with the account that booked it to see the details.",
        taken: "This time was taken before it was accepted. " +
               (by_coach? ? SEND_ANOTHER : unless_off("Pick a new time on #{coach_first_name}'s booking page.")),
        expired: "It wasn't accepted before the lesson's end. #{by_coach? ? SEND_ANOTHER : unless_off("Ask #{coach_first_name} for a new link.")}",
        declined: declined_intro,
        cancelled: cancelled_intro
      }[state]
    end
    private :state_line

    # "Lisa", when it waits for the child's other parent; else nil.
    def other_parent
      return @other_parent if defined?(@other_parent)

      @other_parent = self.class.other_parent(@link, @lesson, @user)&.then { Copy.first_name(_1.name) }
    end

    # Whether whose lesson it is and where may be read (P30). Not by someone signed in to an account it isn't for,
    # unless they are the child's parent too, who sees all of the child's lessons. Signed out they may: the one it was
    # sent to often opens it before signing in.
    def whose? = state != :other_account || Family.member?(@user, @lesson)

    # Label and value pairs for the lesson.
    def rows
      [
        [ "When", when_line ],
        [ "Length", Copy.duration(@lesson.duration_minutes) ],
        ([ "Place", place_line ] if whose?),
        ([ "Court", court_line ] if court_line),
        ([ "For", @lesson.learner.name ] if child_named? && whose?),
        [ "Price", price_line ]
      ].compact
    end

    # A weekly lesson that stops: "Wednesdays at 8:00 am, from Wed 16 Dec to Wed 24 Feb, 11 lessons".
    def when_line
      starts_at = @lesson.starts_at.in_time_zone
      if @link.recurring_series
        run = ending ? Copy.run(ending.first_at, ending.last_at, ending.lessons) : "from #{Copy.day(starts_at)}"
        "#{Copy.weekday_plural(starts_at.to_date.cwday)} at #{Copy.time(starts_at)}, #{run}"
      else
        Copy.day_time(starts_at)
      end
    end

    # Why a weekly lesson stops, under its rows (spec, "Weekly classes", 8 Dec 2026): "It stops there
    # because Daniel's weekly class Beginners' clinic has this time from Wed 3 Mar." nil when it
    # doesn't stop, or no class is there any more.
    def ends_line
      return unless ending&.class_series

      Copy.stops_for_class(ending.class_series, ending.class_from, whose: "#{coach_first_name}'s")
    end

    # A weekly lesson's weeks with no lesson: before accepting, those of its first 4 whose time is taken (what the
    # coach's form warns of, Check); once booked, every one another time can be picked for, with its page.
    WeekOff = Data.define(:line, :path)

    def weeks_off
      return [] unless @link.recurring_series

      @weeks_off ||= case state
      when :waiting, :yours, :other_account then taken_weeks.map { WeekOff.new(line: "No lesson on #{Copy.day(_1)}: #{coach_first_name} isn't free then.", path: nil) }
      when :confirmed then skipped_weeks.map { week_off(_1) }
      else []
      end
    end

    # Lessons of a weekly lesson that has ended which are booked all the same.
    def still_booked
      return [] unless state == :cancelled && mine? && @link.recurring_series

      @still_booked ||= @link.recurring_series.lessons.where(status: "confirmed").where("ends_at > ?", @now).order(:starts_at).to_a
    end

    # The lesson this login can open from here in the app: the one it accepted, also once cancelled, or the next of a weekly lesson.
    def lesson_to_see_id
      return (@lesson.id if lesson_path) unless state == :confirmed
      return @lesson.id unless @link.recurring_series

      @link.recurring_series.lessons.where(status: "confirmed").where("ends_at > ?", @now).order(:starts_at).pick(:id) || @lesson.id
    end

    # The page of a lesson this login accepted here and that is over, or was cancelled since: it has the reason and
    # what became of the money. A weekly lesson's page says what is still booked instead.
    def lesson_path
      "/home/lessons/#{@lesson.id}" if over? || (state == :cancelled && @user && @link.claimed_by_id == @user.id && !@link.recurring_series)
    end

    # Booked through this link for this login, one lesson, and it has ended since.
    def over? = state == :confirmed && !@link.recurring_series && @lesson.ends_at <= @now

    # Seen by the coach who sent it: never told to ask themself for a new link, or to sign in as their student.
    def by_coach? = !@user.nil? && @user.id == @coach.user_id
    SEND_ANOTHER = "You can send a new lesson for another time.".freeze

    # The court or meeting point (it can be a home's unit number) is for the people the link is for, once signed in:
    # anyone the link was passed on to can open the page.
    def place_line
      (@user && %i[yours waiting confirmed].include?(state) ? Places.line(@lesson) : @lesson.location_name) || (needs_place? ? "You choose the place" : "Agree with #{coach_first_name}")
    end

    def court_line
      case @lesson.court_booker
      when "student" then other_parent ? "#{other_parent} books it" : "You book it"
      when "coach" then "#{coach_first_name} books it"
      end
    end

    # What the student pays for a lesson, the distance charge included. A booked lesson that uses credit says so, as
    # its own page does: "1 h of credit", or "30 min of credit, S$40".
    def price_line
      price = Copy.money(@lesson.price_cents + distance_cents)
      return weekly_price_line(price) if @link.recurring_series
      return price unless state == :confirmed && payment.credit_minutes.positive?

      [ Copy.credits(payment.credit_minutes), (Copy.money(payment.card_cents) if payment.card_cents.positive?) ].compact.join(", ")
    end

    # Under the rows, when the price includes a distance charge (spec, "Distance surcharges": the
    # coach's choice for a lesson with no trip is shown clearly at booking): "The price is S$80 for
    # the lesson and a S$30 distance charge, because the place is 5 km or more from where Daniel's
    # trips start. It isn't charged if the lesson is cancelled."
    def surcharge_line
      return unless distance_cents.positive? && whose?

      why = payment.agreed ? "as it was when your card paid: the place changed since" : "because the place is #{Copy.surcharge_band(@lesson.surcharge_km, "#{coach_first_name}'s")}"
      "The price is #{Copy.money(@lesson.price_cents)} for the lesson and a #{Copy.money(distance_cents)} distance charge, #{why}. " +
        Copy.surcharge_no_trip_line(@lesson, late: "you cancel late")
    end

    def note_for_student = @lesson.coach_note_for_student.presence
    def note_label = "From #{coach_first_name}"

    # Whether it had been booked and all of it is cancelled now, as its card in a chat says. A link taken back
    # before anyone confirmed it was never booked.
    def cancelled_once_booked?
      return false unless state == :cancelled && still_booked.empty?

      LessonEvent.exists?(lesson_id: @link.recurring_series ? @link.recurring_series.lessons.select(:id) : @lesson.id, kind: "accepted")
    end

    # Shown under the confirm button: the credit the signed-in person has with the coach pays first
    # (spec, "Charging and credits", 2 and 3), then the card. While payments are on, the part paid by
    # card is held on the card 6 days before the lesson, or on confirming a nearer one, and the
    # charge is taken from the hold at the lesson's end. Then until when cancelling is free, as the booking page says it.
    def payment_line
      [ credit_sentence, card_sentence, cancel_sentence ].compact.join(" ")
    end

    # In place of payment_line until there is a card to charge. Before signing in, someone the coach picked may
    # have credit, which isn't shown to whoever holds the link.
    def signed_out_line
      return payment_line unless card_needed?

      [ "#{SINGAPORE_CARD}#{", after any credit you have with #{coach_first_name}" if @lesson.payer_id}.", payment_line ].join(" ")
    end

    def card_missing_line = "#{CARD_LINE} #{payment_line}"

    # What payment_line says the card pays, in cents: sent back on accepting (Confirm).
    def shown_cents = rest.card_cents

    # Where the lesson is and who books the court, as the rows say it, then for a weekly lesson the weeks it leaves out
    # (weeks_off) and its last one: sent back the same way (Shown). A place the student picks has its own
    # (picked_place_name).
    def shown
      place = [ @lesson.location_name, @lesson.location_detail ] unless @link.place_chosen_by == "student"
      weeks = [ *taken_weeks, ending&.last_at ].map(&:to_i) if @link.recurring_series
      [ Digest::SHA256.hexdigest([ place, @lesson.court_booker ].to_json), *weeks ].join("-")
    end

    # While payments are on, a lesson with a part to pay by card needs a saved card to confirm. The credit of the login
    # confirming pays first. Not a lesson that money already taken from them pays for: nothing more is asked of a card,
    # also when it is cancelled late. A weekly lesson needs the card whatever money or credit there is: they run out and
    # the lessons go on.
    def card_needed?
      return false if !Payments.on? || (pays_early? && @link.recurring_series.nil?)
      return @lesson.fee.charge_cents(@lesson.price_cents + @lesson.surcharge_cents).positive? if @lesson.recurring_series_id

      rest.card_cents.positive?
    end

    # The card named beside the price.
    def paying_card = (card if card_needed?)

    # The signed-in person's card, when it can still be charged.
    def card = @user&.usable_card(@now.in_time_zone("Asia/Singapore").to_date)

    # Said before somebody signs in, here and on the booking page (D115).
    SINGAPORE_CARD = "Lessons are paid with a card issued in Singapore".freeze

    CARD_LINE = "Lessons are paid by card. Nothing is taken when you add your card.".freeze
    def card_missing? = card_needed? && !@user.nil? && card.nil?

    # A login HiCoach's staff stopped from booking (BookingStop).
    def stopped? = BookingStop.stopped?(@user)

    # Someone who still owes for something can't book until it is paid.
    OWES_LINE = "#{Copy::OWES} Pay it before you book another lesson.".freeze
    def owes? = Payments.on? && UnpaidCharge.owing_by?(@user)
    def card_page = "/account/card?return_to=/l/#{@link.display_code}"

    # The open link, for the account it's for: what the confirm form asks.
    def needs_name? = @lesson.payer_id.nil? && @link.claimed_by_id.nil?
    def child? = @link.for_child
    # A new child is added with a birth year (spec, "Parents and children", 9 Dec 2026).
    BIRTH_YEAR_LABEL = "Your child's birth year".freeze
    def needs_birth_year? = needs_name? && child?
    def birth_years = Children.years(@now)
    def needs_place? = @link.place_chosen_by == "student" && state == :waiting

    # The place a student chooses (spec, "Lesson places from Google Maps, 8 Dec 2026"): while place
    # search works they search and pick it (ChoosePlace), so it has a map position and the coach's
    # distance charge; while it doesn't, they type it as before.
    def place_search?
      return @place_search if defined?(@place_search)

      @place_search = needs_place? && Places.working?
    end

    # The place picked so far, with its address; nil before one is picked.
    def picked_place = (@lesson.place if needs_place?)
    def picked_place_name = (@lesson.location_name if picked_place)
    PLACE_LABEL = "Where would you like the lesson?".freeze
    def types_place? = needs_place? && !place_search? && picked_place.nil?

    # Under the search box when the coach charges for far places: "Daniel adds a distance charge for
    # a place 5 km or more away. You'll see the price before you accept." nil when there is none.
    def place_hint
      nearest = @lesson.surcharge_tiers.map { _1["km"] }.min
      return if nearest.nil? || @coach.trips_start_place.nil?

      "#{coach_first_name} adds a distance charge for a place #{nearest} km or more away. You'll see the price before you accept."
    end

    def name_label = child? ? "Your child's name" : "Your name"

    def name_hint
      child? ? "So #{coach_first_name} knows who the lesson is for." : "As #{coach_first_name} will see it."
    end

    def default_name
      child? ? nil : @user&.name
    end

    # The website and the app use the same words (spec, "A lesson the coach sends, 11 Dec 2026").
    def confirm_button = "Accept"
    def sign_in_heading = "Sign in to accept"
    def add_card_button = "Add a card to accept"

    # A lesson the coach sent doesn't hold its time (Decided, 5 Dec 2026).
    def hold_line = "Others can still book this time until you accept."

    # What else the student has on then: "Chloe is away 14 to 15 Jan."
    def other_plans_line = Student::OtherPlans.new(@user, @lesson.learner, @coach, [ [ @lesson.starts_at, @lesson.ends_at ] ]).line

    # Above Accept and Decline in the app (spec: the page is "Accept this lesson?").
    def accept_question = "Accept this #{noun}?"

    # After "Your card is saved.": the button is further down, and a card alone books nothing.
    def accept_below_line = "Accept the #{noun} below to book it."

    DECLINE_BUTTON = "Decline".freeze
    KEEP_BUTTON = "Keep it".freeze

    def decline_path = "/l/#{@link.display_code}/decline"
    def decline_question = "Decline this #{noun}?"
    # Which lesson, on the page that asks: "Chloe's serve with Daniel Reyes, Wed 16 Dec, 8:00 am."
    def decline_summary = "#{heading}, #{when_line}."
    def decline_sign_in_heading = "Sign in to decline"

    # Under the question: it can't be undone, and what follows.
    def decline_line
      return "You can't undo this. Nothing is charged, and #{coach_first_name} is told." unless paid_early&.held?

      "You can't undo this, and #{coach_first_name} is told. #{comes_back}"
    end

    # Which of the two decline_line says, to send back with Decline and never to show: the cents already taken.
    def decline_shown = (paid_early.charged_cents if paid_early&.held?).to_i.to_s

    # Said once the person declined it, on the page and in the app.
    def declined_notice = with_money_back("You declined this #{noun}. Nothing is charged.")
    def message_label = "Message #{coach_first_name}"
    def chat_path = Chat::StudentChat.path(@coach, @user)

    def declined_by_viewer? = state == :declined && !@user.nil? && @lesson.cancellation&.cancelled_by_id == @user.id

    # On hicoach.app, for someone without the app: the link is somewhere in a chat, and the email (Emails::LinkAccepted) can be missed.
    def find_again_line = "You can find #{@link.recurring_series ? "these lessons" : "this lesson"} later at hicoach.app, under Lessons."

    # The line under the confirmed page's title.
    def confirmed_line
      if over?
        "It was on #{when_line}."
      elsif @link.recurring_series
        "#{coach_first_name} has been told. Your lessons are on #{when_line}."
      else
        [ "#{coach_first_name} has been told. See you on #{Copy.day_time(@lesson.starts_at.in_time_zone)}.",
          Student::LessonPage.new(@lesson, @user, now: @now).free_to_cancel_line ].compact.join(" ")
      end
    end

    private

    def payment = @payment ||= Lessons::Payment.new(@lesson, now: @now, confirming: @user)

    # The distance charge this login pays. A lesson that is called off keeps the one it was booked with.
    def distance_cents = payment.agreed ? payment.surcharge_cents : @lesson.surcharge_cents

    # The coach can move one lesson alone, also while the link waits: "S$110 for the first lesson, then S$80 a lesson", or
    # "S$80 a lesson, S$110 on Thu 24 Dec".
    def weekly_price_line(first)
      series = @link.recurring_series
      usual = Copy.money(@lesson.price_cents + series.surcharge_cents)
      moved = series.lessons.where(status: Lesson::OPEN_STATUSES).where.not(id: @lesson.id).order(:starts_at)
                    .map { [ Copy.money(_1.price_cents + _1.surcharge_cents), Copy.day(_1.starts_at) ] }.reject { |money, _| money == usual }
      line = first == usual ? "#{usual} a lesson" : "#{first} for the first lesson, then #{usual} a lesson"
      [ line, *moved.map { |money, day| "#{money} on #{day}" } ].join(", ")
    end

    # The money Airwallex took early from this login's card for the lesson, when it was only to hold it
    # (Payments::TakenEarly); nil for none.
    def paid_early
      return @paid_early if defined?(@paid_early)

      @paid_early = (Payments::TakenEarly.paid_by(@user, @lesson) if @user)
    end

    # Whether the lesson is paid with it once accepted: it covers what the credit they had then doesn't. Else the lesson costs more than was taken, and the money is credit that pays its part.
    def pays_early?
      paid_early&.held? && !Payments::TakenEarly.too_little?(paid_early, @lesson, now: @now)
    end

    # For money taken early that is less than the lesson costs now: what accepting does with it.
    def toward
      return unless paid_early&.held? && !pays_early?

      @toward ||= Payments::TakenEarly.toward(paid_early, @lesson, now: @now)
    end

    # How the lesson is paid once accepted, that money's part taken off.
    def rest = toward&.rest || payment

    # "The S$80 already taken from the card comes back as 1 h of credit."
    def comes_back = "#{Payments::TakenEarly.back_clause(@lesson, now: @now, taken: paid_early).upcase_first}."

    # words with what became of that money, once this isn't their lesson: in place of "Nothing is charged.", or after
    # them. A lesson's own page says it already for one they had accepted (cancelled_intro).
    def with_money_back(words)
      return words if words.nil? || %i[waiting confirmed yours other_account].include?(state)
      return Payments::TakenEarly.checked(words, @lesson) if paid_early.nil?
      # The lesson is over and the timer hasn't closed the link yet.
      return Payments::TakenEarly.in_place(words, comes_back) if paid_early.held?
      return words if words.include?("already taken from")

      Payments::TakenEarly.said(words, @lesson, taken: paid_early)
    end

    def noun = @link.recurring_series ? "weekly lesson" : "lesson"

    # What to do next, or, while the coach's account is switched off and nobody can reach them, that.
    def unless_off(line) = booking_page? ? line : Copy.refusal("coach_off")

    # The one who declined it, the coach who sent it, or anyone else (who learns no more than that it closed).
    def declined_title
      return unless state == :declined
      return "You declined this #{noun}" if declined_by_viewer?
      return "#{Copy.first_name(@lesson.cancellation.cancelled_by&.name)} declined this #{noun}" if by_coach?

      "This link has closed"
    end

    def declined_intro
      return unless state == :declined
      return "Nothing is charged. #{unless_off("If another time suits you better, message #{coach_first_name}.")}" if declined_by_viewer?
      return SEND_ANOTHER if by_coach?

      unless_off("Ask #{coach_first_name} for a new link if you'd like a lesson.")
    end

    # For whom the link is, and not only someone who has its address: a new student's link nobody claimed is nobody's.
    def mine? = !(@link.claimed_by_id || @lesson.payer_id).nil? && self.class.for_user?(@link, @lesson, @user)

    COACH_CANCELLED = %w[coach coach_holiday].freeze

    # Whether the coach cancelled the lesson, or every one of a weekly lesson's.
    def coach_cancelled?
      lessons = @link.recurring_series ? @link.recurring_series.lessons.includes(:cancellation) : [ @lesson ]
      lessons.all? { COACH_CANCELLED.include?(_1.cancellation&.reason) }
    end

    def confirmed_title
      return "This lesson has ended" if over?

      @link.recurring_series ? "Your weekly lesson is booked" : "Your lesson is booked"
    end

    def cancelled_title
      return unless state == :cancelled
      return "#{by_coach? ? "You" : coach_first_name} cancelled this lesson" if coach_cancelled?
      return "This link has closed" unless mine?

      @link.recurring_series ? "This weekly lesson has ended" : "This lesson is cancelled"
    end

    # For the person it was booked for: who cancelled it and whether it is charged, as the lesson's own page says
    # it; or, of a weekly lesson, what is still booked.
    def cancelled_intro
      return unless state == :cancelled
      return SEND_ANOTHER if by_coach?

      ask = unless_off("Ask #{coach_first_name} for a new link if you'd like another lesson.")
      return ask if coach_cancelled? || !mine?
      return Student::LessonPage.new(@lesson, @user, now: @now).intro || ask unless @link.recurring_series
      return "No more of its lessons are booked." if still_booked.empty?

      "Still booked: #{still_booked.map { Copy.day_time(_1.starts_at) }.to_sentence(words_connector: '; ', two_words_connector: ' and ', last_word_connector: ' and ')}."
    end

    # The starts of the first 4 weeks someone else, a class or a holiday has. The link's own lessons take nothing.
    def taken_weeks
      return @taken_weeks if @taken_weeks

      weeks = Series::Occurrences.new(@link.recurring_series).between(@now, @lesson.starts_at + Check::WEEKS_CHECKED.weeks)
      @taken_weeks = weeks.reject { free_week?(_1) }.map(&:starts_at)
    end

    def free_week?(week)
      Requests::TimeCheck.refuse_unless_free!(@coach, week.starts_at, week.ends_at)
      true
    rescue Requests::Refused
      false
    end

    def skipped_weeks = SkippedWeeks.for_user(@user, now: @now).select { _1.series.id == @link.recurring_series_id }

    def week_off(week)
      WeekOff.new(line: "No lesson on #{Copy.day(week.starts_at)}: #{Student::SkippedWeekPage.reason(week, @user)}", path: Student::SkippedWeekPage.path(week))
    end

    # "This lesson uses 1 h of your credit with Daniel."; nil with no credit to use.
    def credit_sentence
      minutes = (pays_early? ? Payments::TakenEarly.beside_credit(paid_early, @lesson, now: @now) : payment).credit_minutes
      return if minutes.zero?
      return "Your credit with #{coach_first_name} is used first." if @link.recurring_series

      "This lesson uses #{Copy.duration(minutes)} of your credit with #{coach_first_name}."
    end

    def card_sentence
      return taken_sentence if paid_early&.held?

      # Credit already: they pressed Accept, and the card said no to the rest.
      [ (Payments::TakenEarly.credited_line(paid_early) if paid_early&.status == "credited"), asked_of_card ].compact.join(" ").presence
    end

    # In place of what is held on accepting: "S$80 was already taken from your card. It pays for this lesson once you accept."
    def taken_sentence
      taken = Payments::TakenEarly.taken_line(paid_early)
      return [ taken, part_paid, asked_of_card ].compact.join(" ") if toward

      over = Payments::TakenEarly.over_line(paid_early, @lesson, now: @now)
      return [ taken, "It pays for #{credit_sentence ? 'the rest' : 'this lesson'} once you accept.", over ].compact.join(" ") unless @link.recurring_series

      [ taken, "It pays for the first lesson once you accept.", over, "Each later lesson's price is held on your card 6 days before it. " \
        "A lesson is charged when it ends.#{test_site}" ].compact.join(" ")
    end

    # "It pays for part of this lesson once you accept.", with what the card still pays said after it (asked_of_card).
    def part_paid
      pays = toward.spare ? "becomes credit with #{coach_first_name}" : "pays for part of #{@link.recurring_series ? 'the first lesson' : 'this lesson'}"
      return "It #{pays} once you accept." unless toward.left_cents.positive?

      why = LeftOverPayment.why(paid_early, @lesson, toward.left_cents)
      "#{Copy.money(paid_early.charged_cents - toward.left_cents)} of it #{pays} once you accept, and " \
        "#{Payments::TakenEarly.left_clause(toward.left_cents, why, to_card: LeftOverPayment.goes_back?(paid_early, why))}."
    end

    def asked_of_card
      cents = rest.card_cents
      if cents.zero? && rest.credit_minutes.positive?
        return unless Payments.on?
        return "Nothing is charged to your card." unless @link.recurring_series

        return "Lessons your credit doesn't cover are held on your card 6 days before they start and charged when they end.#{test_site}"
      end
      return "Payment comes in a later update: on this test site you accept without paying." unless Payments.on? && cents.positive?

      amount = Copy.money(cents)
      due = Payments::PlaceHold.due?(@lesson, @now, confirming: @user)
      held = if @link.recurring_series
        "#{"#{amount} for the first lesson is held on your card when you accept. " if due}" \
          "Each #{'later ' if due}lesson's price is held on your card 6 days before it. A lesson is charged when it ends."
      else
        "#{amount} is held on your card #{due ? 'when you accept' : '6 days before the lesson'}. It is charged when the lesson ends." \
          "#{" If it can't be held, the lesson is cancelled." if hold_at > @now && !other_card_first?}"
      end
      least = " #{Copy.least_payment(@lesson.fee)}." if rest.raised?
      "#{held}#{least}#{test_site}"
    end

    def hold_at = @lesson.starts_at - Lessons::Payment::HOLD_DAYS_BEFORE.days

    # Whether a declined card is asked to be changed first, and the lesson isn't cancelled at once: one that came over from
    # the old app, in the 2 weeks after the move (CardGrace). Signed out, nobody knows whose card it is.
    def other_card_first?
      return Payments::CardGrace.on?(hold_at) if @user.nil?

      !card.nil? && Payments::CardGrace.moved_card?(card, hold_at)
    end

    # "Free to cancel until 24 hours before.", or "This lesson is less than 24 hours away: once you accept, you pay for
    # it even if you cancel." Then what the coach counts when weather stops it. Nobody cancels one that has started.
    def cancel_sentence
      return if !Payments.on? || @lesson.starts_at <= @now

      late = Student::CancelLine.late([ @lesson ], now: @now, confirming: @user)
      weather = Weather.booking_line(@lesson.weather_step_minutes, @link.recurring_series ? "a lesson" : "the lesson") unless Cancellations::Rules.free?(@lesson)
      [ Student::CancelLine.words(@lesson, late, booked: "once you accept", all: !@link.recurring_series), weather ].compact.join(" ")
    end

    def test_site = (" This test site only takes test cards." if Payments.gateway.env == "sandbox")

    # The whole run of a series link whose series has an end date, from its first lesson; else nil.
    def ending
      return @ending if defined?(@ending)

      series = @link.recurring_series
      @ending = series && Series::Ending.summary(series, from: series.first_starts_at)
    end

    def other_account_line
      if other_parent
        "#{coach_first_name} sent this #{noun} to #{other_parent}. Only #{other_parent} can accept or decline it, because #{other_parent} pays for it."
      else
        "#{coach_first_name} sent this lesson to another HiCoach account. Sign out, then sign in with the account it was sent to."
      end
    end

    def find_state
      if self.class.open?(@link, @lesson, @now)
        return :yours if by_coach?

        self.class.for_user?(@link, @lesson, @user) || @user.nil? ? :waiting : :other_account
      elsif booked?
        self.class.for_user?(@link, @lesson, @user) ? :confirmed : :booked
      elsif @lesson.cancellation&.reason == "link_declined"
        :declined
      elsif @link.closed_reason == "taken"
        :taken
      elsif expired?
        :expired
      else
        :cancelled
      end
    end

    def child_named? = child? && @lesson.learner.name != Create::NEW_STUDENT

    def booked?
      series = @link.recurring_series
      return series.status == "active" if series

      BOOKED.include?(@lesson.status)
    end

    def expired?
      return true if @lesson.status == "waiting_for_student" # ended, the timer hasn't closed it yet

      @lesson.cancellation&.reason == "no_answer_from_student"
    end
  end
end
