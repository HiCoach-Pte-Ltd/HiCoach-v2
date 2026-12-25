# A weekly group class (spec, "Weekly classes", 8 Dec 2026): it runs at the same time every week
# from starts_on until the coach stops it, or until ends_on when the coach set an end date. It has
# the one link students join through, and what every week's class is made from. Each week is a
# GroupClass row, made 4 weeks ahead (GroupClasses::ExtendWeekly); a week past weeks_created_until
# has no row yet and holds its time all the same (GroupClasses::WeeklyHolds). A student who joins
# is a member, with a place in every week's class. listed: anyone can find it (GroupClass#anyone?).
# monthly_price_cents: what a student who pays monthly pays for a month of it (GroupClasses::Monthly);
# nil when every student pays for each class. started_by and the distance charge are as a class's own
# (GroupClass), copied to each week. next_on: from when next_rates and the next place count, a change the students were
# told of that hasn't started (GroupClasses::ChangeTerms).
class GroupClassSeries < ApplicationRecord
  include LinkCode
  include CancellationWindow

  # active: running. ended: its end date has passed. cancelled: the coach cancelled every class of
  # it still to come (GroupClasses::Cancel).
  STATUSES = %w[active ended cancelled].freeze

  belongs_to :coach_profile
  belongs_to :sport
  # The place picked from Google's suggestions; nil for a place that was only typed.
  belongs_to :place, optional: true
  belongs_to :started_by, class_name: "Learner", optional: true
  # The weekly request that asked for it, for one a student started.
  has_one :asked_for, class_name: "RecurringSeries", dependent: :nullify, inverse_of: :group_class_series
  has_many :group_classes, dependent: :destroy
  has_many :class_months, dependent: :destroy
  has_many :members, class_name: "GroupClassMember", dependent: :destroy

  validates :weekday, inclusion: { in: 1..7 }
  validates :start_minute, inclusion: { in: 0...1440 }
  validates :duration_minutes, numericality: { only_integer: true, greater_than: 0 }
  validates :starts_on, :location_name, presence: true
  validates :capacity, inclusion: { in: GroupClass::CAPACITIES }
  validates :min_students, numericality: { only_integer: true, greater_than_or_equal_to: 1 }
  validates :status, inclusion: { in: STATUSES }
  validates :weather_step_minutes, inclusion: { in: WeatherReport::STEPS }
  validates :monthly_price_cents, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
  validate :ends_after_it_starts

  def url = WebAddress.url("g/#{display_code}")

  # The class's own title, or "Tennis group class".
  def shown_title = title.presence || "#{sport.name} group class"

  def rate_card = GroupClasses::Rates.new(rates)

  # The price and place of its class on that date: those of a change that has started by then.
  def terms_on(date)
    terms = { rates: rates, location_name: location_name, place_id: place_id, location_detail: location_detail }
    return terms unless next_on && date >= next_on

    terms[:rates] = next_rates if next_rates
    terms.merge!(location_name: next_location_name, place_id: next_place_id, location_detail: next_location_detail) if next_location_name
    terms
  end

  # The first day of the class from that date on, whether or not it runs then (next_class_from).
  def first_class_from(date) = [ date, starts_on ].max.then { |day| (day..(day + 6)).find { _1.cwday == weekday } }

  # "each student pays S$60 with 1 in the class or S$50 with 2", by class size as on the class's page.
  def price_words(by_size)
    rows = GroupClasses::Rates.new(by_size).rows(from: min_students, up_to: capacity, minutes: duration_minutes)
    GroupClasses::Price.line(rows).downcase_first.chomp(".")
  end

  # "From Sat 9 Jan each student pays S$45. Until then each student pays S$40.", without the end when no class is before it.
  def price_line(first, by_size, before)
    [ "From #{Copy.day(first)} #{price_words(by_size)}.", ("Until then #{price_words(before)}." if any_before?(first)) ].compact.join(" ")
  end

  def any_before?(first) = first > first_class_from(starts_on)

  # The classes made already that haven't started.
  def coming_weeks(now) = group_classes.where(status: "open").where("starts_at > ?", now).order(:starts_at).to_a

  # Of weeks (coming_weeks), those whose price or place isn't the one of their day: money was held for them at another, and
  # a class keeps that one (GroupClasses::ChangeTerms). The price of a day is what the block says, or else terms_on's.
  # A sentence for each. but: for after a sentence it is an exception to. court: false as in change_line.
  def held_lines(weeks, but:, court: true)
    weeks.filter_map do |week|
      date = week.starts_at.in_time_zone.to_date
      price = price_words(week.rates)
      price = nil if price == price_words((yield(date) if block_given?) || terms_on(date)[:rates])
      at = place_words(week.location_name, week.location_detail, court)
      place = "the class is at #{at}" unless at == place_words(*terms_on(date).values_at(:location_name, :location_detail), court)
      next unless price || place

      kept = if price && place then "as when money was held for it" else "the #{price ? 'price' : 'place'} it had when money was held for it" end
      "#{but ? 'But on' : 'On'} #{Copy.day(date)} #{[ price, place ].compact.join(' and ')}, #{kept}."
    end
  end

  # "From Wed 13 Jan each student pays S$45. Until then each student pays S$40. From Wed 13 Jan the class is at ...": the
  # change that hasn't started, or nil. court: false leaves out the court or meeting point, for whoever has no place in the
  # class (GroupClasses::Page#rows says why).
  def change_line(court: true)
    return unless next_on

    [ (price_line(first_class_from(next_on), next_rates, rates) if next_rates), place_line(court: court) ].compact.join(" ").presence
  end

  # The place's part of it, which says no price.
  def place_line(court: true)
    return unless next_location_name && (court || next_location_name != location_name)

    first = first_class_from(next_on)
    [ "From #{Copy.day(first)} the class is at #{place_words(next_location_name, next_location_detail, court)}.",
      ("Until then it's at #{place_words(location_name, location_detail, court)}." if any_before?(first)) ].compact.join(" ")
  end

  # A change that has started is the class's own price and place from now on.
  def settle_terms!(now)
    today = now.in_time_zone.to_date
    return unless next_on && next_on <= today

    update!(**terms_on(today), next_on: nil, next_rates: nil, next_location_name: nil, next_place_id: nil, next_location_detail: nil)
  end

  # "Wednesday".
  def weekday_name = Copy::WEEKDAY_NAMES.fetch(weekday - 1)

  # When the class on that Singapore date starts.
  def starts_at_on(date) = date.in_time_zone + start_minute.minutes

  # Whether the class runs on that date: its weekday, from its first date to its end date.
  def runs_on?(date)
    date.cwday == weekday && date >= starts_on && (ends_on.nil? || date <= ends_on)
  end

  # The day of its last class: ends_on can be any later day of that week. nil without an end date.
  def last_class_on = ends_on && ends_on - (ends_on.cwday - weekday) % 7

  # "Wed 31 Mar 2027", or nil.
  def until_words = last_class_on && "#{Copy.day(last_class_on)} #{last_class_on.year}"

  # "Every Wednesday", or "Every Wednesday until Wed 31 Mar 2027".
  def repeats_line = [ "Every #{weekday_name}", ("until #{until_words}" if ends_on) ].compact.join(" ")

  # When it runs next after the weeks that are made, or nil when it doesn't: not while its coach, or the student who
  # started it, is away.
  def next_unmade_week(now)
    return unless status == "active"

    from = [ weeks_created_until, now.in_time_zone.to_date ].compact.max.next_day
    date = (from..(from + Holidays::LONGEST + 1.week)).find do |day|
      runs_on?(day) && !coach_away_on(day) && !(started_by_id && StudentHolidays.away_ids([ started_by_id ], coach_profile, day).any?)
    end
    starts_at_on(date) if date
  end

  # The coach's holiday that this week's class falls in, or nil.
  def coach_away_on(date) = CoachHoliday.overlapping(coach_profile_id, starts_at_on(date), starts_at_on(date) + duration_minutes.minutes)

  # The first day from that date with a class, as far as is known: not one that was cancelled or whose time was taken, nor
  # one the coach is away on.
  def next_class_from(date)
    first = first_class_from(date)
    open = group_classes.where(status: "open").where("starts_at >= ?", first.in_time_zone).map { _1.starts_at.in_time_zone.to_date }
    first.step(first + Holidays::LONGEST + 1.week, 7).find do |day|
      weeks_created_until && day <= weeks_created_until ? open.include?(day) : !coach_away_on(day)
    end || first
  end

  # The week's class a student opening the link sees: the next one to come, or the last one made.
  def class_to_show(now)
    group_classes.where(status: "open").where("starts_at > ?", now).order(:starts_at).first ||
      group_classes.order(:starts_at).last
  end

  private

  # "Kallang Tennis Centre · Court 3", or without the court.
  def place_words(name, detail, court) = Places.words(name, (detail if court))

  def ends_after_it_starts
    errors.add(:ends_on, "can't be before the first class") if starts_on && ends_on && ends_on < starts_on
  end
end
