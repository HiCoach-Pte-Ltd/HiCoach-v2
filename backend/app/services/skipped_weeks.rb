# The weeks of a weekly lesson that were skipped and for which the student can pick another time
# (spec, "Picking another time for a skipped week", Joshua, 9 Dec 2026): every skipped week of a
# weekly lesson that is still running, whatever skipped it (the coach's holiday, the coach skipping
# it, its time taken, the student's own holiday), until 4 weeks after the week, while no other time
# for it waits for the coach or is booked. SkippedWeeks::Ask asks for the time.
module SkippedWeeks
  # How long after a skipped week another time can be picked for it.
  PICK_WITHIN = 28.days

  # A skipped week: its SeriesWeek, its weekly lesson, the time it would have had, and the last
  # moment another time can be picked for it.
  Week = Data.define(:record, :series, :starts_at, :ends_at, :pick_by) do
    def id = record.id
    def usual_starts_at = record.usual_starts_at
    def reason = record.reason
  end

  # The weeks the login can pick another time for: of the weekly lessons it pays for, or a child's
  # (Family), earliest first.
  def self.for_user(user, now:)
    series = Family.series(user).where(status: "active")
    weeks = SeriesWeek.where(status: "skipped", recurring_series_id: series.select(:id))
                      .includes(:lesson, recurring_series: [ :learner, :payer, :series_periods, :series_weeks, { coach_profile: :user } ])
    taken = made_up_weeks(weeks.map(&:recurring_series_id).uniq)
    weeks.filter_map { week(_1, now) }.reject { taken.include?([ _1.series.id, _1.usual_starts_at ]) }.sort_by(&:starts_at)
  end

  # One of them by its id, or nil.
  def self.find(user, id, now:)
    for_user(user, now: now).find { _1.id == id.to_s }
  end

  # The skipped week a lesson was asked for instead of, while the login can pick another time for it, or nil.
  def self.instead_of(lesson, user, now:)
    return unless lesson.make_up?

    record = SeriesWeek.find_by(recurring_series_id: lesson.make_up_series_id, usual_starts_at: lesson.make_up_usual_starts_at)
    find(user, record.id, now: now) if record
  end

  # Whether the id is a week of one of the login's family's weekly lessons, also one that can't have
  # another time picked any more (the app's API refuses that one as week_not_open, not as not found).
  def self.family_week?(user, id)
    SeriesWeek.where(id: id.to_s, recurring_series_id: Family.series(user).select(:id)).exists?
  end

  # Whether another time for this week waits for the coach or is booked.
  def self.made_up?(series, usual_starts_at)
    open_make_ups.where(make_up_series_id: series.id, make_up_usual_starts_at: usual_starts_at).exists?
  end

  # The skipped week as a Week while another time can still be picked for it, else nil.
  def self.week(record, now)
    series = record.recurring_series
    return unless series.status == "active" && record.status == "skipped"

    starts_at, ends_at = times(record, series)
    return unless starts_at

    pick_by = starts_at + PICK_WITHIN
    Week.new(record: record, series: series, starts_at: starts_at, ends_at: ends_at, pick_by: pick_by) if now < pick_by
  end

  # The week's time: its cancelled lesson's, or the time the weekly lesson would have had that week;
  # nil when the weekly lesson has no such week any more.
  def self.times(record, series)
    return [ record.lesson.starts_at, record.lesson.ends_at ] if record.lesson

    occurrence = Series::Occurrences.new(series).for_usual(record.usual_starts_at)
    [ occurrence.starts_at, occurrence.ends_at ] if occurrence
  end

  # When the skipped week that this lesson makes up for would have been. Its usual date is another day once the
  # weekly lesson has moved for good.
  def self.made_up_starts_at(lesson)
    record = SeriesWeek.find_by(recurring_series_id: lesson.make_up_series_id, usual_starts_at: lesson.make_up_usual_starts_at)
    (record && times(record, record.recurring_series)&.first) || lesson.make_up_usual_starts_at
  end

  def self.open_make_ups = Lesson.where(status: %w[waiting_for_coach confirmed completed]).where.not(make_up_series_id: nil)

  # [[series id, usual start]] of the weeks another time waits for or is booked for.
  def self.made_up_weeks(series_ids)
    open_make_ups.where(make_up_series_id: series_ids).pluck(:make_up_series_id, :make_up_usual_starts_at).to_set
  end
end
