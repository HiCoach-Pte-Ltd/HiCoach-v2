# A class several students join through one link (spec, "Group classes", answers of 8 Dec 2026):
# anyone with the link can join while there is space, and each student confirms separately. A
# one-off class holds the coach's time only once one student has joined. One week of a weekly
# class (group_class_series) holds it from the day the class is made, and is shared through the
# series' link. rates is the coach's hourly rate per student by class size (GroupClasses::Rates),
# with a rate for every size from min_students to capacity.
# It keeps the cancellation window the coach had when it was made, as a lesson does.
# weather_step_minutes is kept the same way: how time played is rounded up when weather stops it.
# weather_stopped_at, weather_played_minutes: when weather stopped it partway, and the minutes that
# count as played (GroupClasses::WeatherStop); the students pay for those only.
# listed: anyone can find it, on the coach's booking page (GroupClasses::Listed); otherwise only people
# with the link. Read it with anyone?: a week of a weekly class goes by the weekly class's.
# said_held, said_held_at, said_held_by: whether it was held, as its coach told staff (GroupClasses::WasHeld).
# settled_at: when its students were charged, after it ended (GroupClasses::Settle).
# started_by: the student who started it by booking the time (GroupClasses::FromRequest); nil for one the
# coach made. surcharge_cents, surcharge_km, surcharge_when_no_trip: the coach's distance charge for its
# place, kept as a lesson keeps its own (Surcharges) and split among the students (GroupClasses::Price).
class GroupClass < ApplicationRecord
  include LinkCode
  include CancellationWindow
  include WritesToCalendar
  # Every place in the class has the class's fee: each week of a weekly class is made with its own.
  include HasFee

  # When a class too small to run is first checked: this time on the day before it, Singapore time
  # (GroupClasses::MinimumCheck).
  NIGHT_CHECK_MINUTE = 20 * 60

  # How many students a class can take.
  CAPACITIES = (2..30)
  # open: can be joined until it starts. taken: another booking took its time before anyone joined.
  # cancelled: it isn't happening, for one of CANCEL_REASONS.
  STATUSES = %w[open taken cancelled].freeze
  # coach: the coach cancelled it (cancelled_why says why). weather: the coach cancelled it for the
  # weather. holiday: the coach set a holiday over it. too_few: fewer students than it needs were in
  # it at one of its two checks (GroupClasses::MinimumCheck). starter: the student who started it
  # cancelled it (GroupClasses::GiveUp). starter_card: that student lost their place, because the payment for it couldn't be
  # held (GroupClasses::PlaceLost). account_switched_off: the account of its coach, or of the
  # student who started it, was switched off (SwitchedOff).
  CANCEL_REASONS = %w[coach weather holiday too_few starter starter_card account_switched_off].freeze

  belongs_to :coach_profile
  belongs_to :sport
  belongs_to :group_class_series, optional: true
  belongs_to :started_by, class_name: "Learner", optional: true
  belongs_to :said_held_by, class_name: "User", optional: true
  # The booking that asked for it, for one a student started.
  has_one :asked_for, class_name: "Lesson", dependent: :nullify, inverse_of: :group_class
  # The place picked from Google's suggestions; nil for a place that was only typed.
  belongs_to :place, optional: true
  has_many :places, class_name: "GroupClassPlace", dependent: :destroy
  # Who is in it or cancelled late, in the order they cancelled, for a list that only shows classes: it loads these
  # for all of them at once (GroupClasses::DetailReads, LateCancel.waiting_in), and joined and counted then count
  # them. Nothing that changes a place loads it, so there the database is always asked.
  has_many :shown_places, -> { paid_for.order(:cancelled_at, :id) }, class_name: "GroupClassPlace", inverse_of: :group_class
  has_many :month_shares, class_name: "ClassMonthShare", dependent: :destroy
  # The reports that the coach didn't show up that the coach agreed to or left unanswered (NoShows), one HiCoach overruled
  # since included.
  has_many :accepted_no_shows, -> { where(status: NoShowReport::MISSED) }, through: :places, source: :no_show_report
  has_many :waiting_no_shows, -> { where(status: "waiting") }, through: :places, source: :no_show_report
  has_one :penalty_point, dependent: :destroy

  # Open classes with at least one student in.
  scope :with_students, -> { where(status: "open").where(id: GroupClassPlace.confirmed.select(:group_class_id)) }
  # Open classes the coach came to for at least one student in them: each report that the coach didn't show up is about
  # one place (NoShows), so one family's doesn't undo the class for the others.
  scope :given, -> { where(status: "open").where(id: GroupClassPlace.confirmed.not_missed.select(:group_class_id)) }
  # The classes that hold their coach's time: open, and either a week of a weekly class or a
  # one-off class with at least one student in.
  scope :holding_time, lambda {
    where(status: "open").where("group_classes.group_class_series_id IS NOT NULL OR group_classes.id IN (?)",
                                GroupClassPlace.confirmed.select(:group_class_id))
  }

  validates :starts_at, :ends_at, :location_name, presence: true
  validates :capacity, inclusion: { in: CAPACITIES }
  validates :min_students, numericality: { only_integer: true, greater_than_or_equal_to: 1 }
  validates :status, inclusion: { in: STATUSES }
  validates :cancelled_reason, inclusion: { in: CANCEL_REASONS }, allow_nil: true
  validates :cancelled_detail, inclusion: { in: Cancellation::DETAILS }, allow_nil: true
  validates :weather_step_minutes, inclusion: { in: WeatherReport::STEPS }
  validate :minimum_fits, :ends_after_it_starts

  # Its history, for the admin panel (LessonEvent): made, and cancelled.
  has_many :events, -> { in_order }, class_name: "LessonEvent", dependent: :delete_all
  after_create { LessonEvent.record!(self, "made", at: created_at) }
  after_update do
    if saved_change_to_status? && status == "cancelled"
      LessonEvent.record!(self, "cancelled", at: cancelled_at || Time.current, user: canceller,
                                             data: { reason: cancelled_reason, detail: cancelled_detail }.compact)
    end
    if saved_change_to_weather_stopped_at?
      LessonEvent.record!(self, "weather", user: coach_profile.user, data: { stopped_at: weather_stopped_at, played_minutes: weather_played_minutes })
    end
  end

  def weekly? = group_class_series_id.present?

  # What a weekly class costs in other weeks, and where they are, when that isn't as this week's page says: a change to come
  # (GroupClassSeries#change_line), and the weeks that keep the price and place their money was held at, this one or others.
  # weeks: the weekly class's GroupClassSeries#coming_weeks. court: false as in GroupClassSeries#change_line.
  def change_line(weeks, court: true)
    return unless (series = group_class_series)

    date = starts_at.in_time_zone.to_date
    planned = series.next_on && date < series.next_on
    terms = series.terms_on(date)
    if series.price_words(rates) != series.price_words(terms[:rates])
      only = "This price is for #{Copy.day(date)} only: it is the one it had when money was held for it."
      others = "On other #{series.weekday_name}s #{series.price_words(terms[:rates])}." unless planned && series.next_rates
    end
    if location_name != terms[:location_name]
      there = "This place is for #{Copy.day(date)} only: it is the one it had when money was held for it."
      elsewhere = "On other #{series.weekday_name}s the class is at #{terms[:location_name]}." unless planned && series.next_location_name
    end
    lines = [ only, others, there, elsewhere, (series.change_line(court: court) if planned) ].compact
    [ *lines, *series.held_lines(weeks.reject { _1.id == id }, but: lines.any?, court: court) ].join(" ").presence
  end

  # Anyone can find it, not only people with the link.
  def anyone? = (group_class_series || self).listed

  # Why the coach cancelled it, as the students read it: "Sick", or the words typed for a class
  # cancelled before 11 Dec 2026, in quotes. nil when the coach gave no why.
  def cancelled_why
    Copy.cancel_detail("coach", cancelled_detail) || (%("#{cancelled_note}") if cancelled_note)
  end

  # Open and not started: it can still be joined, left or cancelled.
  def to_come?(now) = status == "open" && starts_at > now

  # When the students' cancellation window closes: leaving after it is late (CancellationWindow).
  def cancellation_window_closes_at = cancellation_window_closes_before(starts_at)

  # 8 pm the night before, Singapore time: the first check for too few students.
  def night_check_at = (starts_at.in_time_zone.to_date - 1).in_time_zone + NIGHT_CHECK_MINUTE.minutes

  # When the class is checked a second time: when the cancellation window closes, if that is later
  # than 8 pm the night before (a window of a few hours, or a later time that night). nil when the
  # window has closed by 8 pm: nobody can leave for free after that check, so it is the only one.
  def window_check_at
    closes_at = cancellation_window_closes_at
    closes_at if closes_at > night_check_at
  end

  # Which checks for too few students it will still be given (GroupClasses::MinimumCheck): each once, and not one
  # whose time had passed when the class was made. With none left it runs with whoever is in it.
  def night_check_ahead? = night_checked_at.nil? && created_at < night_check_at
  def window_check_ahead? = !window_check_at.nil? && window_checked_at.nil? && created_at < window_check_at
  def runs_with_any? = !night_check_ahead? && !window_check_ahead?

  # The code in the link students join through: the series' for a week of a weekly class.
  def shared_code = weekly? ? group_class_series.display_code : display_code

  def url = WebAddress.url("g/#{shared_code}")

  # The class's own title, or "Tennis group class".
  def shown_title = title.presence || "#{sport.name} group class"

  # What a sentence about every week calls it: the weekly class's title, as one week can have its own.
  def every_week_title = weekly? ? group_class_series.shown_title : shown_title

  def duration_minutes = ((ends_at - starts_at) / 60).round

  # The row a learner's place goes on when payer takes it, new if need be: the place they are in the class
  # with; else payer's own, a late one first, so its hold is used again. Never another payer's: their hold, a
  # late cancel they pay for (GroupClasses::LateCancel) and a week a holiday gives back stay theirs. Run it
  # inside the coach's lock.
  def place_for(learner, payer)
    rows = places.where(learner: learner).order(:created_at, :id).to_a
    mine = rows.select { _1.payer_id == payer.id }
    rows.find { _1.status == "confirmed" } || mine.find(&:late?) || mine.last || places.build(learner: learner)
  end

  # The coach didn't come, by one student's report that was accepted: nobody pays for the class. HiCoach can decide for
  # the coach since: then the place it was about is charged after all (GroupClassPlace#missed_by_coach?), and no other.
  def missed_by_coach? = accepted_no_shows.any?

  # Whether that still stands for the coach's own screens: not once HiCoach decided that they were there.
  def coach_absent? = accepted_no_shows.any?(&:accepted?)

  # How many students have joined.
  def joined = shown_places.loaded? ? shown_places.count { _1.status == "confirmed" } : places.confirmed.count

  # How many set what each student pays: those in it, and those who cancelled late and still count.
  def counted = shown_places.loaded? ? shown_places.count(&:counts?) : places.counted.count

  # The student's weather report the coach is asked to answer, or nil. Until then nobody is charged (Settle) and the
  # coach answers it instead of reporting the weather (WeatherStop).
  def waiting_weather_report
    return shown_places.filter_map(&:student_weather_report).find(&:answerable?) if shown_places.loaded?

    StudentWeatherReport.answerable.find_by(group_class_places: { group_class_id: id })
  end

  # "2 of 4 joined".
  def joined_line(count = joined) = "#{count} of #{capacity} joined"

  def rate_card = GroupClasses::Rates.new(rates)

  # What the student asked for, for a class one started: the Lesson, or the RecurringSeries of a weekly one.
  def request = weekly? ? group_class_series.asked_for : asked_for

  private

  # Who cancelled it; nil when HiCoach did.
  def canceller
    case cancelled_reason
    when "coach", "weather", "holiday" then coach_profile.user
    when "starter" then places.where(learner_id: started_by_id).where.not(cancelled_at: nil).order(:cancelled_at).last&.payer
    end
  end

  def minimum_fits
    errors.add(:min_students, "can't be more than the class takes") if min_students && capacity && min_students > capacity
  end

  def ends_after_it_starts
    errors.add(:ends_at, "must be after the start") if starts_at && ends_at && ends_at <= starts_at
  end
end
