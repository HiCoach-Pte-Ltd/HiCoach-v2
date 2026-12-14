module Favourites
  # Keeps the coach in the login's favourites. The same request twice keeps one row: the unique index decides
  # between two sent at once. Refused for a switched-off login (Identity::Access::Refused) and for a coach who
  # can't be added (Gone: see Favourites.addable?). Returns the Favourite.
  module Add
    class Gone < StandardError; end

    def self.call(user:, coach:)
      Identity::Access.check!(user)
      raise Gone unless Favourites.addable?(coach, user)

      Favourite.create_or_find_by!(user_id: user.id, coach_profile_id: coach.id)
    end
  end
end
