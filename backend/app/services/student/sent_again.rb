module Student
  # Coach::SentAgain for a student or a parent: whether what is asked is what this login has done already, so that it is
  # answered as the first time (SentAgainOnce). Something else asked the second time keeps its refusal, and so does
  # what somebody else did, another parent included. Nothing is changed, told, counted or charged here.
  class SentAgain
    include ::Requests::SentAgain

    # A press whose answer was lost comes back within minutes; a child of the same name added long ago is another.
    LATELY = 1.day

    def initialize(user)
      @user = user
    end

    # That the coach didn't show up, at a lesson or a place in a class. Once the coach has answered, "you'll be told"
    # isn't true any more, and the refusal stands.
    def no_show?(subject) = NoShowReport.waiting.about(subject).exists?(reported_by: @user)

    # Weather on a lesson or for a place in a class, stopped at this time (nil before it started), while the coach hasn't answered.
    def weather?(subject, stopped_at:)
      StudentWeatherReport.about(subject).exists?(reported_by: @user, stopped_at: stopped_at, status: "waiting")
    end

    # A holiday set for exactly these people and days: its plan, with nothing more to cancel or tell. Or nil, also when
    # something was booked in it since, which this wouldn't cancel.
    def holiday(learners, starts_on:, ends_on:, now:)
      set = StudentHoliday.where(learner: learners, set_by: @user, coach_profile: nil, starts_on: starts_on, ends_on: ends_on).pluck(:learner_id)
      return if learners.empty? || (learners.map(&:id) - set).any?

      plan = StudentHolidays::Plan.new(@user, learners: learners, starts_on: starts_on, ends_on: ends_on, now: now)
      plan if plan.empty?
    end

    # The child this login added with this name and birth year, or nil.
    def child_added(name:, birth_year:, now:)
      child = ::Children.named(@user, name.to_s.squish)
      child if child && child.created_at > now - LATELY && child.birth_year.to_s == birth_year.to_s &&
               GuardianLink.exists?(parent: @user, learner: child, invited_by: nil)
    end

    # The parent this login took off the child, who had joined through its link; or nil.
    def parent_removed(child, parent_id)
      links = GuardianLink.where(learner: child)
      return if !links.exists?(parent: @user) || links.exists?(parent_id: parent_id.to_s)

      ParentInvite.where(learner: child, invited_by: @user).find_by(used_by_id: parent_id.to_s)&.used_by
    end

    private

    def side = "student"
  end
end
