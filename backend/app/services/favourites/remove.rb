module Favourites
  # Takes the coach out of the login's favourites, whoever the coach is now (switched off, no longer bookable).
  # Sent again, or for a coach who isn't one, it does nothing. Whether one was removed: true or false.
  module Remove
    def self.call(user:, coach:)
      Favourite.where(user_id: user.id, coach_profile_id: coach.id).delete_all.positive?
    end
  end
end
