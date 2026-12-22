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
  # A moved lesson whose deadline had passed before anyone could be told (it starts within a day or so of
  # the move) isn't cancelled (Joshua, 21 Dec 2026: "get the student to pay for it at that point in time for
  # that lesson"): the person paying is asked to pay for it at once (pay_now?), the lesson goes ahead, and
  # what no card has paid at its end is owed, as for any lesson that is still unpaid (Payments::Unpaid).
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

    # Whether this lesson, past its deadline with no card to hold, goes ahead and is paid for at its end.
    def self.pay_now?(lesson, now)
      return false unless no_card?(lesson.payer) && now >= PlaceHold.deadline(lesson)
      return true if asked_to_pay.exists?(lesson_id: lesson.id)

      on?(now) && moved?(lesson) && !Notification.exists?(lesson: lesson, kind: KIND)
    end

    # The notices that asked for the money of a lesson past its deadline.
    def self.asked_to_pay = Notification.where(kind: KIND).where("data ->> 'pay_now' = 'true'")

    # The lesson, or the weekly lesson it is a week of, came from the old app.
    def self.moved?(lesson) = V1Import.exists?(v2_table: %w[lessons recurring_series], v2_id: [ lesson.id, lesson.recurring_series_id ].compact)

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

      Notify.record(user: payer, kind: KIND, lesson: lesson,
                    data: { starts_at: lesson.starts_at.in_time_zone.iso8601, ends_at: lesson.ends_at.in_time_zone.iso8601,
                            coach_name: lesson.coach_profile.user.name, **what_to_do(lesson, now) })
    end

    def self.what_to_do(lesson, now)
      return { add_by: PlaceHold.deadline(lesson).in_time_zone.iso8601 } unless pay_now?(lesson, now)

      { pay_now: true, amount_cents: Lessons::Payment.new(lesson, now: now).card_cents }
    end
    private_class_method :what_to_do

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
