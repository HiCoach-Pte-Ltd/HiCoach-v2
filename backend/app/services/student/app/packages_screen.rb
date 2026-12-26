module Student
  module App
    # "Your packages" in the app: the login's credit and packages with each coach, as the coach cards on
    # hicoach.app/home write them (Student::Home), with the switch for each package's auto-renew (spec,
    # "Lesson packages", "Auto-renew"). Only the coaches the login has credit or a package with are listed, and those whose
    # unused credit went because the payer's bank took back the payment for the package (taken_line), or whose package
    # was to renew and stopped (Home#stopped_lines).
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
        coaches = theirs.filter_map { coach(_1, agenda, home.renewals(_1), home.stopped_lines(_1)) }
        none = theirs.none? { agenda.credit_lines(_1).any? } && coaches.all? { _1[:packages].empty? }
        { title: TITLE, coaches: coaches, none_line: (none_line if none), next: none ? next_steps(theirs) : [] }
      end

      # Whether the page says why unused credit with this coach can't be booked, so Home links to it (App::Home).
      def taken?(coach) = taken.fetch(coach.id, 0).positive?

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

      def coach(coach, agenda, renewals, stopped)
        taken = taken_line(coach)
        return if agenda.credit_lines(coach).empty? && renewals.empty? && taken.nil? && stopped.empty?

        name = coach.user.name
        { name: name, first_name: Copy.first_name(name), photo_url: coach.photo_link,
          credit_lines: [ *agenda.coach_credit_lines(coach), *taken, *stopped ], packages: renewals.map { package(_1) } }
      end

      # Why a package's unused credit is gone (Packages::Chargeback), in the words of Your card (UnpaidCharge#why), until
      # the last day it had. Recommended: Claude's choice, 24 Dec 2026.
      def taken_line(coach)
        minutes = taken.fetch(coach.id, 0)
        "Your #{Copy.duration(minutes)} of unused credit can't be booked: your bank took back the payment for the package." if minutes.positive?
      end

      # { coach id => the minutes }, read once for every coach. An hour of the package that came back for 4 weeks goes
      # with it (Packages::Kept).
      def taken
        @taken ||= CreditBatch.where(payer: @user).bookable(Credits.today(@now)).where("paid_back_minutes > 0")
                              .includes(package_purchase: :card_disputes, kept_from: :card_disputes)
                              .group_by(&:coach_profile_id).transform_values { |batches| batches.sum { taken_minutes(_1) } }
      end

      # Not what went back to the card as money (Packages::PayBack), which paid_back_minutes counts too.
      def taken_minutes(batch)
        purchase = batch.package_purchase || batch.kept_from
        return 0 unless purchase&.package?

        disputes = purchase.card_disputes.select { ::Packages::Chargeback.taking?(_1) }
        return 0 if disputes.empty?

        batch.kept_from ? ::Packages::Kept.bank_minutes(batch) : disputes.sum(&:credit_minutes)
      end

      # api_path: POST it to turn auto-renew off or on; nil while a card is needed first, which web_url adds.
      # renew_now_line: what turning it on does when that buys the next package at once (Packages::Renew), said
      # before the switch is touched; else nil (Recommended: Claude's choice, 16 Dec 2026). shown_cents is the price
      # in that line and on the button: the app sends it back, and nothing is bought once it isn't the price. shown is
      # the same of what the packages bought right after that one take.
      def package(renewal)
        card_first = !renewal.post
        { id: renewal.id, line: renewal.line, button: renewal.button_line, auto_renew: renewal.renews,
          renew_now_line: renewal.now_line, shown_cents: renewal.now_cents, shown: renewal.shown,
          api_path: ("#{PATH}/#{renewal.id}/auto_renew_#{renewal.renews ? 'off' : 'on'}" unless card_first),
          web_url: (self.class.card_url if card_first) }
      end
    end
  end
end
