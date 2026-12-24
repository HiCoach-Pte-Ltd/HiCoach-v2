module Coach
  # The coach's own promo codes (spec, "Promo codes"; slice 11, piece 12): the coach makes a code, sees how
  # often it was used and stops it. The coach bears the discount, and HiCoach's fee is worked out on the price
  # after it. Every sentence on the screen is written here; the app shows it as given.
  class PromoCodes
    # The most codes a coach can have running.
    LIMIT = 20
    AMOUNT_CENTS = (100..100_000)
    # The order of the list: running codes come first (those with a use left before those without), and what is over last.
    STATES = %w[running ended stopped].freeze
    # What the coach chooses for a code, besides its word.
    TERMS = %w[percent_off amount_off_cents packages weekly_weeks new_students_only max_uses ends_on].freeze
    DAY = /\A\d{4}-\d{2}-\d{2}\z/

    TITLE = "Promo codes".freeze
    INTRO = "A code takes a percentage or an amount off for a student who types it when they book from your page. " \
            "The discount comes out of what you earn, and HiCoach's fee is worked out on the price after it. " \
            "Each student can use a code once. A code doesn't work on lesson links or group classes.".freeze
    EMPTY_LINE = "No codes yet.".freeze
    FORM = {
      title: "New code", code_label: "Code", code_hint: "4 to 20 letters and digits. Students can type it in any case.",
      kind_label: "Discount",
      kinds: [ { value: "percent", label: "A percentage off", value_label: "Percentage" },
               { value: "amount", label: "An amount off", value_label: "Amount in S$" } ],
      covers_label: "Works on",
      covers: [ { packages: false, label: "Lessons only" }, { packages: true, label: "Lessons and packages" } ],
      weekly_label: "On a weekly lesson",
      weekly: [ { value: "first", label: "The first lesson only" }, { value: "every", label: "Every lesson" },
                { value: "weeks", label: "A set number of weeks" } ],
      weeks_label: "Number of weeks", most_weeks: ::PromoCodes::MOST_WEEKS,
      new_students_label: "New students only", new_students_hint: "For people who aren't on your Students list yet.",
      max_uses_label: "Most uses in total (optional)", ends_on_label: "Last day it can be typed (optional)",
      save_label: "Save code"
    }.freeze
    STOP = { label: "Stop code", yes: "Stop code", no: "Keep it",
             line: "Nobody can type it from then on. It stays on lessons and packages already booked with it." }.freeze

    def initialize(coach_profile, now: Time.current)
      @coach = coach_profile
      @now = now
    end

    def call
      codes = @coach.promo_codes.order(created_at: :desc).to_a
      used = PromoCodeUse.counted.where(promo_code_id: codes.map(&:id)).group(:promo_code_id).count
      { title: TITLE, intro_line: INTRO, empty_line: EMPTY_LINE, add_label: FORM[:title],
        codes: in_order(codes, used).map { shown(_1, used.fetch(_1.id, 0)) },
        form: FORM, stop: STOP }
    end

    # What a discount would bring, as the coach types it: {discount_line, receive_line}. Nothing is written.
    def preview(params)
      code = PromoCode.new(coach_profile: @coach, **discount(params))
      { discount_line: code.discount_words, receive_line: receive_line(code) }
    end

    # {code, percent_off or amount_off_cents, packages, weekly ("first", "every" or "weeks"), weeks,
    # new_students_only, max_uses, ends_on}. Returns call.
    def create!(params)
      CoachLock.with(@coach) do
        running = @coach.promo_codes.running(today)
        code = built(params)
        # Made already with the same terms (a second press after a lost answer): that code is the answer.
        next if running.find_by(code: code.code)&.slice(*TERMS) == code.slice(*TERMS)

        refuse("promo_limit") if running.count >= LIMIT
        refuse("promo_taken") if PromoCode.where(code: code.code, coach_profile_id: [ @coach.id, nil ]).exists?
        code.save!
      end
      call
    rescue ActiveRecord::RecordNotUnique
      refuse("promo_taken")
    end

    # Stopping: nobody can type it from now on. It stays on what was booked with it.
    def stop!(id)
      code = @coach.promo_codes.find_by(id: id.to_s) || refuse("promo_not_found", as: "not_found")
      ::PromoCodes.stop!(code, now: @now)
      call
    end

    private

    def today = @now.in_time_zone("Asia/Singapore").to_date

    def in_order(codes, used)
      codes.sort_by.with_index { |code, i| [ STATES.index(state_of(code)), spent?(code, used.fetch(code.id, 0)) ? 1 : 0, i ] }
    end

    def state_of(code)
      return "stopped" if code.stopped?

      code.ends_on && code.ends_on < today ? "ended" : "running"
    end

    def spent?(code, used) = code.max_uses.present? && used >= code.max_uses

    def shown(code, used)
      state = state_of(code)
      { id: code.id, code: code.code, discount_line: code.discount_words,
        covers_line: code.packages ? "Lessons and packages" : "Lessons only",
        lines: lines(code), used_line: used_line(code, used),
        receive_line: (receive_line(code) if state == "running" && !spent?(code, used)),
        state: state, state_line: state_line(code, state, used), can_stop: state == "running" }
    end

    def lines(code)
      weekly = case code.weekly_weeks
      when nil then "every lesson"
      when 1 then "the first lesson only"
      else "the first #{code.weekly_weeks} weeks"
      end
      [ "On a weekly lesson: #{weekly}", ("New students only" if code.new_students_only) ].compact
    end

    def used_line(code, used)
      return "Used #{used} of #{code.max_uses} #{'time'.pluralize(code.max_uses)}" if code.max_uses
      return "Not used yet" if used.zero?

      "Used #{used == 1 ? 'once' : "#{used} times"}"
    end

    # A code with every use taken is refused (PromoCodes::Uses.refuse_if_spent!), but it isn't over: a booking
    # cancelled free gives its use back.
    def state_line(code, state, used)
      return "Stopped on #{day(code.stopped_at)}" if state == "stopped"
      return "Ended on #{day(code.ends_on)}" if state == "ended"
      return "All its uses are taken" if spent?(code, used)

      code.ends_on ? "Can be typed until #{day(code.ends_on)}" : "Running"
    end

    # "Sun 31 Jan", or "5 Jan 2028" for a day more than half a year away.
    def day(value)
      date = value.in_time_zone("Asia/Singapore").to_date
      (date - today).abs < 183 ? Copy.day(date) : Copy.day_year(date)
    end

    # What a 1-hour lesson at the coach's rate brings with the code, as the price advice says it. With
    # several sports it is the first one's; nil for a coach with no rate yet.
    def receive_line(code)
      @sports ||= @coach.coach_sports.includes(:sport).to_a
      first = @sports.select(&:hourly_rate_cents).min_by(&:created_at)
      return unless first

      rate = first.hourly_rate_cents
      after = ::PromoCodes::Price.after_cents(code, rate)
      sport = @sports.size > 1 ? "#{first.sport.name.downcase} " : ""
      start = "With this code a 1-hour #{sport}lesson at #{Copy.money(rate)}"
      return "#{start} is free for your student, and you receive nothing for it." if after.zero?

      # A lesson booked with the code now: the fee in force now.
      fee = Fees.now
      charged = fee.charge_cents(after)
      least = charged > after ? " (HiCoach doesn't allow a payment below #{Copy.money(fee.minimum_charge_cents)})" : ""
      "#{start} costs your student #{Copy.money(charged)}#{least}. You receive #{Copy.money(fee.coach_receives_cents(after))} " \
        "after HiCoach's #{Copy.money(fee.fee_cents(after))} fee (#{fee.rule})."
    end

    # The code these fields describe, not saved.
    def built(params)
      word = ::PromoCodes.word(params[:code])
      refuse("promo_word") unless params[:code].is_a?(String) && ::PromoCodes::WORD.match?(word)

      @coach.promo_codes.new(code: word, created_by: @coach.user, **discount(params), packages: flag(params[:packages]),
                             weekly_weeks: weekly(params), new_students_only: flag(params[:new_students_only]),
                             max_uses: max_uses(params[:max_uses]), ends_on: last_day(params[:ends_on]))
    end

    def discount(params)
      percent, amount = whole(params[:percent_off]), whole(params[:amount_off_cents])
      if !given?(params[:amount_off_cents]) && percent&.between?(1, 100) then { percent_off: percent }
      elsif !given?(params[:percent_off]) && amount && AMOUNT_CENTS.cover?(amount) then { amount_off_cents: amount }
      else refuse("promo_discount")
      end
    end

    def weekly(params)
      case params[:weekly]
      when "first" then 1
      when "every" then nil
      when "weeks"
        weeks = whole(params[:weeks])
        refuse("promo_weekly") unless weeks&.between?(1, ::PromoCodes::MOST_WEEKS)
        weeks
      else refuse("promo_weekly")
      end
    end

    def max_uses(value)
      return unless given?(value)

      uses = whole(value)
      refuse("promo_uses") unless uses&.between?(1, 1_000_000)
      uses
    end

    def last_day(value)
      return unless given?(value)

      day = value.is_a?(String) && DAY.match?(value) && Date.iso8601(value)
      refuse("promo_day") unless day && day >= today
      day
    rescue Date::Error
      refuse("promo_day")
    end

    # Yes or no, or not sent (no). Anything else is refused, so a "true" in quotes never saves as no.
    def flag(value)
      return value == true if [ true, false, nil ].include?(value)

      refuse("promo_flag")
    end

    def given?(value) = !value.nil? && value != ""

    # A whole number, sent as one or as its digits (a query string's "50"); nil for anything else.
    def whole(value)
      value.is_a?(Integer) ? value : (Integer(value, 10, exception: false) if value.is_a?(String))
    end

    def refuse(code, as: code) = raise(::Requests::Refused.new(as, Copy.refusal(code)))
  end
end
