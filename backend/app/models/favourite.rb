# A coach the login keeps in "Your favourites" (spec, "Find a coach, 14 Dec 2026"; slice 11, piece 7). One for
# each login and coach (a unique index). Made and removed only by Favourites::Add and Favourites::Remove; who
# shows in the list is Favourites::For's. The coach is never told.
class Favourite < ApplicationRecord
  belongs_to :user
  belongs_to :coach_profile
end
