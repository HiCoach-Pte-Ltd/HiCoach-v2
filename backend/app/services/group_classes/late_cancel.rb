module GroupClasses
  # A student who gives up a place after free cancellation has ended still pays for it (spec, "Paying
  # for a class", Joshua, 11 Dec 2026), as for a lesson. What they pay is the price for the number in
  # the class at that moment, themself included (late_charge_cents), and it is taken from their hold
  # when the class ends (Settle). Nobody pays when the class doesn't happen.
  #
  # Whether they still count towards the class size, which sets what the others pay, is the coach's
  # choice each time (AnswerLateCancel). Until the coach says, and when they never do, the student
  # counts. The coach is only asked when the answer changes what the others pay.
  module LateCancel
    # Whether giving up this place now is charged. A payer who never saved a card joined before
    # payments were on, and isn't. A place from the waiting list can be given up free for an hour,
    # because its student had no other chance to cancel (GroupClassPlace#free_until, waits_for_notice?). Someone who pays
    # monthly has paid for the class already.
    def self.late?(place, now:)
      group_class = place.group_class
      Payments.on? && !place.monthly && place.payer.airwallex_customer_id.present? && group_class.to_come?(now) &&
        now > group_class.cancellation_window_closes_at && !place.waits_for_notice? && !(place.free_until && now <= place.free_until)
    end

    # What giving up this place now costs, in cents; nil when it is free. The student who started the
    # class cancels it for everyone, so nobody travels: their share of the distance charge is in it only
    # when the coach charges it all the same, as for a lesson.
    def self.cost_cents(place, now:)
      return unless late?(place, now: now)

      group_class = place.group_class
      Price.cents(group_class, group_class.counted, trip: !place.starter? || group_class.surcharge_when_no_trip)
    end

    # What giving up these places now costs altogether, as the page and the app send it back (shown_cost): to compare,
    # never to show.
    def self.shown_cost(places, now:) = places.sum { cost_cents(_1, now: now).to_i }.to_s

    # Gives up the place, and tells the payer when it costs them (class_late_charge): another parent,
    # or a holiday, may have given it up. free: never charged. by: the login that gave it up, named in the
    # notice when someone else pays; nil for a holiday, whose own notice says who set it. Run it inside the
    # coach's lock.
    def self.give_up(place, now:, free: false, by: nil)
      cents = cost_cents(place, now: now) unless free
      place.given_up_by = by if by
      place.update!(status: "cancelled", cancelled_at: now, late_charge_cents: cents)
      # The student who started the class takes it with them, so nobody else can take the place.
      return unless cents

      tell(place, "class_late_charge", amount_cents: cents, for_everyone: (true if place.starter?),
                                       parent_name: (by.name if by && by.id != place.payer_id))
    end

    # Someone has joined: when the class would now be over its capacity with those who cancelled
    # late, the first of them had their place taken, so the coach is paid for it already and they pay
    # nothing (class_place_taken). First, whoever cancelled late for a learner who is in the class again: their
    # other parent took the place back and pays for it, and nobody pays twice for one place. Run it inside
    # the coach's lock.
    def self.free_taken(group_class)
      there = group_class.places.confirmed.includes(:payer).index_by(&:learner_id)
      back, late = group_class.places.late.includes(:learner, :payer).order(:cancelled_at, :id).partition { there.key?(_1.learner_id) }
      back.each { free([ _1 ], back_by: there[_1.learner_id].payer) }
      over = group_class.joined + late.size - group_class.capacity
      free(late.first([ over, 0 ].max))
    end

    # Someone else took what these students cancelled late for, so they pay nothing and are told
    # (class_place_taken): a student their place (free_taken), or another booking the time of a
    # one-off class nobody is in any more (Requests::DeclineCompeting). back_by: the other parent, who took
    # the same student's place back.
    def self.free(places, back_by: nil)
      places.each do |place|
        place.update!(late_charge_cents: nil, still_counts: nil)
        tell(place, "class_place_taken", **{ back_by: back_by&.name }.compact) unless back_by == place.payer
      end
    end

    # What giving up the place late costs, for the login asking: "It's less than 24 hours before the
    # class, so you pay S$50 for the place." ("so Lisa pays S$50 ..." when the other parent pays; "for the
    # place on Wed 16 Dec" in a weekly class.)
    def self.cost_line(place, cents, user)
      pays = place.payer_id == user.id ? "you pay" : "#{Copy.first_name(place.payer.name)} pays"
      "#{why(place.group_class)}, so #{pays} #{Copy.money(cents)} for the place#{" on #{Copy.day(place.group_class.starts_at)}" if place.group_class.weekly?}."
    end

    # "It's less than 24 hours before the class", or "It's after 8 pm the night before the class".
    def self.why(group_class)
      minute = group_class.cancellation_night_before_minute
      return "It's after #{CancellationWindow.clock(minute)} the night before the class" if minute

      hours = group_class.cancellation_window_hours
      "It's less than #{hours} #{'hour'.pluralize(hours)} before the class"
    end

    # The places the coach is asked about: cancelled late, not answered, in a class still to come
    # whose other students would pay something else.
    def self.waiting(group_class, now:)
      return [] unless group_class.to_come?(now) && group_class.joined.positive? && choice_matters?(group_class)

      late_places(group_class).select { _1.still_counts.nil? }
    end

    # The same for every class of a coach, the soonest class first.
    def self.waiting_for(coach_profile, now:) = waiting_in(coach_profile.group_classes, now: now)

    # The same for every class among classes (Reminders::Waiting asks for every coach's at once).
    def self.waiting_in(classes, now:)
      places = GroupClassPlace.late.where(still_counts: nil).select(:group_class_id)
      classes.where(id: places, status: "open").where("starts_at > ?", now)
             .includes(:sport, :accepted_no_shows, shown_places: %i[learner payer]).order(:starts_at, :id).flat_map { waiting(_1, now: now) }
    end

    # What the coach reads about one student who cancelled late:
    #   line      "Priya cancelled late and pays S$50." ("Chloe cancelled late, and Lisa pays S$50.")
    #   question  "What do the other 2 students pay?", or nil when there is nothing to choose
    #   answer_by_line  "Choose before Wed 16 Dec, 8:00 am. If you don't, Priya still counts.
    #             You can't change your answer afterwards.", or nil
    #   choices   [{counts: true, label: "S$50 each, as if Priya came"},
    #              {counts: false, label: "S$60 each, the rate for 2"}], empty with no question
    #   shown     what the choices say, sent back with the answer (Shown), or nil with no question
    # While the place is owed for, the line adds "Not paid yet.", and for a payment they disputed
    # what the bank did. Not with a question, which is asked before the class.
    # Once the coach has chosen, or has run out of time to, the line says whether they count.
    def self.about(place, asked:, now:)
      { id: place.id, learner_name: place.learner.name, line: [ paid_line(place), ("#{Details::NOT_PAID}." if !asked && place.owed_to_coach?), (Details.dispute_line(place) unless asked), (counts_line(place, now) unless asked || place.missed_by_coach?) ].compact.join(" "),
        question: (question(place) if asked), answer_by_line: (answer_by_line(place) if asked), choices: asked ? choices(place) : [],
        shown: (shown(place.group_class) if asked) }
    end

    # How many others are in the class, and what each pays with either answer.
    def self.shown(group_class)
      counted = group_class.counted
      [ group_class.joined, Price.cents(group_class, counted), Price.cents(group_class, counted - 1) ].join("-")
    end

    # The list on the class's screen: each student who cancelled late and pays.
    def self.list(group_class, now:)
      return [] unless group_class.status == "open"

      asked = waiting(group_class, now: now)
      late_places(group_class).map { about(_1, asked: asked.include?(_1), now: now) }
    end

    def self.choice_matters?(group_class)
      counted = group_class.counted
      Price.cents(group_class, counted) != Price.cents(group_class, counted - 1)
    end

    def self.paid_line(place)
      name = Copy.first_name(place.learner.name)
      return "#{name} cancelled late, but nobody pays for this class." if place.missed_by_coach?

      money = Copy.money(Price.place_cents(place))
      return "#{name.upcase_first} cancelled late and pays #{money}." if place.learner.user_id == place.payer_id

      "#{name.upcase_first} cancelled late, and #{Copy.first_name(place.payer.name)} pays #{money}."
    end

    def self.counts_line(place, now)
      name = Copy.first_name(place.learner.name)
      if place.still_counts then "You chose that #{name} still counts towards the class size."
      elsif place.still_counts == false then "You chose that #{name} doesn't count towards the class size."
      elsif place.group_class.starts_at <= now && choice_matters?(place.group_class)
        "You didn't choose before the class started, so #{name} still counts towards the class size."
      end
    end

    def self.question(place)
      others = place.group_class.joined
      "What #{others == 1 ? 'does the other student' : "do the other #{others} students"} pay?"
    end

    def self.answer_by_line(place)
      "Choose before #{Copy.day_time(place.group_class.starts_at)}. If you don't, #{Copy.first_name(place.learner.name)} still counts. " \
        "You can't change your answer afterwards."
    end

    def self.choices(place)
      group_class = place.group_class
      counted = group_class.counted
      each = " each" if group_class.joined > 1
      [ { counts: true, label: "#{Copy.money(Price.cents(group_class, counted))}#{each}, as if #{Copy.first_name(place.learner.name)} came" },
        { counts: false, label: "#{Copy.money(Price.cents(group_class, counted - 1))}#{each}, the rate for #{Price.size(group_class, counted - 1)}" } ]
    end

    def self.tell(place, kind, **data)
      Notify.record(user: place.payer, kind: kind,
                    data: GroupClasses.place_data(place).merge(coach_name: place.group_class.coach_profile.user.name, **data))
    end

    # The late ones, in the order they cancelled.
    def self.late_places(group_class)
      return group_class.places.late.includes(:learner, :payer).order(:cancelled_at, :id).to_a unless group_class.shown_places.loaded?

      group_class.shown_places.select(&:late?)
    end
    private_class_method :late_places, :choice_matters?, :paid_line, :counts_line, :question, :answer_by_line, :choices, :tell
  end
end
