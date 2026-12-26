module Coach
  # The packages a coach offers (spec, "Lesson packages" and "Package money"): hours of one sport
  # for one price, how many weeks the credit lasts once bought, and "Paid upfront" or "Paid per
  # lesson". The coach adds one, changes its price, expiry or payout, pauses it and deletes it. A
  # change reaches later purchases only: credit already bought is a CreditBatch of its own.
  #
  # "Paid upfront" is for a coach HiCoach has verified, or one with a completed package: a student
  # has used every hour of credit they bought in one go.
  class Packages
    # The most packages a coach can have on offer or paused.
    LIMIT = 20

    # A discount sets the price, so there is no price to suggest in its place.
    NO_ADVICE = { advice_line: nil, suggested_cents: nil, use_label: nil }.freeze

    # Whether the coach may offer "Paid upfront" (spec, "Package money").
    def self.upfront_allowed?(coach_profile) = new(coach_profile).send(:upfront_allowed?)

    def initialize(coach_profile, now: Time.current)
      @coach = coach_profile
      @now = now
    end

    def call
      { packages: kept.map { shown(_1) },
        links: PackageLinks.new(@coach, now: @now).call,
        sports: coach_sports.map { { sport_id: _1.sport_id, name: _1.sport.name, hourly_rate_cents: _1.hourly_rate_cents } },
        hours_choices: Package::HOURS_CHOICES,
        expiry_weeks: Package::DEFAULT_EXPIRY_WEEKS,
        upfront_allowed: upfront_allowed?,
        upfront_line: (Copy.refusal("package_upfront") unless upfront_allowed?),
        get_checked: (GetChecked.for(@coach) unless upfront_allowed?),
        # Whether the package's screen says what its changes do to packages that renew: not while staff have renewals off.
        renewals_on: RenewalSwitch.on? }
    end

    # What a package would say before it is saved. With id: one of the coach's packages with these
    # changes; without: a new one. Nothing is written.
    def preview(params)
      package = params[:id].present? ? changed(find(params[:id]), params) : built(params)
      shown(package).slice(:title, :price_cents, :discount_percent, :discount_line, :price_line, :terms_line, :receive_line).merge(shown: package.price_cents.to_s)
                    .merge(package.discounted? ? NO_ADVICE : PriceAdvice.package(package.price_cents, package.hours))
    end

    # {sport_id, hours, price_cents or discount_percent, expiry_weeks, payout}. The sport can be left
    # out by a coach who teaches one; the weeks default to 52 and the payout to "per_lesson". With
    # discount_percent the price is the sport's hourly rate times the hours, less that percentage,
    # rounded up to the whole dollar, and it follows the rate (Package.follow_rate!). shown: preview's, so that the
    # price is the one the coach read. Returns call.
    def create!(params)
      CoachLock.with(@coach) do
        refuse("package_limit") if @coach.packages.kept.count >= LIMIT

        built(params).save!
      end
      call
    end

    # {price_cents or discount_percent, expiry_weeks, payout, status, shown}, each optional; status is
    # "active" or "paused". A price typed without a discount ends the discount.
    def update!(id, params)
      CoachLock.with(@coach) { changed(find(id), params).save! }
      call
    end

    # Deleting: it can't be bought again. Credit already bought from it stays.
    def remove!(id)
      # Deleted already (a second press after a lost answer) answers the same.
      CoachLock.with(@coach) { find(id).update!(status: "deleted") } unless @coach.packages.exists?(id: id.to_s, status: "deleted")
      call
    end

    private

    def kept
      @coach.packages.kept.includes(:sport).sort_by { [ _1.sport.name.downcase, _1.hours, _1.price_cents, _1.created_at ] }
    end

    def coach_sports
      @coach_sports ||= @coach.coach_sports.includes(:sport).sort_by(&:created_at)
    end

    def find(id)
      @coach.packages.kept.includes(:sport).find_by(id: id.to_s) ||
        raise(::Requests::Refused.new("not_found", "That isn't one of your packages."))
    end

    def built(params)
      hours = whole(params[:hours])
      refuse("package_hours") unless hours && Package::HOURS.cover?(hours)

      package = @coach.packages.new(sport: read_sport(params[:sport_id]), hours: hours,
                                    expiry_weeks: Package::DEFAULT_EXPIRY_WEEKS, payout: "per_lesson")
      # Neither a price nor a discount: refused as a missing price.
      price(package, params) || read_price(nil, hours)
      changed(package, params.slice(:expiry_weeks, :payout))
    end

    # The package with the changes asked for, not saved. Its sport and hours stay as they are.
    def changed(package, params)
      refuse("package_fixed") if differs?(params[:sport_id], package.sport_id) || differs?(whole(params[:hours]) || params[:hours], package.hours)

      price(package, params)
      package.expiry_weeks = read_weeks(params[:expiry_weeks]) if given?(params, :expiry_weeks)
      package.payout = read_payout(params[:payout], package) if given?(params, :payout)
      package.status = read_status(params[:status]) if given?(params, :status)
      package
    end

    # Sets the package's price from a discount or a typed price, whichever was given; nil for neither.
    def price(package, params)
      if given?(params, :discount_percent)
        percent = whole(params[:discount_percent])
        refuse("package_discount") unless percent && Package::DISCOUNTS.cover?(percent)
        refuse("package_discount_rate") unless (rate = rate_cents(package))

        cents = Package.discounted_price_cents(rate, package.hours, percent)
        min = Package.min_price_cents(package.hours)
        raise ::Requests::Refused.new("package_price", Copy.package_discount_too_big(min)) if cents < min

        # The price follows the rate, which another phone may have changed since the summary (preview).
        Shown.check!(params[:shown]&.to_s, cents.to_s, Copy.refusal("package_does_other"))

        package.discount_percent = percent
        package.price_cents = cents
      elsif given?(params, :price_cents)
        package.discount_percent = nil
        package.price_cents = read_price(params[:price_cents], package.hours)
      end
    end

    def rate_cents(package) = coach_sports.find { _1.sport_id == package.sport_id }&.hourly_rate_cents

    def given?(params, key) = !params[key].nil? && params[key] != ""

    def differs?(value, current) = value.present? && value.to_s != current.to_s

    def read_sport(id)
      taught = id.present? ? coach_sports.find { _1.sport_id == id.to_s } : (coach_sports.first if coach_sports.one?)
      taught&.sport || refuse("package_sport")
    end

    def read_price(value, hours)
      cents = whole(value)
      min, max = Package.min_price_cents(hours), Package.max_price_cents(hours)
      raise ::Requests::Refused.new("package_price", Copy.package_price(min, max)) unless cents && (min..max).cover?(cents)

      cents
    end

    def read_weeks(value)
      weeks = whole(value)
      refuse("package_expiry") unless weeks && Package::EXPIRY_WEEKS.cover?(weeks)
      weeks
    end

    # A package already paid upfront can stay so.
    def read_payout(value, package)
      refuse("package_payout") unless Package::PAYOUTS.include?(value.to_s)
      refuse("package_upfront") if value.to_s == "upfront" && !(upfront_allowed? || package.payout_was == "upfront")
      value.to_s
    end

    def read_status(value)
      refuse("package_status") unless %w[active paused].include?(value.to_s)
      value.to_s
    end

    def whole(value)
      value.is_a?(Integer) ? value : Integer(value.to_s, 10, exception: false)
    end

    def upfront_allowed?
      return @upfront_allowed if defined?(@upfront_allowed)

      @upfront_allowed = @coach.verified? || package_completed?
    end

    # A package counts as completed once all its credits have been used (spec, "Package money").
    def package_completed?
      used = "SELECT COALESCE(SUM(credit_uses.minutes), 0) FROM credit_uses " \
             "WHERE credit_uses.credit_batch_id = credit_batches.id AND credit_uses.status = 'used'"
      CreditBatch.where(coach_profile_id: @coach.id, source: "package").where("credit_batches.minutes <= (#{used})").exists?
    end

    def shown(package)
      { id: package.id, sport_id: package.sport_id, sport: package.sport.name, hours: package.hours,
        price_cents: package.price_cents, discount_percent: package.discount_percent, discount_line: discount_line(package),
        expiry_weeks: package.expiry_weeks, payout: package.payout, status: package.status,
        title: Copy.package_title(package.hours, package.sport.name),
        price_line: price_line(package), terms_line: terms_line(package), receive_line: receive_line(package) }
    end

    # "10% off S$1,000 (10 hours at your S$100 rate). It follows your rate if you change it."
    def discount_line(package)
      return unless package.discounted? && (rate = rate_cents(package))

      "#{package.discount_percent}% off #{Copy.money(rate * package.hours)} (#{package.hours} hours at your " \
        "#{Copy.money(rate)} rate). It follows your rate if you change it."
    end

    # "S$900 · S$90 an hour, S$10 less than your rate", or "..., 10% off your rate" for a discount.
    def price_line(package)
      an_hour = (package.price_cents.to_f / package.hours).round
      rate = rate_cents(package)
      beside = if rate.nil? then nil
      elsif package.discounted? then "#{package.discount_percent}% off your rate"
      elsif an_hour < rate then "#{Copy.money(rate - an_hour)} less than your rate"
      elsif an_hour > rate then "#{Copy.money(an_hour - rate)} more than your rate"
      else "the same as your rate"
      end
      "#{Copy.money(package.price_cents)} · #{[ "#{Copy.money(an_hour)} an hour", beside ].compact.join(', ')}"
    end

    def terms_line(package)
      "Credit lasts #{package.expiry_weeks} weeks · #{package.upfront? ? 'Paid upfront' : 'Paid per lesson'}"
    end

    # What reaches the coach's wallet: the price minus the package fee, taken once. Paid per lesson,
    # each hour's value is rounded down to the cent and the cents left over go on the last hour.
    #
    # For a purchase made now, so at the fee in force now. A package from before a fee change whose price
    # the fee now passes can't be bought (Package#on_sale?), and this line says so in place of the sum.
    def receive_line(package)
      now = Fees.now
      fee = now.package_fee_cents(package.price_cents, package.hours)
      if package.under_its_fee?
        return "HiCoach's fee on this package is now #{Copy.money(fee)} (#{now.package_rule}), more than its price, so students " \
               "can't buy it. Set a price of #{Copy.money(Package.min_price_cents(package.hours))} or more."
      end

      receives = package.price_cents - fee
      start = "You receive #{Copy.money(receives)} after the #{Copy.money(fee)} fee (#{now.package_rule})"
      return "#{start}, when a student buys it." if package.upfront?

      an_hour, left_over = receives.divmod(package.hours)
      "#{start}: #{'about ' if left_over.positive?}#{Copy.money(an_hour)} for each hour a student uses."
    end

    def refuse(code)
      raise ::Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
