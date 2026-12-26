module PackageLinks
  # A coach's packages on their booking page (spec, "Buying a package from the coach's booking page"; Joshua, 21
  # Dec 2026: "its own button beside Book", "make it easy for people who want to buy a package"). Only the way
  # in: picking a package gives the signed-in login a package link of their own, as the coach would send them,
  # and its page is where it is bought (PackageLinks::Page, Packages::Buy). No price, fee or credit is worked
  # out here; each package is shown in the link page's own rows. States:
  #   none        nothing to buy: no package on offer, or the coach isn't taking bookings on the page
  #   signed_out  the packages; sign in to buy one
  #   own         the coach looking at their own packages
  #   stopped     HiCoach stopped this login booking (BookingStop), so it can't buy either
  #   closed      HiCoach is closed for a short while (Paused): picking one would be refused
  #   open        the packages, each with its button
  # Every sentence is written here; the page and the app show it as given.
  class Offered
    BUTTON = "Buy a package".freeze
    # The same on each package, whose name is the heading over it (Recommended: Claude's choice, 23 Dec 2026).
    SEE_BUTTON = "See package".freeze
    SIGN_IN_BUTTON = "Sign in to buy".freeze
    OPEN_LINE = "Choose a package to see it in full. Nothing is bought until you confirm on the next page.".freeze
    # Recommended: Claude's choice, 25 Dec 2026.
    CLOSED_LINE = "HiCoach is closed for a short while. You can buy a package once it is open again.".freeze
    OWN_LINE = "This is what students see on your booking page. They sign in and buy a package here.".freeze

    # title: "10 hours of tennis", with its price when another on the list has the same name. rows: the link page's,
    # less the title ([ "Price", "S$955 · S$95.50 an hour" ], [ "Use it by", "11 Dec 2027" ]); deal: the link page's,
    # for a package priced as a discount. button: "See package".
    Offer = Data.define(:id, :title, :rows, :deal, :button)

    attr_reader :coach

    def initialize(coach_profile, user, now:)
      @coach = coach_profile
      @user = user
      @now = now
    end

    def state
      @state ||= if packages.empty? then :none
      elsif @user.nil? then :signed_out
      elsif @user.id == @coach.user_id then :own
      elsif BookingStop.stopped?(@user) then :stopped
      elsif Paused.stops_buying?(@user) then :closed
      else :open
      end
    end

    # Whether the booking page shows "Buy a package": there is one this visitor could buy, once signed in.
    def button? = %i[signed_out open].include?(state)

    # Whether this login finds the package there, so it can be told to buy it again (not while HiCoach stopped it booking).
    def sells?(package) = state != :stopped && packages.include?(package)

    def coach_name = @coach.user.name
    def coach_first_name = Copy.first_name(coach_name)
    def coach_photo_url = @coach.photo_link
    def path = "/#{@coach.slug}/packages"
    def booking_path = "/#{@coach.slug}"
    def back_label = state == :own ? "Your booking page" : "Book #{coach_first_name}"
    def book_button = "Book a lesson with #{coach_first_name}"

    def title = "Packages with #{coach_name}"
    # The heading in the band: the button that led here.
    def heading = state == :own ? "Your packages" : BUTTON
    # Beside the coach's photo in the band (web/shared/_head).
    def about = coach_name
    def who_line = nil

    # The sentence above the packages, or in their place.
    def line
      { none: "#{coach_first_name} has no packages on offer right now.",
        signed_out: "Sign in to buy one, and you come back to this page.",
        own: OWN_LINE, stopped: Copy.refusal("account_stopped"), closed: CLOSED_LINE, open: OPEN_LINE }.fetch(state)
    end

    # The packages as the link page words them, by sport, then the smallest first.
    def offers
      @offers ||= begin
        pages = packages.map { [ _1, Page.new(PackageLink.new(coach_profile: @coach, package: _1), @user, now: @now) ] }
        same_name = pages.map { |_, page| page.package_title }.tally
        pages.map do |package, page|
          title = page.package_title
          title += ", #{Copy.money(package.price_cents)}" if same_name[title] > 1
          Offer.new(id: package.id, title: title, rows: page.rows.reject { |label, _| label == "Package" }, deal: page.deal, button: SEE_BUTTON)
        end
      end
    end

    # The link this login buys the package through: the open one it already has for it (one the coach sent, or one
    # made here before), else a new one that is theirs alone, as one the coach sent them. Raises Requests::Refused
    # (account_stopped, package_not_offered, or person_switched_off while either account is switched off).
    def link_for(package_id)
      Identity::Access.check_people!(@user, @coach.user)
      refuse("account_stopped") if state == :stopped
      package = (packages.find { _1.id == package_id.to_s } if state == :open) || refuse("package_not_offered")
      # One at a time for a login, so a double click doesn't make two links.
      @user.with_lock do
        mine = @coach.package_links.where(package: package, payer: @user, cancelled_at: nil).includes(:package_purchases).order(:created_at)
        mine.find { !_1.bought? } || PackageLink.create!(coach_profile: @coach, package: package, payer: @user, from_booking_page: true)
      end
    end

    private

    # On offer, in a sport the page takes bookings for, while it takes bookings at all.
    def packages
      @packages ||= if Identity::Access.bookable?(@coach) && Requests::Book.open?(@coach)
        sports = Requests::Book.coach_sports(@coach).map(&:sport_id)
        @coach.packages.where(status: "active", sport_id: sports).includes(:sport).select(&:on_sale?)
              .sort_by { [ _1.sport.name, _1.hours, _1.price_cents ] }
      else
        []
      end
    end

    def refuse(code)
      raise Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
