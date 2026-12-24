module Coach
  # "Your booking page" on Stats (spec, "Coach insights"): how often it was opened in the period, by
  # how many people, how many bookings were asked for and how many of those the coach accepted. A
  # weekly lesson is one booking. Nothing is counted from before the coach's first counted view, so
  # the bookings never come from visits that weren't counted. Visits are deleted after 2 years (Retention), and a
  # period that began before then says so.
  class PageVisits
    KEPT = "Visits are kept for 2 years.".freeze

    def initialize(coach_profile, period:, now:)
      @coach = coach_profile
      @period = period
      @now = now
    end

    # {rows: [{label, note, line, percent}], note}; rows is empty when nobody opened it. percent is the
    # share of the views, for the bar.
    def call
      return { rows: [], note: nobody_note } if views.none?

      people = views.distinct.count(:visitor)
      total = views.count
      rows = [ [ "Views", "from #{people == 1 ? '1 person' : "#{people} people"}", total ],
               [ "Asked to book", nil, asked.size ], [ "Booked", nil, booked ] ]
      { rows: rows.map { |label, note, count| { label: label, note: note, line: count.to_s, percent: [ (count * 100.0 / total).round, 100 ].min } },
        note: [ ("Counted from #{Copy.day_year(first_view.in_time_zone.to_date)}." if first_view > @period.range.begin), (KEPT if older?), "Your own visits don't count." ].compact.join(" ") }
    end

    private

    # "No one opened it" can't be said of a time whose visits are deleted.
    def nobody_note
      return "This fills in when someone opens your booking page." unless first_view

      older? ? "Nothing to show. #{KEPT}" : "No one opened it #{@period.words}."
    end

    def older? = @period.range.begin < @now - Retention::PAGE_VISITS_FOR

    def views = @coach.booking_page_views.where(viewed_at: @period.range)
    def first_view = @first_view ||= @coach.booking_page_views.minimum(:viewed_at)

    # The first lesson of each booking asked for.
    def asked
      @asked ||= LessonEvent.where(kind: "made", at: [ first_view, @period.range.begin ].max...@period.range.end)
                            .where("data->>'status' = ?", "waiting_for_coach").joins(:lesson).where(lessons: { coach_profile_id: @coach.id })
                            .pluck("lesson_events.lesson_id", "lessons.recurring_series_id").uniq { |lesson_id, series_id| series_id || lesson_id }
    end

    def booked = LessonEvent.where(lesson_id: asked.map(&:first), kind: "accepted").distinct.count(:lesson_id)
  end
end
