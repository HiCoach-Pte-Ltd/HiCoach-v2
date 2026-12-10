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
        upfront_line: (Copy.refusal("package_upfront") unless upfront_allowed?) }
    end

    # What a package would say before it is saved. With id: one of the coach's packages with these
    # changes; without: a new one. Nothing is written.
    def preview(params)
      package = params[:id].present? ? changed(find(params[:id]), params) : built(params)
      shown(package).slice(:title, :price_line, :terms_line, :receive_line)
                    .merge(PriceAdvice.package(package.price_cents, package.hours))
    end

    # {sport_id, hours, price_cents, expiry_weeks, payout}. The sport can be left out by a coach who
    # teaches one; the weeks default to 52 and the payout to "per_lesson". Returns call.
    def create!(params)
      CoachLock.with(@coach) do
        refuse("package_limit") if @coach.packages.kept.count >= LIMIT

        built(params).save!
      end
      call
    end

    # {price_cents, expiry_weeks, payout, status}, each optional; status is "active" or "paused".
    def update!(id, params)
      CoachLock.with(@coach) { changed(find(id), params).save! }
      call
    end

    # Deleting: it can't be bought again. Credit already bought from it stays.
    def remove!(id)
      CoachLock.with(@coach) { find(id).update!(status: "deleted") }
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

      package = @coach.packages.new(sport: read_sport(params[:sport_id]), hours: hours, price_cents: read_price(params[:price_cents], hours),
                                    expiry_weeks: Package::DEFAULT_EXPIRY_WEEKS, payout: "per_lesson")
      changed(package, params.slice(:expiry_weeks, :payout))
    end

    # The package with the changes asked for, not saved. Its sport and hours stay as they are.
    def changed(package, params)
      refuse("package_fixed") if differs?(params[:sport_id], package.sport_id) || differs?(whole(params[:hours]) || params[:hours], package.hours)

      package.price_cents = read_price(params[:price_cents], package.hours) if given?(params, :price_cents)
      package.expiry_weeks = read_weeks(params[:expiry_weeks]) if given?(params, :expiry_weeks)
      package.payout = read_payout(params[:payout], package) if given?(params, :payout)
      package.status = read_status(params[:status]) if given?(params, :status)
      package
    end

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
        price_cents: package.price_cents, expiry_weeks: package.expiry_weeks, payout: package.payout, status: package.status,
        title: Copy.package_title(package.hours, package.sport.name),
        price_line: price_line(package), terms_line: terms_line(package), receive_line: receive_line(package) }
    end

    # "S$900 · S$90 an hour, S$10 less than your rate".
    def price_line(package)
      an_hour = (package.price_cents.to_f / package.hours).round
      rate = coach_sports.find { _1.sport_id == package.sport_id }&.hourly_rate_cents
      beside = if rate.nil? then nil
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
    def receive_line(package)
      fee = Fees.package_fee_cents(package.price_cents, package.hours)
      receives = package.price_cents - fee
      start = "You receive #{Copy.money(receives)} after the #{Copy.money(fee)} fee (#{Fees::PACKAGE_RULE})"
      return "#{start}, when a student buys it." if package.upfront?

      an_hour, left_over = receives.divmod(package.hours)
      "#{start}: #{'about ' if left_over.positive?}#{Copy.money(an_hour)} for each hour a student uses."
    end

    def refuse(code)
      raise ::Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
