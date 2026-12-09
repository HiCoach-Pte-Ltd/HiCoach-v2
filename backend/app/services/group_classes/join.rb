module GroupClasses
  # A student joins a group class on its page (spec, "Group classes", answers of 8 Dec 2026). Until
  # payments are built (slice 4) nothing is paid.
  #
  # - Anyone with the link can join while there is space. The account joins for itself, for one or
  #   more children (a parent takes a place for each child who joins), or both; each learner has one
  #   place. A child is found by name among the account's children, or added to them with the birth
  #   year given beside the name (Children.find_or_add): a new child needs one (child_birth_year).
  # - The first student to join takes the coach's time for the class: every request waiting for that
  #   time is declined and a lesson link there closes (Requests::DeclineCompeting), as when a lesson
  #   is confirmed. If the time has been taken meanwhile (a confirmed lesson, a series' held week, a
  #   holiday or another class), the class closes as taken instead and the coach is told (class_taken).
  # - Each learner joins the coach's students, and the coach is told (class_joined).
  # - A weekly class (spec, "Weekly classes") is joined as a whole: group_class is its next class to
  #   come, and each learner becomes a member with a place in every week's class made so far and
  #   still to start (ExtendWeekly gives members their places in the weeks made later). Its time is
  #   held already, so it never closes as taken.
  class Join
    NAME_MAX = LessonLinks::Confirm::NAME_MAX

    Result = Data.define(:status, :learners)

    # child_birth_years: the birth year typed beside each name, in the same order.
    def initialize(group_class, user, now:, myself: false, child_names: [], child_birth_years: [])
      @class = group_class
      @user = user
      @now = now
      @myself = ActiveModel::Type::Boolean.new.cast(myself) || false
      years = Array(child_birth_years)
      @children = Array(child_names).each_with_index.map { |name, i| [ name.to_s.strip, years[i] ] }
                                    .reject { _1.first.blank? }.uniq { _1.first.downcase }
      @child_names = @children.map(&:first)
      @coach = group_class.coach_profile
      @series = group_class.group_class_series
    end

    # Result status :joined (learners: those who took a place now) or :taken. Raises Requests::Refused
    # (class_closed, account_stopped, class_who, class_name, class_full, child_birth_year).
    def call
      CoachLock.with(@coach) do
        @class.reload
        refuse("class_closed") unless Page.open?(@class, @now)
        refuse("account_stopped") if BookingStop.stopped?(@user)
        refuse("class_who") unless @myself || @child_names.any?
        refuse("class_name") if @child_names.any? { _1.length > NAME_MAX }
        in_class = @class.places.confirmed.pluck(:learner_id)
        next taken if in_class.empty? && !@series && !free?

        fresh = wanted_learners.reject { in_class.include?(_1.id) }
        refuse("class_full") if fresh.size > @class.capacity - in_class.size
        fresh.each { take_place(_1) }
        hold_time if in_class.empty? && !@series
        tell_coach(fresh, in_class.size + fresh.size) if fresh.any?
        Result.new(status: :joined, learners: fresh)
      end
    end

    private

    def free?
      Requests::TimeCheck.refuse_unless_free!(@coach, @class.starts_at, @class.ends_at, except_class: @class)
      true
    rescue Requests::Refused
      false
    end

    def taken
      @class.update!(status: "taken")
      Notify.record(user: @coach.user, kind: "class_taken", data: class_data)
      Result.new(status: :taken, learners: [])
    end

    # The account's own learner, then each child named.
    def wanted_learners
      own = Learner.find_by(user: @user) || Learner.create!(user: @user, name: @user.name) if @myself
      [ own, *@children.map { |name, year| Children.find_or_add(@user, name: name, birth_year: year, now: @now) } ].compact
    end

    def take_place(learner)
      classes_joined.each { _1.places.find_or_initialize_by(learner: learner).update!(payer: @user, status: "confirmed") }
      @series&.members&.find_or_initialize_by(learner: learner)&.update!(payer: @user, status: "confirmed")
      CoachStudent.find_or_create_by!(coach_profile: @coach, payer: @user, learner: learner) do |pair|
        pair.joined_on = @now.in_time_zone.to_date
      end
      @user.update!(roles: @user.roles | [ learner.user_id == @user.id ? "student" : "parent" ])
    end

    # The class itself, or every week of a weekly class that is open and still to start.
    def classes_joined
      return [ @class ] unless @series

      @classes_joined ||= @series.group_classes.where(status: "open").where("starts_at > ?", @now).order(:starts_at).to_a
    end

    def hold_time
      Requests::DeclineCompeting.call(@coach, starts_at: @class.starts_at, ends_at: @class.ends_at, except: [], now: @now)
    end

    def tell_coach(learners, joined)
      Notify.record(user: @coach.user, kind: "class_joined",
                    data: class_data.merge(learner_names: learners.map(&:name), payer_name: @user.name, joined: joined,
                                           capacity: @class.capacity))
    end

    def class_data
      { group_class_id: @class.id, title: @class.shown_title, starts_at: @class.starts_at.in_time_zone.iso8601 }
    end

    def refuse(code)
      raise Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
