module LessonLinks
  # What the coach fills in on New lesson (spec, "Payment links": the date, time, whether it repeats,
  # the place or leaving it to the student, who books the court, which student, a title and notes),
  # and the hourly rate: the coach's rate for the sport, or one the coach sets for this link only
  # (Decided, 8 Dec 2026), read from the request and checked. Shared by Check and Create; raises Requests::Refused (422) on
  # anything that isn't allowed.
  class Form
    # A lesson link is 30 minutes to 3 hours, in 30-minute steps (plan ruling, 7 Dec 2026).
    LENGTHS = (30..180).step(30).to_a.freeze
    TEXT_MAX = 300
    TITLE_MAX = 60
    PLACE_MAX = 120

    # The student it's for: an existing pair from the coach's students, or a new student. Not a parent another
    # parent removed, for that child (not_parent).
    Student = Data.define(:learner, :payer, :for_child) do
      def new? = learner.nil?
    end

    attr_reader :now, :coach, :sport, :rate_cents, :starts_at, :duration_minutes, :repeats, :student, :place_chosen_by,
                :location_name, :place, :location_detail, :court_booker, :title, :note_for_student, :private_note

    # time_only: read only what checking a time needs (Check).
    def initialize(coach_profile, params, now:, time_only: false)
      @coach = coach_profile
      @params = params
      @now = now
      read_time
      read_rest unless time_only
    end

    def ends_at = starts_at + duration_minutes.minutes

    # The coach's rate for the sport.
    def usual_rate_cents
      @usual_rate_cents ||= @coach.coach_sports.find_by!(sport: sport).hourly_rate_cents
    end

    def price_cents = Lesson.price_cents_for(rate_cents, duration_minutes)

    private

    def read_time
      @sport = read_sport
      @rate_cents = read_rate
      @starts_at = read_starts_at
      @duration_minutes = Integer(@params[:duration_minutes].to_s, exception: false)
      refuse("link_length") unless LENGTHS.include?(@duration_minutes)
      @repeats = ActiveModel::Type::Boolean.new.cast(@params[:repeats]) || false
    end

    # A coach with one sport needn't say which; with more, the form asks.
    # The sport, which needs its rate (a sport added in the set-up path waits for it: rate_needed).
    def read_sport
      sport = @coach.sport_for(@params[:sport_id])
      refuse("link_sport") unless sport
      @sport = sport
      raise Requests::Refused.new("rate_needed", Copy.rate_needed(sport.name)) if usual_rate_cents.nil?

      sport
    end

    # hourly_rate_cents, the rate for this link only (as a sport's rate can be, CoachSport.rate_range), or
    # the coach's rate when it isn't sent.
    def read_rate
      value = @params[:hourly_rate_cents]
      return usual_rate_cents if value.blank?

      cents = value.is_a?(Integer) ? value : Integer(value.to_s, 10, exception: false)
      refuse("link_rate") unless cents && CoachSport.rate_range.cover?(cents)
      cents
    end

    # On the hour or half hour, and not yet started.
    def read_starts_at
      time = Time.iso8601(@params[:starts_at].to_s).in_time_zone
      refuse("link_time") unless time > @now && time.min % 30 == 0 && time.sec.zero?
      time
    rescue ArgumentError
      refuse("link_time")
    end

    def read_rest
      @student = read_student
      @place_chosen_by = @params[:place_chosen_by].presence || "coach"
      refuse("link_place") unless LessonLink::PLACE_CHOSEN_BY.include?(@place_chosen_by)
      @location_name = text(:location_name, PLACE_MAX)
      refuse("link_place") if @place_chosen_by == "coach" && @location_name.nil?
      @location_name = nil if @place_chosen_by == "student"
      @place, @location_detail = Places::Choice.read(@params, named: !@location_name.nil?).values_at(:place, :location_detail)
      @court_booker = @params[:court_booker].presence
      refuse("link_court") unless Lesson::COURT_BOOKERS.include?(@court_booker)
      @title = text(:title, TITLE_MAX)
      @note_for_student = text(:note_for_student, TEXT_MAX)
      @private_note = text(:private_note, TEXT_MAX)
      [ @title, @note_for_student ].each { BlockedWords.check!(_1, code: "text_too_long") }
    end

    def read_student
      given = @params[:student] || {}
      for_child = ActiveModel::Type::Boolean.new.cast(given[:for_child]) || false
      return Student.new(learner: nil, payer: nil, for_child: for_child) if ActiveModel::Type::Boolean.new.cast(given[:new])

      pair = @coach.coach_students.includes(:learner, :payer).find_by(learner_id: given[:learner_id].to_s, payer_id: given[:payer_id].to_s)
      # A coach who got onto their own Students list can't send themselves a lesson.
      refuse("link_student") unless pair && pair.payer_id != @coach.user_id
      Identity::Access.check_student!(pair)
      raise Requests::Refused.new("not_parent", Copy.payer_not_parent(pair.payer.name, pair.learner.name)) if Children.acting([ pair ]).empty?

      Student.new(learner: pair.learner, payer: pair.payer, for_child: pair.learner.user_id != pair.payer_id)
    end

    def text(key, max)
      value = (@params[key].strip.presence if @params[key].is_a?(String))
      refuse("text_too_long") if value && value.length > max
      value
    end

    def refuse(code)
      raise Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
