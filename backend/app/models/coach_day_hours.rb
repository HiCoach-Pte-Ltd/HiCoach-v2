# One past Singapore day of a coach's open hours, as it was on the day (Coach::DayHours). Each column
# holds 24 numbers, seconds in each hour from midnight.
class CoachDayHours < ApplicationRecord
  self.table_name = "coach_day_hours"

  belongs_to :coach_profile

  # 24 Coach::OpenHours::Split, one for each hour.
  def hours = lessons_seconds.zip(travel_seconds, free_seconds).map { |l, t, f| Coach::OpenHours::Split.new(lessons: l, travel: t, free: f) }

  # The whole day's.
  def total = Coach::OpenHours::Split.new(lessons: lessons_seconds.sum, travel: travel_seconds.sum, free: free_seconds.sum)
end
