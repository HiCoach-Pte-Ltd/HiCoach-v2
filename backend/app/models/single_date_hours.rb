# One block of a coach's hours on a single date. A date with any such row has those hours in place of the coach's usual
# weekly ones (CoachProfile#hours_on). They come from the old app (Import::V1::Coaches); in v2 a coach can only go back
# to the usual hours (Coach::WeeklyHours#use_usual!).
class SingleDateHours < ApplicationRecord
  self.table_name = "single_date_hours"

  belongs_to :coach_profile
end
