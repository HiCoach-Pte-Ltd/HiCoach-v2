module GroupClasses
  # The coach cancels a group class (spec, "Leaving and cancelling a class", 8 Dec 2026): one class,
  # or for a weekly class this one and every later one. The students are told, nobody is charged and
  # the time is free again.
  #   this_class  that class only. A weekly class carries on in its other weeks.
  #   all_later   (weekly) that week and every week after it: the weeks made are cancelled, and the
  #               weekly class ends the day before, so no later week is made or held. Earlier weeks
  #               still to come go ahead; with none of them left the weekly class is cancelled.
  #
  # A class follows the lesson rules (Decided, 8 Dec 2026), so the coach gives a reason, as for a
  # lesson (Lessons::CancelByCoach): Weather cancels one class only, and only from 2 hours before it
  # starts; "other" is the coach not being able to make it (Joshua, 11 Dec 2026), with an optional
  # why (detail, Cancellation::DETAILS), which the students and HiCoach see. It gives the coach a
  # penalty point for each class cancelled less than 24 hours before it starts: one for the class,
  # however many students are in it (Cancellations::Rules.class_penalty_reason). Weather gives none.
  # A class nobody is in is taken back like a lesson link nobody accepted: no reason and no point.
  #
  # The app sends back what the sheet said (shown: Details' cancel_choices). When the penalty points, or how many classes
  # are cancelled, have changed since, nothing is cancelled.
  #
  # Refused (Requests::Refused): shown_changed; class_started once the class has started, or when it isn't open;
  # class_scope for a scope that isn't one of these (all_later on a one-off class too);
  # invalid_reason for a reason this class and scope can't be cancelled for now, or a detail that
  # isn't one; reason_needed for a note over 300 characters or with a word
  # HiCoach doesn't allow.
  class Cancel
    SCOPES = %w[this_class all_later].freeze
    # The cancel sheet's reasons => Cancellations::Rules kinds.
    KINDS = { "weather" => "coach_weather", "other" => "coach_other" }.freeze
    LABELS = { "weather" => "Weather", "other" => "I'm not able to make it" }.freeze
    # kind => the class's cancelled_reason.
    CLOSED_AS = { "coach_weather" => "weather", "coach_other" => "coach" }.freeze
    NOTE_MAX_LENGTH = Lessons::CancelByCoach::NOTE_MAX_LENGTH

    # told_names: the payers told. points: the penalty points given. said: the coach's
    # confirmation, "Class cancelled. Marcus Tan and Lisa Moh have been told. You got 1 penalty point."
    Result = Data.define(:group_class, :told_names, :every_week, :points) do
      def said
        told = Copy.sentences("#{told_names.to_sentence} #{told_names.one? ? 'has' : 'have'} been told.") if told_names.any?
        got = "You got #{points == 1 ? '1 penalty point' : "#{points} penalty points"}." if points.positive?
        [ every_week ? "This class and all future ones are cancelled." : "Class cancelled.", told, got ].compact.join(" ")
      end
    end

    # The classes a cancellation covers, earliest first: this class; for all_later every open class
    # of its weekly class from this one on.
    def self.classes_for(group_class, scope)
      return [ group_class ] unless scope == "all_later"

      group_class.group_class_series.group_classes.where(status: "open").where("starts_at >= ?", group_class.starts_at)
                 .order(:starts_at).to_a
    end

    # The reasons the cancel sheet offers for this class and scope, in the sheet's order. joined is
    # how many students are in the classes it covers: with none there is no reason to give.
    def self.reasons_for(group_class, scope:, joined:, now:)
      return [] if joined.zero?

      weather = scope == "this_class" && Cancellations::Rules.weather_open?(group_class, now: now)
      [ ("weather" if weather), "other" ].compact
    end

    # The whys a reason offers, {detail => words}, in the sheet's order: none for weather.
    def self.details_for(reason)
      reason == "other" ? Copy::CANCEL_DETAILS.fetch("coach") : {}
    end

    # The classes among these that would give a penalty point when cancelled for this kind now.
    def self.with_point(classes, joined, kind:, now:)
      classes.select { Cancellations::Rules.class_penalty_reason(_1, kind: kind, joined: joined[_1.id], set_at: now) }
    end

    # What cancelling for this reason now does, to compare and never to show: how many classes, and the penalty points.
    def self.shown(classes, joined, kind:, now:) = [ classes.size, with_point(classes, joined, kind: kind, now: now).size ].join("-")

    # What the sheet says about penalty points under a reason, or nil when there is nothing to say.
    def self.penalty_line(classes, joined, reason:, now:)
      return "No penalty point: weather cancellations don't count." if reason == "weather"

      late = with_point(classes, joined, kind: KINDS.fetch(reason), now: now)
      return if late.empty?
      return "You get #{late.size} penalty points, for the #{late.size} classes less than 24 hours away." if late.size > 1

      which = classes.one? ? "the class" : "the class on #{Copy.day(late.first.starts_at)}"
      "You get 1 penalty point, because #{which} is less than 24 hours away."
    end

    def initialize(coach_profile, group_class, scope:, now:, reason: nil, note: nil, detail: nil, shown: nil)
      @coach = coach_profile
      @class = group_class
      @scope = scope.to_s.presence || "this_class"
      @reason = reason.to_s
      @note = note.to_s.squish.presence
      @detail = detail.to_s.presence
      @shown = shown
      @now = now
    end

    def call
      CoachLock.with(@coach) do
        @class.reload
        series = @class.group_class_series
        refuse("class_scope") unless SCOPES.include?(@scope) && (series || @scope == "this_class")
        refuse("class_started") unless @class.to_come?(@now)

        every_week = @scope == "all_later"
        classes = self.class.classes_for(@class, @scope)
        joined = Card.joined_counts(classes)
        kind = kind_for(joined.values.sum)
        Shown.check!(@shown, self.class.shown(classes, joined, kind: kind, now: @now), Copy.refusal("cancel_changed")) if kind
        note = note_for(kind)
        detail = detail_for(kind)
        late = kind ? self.class.with_point(classes, joined, kind: kind, now: @now) : []

        told = Close.call(classes, reason: CLOSED_AS.fetch(kind, "coach"), now: @now, every_week: every_week,
                                  note: note, detail: detail)
        late.each { PenaltyPoint.create!(coach_profile: @coach, group_class: _1, reason: "cancelled_within_24_hours", given_at: @now) }
        stop(series) if every_week
        Result.new(group_class: @class.reload, told_names: told, every_week: every_week, points: late.size)
      end
    end

    private

    # The Rules kind for the reason sent, or nil for classes nobody is in (whatever is sent is
    # ignored); invalid_reason, with the sentence that says why, for a reason that isn't offered.
    def kind_for(joined)
      offered = self.class.reasons_for(@class, scope: @scope, joined: joined, now: @now)
      return if offered.empty?
      return KINDS.fetch(@reason) if offered.include?(@reason)

      message = if @reason.empty? then "class_joined"
      elsif @reason != "weather" then "class_reason"
      elsif @scope == "all_later" then "class_weather_all_later"
      else "class_weather_too_early"
      end
      raise Requests::Refused.new("invalid_reason", Copy.refusal(message))
    end

    # The coach's own words, optional, as on a lesson; weather keeps none.
    def note_for(kind)
      return unless kind == "coach_other" && @note
      raise Requests::Refused.new("reason_needed", Copy.refusal("reason_too_long")) if @note.length > NOTE_MAX_LENGTH
      BlockedWords.check!(@note, code: "reason_needed")

      @note
    end

    # The why picked, optional; weather keeps none.
    def detail_for(kind)
      return unless kind == "coach_other" && @detail
      raise Requests::Refused.new("invalid_reason", Copy.refusal("class_reason")) unless Cancellation::DETAILS.include?(@detail)

      @detail
    end

    # The weekly class ends the day before this class. It stays active while an earlier week is
    # still to come (the daily job ends it after that); otherwise it is cancelled now.
    def stop(series)
      date = @class.starts_at.in_time_zone.to_date
      earlier_to_come = series.group_classes.where(status: "open").where("starts_at > ? AND starts_at < ?", @now, @class.starts_at).exists?
      series.ends_on = date - 1 if date > series.starts_on
      series.status = "cancelled" unless earlier_to_come
      series.save!
    end

    def refuse(code)
      raise Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
