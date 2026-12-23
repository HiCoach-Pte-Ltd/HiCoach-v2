module Import
  module V1
    # The saved cards that moved from Stripe to Airwallex (docs/superpowers/plans/2026-12-12-v1-import.md, piece 11;
    # docs/requirements.md, "Saved cards"). Stripe sends the cards to Airwallex. Airwallex checks each one and gives
    # back a list, and this reads that list: for each person it writes the customer Airwallex made for them
    # (users.airwallex_customer_id) and their one card (payment_cards). A card written here is a saved card like any
    # other, so its owner isn't asked to add one and isn't asked for a second check.
    #
    # The list is a CSV file with Airwallex's own headings, plus one HiCoach asks for: the country each card was issued
    # in, because only cards issued in Singapore are taken (Payments.card_allowed?). The brand, last 4 digits and
    # expiry come from v1, matched by Stripe's card id. A list without one of the headings is refused whole.
    #
    # It runs after the import, on the same copy of v1, and can be run again with a later list: a card already written
    # is left as it is. It calls nobody. Quiet is on, and it all happens in one transaction: a dry run undoes it.
    # A rehearsal's database only takes a dry run, so no real card can be charged from there.
    #
    # Left out, with the reason code it counts:
    #   ids_missing                    a row without a consent, a customer or a card
    #   refused_by_airwallex           Airwallex gives a reason it failed, or doesn't say it is verified
    #   country_not_given, not_issued_in_singapore
    #   card_not_in_v1                 Stripe has a card v1 doesn't
    #   switched_off_in_v1, not_the_default_card   findings 9.13: only the default card that is still on moves
    #   customer_not_the_same          the list and v1 name different Stripe customers for the card
    #   login_not_moved, login_closed_in_v2
    #   has_a_card_in_v2               the person saved one in v2: theirs stands
    #   customer_of_another_login      v2 has that Airwallex customer on another login
    #   details_not_readable           v1's last 4 digits or expiry aren't what v2 can keep
    class Cards
      # The list can't be used at all. Says why, without a word of what a row holds.
      class BadList < StandardError; end
      class NothingImported < StandardError; end

      # What is read => the headings it may have, in small letters.
      HEADINGS = {
        consent: [ "airwallex consent id" ], customer: [ "airwallex customer id" ], method: [ "airwallex payment method id" ],
        card: [ "external card id" ], stripe_customer: [ "external customer id" ], failure: [ "migration failure reason" ],
        verified: [ "is verified" ], country: [ "card issuing country", "issuing country", "issuer country", "issuer country code" ]
      }.freeze
      YES = %w[true yes y 1 verified].freeze
      NONE = [ "", "null", "nil", "n/a" ].freeze
      # The findings don't name these two columns of payment_methods: the names they may have.
      LAST4 = %w[last_4 last4 last_four card_last4].freeze
      BRAND = %w[brand card_brand card_type].freeze

      Result = Data.define(:wrote, :rows, :written, :joined, :skipped, :notes, :after) do
        def to_s
          [ "v1 saved cards: #{wrote ? 'written to v2.' : 'dry run. Nothing was written to v2.'}", "",
            "cards in Airwallex's list: #{rows}, #{written} #{wrote ? 'written to v2' : 'would be written to v2'}, #{joined} already in v2, #{skipped.values.sum} left out",
            *skipped.sort.map { |reason, count| "  left out, #{reason}: #{count}" }, *notes.sort.map { |note, count| "  note, #{note}: #{count}" }, *after ].join("\n")
        end
      end

      # list: the CSV's text.
      def self.call(list:, write: false)
        raise NothingImported, "v2 holds no import from v1, so there is nobody to give a card to. Run v1:import first." unless V1Import.exists?

        ContactScrub.check_plain_import! if write
        rows = parse(list)
        result = nil
        Quiet.during do
          Run.without_sql_log do
            ApplicationRecord.transaction(requires_new: true) do
              result = new(rows, write).call
              raise ActiveRecord::Rollback unless write
            end
          end
        end
        result
      rescue NothingImported, BadList, ContactScrub::Refused
        raise
      rescue StandardError => error
        raise Run::Stopped.new(error), cause: nil
      end

      # The list's rows as { consent:, customer:, ... }.
      def self.parse(list)
        text = list.dup.force_encoding(Encoding::UTF_8).delete_prefix("\uFEFF")
        raise BadList, "The list isn't plain text (UTF-8), so nothing was read." unless text.valid_encoding?

        heading, *lines = text.lines(chomp: true).each_with_index.reject { |line, _| line.strip.empty? }
        raise BadList, "The list is empty." unless heading

        names = fields(*heading).map { _1.downcase.tr("_", " ").squish }
        places = HEADINGS.transform_values { |known| names.index { known.include?(_1) } }
        missing = places.select { |_, place| place.nil? }.keys.map { "\"#{HEADINGS[_1].first}\"" }
        raise BadList, "The list has no column called #{missing.to_sentence}. Nothing was read." if missing.any?

        lines.map do |line, index|
          values = fields(line, index)
          raise BadList, "Line #{index + 1} has #{values.size} columns and the headings have #{names.size}. Nothing was read." unless values.size == names.size

          places.transform_values { values[_1].then { |value| value unless NONE.include?(value.downcase) } }
        end
      end

      # One line of a CSV file: fields between commas, any of them in double quotes.
      FIELD = /\G(?:\s*"((?:[^"]|"")*)"\s*|([^,"]*)),/
      def self.fields(line, index)
        ended = "#{line},"
        found = ended.to_enum(:scan, FIELD).map { Regexp.last_match }
        raise BadList, "Line #{index + 1} can't be read as a line of a CSV file. Nothing was read." unless found.sum { _1[0].length } == ended.length

        found.map { (_1[1]&.gsub('""', '"') || _1[2]).strip }
      end
      private_class_method :fields

      def initialize(rows, write)
        @rows = rows
        @write = write
        @now = Time.current
      end

      def call
        read_v1
        cards = []
        @taken = Set.new
        outcomes = @rows.map do |row|
          reason = why_not(row)
          next reason if reason

          @taken << @logins[@v1_cards[row[:card]]["user_id"]]
          cards << card(row)
          :written
        end
        save(cards)
        counts = outcomes.tally
        Result.new(wrote: @write, rows: @rows.size, written: counts.fetch(:written, 0), joined: counts.fetch(:already_there, 0),
                   skipped: counts.except(:written, :already_there), notes: notes(cards), after: SavedCards.in_v2(@to_move))
      end

      private

      def read_v1
        there = Source.columns("payment_methods")
        last4, brand = [ LAST4, BRAND ].map { |names| names.find { there.key?(_1) } }
        raise BadList, "v1's saved cards aren't as expected: the last 4 digits or the brand weren't found. Tell Claude." unless last4 && brand

        @v1_cards = Source.rows("SELECT id, user_id, payment_method_id, active, is_default, #{last4} AS last4, #{brand} AS brand, expiry_month, expiry_year " \
                                "FROM payment_methods WHERE payment_method_id IS NOT NULL").index_by { _1["payment_method_id"] }
        @to_move = SavedCards.to_move
        @logins = V1Import.where(v1_table: "users", v2_table: "users", v1_id: @to_move.keys).pluck(:v1_id, :v2_id).to_h
        # Locked, so a card someone is saving at this moment is either here already or replaces the moved one.
        @users = User.where(id: @logins.values).order(:id).lock.index_by(&:id)
        @own = PaymentCard.where(user_id: @users.keys).pluck(:user_id).to_set
        @there = PaymentCard.where(consent_id: @rows.filter_map { _1[:consent] }).pluck(:consent_id).to_set
        @customers = User.where(airwallex_customer_id: @rows.filter_map { _1[:customer] }).pluck(:airwallex_customer_id, :id).to_h
      end

      # The reason a row's card isn't written, :already_there, or nil when it is to be written.
      def why_not(row)
        return "ids_missing" unless row.values_at(:consent, :customer, :card).all?
        return :already_there if @there.include?(row[:consent])
        return "refused_by_airwallex" if row[:failure] || !YES.include?(row[:verified].to_s.downcase)
        return "country_not_given" unless row[:country]
        return "not_issued_in_singapore" unless Payments.card_allowed?(row[:country])

        v1 = @v1_cards[row[:card]] or return "card_not_in_v1"
        return "switched_off_in_v1" unless v1["active"]

        chosen = @to_move[v1["user_id"]]
        return "not_the_default_card" unless chosen && chosen["id"] == v1["id"]
        return "customer_not_the_same" unless row[:stripe_customer] && row[:stripe_customer] == chosen["customer_id"]

        user = @users[@logins[v1["user_id"]]] or return "login_not_moved"
        return "login_closed_in_v2" if Identity::Access.closed?(user)
        return "has_a_card_in_v2" if @own.include?(user.id) || @taken.include?(user.id)
        return "customer_of_another_login" unless @customers.fetch(row[:customer], user.id) == user.id

        "details_not_readable" unless v1["last4"].to_s.match?(/\A\d{4}\z/) && (1..12).cover?(v1["expiry_month"].to_i) && v1["expiry_year"].to_i > 2000
      end

      # The rows that make one card. The same Airwallex customer can't then go to a second login.
      def card(row)
        v1 = @v1_cards[row[:card]]
        user_id = @logins[v1["user_id"]]
        @customers[row[:customer]] = user_id
        { v1_id: v1["id"], customer: row[:customer],
          card: { id: SecureRandom.uuid, user_id:, consent_id: row[:consent], payment_method_id: row[:method], brand: v1["brand"].presence&.downcase,
                  last4: v1["last4"], expiry_month: v1["expiry_month"].to_i, expiry_year: v1["expiry_year"].to_i, status: "active",
                  issuer_country: row[:country].upcase, created_at: @now, updated_at: @now } }
      end

      # A login that opened "Your card" in v2 and saved none has an Airwallex customer of its own. The moved card
      # belongs to the customer in the list, so that one takes its place.
      def save(cards)
        return if cards.empty?

        cards.each { |each| User.where(id: each[:card][:user_id]).update_all(airwallex_customer_id: each[:customer], updated_at: @now) }
        PaymentCard.insert_all!(cards.pluck(:card))
        V1Import.insert_all!(cards.map { { v1_table: "payment_methods", v1_id: _1[:v1_id], v2_table: "payment_cards", v2_id: _1[:card][:id], created_at: @now } })
      end

      def notes(cards)
        today = @now.in_time_zone.to_date
        { "past_its_date_in_v1" => cards.count { |each| Date.new(*each[:card].values_at(:expiry_year, :expiry_month), -1) < today } }.reject { |_, n| n.zero? }
      end
    end
  end
end
