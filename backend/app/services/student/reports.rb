module Student
  # What a person can report on a coach's pages (spec, "Reporting a review or a coach's profile"), on
  # hicoach.app and in the app: each review but their own, and the coach's profile unless it is theirs. Every
  # sentence is written here. user: nil signed out, who can open either and is asked to sign in first.
  class Reports
    LABEL = Coach::ReviewsScreen::REPORT_LABEL
    SEND = Coach::ReviewsScreen::REPORT_SEND
    REVIEW_TITLE = Coach::ReviewsScreen::REPORT_TITLE
    REVIEW_HINT = Coach::ReviewsScreen::REPORT_HINT
    REVIEW_REPORTED = Coach::ReviewsScreen::REPORTED_LINE
    PROFILE_LABEL = "Report this coach".freeze
    PROFILE_REPORTED = "You reported this coach. HiCoach will look at it.".freeze

    def initialize(coach, user)
      @coach = coach
      @user = user
    end

    def own_profile? = @user.present? && @coach.user_id == @user.id

    # reported: the person's own report is open; own: they wrote it, so there is nothing to report; else open.
    def review_state(id)
      return :open unless @user

      @reported ||= ReviewReport.open.where(reporter_id: @user.id, review_id: Review.where(coach_profile_id: @coach.id).select(:id)).pluck(:review_id).to_set
      @own ||= Review.where(coach_profile_id: @coach.id, author_id: @user.id).pluck(:id).to_set
      return :reported if @reported.include?(id)

      @own.include?(id) ? :own : :open
    end

    def profile_state
      return :own if own_profile?

      @user && ProfileReport.not_dealt_with.exists?(coach_profile_id: @coach.id, reporter_id: @user.id) ? :reported : :open
    end

    # "Report Daniel's profile", and who reads it and who isn't told.
    def profile_title = "Report #{first_name}'s profile"
    def profile_hint = "Say what is wrong, in up to #{ProfileReport::REASON_MAX} characters. HiCoach reads it. #{first_name} isn't told."

    # For the app: the words of the two sheets, and where the coach's own goes.
    def words
      { review: { label: LABEL, title: REVIEW_TITLE, hint: REVIEW_HINT, send: SEND, reason_max: ReviewReport::REASON_MAX },
        profile: profile }
    end

    # What a review shows in the app: { can_report:, reported_line: }.
    def review_json(id)
      state = review_state(id)
      { can_report: state == :open, reported_line: (REVIEW_REPORTED if state == :reported) }
    end

    private

    # nil on the person's own profile.
    def profile
      state = profile_state
      return if state == :own

      { label: PROFILE_LABEL, title: profile_title, hint: profile_hint, send: SEND, reason_max: ProfileReport::REASON_MAX,
        reported_line: (PROFILE_REPORTED if state == :reported) }
    end

    def first_name = Copy.first_name(@coach.user.name)
  end
end
