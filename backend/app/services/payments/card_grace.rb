module Payments
  # Cards that don't transfer (spec, "Cards that don't transfer", Decided): a student moved from the old
  # app whose card didn't move, or who has no Airwallex customer at all (Joshua, 21 Dec 2026), has no
  # card when a lesson's hold falls due. However long after the move that is (Joshua, M133; it was 2 weeks), and the same
  # for somebody who joined here and has no card left (Joshua, M133's second part), whose lesson is cancelled
  # without one just as well:
  #
  # - The lesson isn't cancelled at once: CardHoldsJob already waits for the hold's deadline when there
  #   is no card, and cancels it then (24 hours before, or when free cancellation ends if earlier).
  # - The person paying is told at once (between 10 pm and 8 am only when it can't wait for 8 am: remind), then each
  #   later day at 10 am, until a card is added or the lesson is cancelled: "Add your card to keep your lesson on
  #   Sat 26 Dec" (lesson_card_missing, an urgent kind, pushed and emailed both; Emails::Urgent). One notice a day for
  #   each person, which lists every lesson of theirs that needs the card (remind).
  # - The coach sees "card missing" on the lesson (missing_ids).
  #
  # A lesson that came over as booked and starts within 48 hours of the import, so past its hold's deadline already or
  # within a day, perhaps at night, isn't cancelled (Joshua, 21 Dec 2026: "get the student to pay for it at that point
  # in time for that lesson", for the first 24 hours; M116 for the second; paid_at_once). Its payer is asked to pay at
  # once (ask). A missing card, a declined one, an approval the bank wants or Airwallex being down never cancels it, and
  # what isn't paid when it ends, or when it is cancelled late, is owed (Payments::Unpaid). It is read from what the
  # import wrote, never from who was told. One moved in v2 to later than those 48 hours, a week v2 made and a request
  # accepted later keep the rule above.
  #
  # A card that did move, and that its bank says no to in the 2 weeks after the move, gets the same (Joshua, M122): the
  # lesson stays until its hold's deadline, whichever card is declined for it meanwhile, and its payer is asked for
  # another at once and then daily (moved_card_failed?). So does one that Airwallex itself won't take (PlaceHold,
  # counts_as_declined?). CardHoldsJob tries the card again once a day, in case what was wrong was HiCoach's to put
  # right or the money is there now. A place in a class keeps its own rule there: a declined card gives it up at once.
  #
  # A place in a class whose payer has no card is asked about in the same notice (places; Joshua, M133's
  # second part for a class): it is given up at its deadline without one (ClassPaymentsJob).
  #
  # Those 2 weeks, for a declined card alone, count from the first row the import wrote (V1Import.minimum(:created_at)).
  # Adding a card stops both the next run: the hold is placed
  # and there is no card missing any more.
  module CardGrace
    KIND = "lesson_card_missing".freeze
    DAYS = 14
    REMIND_HOUR = 10
    PAID_AT_ONCE_HOURS = 48

    def self.ends_at
      first = V1Import.minimum(:created_at)
      first && first + DAYS.days
    end

    def self.on?(now)
      ends = ends_at
      ends.present? && now < ends
    end

    # Whether the lesson's payer is asked for a card: they have none, and the lesson is cancelled for it (not PlaceHold.left_alone?).
    def self.waits_for_card?(lesson) = PlaceHold.card_for(lesson.payer).nil? && !PlaceHold.left_alone?(lesson)

    # Whether a card that came over from the old app was declined for this lesson in the 2 weeks.
    def self.moved_card_failed?(lesson)
      ends = ends_at or return false

      lesson.card_payments.exists?(status: "failed", settled_at: ...ends, payment_card_id: V1Import.where(v2_table: "payment_cards").select(:v2_id))
    end

    # Whether a card came over from the old app, and it is still the 2 weeks.
    def self.moved_card?(card, now) = on?(now) && V1Import.exists?(v2_table: "payment_cards", v2_id: card.id)

    # The lessons still to come that a card pays something for, and whose payer has none. CardHoldsJob asks
    # about each once its hold is due. One that credit pays for in full isn't here.
    # shortcut: every booked lesson is read, fine for the night of the move; don't use it for a page.
    def self.without_card(now)
      cards = Hash.new { |known, payer| known[payer] = PlaceHold.card_for(payer) }
      Lesson.where(status: "confirmed", starts_at: now..).where.not(payer_id: nil).includes(:payer)
            .select { cards[_1.payer].nil? && Lessons::Payment.new(_1, now: now).card_cents.positive? }
    end

    # The lessons that came over as booked, starting within PAID_AT_ONCE_HOURS of the import, and still start within them.
    def self.paid_at_once
      Lesson.where("EXISTS (SELECT 1 FROM v1_imports WHERE v1_imports.v2_table = 'lessons' AND v1_imports.v2_id = lessons.id " \
                   "AND v1_imports.booked_for BETWEEN v1_imports.created_at AND v1_imports.created_at + INTERVAL '#{PAID_AT_ONCE_HOURS} hours' " \
                   "AND lessons.starts_at <= v1_imports.created_at + INTERVAL '#{PAID_AT_ONCE_HOURS} hours')")
    end

    # Whether the lesson goes ahead so: one of those, or one that staff made longer too late to ask for a card first.
    # Asked too of a lesson as it would be at another time, never saved (Student::CardFirst), so its start is read from it.
    def self.paid_at_once?(lesson)
      V1Import.where(v2_table: "lessons", v2_id: lesson.id, created_at: (lesson.starts_at - PAID_AT_ONCE_HOURS.hours)..)
              .where("booked_for BETWEEN created_at AND created_at + INTERVAL '#{PAID_AT_ONCE_HOURS} hours'").exists? || MadeLonger.late?(lesson)
    end

    # What to ask the payer of such a lesson, for remind. Nil when there is nothing they can do: Airwallex can't be
    # reached just now. The bank's approval is asked for as for any lesson (CardHoldsJob). card_ended as in add_by.
    def self.pay_now(lesson, now)
      declined = declined_payment(lesson)
      return unless declined || PlaceHold.card_for(lesson.payer).nil?

      { pay_now: true, declined: !declined.nil?, amount_cents: Lessons::Payment.new(lesson, now: now).card_cents,
        longer: MadeLonger.at(lesson) && true, card_ended: (true if !declined && lesson.payer.payment_cards.any?) }.compact
    end

    # The same for a booked lesson of theirs, said on their own pages (Student::LessonPage, CardPage): what a card still
    # has to pay for a lesson that goes ahead whatever the card does. Nil for any other, and for one whose hold was lost:
    # its coach can call it off (LostHold), and those pages say that instead.
    def self.goes_ahead_unpaid(lesson, now)
      return unless lesson.status == "confirmed" && PlaceHold.due?(lesson, now) && paid_at_once?(lesson)

      pay_now(lesson, now) if lesson.lost_hold.nil? && lesson.card_payments.none?(&:held?)
    end

    # The same for a confirmed lesson whose hold is due and wasn't placed: by when it needs the card. Nil when nobody is
    # asked for one. After a moved card was declined: by when it needs another. longer: staff made it longer than its
    # credit. card_ended: they had a card in v2, which Airwallex says can't be charged any more.
    def self.add_by(lesson, now)
      by = { add_by: PlaceHold.deadline(lesson).in_time_zone.iso8601 }
      if moved_card_failed?(lesson)
        { **by, declined: true } if declined_payment(lesson) || PlaceHold.card_for(lesson.payer).nil?
      elsif waits_for_card?(lesson)
        by[:card_ended] = true if lesson.payer.payment_cards.any?
        MadeLonger.at(lesson) ? { **by, longer: true, amount_cents: Lessons::Payment.new(lesson, now: now).card_cents } : by
      end
    end

    # The same for every place in a class whose hold is due and whose payer has no card: { place => what add_by gives }.
    # Not somebody never set up to pay by card: ClassPaymentsJob leaves their place alone.
    def self.places(now)
      no_card = User.where.not(airwallex_customer_id: nil).where.not(id: PaymentCard.active.select(:user_id))
      CardStopped.places_to_hold(no_card, now).includes(:payer).filter_map { |place|
        by = ClassHold.deadline(place.group_class)
        next unless ClassHold.due?(place.group_class, now) && by > now && !Identity::Access.refused_now?(place.payer)

        [ place, { add_by: by.in_time_zone.iso8601, card_ended: (true if place.payer.payment_cards.any?) }.compact ]
      }.to_h
    end

    # By when a booked lesson needs the card its payer doesn't have (waits_for_card?): said on their own pages
    # whether or not a notice has gone yet (Student::LessonPage, CardPage). So does one whose moved card was declined for
    # it (declined?). Nil when nothing cancels it for that: credit pays, it goes ahead whatever the card does
    # (paid_at_once?), or the week is sent as a link instead.
    def self.needs_card_by(lesson, now)
      return unless Payments.on? && lesson.status == "confirmed" && lesson.payer && (waits_for_card?(lesson) || declined?(lesson))
      return if paid_at_once?(lesson) || Series::WeekAsLink.for?(lesson) || LostHold.payment_for(lesson) || lesson.card_payments.any?(&:held?)

      by = PlaceHold.deadline(lesson)
      by if by > now && Lessons::Payment.new(lesson, now: now).card_cents.positive?
    end

    # Whether a lesson waits for another card: a moved card was declined for it, and the card the payer has now was too.
    def self.declined?(lesson) = moved_card_failed?(lesson) && !declined_payment(lesson).nil?

    # The first try on the card the payer has now that their bank said no to; nil when it wasn't tried yet.
    def self.declined_payment(lesson)
      card = PlaceHold.card_for(lesson.payer)
      card && lesson.card_payments.where(status: "failed", payment_card: card).order(:created_at).first
    end

    # Tells payer about their lessons and places that need a card (asks: { lesson => pay_now or add_by }), all in one
    # notice: at once the first time, then on each later day at 10 am. A lesson that comes to need one in between waits
    # for the next of those, unless it is one to pay now or would be cancelled before then or within a day of it. So
    # does one that needs the card sooner than they were told, because it was moved say. A card that was declined since
    # is said at once too. One at a time for each payer, so that two runs of CardHoldsJob at once tell them once. Nobody
    # is woken for it: between 10 pm and 8 am it waits, unless one of the lessons has to be paid for before then (Q13).
    def self.remind(payer, asks, now) = payer.with_lock("FOR NO KEY UPDATE") { remind_if_due(payer, asks, now) }

    def self.remind_if_due(payer, asks, now)
      # A card that stopped has a notice of its own, which already asks for a new one (CardStopped).
      told = Notification.where(user: payer, kind: [ KIND, CardStopped::KIND ]).order(:created_at).to_a
      return if waits_for_morning?(asks, now)

      tell(payer, asks) if told.empty? || daily?(told.last, now) ||
                           asks.any? { |lesson, ask| urgent?(lesson, ask, last_told(told, lesson, ask), next_reminder(told.last, now)) }
    end

    # Until 8 am, when no lesson is cancelled for want of a card, or starts, by then.
    def self.waits_for_morning?(asks, now)
      morning = Reminders::Schedule.morning(now)
      morning && asks.none? { |lesson, ask| (ask[:pay_now] ? lesson.starts_at : Time.zone.parse(ask[:add_by])) <= morning }
    end

    # The lessons and places a notice asked for a card for, each with the deadline it said (nil for one to pay now).
    def self.asked_about(notice)
      asked = notice.data["bookings"] || notice.data["lessons"] || [ notice.data.merge("id" => notice.lesson_id || notice.data["place_id"]) ]
      asked.to_h { [ _1["id"] || _1["lesson_id"] || _1["place_id"], _1["by"] || _1["add_by"] ] }
    end

    # When the payer was last told about this lesson: only its newest notice counts, and not when that gave them longer
    # than they have now.
    def self.last_told(told, lesson, ask)
      notice = told.reverse.find { asked_about(_1).key?(lesson.id) } or return
      by = asked_about(notice)[lesson.id]
      notice.created_at unless ask[:add_by] && by && Time.zone.parse(ask[:add_by]) < Time.zone.parse(by)
    end

    def self.daily?(last, now) = now >= next_reminder(last, now)

    # 10 am on the first day after the last notice, or today's when that has gone by.
    def self.next_reminder(last, now)
      [ last.created_at.in_time_zone.to_date.tomorrow, now.to_date ].max.in_time_zone.change(hour: REMIND_HOUR)
    end

    def self.urgent?(lesson, ask, last_told, next_reminder)
      return last_told.nil? || declined_payment(lesson)&.created_at&.after?(last_told) if ask[:declined]

      last_told.nil? && (ask[:pay_now] || Time.zone.parse(ask[:add_by]) <= next_reminder + 1.day)
    end

    # The notice is kept with the soonest lesson or place; with several, "lessons" has each one's own ask.
    def self.tell(payer, asks)
      asks = asks.sort_by { |lesson, _| lesson.starts_at }
      booking, ask = asks.first
      lessons = asks.map { |each, its| { (each.is_a?(Lesson) ? :id : :place_id) => each.id, **its } } if asks.many?
      Notify.about(booking, user: payer, kind: KIND,
                   data: { starts_at: booking.starts_at.in_time_zone.iso8601, ends_at: booking.ends_at.in_time_zone.iso8601,
                           coach_name: booking.coach_profile.user.name, **ask, lessons: lessons }.compact)
    end
    private_class_method :remind_if_due, :waits_for_morning?, :asked_about, :last_told, :daily?, :next_reminder, :urgent?, :tell

    # Under "Card missing" on the coach's lesson screen: what to do, and what happens to the lesson.
    def self.coach_line(lesson)
      after = paid_at_once?(lesson) ? Coach::LessonDetailLines::GOES_AHEAD : "Without one the lesson is cancelled."
      "Remind #{lesson.payer.name} to add a card. #{after}"
    end

    # The ids among these lessons the coach sees "card missing" on: confirmed and not started, a card pays something for
    # it (credit that came since can pay for all of it), and the payer still has no card and was told about the lesson,
    # or was told about another and will be about this one at the next 10 am.
    # Not a lesson that lost its hold: it stays on unless the coach calls it off (LostHold).
    # One query for the reminders; only the lessons of somebody who was told are read further.
    def self.missing_ids(lessons, now:)
      upcoming = lessons.select { _1.status == "confirmed" && _1.starts_at > now && _1.payer_id }
      return Set.new if upcoming.empty?

      told = Notification.where(kind: KIND, user_id: upcoming.map(&:payer_id).uniq).select(:user_id, :lesson_id, :data).group_by(&:user_id)
      upcoming.select do |lesson|
        notices = told[lesson.payer_id] or next
        waits_for_card?(lesson) && Lessons::Payment.new(lesson, now: now).card_cents.positive? &&
          (notices.any? { asked_about(_1).key?(lesson.id) } || PlaceHold.due?(lesson, now)) && LostHold.payment_for(lesson).nil?
      end.to_set(&:id)
    end
  end
end
