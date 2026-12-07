# An address a coach's booking page had before: it forwards to the current one and is never given to
# another coach (spec, "Lesson links and Invite: answers of 7 Dec 2026").
class CoachProfileOldSlug < ApplicationRecord
  belongs_to :coach_profile

  validates :slug, presence: true, uniqueness: true
end
