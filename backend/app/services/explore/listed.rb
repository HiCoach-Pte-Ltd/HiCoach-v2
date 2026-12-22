module Explore
  # Who is in Find a coach (spec, "Find a coach, 14 Dec 2026", 1): a coach a student could book now.
  # They have a sport with a rate and weekly hours (Requests::Book.open?), their account isn't switched
  # off (Identity::Access) and they have fewer than 5 penalty points (CoachProfile#hidden_from_search?).
  # They can take themselves out ("Show me in Find a coach" in Settings; Joshua, 21 Dec 2026). The cards, the sports list and the daily position job
  # all ask here, so they never disagree; the group classes too (Classes).
  module Listed
    # shortcut: every coach is read, with a fixed number of queries, and the rule runs on each in memory; move it
    # into the query once there are thousands.
    def self.coaches(now: Time.current)
      CoachProfile.where(in_find_a_coach: true).where.not(user_id: Identity::Access.shut.select(:id))
                  .includes(:user, :penalty_points, :trips_start_place, *Requests::Book::PRELOAD)
                  .select { listed?(_1, now) }
    end

    # The same rule for one coach: whether search engines may list their booking page too.
    def self.shown?(coach, now)
      coach.in_find_a_coach && !Identity::Access.refused?(coach.user) && listed?(coach, now)
    end

    def self.listed?(coach, now)
      Requests::Book.open?(coach) && !coach.hidden_from_search?(now)
    end
  end
end
