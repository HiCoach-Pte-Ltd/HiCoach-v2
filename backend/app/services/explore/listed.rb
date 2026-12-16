module Explore
  # Who is in Find a coach (spec, "Find a coach, 14 Dec 2026", 1): a coach a student could book now.
  # They have a sport with a rate and weekly hours (Requests::Book.open?), their account isn't switched
  # off (Identity::Access) and they have fewer than 5 penalty points (CoachProfile#hidden_from_search?).
  # Nothing else is checked, and a coach can't leave. The cards, the sports list and the daily position job
  # all ask here, so they never disagree; the group classes will too (piece 9).
  module Listed
    # shortcut: the rule runs one coach at a time (a few queries each), fine for the 58 coaches of v1;
    # move it into one query once there are thousands.
    def self.coaches(now: Time.current)
      CoachProfile.where.not(user_id: Identity::Access.shut.select(:id))
                  .includes(:user, :penalty_points, :trips_start_place)
                  .select { listed?(_1, now) }
    end

    def self.listed?(coach, now)
      Requests::Book.open?(coach) && !coach.hidden_from_search?(now)
    end
  end
end
