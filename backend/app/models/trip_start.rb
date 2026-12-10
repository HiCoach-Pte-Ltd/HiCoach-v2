# Where a coach's trips started from a day on (spec, "Earnings dashboard": past lessons are measured
# from where the trips started back then; Joshua, 11 Dec 2026). One row each time the place in Settings
# changes; place is nil once the coach has cleared it.
class TripStart < ApplicationRecord
  belongs_to :coach_profile
  belongs_to :place, optional: true
end
