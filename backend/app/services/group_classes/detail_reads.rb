module GroupClasses
  # What the coach's view of a class (Details) reads, for one class or for every class of the list at once, so a list
  # of 20 asks the database as often as a list of one. Make a new one for each answer: nothing here is read twice.
  class DetailReads
    PLACE_READS = [ :learner, :payer, :unpaid_charge, { no_show_report: :reported_by, disagreement: %i[files opened_by replied_by], student_weather_report: :reported_by, card_payments: [ :card_refunds, { card_disputes: :coach_earnings } ] } ].freeze

    def initialize(classes, now:)
      @classes = classes
      @now = now
      classes.each { _1.association(:shown_places).reset } # as they are now, for a class shown before
      load(classes, :sport, :place, :group_class_series, :started_by, :accepted_no_shows, coach_profile: :user, shown_places: PLACE_READS)
      load(classes.select(&:started_by_id), :asked_for, group_class_series: :asked_for) # GroupClass#request
    end

    # Who is in line, first in line first.
    def waits(group_class)
      @waits ||= WaitingList.waits(@classes).includes(:learner, :payer).in_line.group_by(&:group_class_id)
      @waits.fetch(group_class.id, [])
    end

    def rain(group_class) = (@rain ||= Rain::Cards.for(@classes, now: @now))[group_class.id]

    # The names of the students it is hidden from.
    def hidden_from(group_class)
      @hidden_from ||= Hiding.names(@classes)
      @hidden_from.fetch(group_class.group_class_series_id || group_class.id, [])
    end

    # A week of a weekly class and those after it (Cancel.classes_for, "all_later").
    def later_weeks(group_class)
      weeks.fetch(group_class.group_class_series_id, []).select { _1.starts_at >= group_class.starts_at }
    end

    # The weekly class's weeks to come (GroupClassSeries#coming_weeks); none for a class that isn't weekly.
    def coming_weeks(group_class) = weeks.fetch(group_class.group_class_series_id, []).select { _1.starts_at > @now }

    # How many are in each class and each later week, by class id.
    def joined_counts = @joined_counts ||= Card.joined_counts(@classes | weeks.values.flatten)

    # Whether "Add to calendar" is offered (LessonCalendarFile.offered?).
    def calendar_file?(group_class)
      return false unless LessonCalendarFile.to_come?(group_class, now: @now)

      user_id = group_class.coach_profile.user_id
      @in_a_calendar ||= {}
      !@in_a_calendar.fetch(user_id) { @in_a_calendar[user_id] = LessonCalendarFile.in_a_calendar?(user_id) }
    end

    private

    # { weekly class id => its open weeks from now on, or from the first one shown if that is sooner }.
    def weeks
      @weeks ||= begin
        shown = @classes.select(&:weekly?)
        GroupClass.where(group_class_series_id: shown.map(&:group_class_series_id).uniq, status: "open")
                  .where(starts_at: [ @now, *shown.map(&:starts_at) ].min..).order(:starts_at).group_by(&:group_class_series_id)
      end
    end

    def load(classes, *associations) = ActiveRecord::Associations::Preloader.new(records: classes, associations: associations).call
  end
end
