# A student or parent asked HiCoach to look at a coach's profile (spec, "Reporting a review or a coach's
# profile"; ProfileReports). Nothing is hidden by it: staff decide on the coach's admin page, then mark it dealt
# with. One open report for each person and coach (a partial unique index).
class ProfileReport < ApplicationRecord
  include DealtWith

  REASON_MAX = 500

  belongs_to :coach_profile
  belongs_to :reporter, class_name: "User"

  validates :reason, presence: true, length: { maximum: REASON_MAX }
end
