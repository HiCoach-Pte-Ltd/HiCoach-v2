module Import
  module V1
    # Before the night: asks Airwallex about each card in the list it sent back, the way Payments::SaveCard asks about a
    # card someone just saved, so a list that is wrong is found while there is time (docs/deploy/cutover.md). It only
    # asks. It writes nothing, here or at Airwallex, needs no copy of v1 and no import, and prints counts only.
    class CardsLookup
      LINES = {
        found: "found at Airwallex",
        not_found: "not found there",
        not_asked: "Airwallex couldn't be asked about, so run it again",
        customer: "belong to the customer in the list",
        chargeable: "may be charged without the person there",
        expired: "expired",
        country_missing: "Airwallex gives no country for the card",
        country_other: "Airwallex gives another country than the list",
        not_singapore: "not issued in Singapore, by Airwallex or by the list",
        ready: "ready (found, theirs, may be charged, not expired, issued in Singapore)"
      }.freeze

      class NoAirwallex < StandardError; end

      def self.call(list:, today: Time.current.in_time_zone.to_date)
        raise NoAirwallex, "This server has no Airwallex keys, so there is nobody to ask." unless Payments.on?

        rows = Cards.parse(list)
        wrong = Cards.ids_wrong(rows)
        asked = rows.reject { wrong[_1] }.uniq
        said = asked.flat_map { about(_1, today) }.tally
        [ "Airwallex's list, looked up in its #{Payments.gateway.env} account. Nothing was written.",
          "rows in the list: #{rows.size}. Compare this with the number Airwallex says it sent.",
          "rows with an id missing or not as expected, not asked about: #{rows.count { wrong[_1] }}",
          "cards asked about: #{asked.size}", *LINES.map { |key, words| "  #{words}: #{said.fetch(key, 0)}" } ].join("\n")
      end

      # What is true of one row, as keys of LINES.
      def self.about(row, today)
        consent = Payments.gateway.consent(row[:consent])
        countries = [ consent.issuer_country, row[:country] ].compact.map(&:upcase).uniq
        theirs = consent.customer_id == row[:customer]
        chargeable = consent.status == "VERIFIED" && consent.next_triggered_by == "merchant"
        dated = (1..12).cover?(consent.expiry_month) && consent.expiry_year.to_i > 2000
        expired = dated && Date.new(consent.expiry_year, consent.expiry_month, -1) < today
        singapore = countries.any? && countries.all? { Payments.card_allowed?(_1) }
        { found: true, customer: theirs, chargeable: chargeable, expired: expired, country_missing: consent.issuer_country.nil?,
          country_other: countries.many?, not_singapore: countries.any? && !singapore,
          ready: theirs && chargeable && dated && !expired && singapore }.select { |_, true_of_it| true_of_it }.keys
      rescue Payments::Unavailable => e
        [ e.status == 404 ? :not_found : :not_asked ]
      end
      private_class_method :about
    end
  end
end
