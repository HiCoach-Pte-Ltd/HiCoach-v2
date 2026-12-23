module Admin
  module Pauses
    # What "Hold and charge no card" would leave waiting in the next 24 hours: said to whoever ticks it, before they do.
    # Lessons and places in group classes, as CardHoldsJob, CardChargesJob and ClassPaymentsJob find them.
    class Waiting
      AHEAD = 24.hours

      def initialize(now:)
        @now = now
        @until = now + AHEAD
      end

      # No money held yet, and due to be held by then.
      def holds = unheld_lessons.size + unheld_places.size

      # Those of them that must have their hold by then: the first run afterwards cancels one whose card says no.
      def last_moment
        unheld_lessons.count { Payments::PlaceHold.deadline(_1) <= @until } +
          unheld_places.count { Payments::ClassHold.deadline(_1.group_class) <= @until }
      end

      # Over by then, with something for the card to pay.
      def charges
        Lesson.where(status: "confirmed", ends_at: ..@until).where.not(payer_id: nil).count { by_card?(_1) } +
          GroupClassPlace.confirmed.where(monthly: false).joins(:group_class)
                         .where(group_classes: { status: "open", settled_at: nil, ends_at: ..@until }).count
      end

      def line
        "In the next 24 hours, counting lessons and class places: #{holds} would wait for a hold, #{last_moment} of them " \
          "past the last moment for it, and #{charges} would end and wait for the charge."
      end

      private

      def starting = @now..(@until + Lessons::Payment::HOLD_DAYS_BEFORE.days)

      def unheld_lessons
        @unheld_lessons ||= Lesson.where(status: "confirmed", starts_at: starting).where.not(payer_id: nil)
                                  .where.not(id: CardPayment.where(status: "held").for_lessons.select(:lesson_id))
                                  .includes(:payer).select { by_card?(_1) }
      end

      def unheld_places
        @unheld_places ||= GroupClassPlace.confirmed.where(monthly: false).joins(:group_class)
                                          .where(group_classes: { status: "open", starts_at: starting })
                                          .where.not(id: CardPayment.where(status: "held").for_classes.select(:group_class_place_id))
                                          .includes(:payer, :group_class).select { _1.payer.airwallex_customer_id }
      end

      # A payer who was never set up to pay by card is left alone by the jobs too.
      def by_card?(lesson)
        (lesson.payer.airwallex_customer_id || lesson.payer.moved_from_v1?) && Lessons::Payment.new(lesson, now: @now).card_cents.positive?
      end
    end
  end
end
