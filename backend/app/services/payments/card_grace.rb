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
                            coach_name: lesson.coach_profile.user.name,
                            add_by: PlaceHold.deadline(lesson).in_time_zone.iso8601 })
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
