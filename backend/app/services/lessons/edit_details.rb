module Lessons
  # The coach changes a lesson's title, their note for the student, their private note, the place or who
  # books the court (spec, "Class title and notes" and "Recurring lessons": for a lesson of a running
  # series, this lesson only or all later lessons, as Apple Calendar asks). Only the fields sent change;
  # an empty title, note or place clears it. A lesson that has ended, or isn't booked or waiting for the
  # student, can't be changed. For all later lessons the series keeps the new title, place and court
  # booker too, so the weeks made later have them. An emptied note is kept as "", not nil: nil means
  # the lesson has no note of its own yet and shows the previous lesson's (Coach::PreviousNotes).
  class EditDetails
    FIELDS = { title: [ :title, LessonLinks::Form::TITLE_MAX ], note_for_student: [ :coach_note_for_student, LessonLinks::Form::TEXT_MAX ],
               private_note: [ :coach_private_note, LessonLinks::Form::TEXT_MAX ],
               location_name: [ :location_name, LessonLinks::Form::PLACE_MAX ] }.freeze
    SERIES_FIELDS = %i[title location_name place_id location_detail court_booker].freeze
    PLACE_PARAMS = %i[location_name place_id location_detail].freeze
    NOTE_COLUMNS = %i[coach_note_for_student coach_private_note].freeze
    SCOPES = %w[this_lesson all_later].freeze
    EDITABLE_STATUSES = %w[confirmed waiting_for_student].freeze

    def initialize(coach_profile, lesson, params, now:)
      @coach = coach_profile
      @lesson = lesson
      @params = params
      @now = now
    end

    # The lessons changed.
    def call
      CoachLock.with(@coach) do
        @lesson.reload
        refuse("not_editable") unless EDITABLE_STATUSES.include?(@lesson.status) && @lesson.ends_at > @now
        scope = @params[:scope].presence || "this_lesson"
        series = @lesson.recurring_series if @lesson.recurring_series&.status == "active"
        refuse("invalid_scope", "edit_scope") unless SCOPES.include?(scope) && (scope == "this_lesson" || series)

        changes = read_changes
        lessons = scope == "all_later" ? [ @lesson, *later(series) ] : [ @lesson ]
        lessons.each { _1.update!(changes) }
        series.update!(changes.slice(*SERIES_FIELDS)) if scope == "all_later"
        lessons
      end
    end

    private

    def read_changes
      changes = {}
      FIELDS.each do |key, (column, max)|
        next unless @params.key?(key)

        value = @params[key].to_s.strip.presence
        refuse("text_too_long") if value && value.length > max
        changes[column] = value || (NOTE_COLUMNS.include?(column) ? "" : nil)
      end
      if @params.key?(:court_booker)
        refuse("link_court") unless Lesson::COURT_BOOKERS.include?(@params[:court_booker])
        changes[:court_booker] = @params[:court_booker]
      end
      changes.merge!(place_changes(changes)) if PLACE_PARAMS.any? { @params.key?(_1) }
      changes
    end

    # The place the words were picked as, and the "Court or meeting point" line. New words need a
    # picked place while place search is on (Places::Choice); the same words keep the place they had.
    # No place at all has neither.
    def place_changes(changes)
      name = changes.fetch(:location_name) { @lesson.location_name }
      return { place_id: nil, location_detail: nil } if name.nil?

      moved = name != @lesson.location_name || @params.key?(:place_id)
      choice = Places::Choice.read(@params, named: true, pick_needed: moved)
      out = {}
      out[:place_id] = choice[:place]&.id if moved
      out[:location_detail] = choice[:location_detail] if moved || @params.key?(:location_detail)
      out
    end

    def later(series)
      series.lessons.where(status: EDITABLE_STATUSES).where("series_usual_starts_at > ?", @lesson.series_usual_starts_at)
            .where("ends_at > ?", @now).order(:series_usual_starts_at).to_a
    end

    def refuse(code, copy = code)
      raise Requests::Refused.new(code, Copy.refusal(copy))
    end
  end
end
