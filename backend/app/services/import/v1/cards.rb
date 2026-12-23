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
    # A rehearsal only takes a dry run, so no real card can be charged from there.
    #
    # Nothing a row holds may reach a log. Postgres writes a statement that fails into its own log, and the row that
    # broke a rule beside it. So both tables are locked, everything a rule could refuse is checked first, and the
    # list's values travel beside the SQL, never inside it.
    #
    # Left out, with the reason code it counts:
    #   ids_missing                    a row without a consent, a customer or a card
    #   ids_not_as_expected            one of Airwallex's ids has another shape, or is shorter than the list's others:
    #                                  cut short, or with a hidden character in it
    #   list_disagrees                 two columns, or two rows of the same card, say different things
    #   consent_on_two_cards           one consent for two cards
    #   said_before                    the same row again
    #   refused_by_airwallex           Airwallex gives a reason it failed, or doesn't say it is verified
    #   country_not_given, not_issued_in_singapore
    #   card_not_in_v1                 Stripe has a card v1 doesn't
    #   switched_off_in_v1, not_the_default_card   findings 9.13: only the default card that is still on moves
    #   customer_not_the_same          the list and v1 name different Stripe customers for the card
    #   login_not_moved, login_closed_in_v2
    #   has_a_card_in_v2               the person saved one in v2: theirs stands
    #   customer_of_another_login      v2 has that Airwallex customer on another login
    #   details_not_readable           v1's last 4 digits or expiry aren't what v2 can keep
    #   past_its_date_in_v1            its owner is asked for a new card like anyone whose card didn't move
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
      # How Airwallex's ids begin; then letters, digits and _ only.
      IDS = { consent: /\Acst_\w{6,76}\z/, customer: /\Acus_\w{6,76}\z/, method: /\Amtd_\w{6,76}\z/ }.freeze
      # The findings don't name these two columns of payment_methods: the names they may have.
      LAST4 = %w[last_4 last4 last_four card_last4].freeze
      BRAND = %w[brand card_brand card_type].freeze

      Result = Data.define(:wrote, :rows, :written, :joined, :skipped, :after) do
        def to_s
          [ "v1 saved cards: #{wrote ? 'written to v2.' : 'dry run. Nothing was written to v2.'}", "",
            "cards in Airwallex's list: #{rows}, #{written} #{wrote ? 'written to v2' : 'would be written to v2'}, #{joined} already in v2, #{skipped.values.sum} left out",
            *skipped.sort.map { |reason, count| "  left out, #{reason}: #{count}" }, *after ].join("\n")
        end
      end

      # list: the CSV's text.
      def self.call(list:, write: false)
        raise NothingImported, "v2 holds no import from v1, so there is nobody to give a card to. Run v1:import first." unless V1Import.exists?

        ContactScrub.check_no_rehearsal! if write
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

      # The list's rows as { consent:, customer:, ... }; disagrees: is there when two columns of one kind differ.
      def self.parse(list)
        text = list.dup.force_encoding(Encoding::UTF_8).delete_prefix("\uFEFF")
        raise BadList, "The list isn't plain text (UTF-8), so nothing was read." unless text.valid_encoding?

        heading, *lines = text.lines.each_with_index.reject { |line, _| line.strip.empty? }
        raise BadList, "The list is empty." unless heading
        unless text.end_with?("\n")
          raise BadList, "The last line doesn't end, so the list may be cut short. Nothing was read. Compare its rows with what Airwallex says it sent."
        end

        names = fields(*heading).map { _1.downcase.tr("_", " ").squish }
        places = HEADINGS.transform_values { |known| names.each_index.select { known.include?(names[_1]) } }
        missing = places.select { |_, found| found.empty? }.keys.map { "\"#{HEADINGS[_1].first}\"" }
        raise BadList, "The list has no column called #{missing.to_sentence}. Nothing was read." if missing.any?

        lines.map do |line, index|
          values = fields(line, index)
          raise BadList, "Line #{index + 1} has #{values.size} columns and the headings have #{names.size}. Nothing was read." unless values.size == names.size

          said = places.transform_values { |found| found.map { values[_1].then { |value| value unless NONE.include?(value.downcase) } }.uniq }
          said.transform_values(&:first).merge({ disagrees: said.values.any?(&:many?) || nil }.compact)
        end
      end

      # The rows whose ids can be sent to Airwallex and kept: none is missing, of another shape or cut short.
      def self.ids_wrong(rows)
        usual = IDS.keys.index_with { |kind| rows.filter_map { _1[kind]&.length }.tally.max_by { |length, count| [ count, -length ] }&.first }
        rows.to_h do |row|
          wrong = "ids_missing" unless row.values_at(:consent, :customer, :card).all?
          wrong ||= "ids_not_as_expected" if IDS.any? { |kind, shape| row[kind] && (!row[kind].match?(shape) || row[kind].length < usual[kind]) }
          [ row, wrong ]
        end
      end

      # One line of a CSV file: fields between commas, any of them in double quotes.
      FIELD = /\G(?:\s*"((?:[^"]|"")*)"\s*|([^,"]*)),/
      def self.fields(line, index)
        ended = "#{line.chomp},"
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
        ApplicationRecord.connection.execute("LOCK TABLE users, payment_cards IN SHARE ROW EXCLUSIVE MODE")
        read_v1
        read_list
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
                   skipped: counts.except(:written, :already_there), after: SavedCards.in_v2(@to_move))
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
        # The tables are locked, so nobody saves a card or changes a customer until this is done. All of them are read, so
        # that no id of the list is written into a query. shortcut: fine for some thousands of cards.
        @users = User.where(id: @logins.values).index_by(&:id)
        @own = PaymentCard.where(user_id: @users.keys).pluck(:user_id).to_set
        @there = PaymentCard.pluck(:consent_id).to_set
        @customers = User.where.not(airwallex_customer_id: nil).pluck(:airwallex_customer_id, :id).to_h
      end

      def read_list
        @wrong = self.class.ids_wrong(@rows)
        @of_card = @rows.group_by { _1[:card] }
        @cards_of_consent = @rows.group_by { _1[:consent] }.transform_values { |rows| rows.pluck(:card).uniq.size }
        @seen = Set.new
      end

      # The reason a row's card isn't written, :already_there, or nil when it is to be written.
      def why_not(row)
        return @wrong[row] if @wrong[row]
        return "list_disagrees" if row[:disagrees] || @of_card[row[:card]].uniq.many?
        return "consent_on_two_cards" if @cards_of_consent[row[:consent]] > 1
        return "said_before" unless @seen.add?(row[:card])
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

        return "details_not_readable" unless v1["last4"].to_s.match?(/\A\d{4}\z/) && (1..12).cover?(v1["expiry_month"].to_i) && (2001..2100).cover?(v1["expiry_year"].to_i)

        "past_its_date_in_v1" if SavedCards.expired?(v1, @now.in_time_zone.to_date)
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

        write(CUSTOMERS, cards.map { { user_id: _1[:card][:user_id], customer: _1[:customer] } })
        write(CARDS, cards.pluck(:card))
        V1Import.insert_all!(cards.map { { v1_table: "payment_methods", v1_id: _1[:v1_id], v2_table: "payment_cards", v2_id: _1[:card][:id], created_at: @now } })
      end

      CUSTOMERS = <<~SQL.freeze
        UPDATE users SET airwallex_customer_id = c.customer, updated_at = clock_timestamp() AT TIME ZONE 'UTC'
        FROM jsonb_to_recordset($1::jsonb) AS c(user_id uuid, customer text) WHERE users.id = c.user_id
      SQL
      CARDS = <<~SQL.freeze
        INSERT INTO payment_cards (id, user_id, consent_id, payment_method_id, brand, last4, expiry_month, expiry_year, status, issuer_country, created_at, updated_at)
        SELECT id, user_id, consent_id, payment_method_id, brand, last4, expiry_month, expiry_year, status, issuer_country, created_at, updated_at
        FROM jsonb_populate_recordset(NULL::payment_cards, $1::jsonb)
      SQL

      # rows go beside the SQL as one value.
      def write(sql, rows)
        ApplicationRecord.connection.exec_query(sql, "v1 cards", [ ActiveRecord::Relation::QueryAttribute.new("rows", rows.to_json, ActiveRecord::Type::String.new) ])
      end
    end
  end
end
