module Student
  module App
    # "Your packages" in the app: the login's credit and packages with each coach, as the coach cards on
    # hicoach.app/home write them (Student::Home), with the switch for each package's auto-renew (spec,
    # "Lesson packages", "Auto-renew"). Only the coaches the login has credit or a package with are listed.
    class PackagesScreen
      TITLE = "Your packages".freeze
      PATH = "/api/v1/student/packages".freeze
      # Recommended: Claude's choice, 16 Dec 2026.
      NONE_LINE = "No packages or credit yet".freeze
      # For someone whose credit is all booked, used or past its last day. Recommended: Claude's choice, 23 Dec 2026.
      NONE_LEFT_LINE = "No credit left to book with".freeze

      def initialize(user, now:)
        @user = user
        @now = now
      end

      def call
        agenda = Agenda.new(@user, now: @now)
        home = Student::Home.new(@user, now: @now)
        theirs = agenda.coaches
        coaches = theirs.filter_map { coach(_1, agenda, home.renewals(_1)) }
        { title: TITLE, coaches: coaches, none_line: (none_line if coaches.empty?), next: coaches.empty? ? next_steps(theirs) : [] }
      end

      # hicoach.app's card page, which comes back to the home page; nil while payments are off, as that page is.
      def self.card_url = (WebAddress.url("account/card?#{{ return_to: '/home' }.to_query}") if Payments.on?)

      private

      def none_line = CreditBatch.exists?(payer: @user) ? NONE_LEFT_LINE : NONE_LINE

      # With none, the way on (docs/brand.md, "No dead ends"), each with the app's screen it opens: the packages of
      # their coaches who have some on offer; else booking their coaches; else Find a coach.
      # Recommended: Claude's choice, 23 Dec 2026.
      def next_steps(coaches)
        return [ { label: Explore::Words::TITLE, address: "/my/find" } ] if coaches.empty?

        offered = coaches.map { PackageLinks::Offered.new(_1, @user, now: @now) }
        selling = offered.select(&:button?)
        return selling.map { { label: _1.title, address: "/my/coaches/#{_1.coach.slug}/packages" } } if selling.any?

        offered.map { { label: _1.book_button, address: "/my/coaches/#{_1.coach.slug}/book" } }
      end

      def coach(coach, agenda, renewals)
        return if agenda.credit_lines(coach).empty? && renewals.empty?

        name = coach.user.name
        { name: name, first_name: Copy.first_name(name), photo_url: coach.photo_link,
          credit_lines: [ *agenda.coach_credit_lines(coach), *agenda.kept_credit_line(coach) ], packages: renewals.map { package(_1) } }
      end

      # api_path: POST it to turn auto-renew off or on; nil while a card is needed first, which web_url adds.
      # renew_now_line: what turning it on does when that buys the next package at once (Packages::Renew), said
      # before the switch is touched; else nil (Recommended: Claude's choice, 16 Dec 2026). shown_cents is the price
      # in that line and on the button: the app sends it back, and nothing is bought once it isn't the price.
      def package(renewal)
        card_first = !renewal.post
        { id: renewal.id, line: renewal.line, button: renewal.button_line, auto_renew: renewal.renews,
          renew_now_line: renewal.now_line, shown_cents: renewal.now_cents,
          api_path: ("#{PATH}/#{renewal.id}/auto_renew_#{renewal.renews ? 'off' : 'on'}" unless card_first),
          web_url: (self.class.card_url if card_first) }
      end
    end
  end
end
