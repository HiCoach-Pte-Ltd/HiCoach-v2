module Payments
  # Cards that don't transfer (spec, "Cards that don't transfer", Decided): a student moved from the old
  # app whose card didn't move, or who has no Airwallex customer at all (Joshua, 21 Dec 2026), has no
  # card when a lesson's hold falls due. For 2 weeks after the move:
  #
  # - The lesson isn't cancelled at once: CardHoldsJob already waits for the hold's deadline when there
  #   is no card, and cancels it then (24 hours before, or when free cancellation ends if earlier).
  # - The person paying is told at once, then each later day at 10 am, until a card is added or the
  #   lesson is cancelled: "Add your card to keep your lesson on Sat 26 Dec" (lesson_card_missing, an
  #   urgent kind, pushed and emailed both; Emails::Urgent).
  # - The coach sees "card missing" on the lesson (missing_ids).
  #
  # A lesson that came over as booked and starts within 24 hours of the import, so already past its hold's
  # deadline, isn't cancelled (Joshua, 21 Dec 2026: "get the student to pay for it at that point in time for that
  # lesson"; paid_at_once). Its payer is asked to pay at once (ask). A missing card, a declined one, an approval the
  # bank wants or Airwallex being down never cancels it, and what isn't paid when it ends, or when it is cancelled
  # late, is owed (Payments::Unpaid). It is read from what the import wrote, never from who was told. One moved in
  # v2 to later than those 24 hours, a week v2 made and a request accepted later keep the rule above.
  #
  # The 2 weeks count from the first row the import wrote (V1Import.minimum(:created_at)); with no
  # import there is no grace. A lesson already reminded in the 2 weeks keeps its daily reminders after
  # them, until it is held or cancelled. Adding a card stops both the next run: the hold is placed
  # and there is no card missing any more.
  module CardGrace
    KIND = "lesson_card_missing".freeze
    DAYS = 14
    REMIND_HOUR = 10

    def self.ends_at
      first = V1Import.minimum(:created_at)
      first && first + DAYS.days
    end

    def self.on?(now)
      ends = ends_at
      ends.present? && now < ends
    end

    def self.no_card?(payer) = payer.moved_from_v1? && PlaceHold.card_for(payer).nil?

    # The lessons that came over as booked, starting within 24 hours of the import, and still start within them.
    def self.paid_at_once
      Lesson.where("EXISTS (SELECT 1 FROM v1_imports WHERE v1_imports.v2_table = 'lessons' AND v1_imports.v2_id = lessons.id " \
                   "AND v1_imports.booked_for BETWEEN v1_imports.created_at AND v1_imports.created_at + INTERVAL '24 hours' " \
                   "AND lessons.starts_at <= v1_imports.created_at + INTERVAL '24 hours')")
    end

    def self.paid_at_once?(lesson) = paid_at_once.exists?(lesson.id)

    # Asks the payer of such a lesson for a card: at once, for each card that is declined, and on each later day at 10 am.
    # Nil when there is nothing they can do: Airwallex can't be reached just now. The bank's approval is asked for
    # as for any lesson (CardHoldsJob).
    def self.ask(lesson, now)
      declined = declined_payment(lesson)
      return unless declined || PlaceHold.card_for(lesson.payer).nil?

      last = Notification.where(user: lesson.payer, lesson: lesson, kind: KIND).maximum(:created_at)
      return if last && !(declined && declined.created_at > last) && (last.in_time_zone.to_date >= now.to_date || now.hour < REMIND_HOUR)

      tell(lesson, pay_now: true, declined: !declined.nil?, amount_cents: Lessons::Payment.new(lesson, now: now).card_cents)
    end

    # The try on the card the payer has now that their bank said no to; nil when it wasn't tried yet.
    def self.declined_payment(lesson)
      card = PlaceHold.card_for(lesson.payer)
      card && lesson.card_payments.where(status: "failed", payment_card: card).order(:created_at).last
    end

    # For a confirmed lesson whose hold is due and wasn't placed (CardHoldsJob). The notice, or nil.
    def self.remind(lesson, now)
      payer = lesson.payer
      return unless no_card?(payer)

      last = Notification.where(user: payer, lesson: lesson, kind: KIND).maximum(:created_at)
      if last
        return if last.in_time_zone.to_date >= now.to_date || now.hour < REMIND_HOUR
      else
        return unless on?(now)
      end

      tell(lesson, add_by: PlaceHold.deadline(lesson).in_time_zone.iso8601)
    end

    def self.tell(lesson, **data)
      Notify.record(user: lesson.payer, kind: KIND, lesson: lesson,
                    data: { starts_at: lesson.starts_at.in_time_zone.iso8601, ends_at: lesson.ends_at.in_time_zone.iso8601,
                            coach_name: lesson.coach_profile.user.name, **data })
    end
    private_class_method :tell

    # Under "Card missing" on the coach's lesson screen: what to do, and what happens to the lesson.
    def self.coach_line(lesson)
      after = paid_at_once?(lesson) ? Coach::LessonDetailLines::GOES_AHEAD : "Without one the lesson is cancelled."
      "Remind #{lesson.payer.name} to add a card. #{after}"
    end

    # The ids among these lessons the coach sees "card missing" on: confirmed and not started, reminded,
    # and the payer still has no card. One query for the reminders; the payers' cards are read per payer.
    def self.missing_ids(lessons, now:)
      upcoming = lessons.select { _1.status == "confirmed" && _1.starts_at > now && _1.payer_id }
      return Set.new if upcoming.empty?

      reminded = Notification.where(kind: KIND, lesson_id: upcoming.map(&:id)).distinct.pluck(:lesson_id).to_set
      no_card = Hash.new { |known, payer| known[payer] = no_card?(payer) }
      upcoming.select { |lesson| reminded.include?(lesson.id) && no_card[lesson.payer] }.to_set(&:id)
    end
  end
end
