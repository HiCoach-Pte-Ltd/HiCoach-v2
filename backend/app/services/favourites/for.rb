module Favourites
  # Who shows in the login's "Your favourites" (gap choice 12): their own favourites that a student could book now
  # (Requests::Book.open?, account not switched off), by name. A coach hidden from Find a coach for 5 penalty
  # points stays, because they can still be booked from here.
  #
  # A coach whose account is switched off, or who can't be booked for now (no rate, no weekly hours), is left
  # out but keeps the row, so they come back by themselves once they can be booked again (Recommended:
  # Claude's choice, 14 Dec 2026: filtering is simpler than deleting, and deleting would lose them for good).
  module For
    # shortcut: Requests::Book.open? runs one coach at a time, as Explore::Listed does; a login has a few
    # favourites, so this is fine until someone keeps hundreds.
    def self.coaches(user)
      return [] unless user

      CoachProfile.where(id: Favourite.where(user_id: user.id).select(:coach_profile_id))
                  .where.not(user_id: Identity::Access.shut.select(:id))
                  .includes(:user, :trips_start_place)
                  .select { Requests::Book.open?(_1) }
                  .sort_by { [ _1.user.name.downcase, _1.id ] }
    end
  end
end
