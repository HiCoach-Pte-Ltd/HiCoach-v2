module Identity
  # A login that opens the coach app becomes a coach with a coach profile (spec, "Coach set-up, 7 Dec
  # 2026"): the set-up path's first step, Account, is that sign-in. A login can hold several roles, so
  # a student or parent keeps theirs. Calling it again changes nothing.
  class BecomeCoach
    def initialize(user)
      @user = user
    end

    # [coach_profile, created]: created is false when the login was already a coach with a profile.
    def call
      @user.with_lock do
        @user.update!(roles: @user.roles + [ "coach" ]) unless @user.has_role?("coach")
        existing = @user.coach_profile
        existing ? [ existing, false ] : [ CoachProfile.create!(user: @user), true ]
      end
    end
  end
end
