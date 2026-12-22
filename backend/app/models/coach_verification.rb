# Each time HiCoach staff changed a coach's badge (Admin::Verification): who, when, and the note (what they
# checked, or why it was taken away). given: verified; id_checked: the ID alone. The badge itself is on
# coach_profiles; these rows are never changed.
class CoachVerification < ApplicationRecord
  ACTIONS = %w[given id_checked taken_away].freeze
  NOTE_MAX = 500

  belongs_to :coach_profile
  belongs_to :staff, class_name: "User"

  validates :action, inclusion: { in: ACTIONS }
  validates :note, presence: true, length: { maximum: NOTE_MAX }
end
