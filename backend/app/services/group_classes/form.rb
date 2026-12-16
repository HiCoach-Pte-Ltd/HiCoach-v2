module GroupClasses
  # What the coach fills in for a group class (spec, "Group classes", answers of 8 Dec 2026): the
  # sport, date, time and length, the place, the hourly rate per student by class size, how many
  # students it takes (the largest size with a rate when not sent), the fewest it needs, a title, a
  # description and any prerequisite, and whether anyone can find it (listed) or only people with the
  # link, which it is when not sent. repeats makes it a weekly class (spec, "Weekly classes"): it
  # runs every week until the coach stops it, or until ends_on (a date on or after the first class)
  # when one is sent, and it can have a price for a month of it (monthly_price_cents; spec, "Monthly
  # subscriptions"), which students can then pay instead of paying for each class. The sport and
  # time are read as a lesson link's (LessonLinks::Form: on the hour or half hour, 30 minutes to 3
  # hours). Raises Requests::Refused (422) on anything that isn't allowed.
  class Form
    DESCRIPTION_MAX = 600
    PREREQUISITE_MAX = 300
    TIME_KEYS = %i[sport_id starts_at duration_minutes repeats].freeze

    attr_reader :coach, :time, :ends_on, :location_name, :place, :location_detail, :capacity, :min_students, :rates, :title, :description, :prerequisite, :listed, :monthly_price_cents

    delegate :sport, :starts_at, :ends_at, :duration_minutes, :repeats, to: :time

    # The sport and time alone, as LessonLinks::Check reads them.
    def self.time(coach_profile, params, now:)
      LessonLinks::Form.new(coach_profile, params.slice(*TIME_KEYS), now: now, time_only: true)
    end

    # A weekly class's end date, or nil: none sent (it runs until the coach stops it), or a one-off
    # class. time: what Form.time read.
    def self.ends_on(params, time)
      return nil if !time.repeats || params[:ends_on].blank?

      date = Date.iso8601(params[:ends_on].to_s)
      date >= time.starts_at.in_time_zone.to_date ? date : raise(Date::Error)
    rescue Date::Error
      raise Requests::Refused.new("class_ends_on", Copy.refusal("class_ends_on"))
    end

    def initialize(coach_profile, params, now:)
      @coach = coach_profile
      @params = params
      @time = self.class.time(coach_profile, params, now: now)
      @ends_on = self.class.ends_on(params, @time)
      @location_name = text(:location_name, LessonLinks::Form::PLACE_MAX) || refuse("class_place")
      @place, @location_detail = Places::Choice.read(@params, named: true).values_at(:place, :location_detail)
      @rates = Rates.read(@params[:rates])
      @capacity = @params[:capacity].blank? ? @rates.largest : whole(:capacity)
      refuse("class_capacity") unless GroupClass::CAPACITIES.cover?(@capacity)
      @min_students = @params[:min_students].blank? ? 1 : whole(:min_students)
      refuse("class_minimum") unless @min_students && (1..@capacity).cover?(@min_students)
      @rates.refuse_unless_set!(from: @min_students, up_to: @capacity)
      @title = text(:title, LessonLinks::Form::TITLE_MAX)
      @description = text(:description, DESCRIPTION_MAX)
      @prerequisite = text(:prerequisite, PREREQUISITE_MAX)
      @listed = ActiveModel::Type::Boolean.new.cast(@params[:listed]) || false
      @monthly_price_cents = read_monthly_price if repeats
    end

    private

    def read_monthly_price
      return if @params[:monthly_price_cents].blank?

      cents = whole(:monthly_price_cents)
      range = Monthly.min_price_cents(duration_minutes)..Monthly.max_price_cents(duration_minutes)
      return cents if cents && range.cover?(cents)

      raise Requests::Refused.new("class_monthly_price", Copy.class_monthly_price(range))
    end

    def whole(key)
      value = @params[key]
      value.is_a?(Integer) ? value : Integer(value.to_s, 10, exception: false)
    end

    def text(key, max)
      value = (@params[key].strip.presence if @params[key].is_a?(String))
      refuse("class_text") if value && value.length > max
      value
    end

    def refuse(code)
      raise Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
