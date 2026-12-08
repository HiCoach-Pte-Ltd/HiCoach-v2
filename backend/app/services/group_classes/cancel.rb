module GroupClasses
  # The coach cancels a group class (spec, "Leaving and cancelling a class", 8 Dec 2026): one class,
  # or for a weekly class this one and every later one. The students are told, nobody is charged and
  # the time is free again.
  #   this_class  that class only. A weekly class carries on in its other weeks.
  #   all_later   (weekly) that week and every week after it: the weeks made are cancelled, and the
  #               weekly class ends the day before, so no later week is made or held. Earlier weeks
  #               still to come go ahead; with none of them left the weekly class is cancelled.
  # Refused (class_started) once the class has started, or when it isn't open; class_scope for a
  # scope that isn't one of these (all_later on a one-off class too).
  class Cancel
    SCOPES = %w[this_class all_later].freeze

    # told_names: the payers told. said: the coach's confirmation, "Class cancelled. Marcus Tan and
    # Lisa Moh have been told."
    Result = Data.define(:group_class, :told_names, :every_week) do
      def said
        told = "#{told_names.to_sentence} #{told_names.one? ? 'has' : 'have'} been told." if told_names.any?
        [ every_week ? "This class and all later ones are cancelled." : "Class cancelled.", told ].compact.join(" ")
      end
    end

    def initialize(coach_profile, group_class, scope:, now:)
      @coach = coach_profile
      @class = group_class
      @scope = scope.to_s.presence || "this_class"
      @now = now
    end

    def call
      CoachLock.with(@coach) do
        @class.reload
        series = @class.group_class_series
        refuse("class_scope") unless SCOPES.include?(@scope) && (series || @scope == "this_class")
        refuse("class_started") unless @class.to_come?(@now)

        every_week = @scope == "all_later"
        classes = every_week ? series.group_classes.where(status: "open").where("starts_at >= ?", @class.starts_at).to_a : [ @class ]
        told = Close.call(classes, reason: "coach", now: @now, every_week: every_week)
        stop(series) if every_week
        Result.new(group_class: @class.reload, told_names: told, every_week: every_week)
      end
    end

    private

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
