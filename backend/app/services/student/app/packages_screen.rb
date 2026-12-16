module Student
  module App
    # "Your packages" in the app: the login's credit and packages with each coach, as the coach cards on
    # hicoach.app/home write them (Student::Home), with the switch for each package's auto-renew (spec,
    # "Lesson packages", "Auto-renew"). Only the coaches the login has credit or a package with are listed.
    class PackagesScreen
      TITLE = "Your packages".freeze
      PATH = "/api/v1/student/packages".freeze
      # Recommended: Claude's choice, 16 Dec 2026.
      NONE_LINE = "You have no packages or credit yet.".freeze

      def initialize(user, now:)
        @user = user
        @now = now
      end

      def call
        coaches = Student::Home.new(@user, now: @now).coaches.filter_map { coach(_1) }
        { title: TITLE, coaches: coaches, none_line: (NONE_LINE if coaches.empty?) }
      end

      # hicoach.app's card page, which comes back to the home page; nil while payments are off, as that page is.
      def self.card_url = (WebAddress.url("account/card?#{{ return_to: '/home' }.to_query}") if Payments.on?)

      private

      def coach(card)
        return if card.credit_lines.empty? && card.renewals.empty?

        { name: card.name, first_name: card.first_name, photo_url: card.photo_url,
          credit_lines: card.credit_lines, packages: card.renewals.map { package(_1) } }
      end

      # api_path: POST it to turn auto-renew off or on; nil while a card is needed first, which web_url adds.
      # renew_now_line: what turning it on does when that buys the next package at once (Packages::Renew), said
      # before the switch is touched; else nil (Recommended: Claude's choice, 16 Dec 2026).
      def package(renewal)
        card_first = !renewal.post
        { id: renewal.id, line: renewal.line, button: renewal.button, auto_renew: renewal.renews,
          renew_now_line: (renew_now_line(renewal.id) unless renewal.renews || card_first),
          api_path: ("#{PATH}/#{renewal.id}/auto_renew_#{renewal.renews ? 'off' : 'on'}" unless card_first),
          web_url: (self.class.card_url if card_first) }
      end

      # "Turning this on buys the next package now: S$955 from your card."
      # shortcut: one more read of the purchase for each package that is off; a login has a handful at most.
      def renew_now_line(id)
        cents = Packages::Renew.new(PackagePurchase.find(id), now: @now).price_now_cents
        "Turning this on buys the next package now: #{Copy.money(cents)} from your card." if cents
      end
    end
  end
end
