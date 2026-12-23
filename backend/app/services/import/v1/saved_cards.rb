module Import
  module V1
    # Who should have a saved card once the cards have moved from Stripe to Airwallex
    # (docs/superpowers/plans/2026-12-12-v1-import.md, piece 11): the people whose default card in v1 is still
    # switched on (docs/migration/v1-findings.md, 9.13). Stripe sends the cards to Airwallex itself, so this
    # reads who has one and moves nothing.
    #
    # It can be run before the import, to compare with Stripe's export, and after it, to see who still has no
    # card in v2. It writes nothing. It prints counts and v2 login ids only, never a name, an email or a card.
    class SavedCards
      SWITCHED_ON = <<~SQL.freeze
        SELECT pm.id, pm.user_id, pm.payment_method_id, pm.is_default, pm.expiry_month, pm.expiry_year,
               (SELECT min(sc.customer_id) FROM stripe_credentials sc WHERE sc.user_id = pm.user_id AND sc.customer_id <> '') AS customer_id
        FROM payment_methods pm WHERE pm.active ORDER BY pm.is_default DESC, pm.updated_at DESC, pm.id
      SQL
      TOTAL = "SELECT count(*) AS n FROM payment_methods".freeze
      # People with a lesson still to come that v1 would charge to a card.
      WAITING = <<~SQL.freeze
        SELECT DISTINCT s.user_id FROM bookings b JOIN students s ON s.id = b.student_id
        WHERE b.payment_type = 'card' AND b.status IN ('waiting_for_confirmation', 'upcoming') AND b.deleted_at IS NULL
          AND b.start_at > now() AT TIME ZONE 'UTC'
      SQL

      # Each person's one card to move: v1 user id => the row. v1 lets someone have two default cards; the one
      # changed last is theirs.
      def self.to_move(rows = Source.rows(SWITCHED_ON)) = rows.select { _1["is_default"] }.uniq { _1["user_id"] }.index_by { _1["user_id"] }

      def self.call(today: Date.current) = Run.without_sql_log { new(today).call }

      # After the import: whose login moved, and which of them can pay by card in v2.
      def self.in_v2(cards)
        return [ "v2 holds no import yet, so who has a card there isn't counted." ] unless V1Import.exists?

        logins = V1Import.where(v1_table: "users", v2_table: "users", v1_id: cards.keys).pluck(:v2_id)
        without = User.where(id: logins).reject { Payments::PlaceHold.card_for(_1) }.map(&:id)
        [ "of those #{cards.size}, in v2: #{logins.size} #{'login'.pluralize(logins.size)} moved, #{logins.size - without.size} with a card, #{without.size} still without one",
          ("    v2 login ids without one: #{without.sort.join(', ')}" if without.any?),
          *needing_one ].compact
      end

      # Whoever a lesson to come makes need a card, saved in v1 or not. HiCoach asks each of them once their lesson is
      # within 6 days, in the first 2 weeks (Payments::CardGrace); the last line is whoever it never asks.
      def self.needing_one
        lessons = Payments::CardGrace.without_card(Time.current)
        ids, never = lessons.map(&:payer_id).uniq, Payments::CardGrace.never_asked(lessons)
        [ "people in v2 with a lesson to come that needs a card, and no card: #{ids.size}", ("    v2 login ids: #{ids.sort.join(', ')}" if ids.any?),
          ("    of them, never asked for one, as their first such lesson is more than 20 days after the import: #{never.sort.join(', ')}" if never.any?) ]
      end

      def initialize(today)
        @today = today
      end

      def call
        on = Source.rows(SWITCHED_ON)
        cards = self.class.to_move(on)
        people = on.map { _1["user_id"] }.uniq
        waiting = Source.rows(WAITING).map { _1["user_id"] }
        [ "v1 saved cards. Nothing was written.",
          "saved cards in v1: #{Source.rows(TOTAL).first['n']}, of them switched on: #{on.size}",
          "people with a card that is switched on: #{people.size}",
          "  whose default card should move: #{cards.size}",
          "    of them, past its expiry date in v1: #{cards.values.count { self.class.expired?(_1, @today) }}",
          "    of them, with no Stripe customer in v1, so they can't be matched: #{cards.values.count { _1['customer_id'].nil? }}",
          "    of them, with a card lesson still to come: #{(cards.keys & waiting).size}",
          "  with no default card, so none moves: #{people.size - cards.size}",
          *self.class.in_v2(cards) ].join("\n")
      end

      # Whether a card's date in v1 had passed by today. One with no readable date isn't said to have.
      def self.expired?(card, today)
        month, year = card.values_at("expiry_month", "expiry_year").map(&:to_i)
        (1..12).cover?(month) && year > 2000 && Date.new(year, month, -1) < today
      end
    end
  end
end
