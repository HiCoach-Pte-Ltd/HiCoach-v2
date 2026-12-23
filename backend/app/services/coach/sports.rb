module Coach
  # The sports a coach teaches, each with its own hourly rate (spec, "Multiple sports"), and adding a
  # new sport (spec, "Coach set-up, 7 Dec 2026"): the coach picks one from HiCoach's list, or types a
  # name that isn't there, which joins the list and search at once. HiCoach can rename or merge sports,
  # and move a coach's listing to another sport, from the admin panel.
  #
  # A sport added in the set-up path waits for its rate until the Rate step (hourly_rate_cents nil);
  # a lesson link can't be sent for it until then (rate_needed). Setting a rate, and the recurring
  # classes a new one reaches, is Prices::Change; the rates by class size are GroupClasses::UsualRates.
  class Sports
    NAME_LENGTH = (2..40)
    NAME_FORMAT = /\A[\p{L}\p{N}][\p{L}\p{N} '&-]*\z/

    def initialize(coach_profile, now: Time.current)
      @coach = coach_profile
      @now = now
    end

    def call
      mine = @coach.coach_sports.includes(:sport).sort_by { _1.created_at }
      { sports: mine.map { taught(_1) },
        choices: Sport.where.not(id: mine.map(&:sport_id)).order(Arel.sql("lower(name)")).map { { id: _1.id, name: _1.name } } }
    end

    # sport_id: one of HiCoach's sports; or name: a sport typed in (an existing one, whatever its case,
    # is used). Teaching it already changes nothing. Returns call.
    def add!(sport_id: nil, name: nil)
      sport = sport_id.present? ? Sport.find_by(id: sport_id.to_s) || refuse("sport_unknown") : sport_named(name)
      CoachLock.with(@coach) { @coach.coach_sports.find_or_create_by!(sport: sport) }
      call
    end

    # Stops teaching a sport, unless a lesson, series or group class for it is still open or a student
    # still has credit for it. Its packages are deleted with it.
    def remove!(id)
      coach_sport = find(id)
      CoachLock.with(@coach) do
        raise ::Requests::Refused.new("sport_in_use", Copy.sport_in_use(coach_sport.sport.name)) if in_use?(coach_sport.sport)
        raise ::Requests::Refused.new("sport_in_use", Copy.sport_in_use(coach_sport.sport.name, "group classes")) if classes?(coach_sport.sport)
        raise ::Requests::Refused.new("sport_has_credit", Copy.sport_has_credit(coach_sport.sport.name)) if credit_left?(coach_sport.sport)

        @coach.packages.kept.where(sport: coach_sport.sport).update_all(status: "deleted", updated_at: @now)
        coach_sport.destroy!
      end
      call
    end

    private

    def taught(coach_sport)
      rate = coach_sport.hourly_rate_cents
      { id: coach_sport.id, sport_id: coach_sport.sport_id, name: coach_sport.sport.name, hourly_rate_cents: rate,
        rate_label: (rate ? "#{Copy.money(rate)} an hour" : nil),
        class_rates: ::GroupClasses::Rates.new(coach_sport.class_rates).typed }
    end

    def find(id)
      @coach.coach_sports.find_by(id: id.to_s) || raise(::Requests::Refused.new("not_found", "That isn't one of your sports."))
    end

    # "pickleball" -> Pickleball (an existing sport keeps its own spelling).
    def sport_named(name)
      name = name.to_s.squish.sub(/\A\p{Ll}/, &:upcase)
      refuse("sport_name") unless NAME_LENGTH.cover?(name.length) && NAME_FORMAT.match?(name)

      existing = Sport.find_by("lower(name) = ?", name.downcase)
      return existing if existing

      BlockedWords.check!(name, code: "sport_name")
      Sport.create!(name: name)
    rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
      Sport.find_by!("lower(name) = ?", name.downcase)
    end

    def in_use?(sport)
      Lesson.where(coach_profile: @coach, sport: sport, status: Lesson::OPEN_STATUSES).where("ends_at > ?", @now).exists? ||
        RecurringSeries.where(coach_profile: @coach, sport: sport, status: %w[waiting_for_coach waiting_for_student active]).exists?
    end

    def classes?(sport)
      @coach.group_classes.where(sport: sport, status: "open").where("ends_at > ?", @now).exists? ||
        @coach.group_class_series.where(sport: sport, status: "active").exists?
    end

    def credit_left?(sport)
      CreditBatch.where(coach_profile: @coach, sport: sport).bookable(Credits.today(@now)).any? { _1.left_minutes.positive? }
    end

    def refuse(code)
      raise ::Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
