# The one time a month a coach may have their travel worked out (spec, "Earnings dashboard"; Joshua, 11
# Dec 2026). month is the first day of the Singapore month, and a coach has one row for each. The
# figures themselves are never kept: Google's terms forbid it (Trips).
class TravelLook < ApplicationRecord
  belongs_to :coach_profile
end
