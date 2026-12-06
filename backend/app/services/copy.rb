# The one place the backend's wording is formatted: money, credits, durations, Singapore dates and
# times, and the Google Calendar line. Outcome sentences are built from these by the *Lines classes.
module Copy
  WEEKDAY_NAMES = %w[Monday Tuesday Wednesday Thursday Friday Saturday Sunday].freeze

  # The sentence shown with each refusal code (Requests::Refused), shared by the journey services.
  REFUSALS = {
    "invalid_reason" => "That isn't a reason a lesson can be cancelled for.",
    "not_found" => "That lesson isn't in your schedule."
  }.freeze

  def self.refusal(code)
    REFUSALS.fetch(code)
  end

  # 8000 -> "S$80", 9650 -> "S$96.50", 148_600 -> "S$1,486".
  def self.money(cents)
    dollars, rest = cents.divmod(100)
    text = "S$#{dollars.to_fs(:delimited)}"
    rest.zero? ? text : "#{text}.#{format('%02d', rest)}"
  end

  # 60 -> "1 credit", 45 -> "0.75 credit", 90 -> "1.5 credits" (1 credit = 60 minutes).
  def self.credits(minutes)
    "#{number(minutes)} #{plural?(minutes) ? 'credits' : 'credit'}"
  end

  # The verb form that agrees with an amount of credit: credit_verb(90, "is", "are") -> "are".
  def self.credit_verb(minutes, singular, plural)
    plural?(minutes) ? plural : singular
  end

  # 60 -> "1 credit hour", 90 -> "1.5 credit hours".
  def self.credit_hours(minutes)
    "#{number(minutes)} #{plural?(minutes) ? 'credit hours' : 'credit hour'}"
  end

  # 5 -> "5 min", 60 -> "1 h", 75 -> "1 h 15 min".
  def self.duration(minutes)
    hours, rest = minutes.divmod(60)
    [ ("#{hours} h" if hours.positive?), ("#{rest} min" if rest.positive? || hours.zero?) ].compact.join(" ")
  end

  # "9:20 am", Singapore time.
  def self.time(time)
    time.in_time_zone.strftime("%-l:%M %P")
  end

  # "Thu 31 Dec", from a date, a time or a DateTime (times in Singapore time). A Date stays the same
  # day: Date#in_time_zone is its midnight in Singapore.
  def self.day(date_or_time)
    date_or_time.in_time_zone.to_date.strftime("%a %-d %b")
  end

  # "Sat 12 Dec, 11:00 am".
  def self.day_time(time)
    "#{day(time)}, #{time(time)}"
  end

  # 1 (Monday) to 7 (Sunday) -> "Mondays" ... "Sundays".
  def self.weekday_plural(weekday)
    "#{WEEKDAY_NAMES.fetch(weekday - 1)}s"
  end

  # 1 (Monday) to 7 (Sunday) -> "Mon" ... "Sun".
  def self.weekday_short(weekday)
    WEEKDAY_NAMES.fetch(weekday - 1).first(3)
  end

  def self.first_name(name)
    name.to_s.split.first
  end

  # The line saying which Google Calendars the lesson leaves, or nil when nobody has connected one.
  # students: the first names of the students whose calendars are connected.
  def self.calendar_line(coach_connected:, students:, plural: false)
    plural ? plural_calendar_line(coach_connected, students.any?) : single_calendar_line(coach_connected, students.first)
  end

  def self.single_calendar_line(coach_connected, student)
    if coach_connected && student then "The lesson leaves your Google Calendar and #{student}'s."
    elsif coach_connected then "The lesson leaves your Google Calendar."
    elsif student then "The lesson leaves #{student}'s Google Calendar."
    end
  end

  def self.plural_calendar_line(coach_connected, students)
    if coach_connected && students then "The lessons leave your Google Calendar and your students'."
    elsif coach_connected then "The lessons leave your Google Calendar."
    elsif students then "The lessons leave your students' Google Calendars."
    end
  end

  # Minutes as hours, up to 2 decimals without trailing zeros: 45 -> "0.75", 90 -> "1.5".
  def self.number(minutes)
    (minutes / 60r).round(2).to_f.to_s.delete_suffix(".0")
  end

  def self.plural?(minutes)
    minutes > 60 || minutes.zero?
  end

  private_class_method :single_calendar_line, :plural_calendar_line, :number, :plural?
end
