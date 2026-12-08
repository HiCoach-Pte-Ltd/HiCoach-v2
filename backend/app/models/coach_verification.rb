# Each time HiCoach staff gave a coach the verified badge or took it away (spec, "Admin panel sign-in",
# Decided 9 Dec 2026): who, when, and the note (what they checked, or why it was taken away). The
# badge itself is coach_profiles.verified_at; these rows are never changed.
class CoachVerification < ApplicationRecord
  ACTIONS = %w[given taken_away].freeze
  NOTE_MAX = 500

  belongs_to :coach_profile
  belongs_to :staff, class_name: "User"

  validates :action, inclusion: { in: ACTIONS }
  validates :note, presence: true, length: { maximum: NOTE_MAX }
end
