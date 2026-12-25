# How many trips Google was asked to measure in a month for one login (RouteRequestCount). What was measured isn't kept.
class RouteRequestShare < ApplicationRecord
  COACH = 2_000
  STUDENT = 200

  belongs_to :user

  def self.of(user) = user.coach_profile ? COACH : STUDENT
end
