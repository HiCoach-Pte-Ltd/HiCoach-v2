# Favourite coaches (spec, "Find a coach, 14 Dec 2026"; slice 11, plan
# docs/superpowers/plans/2026-12-14-slice-11-find-a-coach.md, piece 7 and gap choice 12): the heart on a coach's
# card and booking page keeps the coach in "Your favourites" at the top of Find a coach, for that login only.
# Adding (Add), removing (Remove), and who shows in the list (For). Booking a coach doesn't make them a
# favourite, and the coach is never told.
module Favourites
  SECTION = "Your favourites".freeze

  # The heart's name for a screen reader, which says what pressing it does (Recommended: Claude's choice, 14
  # Dec 2026): "Add Daniel Reyes to your favourites", "Remove Daniel Reyes from your favourites". The full name,
  # as the card shows it, so two coaches called Daniel are told apart.
  def self.heart_label(name, on) = on ? "Remove #{name} from your favourites" : "Add #{name} to your favourites"

  # The page a heart pressed signed out opens: sign in, then back to the page it was on, where the heart is
  # pressed again (nothing is added on the way: a GET never changes anything).
  def self.sign_in_heading(coach) = "Keep #{Copy.first_name(coach.user.name)} in your favourites"
  SIGN_IN_LINE = "Sign in and you come back to the page you were on. Then press the heart again.".freeze

  # Whether the login can add this coach: one a student could book now (a sport with a rate and weekly hours,
  # Requests::Book.open?) whose account isn't switched off, and not the login's own coach profile. Penalty
  # points don't count: a coach hidden from Find a coach for them can still be kept and booked (gap choice 12).
  def self.addable?(coach, user)
    coach.user_id != user&.id && Identity::Access.bookable?(coach) && Requests::Book.open?(coach)
  end

  # The ids of every coach the login has a heart on, shown or not, for drawing the hearts.
  def self.coach_ids(user) = user ? Favourite.where(user_id: user.id).pluck(:coach_profile_id).to_set : Set.new
end
