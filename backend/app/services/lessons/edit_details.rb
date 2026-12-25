module Lessons
  # The coach changes a lesson's title, their note for the student, their private note, the place or who
  # books the court (spec, "Class title and notes" and "Recurring lessons": for a lesson of a running
  # series, this lesson only or all later lessons, as Apple Calendar asks). Only the fields sent change;
  # an empty title, note or place clears it. A lesson that has ended, or isn't booked or waiting for the
  # student, can't be changed. For all later lessons the series keeps the new title, place and court
  # booker too, so the weeks made later have them. An emptied note is kept as "", not nil: nil means
  # the lesson has no note of its own yet and shows the previous lesson's (Coach::PreviousNotes).
  #
  # A new place is a new trip (spec, "Distance surcharges"): the distance charge is worked out again
  # from the tiers the lesson was booked with, and whoever pays is told when it changes
  # (distance_charge_changed, once for all the lessons changed). Google must measure the new trip:
  # while it can't, the place isn't changed (distance_unmeasured). A place that is cleared, or only
  # typed while place search is down, has no charge. The card always pays the charge, so a lesson that credit pays for
  # can't move to a place that has one while whoever pays has no saved card (distance_needs_card): nobody would be
  # asked for it, and the coach would be shown money that never comes. A lesson whose money Airwallex has taken already
  # keeps the charge it was paid with (Payments::TakenEarly); on a link anybody can accept, only for the one who paid.
  # When the new place costs more there, the coach says whether anyone else pays it (charge_distance, M242): true, or
  # left out by an older app, and they do; false, and the lesson keeps the charge it has for everybody.
  #
  # Whoever pays for a booked lesson is told where it is now when its place, or its court or meeting point, changes
  # (lesson_place_changed, once for all the lessons changed). For a lesson whose charge changes, the notice above says it.
  #
  # hourly_rate_cents lowers the price of this lesson only (LowerPrice).
  class EditDetails
    FIELDS = { title: [ :title, LessonLinks::Form::TITLE_MAX ], note_for_student: [ :coach_note_for_student, LessonLinks::Form::TEXT_MAX ],
               private_note: [ :coach_private_note, LessonLinks::Form::TEXT_MAX ],
               location_name: [ :location_name, LessonLinks::Form::PLACE_MAX ] }.freeze
    SERIES_FIELDS = %i[title location_name place_id location_detail court_booker].freeze
    PLACE_PARAMS = %i[location_name place_id location_detail].freeze
    NOTE_COLUMNS = %i[coach_note_for_student coach_private_note].freeze
    SCOPES = %w[this_lesson all_later].freeze
    EDITABLE_STATUSES = %w[confirmed waiting_for_student].freeze

    # The distance charge before and after, of the first lesson whose charge changed, for staff's notice. Later only: the
    # lesson itself keeps its charge, because its money was taken already.
    attr_reader :new_charge

    # A note the coach's screen showed (shown) reads otherwise by now: it was rewritten on another phone. Nothing is
    # changed. notes: { note_for_student: "Bring water" }, as each reads now.
    class NoteChanged < ::Requests::Refused
      attr_reader :notes

      def initialize(notes)
        @notes = notes
        super("note_changed", Copy.changed_since("you", "on another phone or computer"))
      end
    end

    # params[:shown] ({ note_for_student:, private_note:, place_charge: }): the notes sent, as the screen showed them, and
    # the `seen` of what it showed for the place (place_charge). An older app doesn't send it, and all is saved as before.
    # by_hicoach: staff change it (Admin::ChangeLesson), who tell of the new place and its charge themselves.
    def initialize(coach_profile, lesson, params, now:, by_hicoach: false)
      @coach = coach_profile
      @lesson = lesson
      @params = params
      @now = now
      @by_hicoach = by_hicoach
    end

    # The lessons changed.
    def call
      charge_distance = read_charge_distance
      CoachLock.with(@coach) do
        @lesson.reload
        series = series_changed
        changes = read_changes
        check_notes!(changes)
        lessons = [ @lesson, *(later(series) if series) ]
        charges = lessons.map { surcharge_changes(_1, changes) }
        series_charge = surcharge_changes(series, changes) if series
        repriced = repriced(lessons, charges)
        check_card!(repriced)
        check_charge!(lessons, repriced) if changes.key?(:place_id)
        charges, repriced = [ {} ], [] if !charge_distance && charge_choice(lessons, repriced)
        @new_charge = repriced.first&.then do |lesson, charge|
          { was_surcharge_cents: lesson.surcharge_cents, surcharge_cents: charge[:surcharge_cents], surcharge_later_only: lesson != @lesson }
        end
        unless @by_hicoach
          tell_payer(repriced, changes) if repriced.any?
          tell_place(lessons - repriced.map(&:first), changes)
        end
        lessons.zip(charges) do |lesson, charge|
          Payments::TakenEarly.keep_agreed(lesson) if charge.any? && Payments::TakenEarly.open_to_all?(lesson)
          lesson.update!(changes.merge(charge))
        end
        series&.update!(changes.slice(*SERIES_FIELDS).merge(series_charge))
        tell_other_parents(series) if %i[location_name place_id location_detail].any? { @lesson.saved_change_to_attribute?(_1) }
        # Last: it saves the lesson again, which would hide the new place from the line above.
        LowerPrice.new(@lesson, now: @now).call(@params[:hourly_rate_cents]) if @params.key?(:hourly_rate_cents)
        lessons
      end
    end

    # What changing the place would do to the distance charge, for the coach to read before saving: { line:, choice:, seen: }.
    # line is nil when there is no charge before or after, choice when there is nothing to choose (charge_choice). seen
    # comes back with the save (params[:shown]). Changes nothing. Raises what `call` would.
    def place_charge
      series = series_changed
      lessons = [ @lesson, *(later(series) if series) ]
      charges = lessons.map { surcharge_changes(_1, read_changes) }
      repriced = repriced(lessons, charges)
      check_card!(repriced)
      told_of_charge(lessons, repriced)
    end

    private

    def told_of_charge(lessons, repriced)
      said = { line: charge_line(lessons, repriced), choice: charge_choice(lessons, repriced) }
      { **said, seen: Digest::SHA256.hexdigest(said.to_json).first(16) }
    end

    def charge_line(lessons, repriced)
      return Copy.distance_charge_change(repriced.first[0], repriced.first[1][:surcharge_cents], each: lessons.many?) if repriced.any?

      "The distance charge stays #{Copy.money(@lesson.surcharge_cents)}#{' a lesson' if lessons.many?}." if @lesson.surcharge_cents.positive?
    end

    # Whether anyone else pays the new place's charge (M242), in words, or nil: only on a link anybody can accept that
    # somebody's card was charged for already, and only when the charge goes up.
    def charge_choice(lessons, repriced)
      return unless lessons.one? && Payments::TakenEarly.open_to_all?(@lesson)

      cents = repriced.first&.last&.fetch(:surcharge_cents)
      return unless cents && cents > @lesson.surcharge_cents

      paid = Payments::TakenEarly.waiting(@lesson) or return
      Copy.distance_charge_choice(@lesson, cents, keeps_cents: @lesson.price_cents + (paid.agreed_surcharge_cents || @lesson.surcharge_cents))
    end

    def read_charge_distance
      @params.fetch(:charge_distance, true).tap { refuse("charge_distance") unless [ true, false ].include?(_1) }
    end

    # Between the look and the save somebody can accept the link, or their money come or go, and the coach would get
    # another price than the one they read. Nothing is saved then.
    def check_charge!(lessons, repriced)
      shown = @params[:shown]
      seen = shown[:place_charge] if shown.respond_to?(:key?)
      refuse("place_charge_changed") if seen.is_a?(String) && seen != told_of_charge(lessons, repriced)[:seen]
    end

    # The weekly lesson that changes too, or nil for this lesson only.
    def series_changed
      unless EDITABLE_STATUSES.include?(@lesson.status) && @lesson.ends_at > @now
        raise ::Requests::Refused.new("not_editable", Copy.lesson_refusal("not_editable", @lesson))
      end
      scope = @params[:scope].presence || "this_lesson"
      series = @lesson.recurring_series if @lesson.recurring_series&.status == "active"
      refuse("invalid_scope", "edit_scope") unless SCOPES.include?(scope) && (scope == "this_lesson" || series)
      refuse("invalid_scope", "price_scope") if scope == "all_later" && @params.key?(:hourly_rate_cents)
      series if scope == "all_later"
    end

    # [[lesson, its new charge]] for the lessons whose distance charge changes.
    def repriced(lessons, charges)
      lessons.zip(charges).select { |lesson, charge| charge.key?(:surcharge_cents) && charge[:surcharge_cents] != lesson.surcharge_cents }
    end

    def read_changes
      changes = {}
      FIELDS.each do |key, (column, max)|
        next unless sent_text?(key)

        value = @params[key]&.strip.presence
        refuse("text_too_long") if value && value.length > max
        # Only the coach reads the private note.
        BlockedWords.check!(value, code: "text_too_long") unless key == :private_note
        changes[column] = value || (NOTE_COLUMNS.include?(column) ? "" : nil)
      end
      if @params.key?(:court_booker)
        refuse("link_court") unless Lesson::COURT_BOOKERS.include?(@params[:court_booker])
        changes[:court_booker] = @params[:court_booker]
      end
      changes.merge!(place_changes(changes)) if PLACE_PARAMS.any? { @params.key?(_1) }
      changes
    end

    def check_notes!(changes)
      shown = @params[:shown]
      return unless shown.respond_to?(:key?)

      before = ::Coach::PreviousNotes.new(@lesson, now: @now)
      now = { note_for_student: -> { before.note_for_student }, private_note: -> { before.private_note } }.filter_map do |key, previous|
        column = FIELDS.dig(key, 0)
        next unless changes.key?(column) && shown[key].is_a?(String)

        note = (@lesson[column].presence || previous.call&.text).to_s
        [ key, note.presence ] unless [ shown[key].strip, changes[column] ].include?(note.strip)
      end.to_h
      raise NoteChanged, now if now.any?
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
      out[:location_detail] = choice[:location_detail] if moved || sent_text?(:location_detail)
      out
    end

    # Sent, as text or as nothing (which clears it). A list or an object is no text, and leaves the field as it is.
    def sent_text?(key) = @params.key?(key) && (@params[key].nil? || @params[key].is_a?(String))

    # The distance charge for the place the lesson moves to, when the place changes.
    def surcharge_changes(record, changes)
      return {} unless changes.key?(:place_id)
      # Paid for already (Payments::TakenEarly): what was agreed then stays.
      return {} if record.is_a?(Lesson) && !Payments::TakenEarly.open_to_all?(record) && Payments::TakenEarly.waiting(record)

      @new_place ||= changes[:place_id] && Place.find(changes[:place_id])
      (@quotes ||= {})[record.surcharge_tiers] ||= Surcharges.quote(@coach, @new_place, tiers: record.surcharge_tiers, strict: true,
                                                                                  by: (@coach.user unless @by_hicoach))
      @quotes[record.surcharge_tiers].columns
    rescue Trips::Unavailable
      refuse("distance_unmeasured")
    end

    # A week of a weekly lesson the coach booked as confirmed is left: it goes to the payer as a link that asks for a
    # card (Series::WeekAsLink). So is a lesson whose card part is due already: the holds check follows it.
    def check_card!(repriced)
      return unless Payments.on?

      lesson, charge = repriced.find do |lesson, charge|
        lesson.status == "confirmed" && charge[:surcharge_cents].positive? && Payments::PlaceHold.card_for(lesson.payer).nil? &&
          Payment.new(lesson, now: @now).card_cents.zero? && !Series::WeekAsLink.for?(lesson)
      end
      raise Requests::Refused.new("distance_needs_card", Copy.distance_needs_card(lesson, charge[:surcharge_cents])) if lesson
    end

    # repriced: [[lesson, its new charge]], the first being the earliest. Called before they are saved.
    def tell_payer(repriced, changes)
      lesson, charge = repriced.first
      return unless lesson.payer

      Notify.record(user: lesson.payer, kind: "distance_charge_changed", lesson: lesson,
                    data: { starts_at: lesson.starts_at.in_time_zone.iso8601, lessons: repriced.size,
                            old_cents: lesson.surcharge_cents, new_cents: charge[:surcharge_cents],
                            coach_name: @coach.user.name, **place_of(lesson, changes) })
    end

    # lessons: those whose charge stays, the earliest first. Called before they are saved. A lesson link nobody has
    # accepted shows its place itself.
    def tell_place(lessons, changes)
      moved = lessons.select { _1.status == "confirmed" && _1.payer && place_of(_1, changes) != place_of(_1) }
      return if moved.empty?

      lesson = moved.first
      Notify.record(user: lesson.payer, kind: "lesson_place_changed", lesson: lesson,
                    data: { starts_at: lesson.starts_at.in_time_zone.iso8601, lessons: moved.size, coach_name: @coach.user.name,
                            was_location_name: lesson.location_name, **place_of(lesson, changes) })
    end

    # The lesson's place, and its court or meeting point, once the changes are saved.
    def place_of(lesson, changes = {})
      %i[location_name location_detail].to_h { |column| [ column, changes.fetch(column, lesson[column]).presence ] }
    end

    # Not of a lesson link nobody has accepted, nor when staff change it (Admin::ChangeLesson tells every parent).
    def tell_other_parents(series)
      return if @by_hicoach || @lesson.status != "confirmed"

      OtherParents.tell_of("place", @lesson, place: Places.words(@lesson.location_name, @lesson.location_detail), weekly: !series.nil? || nil)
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
