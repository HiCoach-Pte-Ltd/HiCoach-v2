module GroupClasses
  # What a class's page (Page) reads about the people in the class and in line for it. For one class, or for every
  # class of a list at once (Listed.items), so a list of 50 asks the database as often as a list of one. Each is
  # read when it is first asked for and then kept: make a new one for each page or list.
  class PageReads
    # user: the login the page is for; nil when nobody is signed in, who has no places, members or waits.
    def initialize(classes, user)
      @classes = classes.index_by(&:id)
      @series = classes.filter_map(&:group_class_series).index_by(&:id)
      @user = user
    end

    # How many are in the class.
    def joined(group_class)
      @joined ||= places_in.group(:group_class_id).count
      @joined.fetch(group_class.id, 0)
    end

    # How many come to the weekly class every week.
    def every_week(series)
      @every_week ||= members_of.group(:group_class_series_id).count
      @every_week.fetch(series.id, 0)
    end

    # Everyone in line for the class who can be given a place (WaitingList.line).
    def line(group_class)
      @line ||= WaitingList.line(@classes.values).group_by(&:group_class_id)
      @line.fetch(group_class.id, [])
    end

    # The login's own: those it pays for, and those of a child it is a parent of (Family).
    def places(group_class)
      @places ||= places_in.where(id: Family.places(@user).select(:id)).includes(:learner, :payer, no_show_report: :reported_by, disagreement: %i[files opened_by replied_by], student_weather_report: :reported_by)
                           .each { _1.group_class = @classes.fetch(_1.group_class_id) }.group_by(&:group_class_id)
      @places.fetch(group_class.id, [])
    end

    def members(series)
      @members ||= members_of.where(id: Family.members(@user).select(:id)).includes(:learner, :payer)
                             .each { _1.group_class_series = @series.fetch(_1.group_class_series_id) }.group_by(&:group_class_series_id)
      @members.fetch(series.id, [])
    end

    def waits(group_class)
      @waits ||= WaitingList.waits(@classes.values).where(id: Family.waits(@user).select(:id)).includes(:learner, :payer).group_by(&:group_class_id)
      @waits.fetch(group_class.id, [])
    end

    private

    def places_in = GroupClassPlace.confirmed.where(group_class_id: @classes.keys)
    def members_of = GroupClassMember.confirmed.where(group_class_series_id: @series.keys)
  end
end
