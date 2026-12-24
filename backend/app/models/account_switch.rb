# Each time HiCoach staff switched a whole account off, or on again (Admin::AccountSwitches), or
# removed a coach (Admin::CoachRemovals), signed somebody out on every phone, or corrected a name (Admin::Names): who,
# when and why. The state itself is users.switched_off_at (Identity::Access); these rows are never changed. An account the
# v1 import wrote switched off has no row here.
class AccountSwitch < ApplicationRecord
  ACTIONS = %w[switched_off switched_on removed signed_out renamed].freeze
  WORDS = { "switched_off" => "Switched off", "switched_on" => "Switched on again", "removed" => "Removed",
            "signed_out" => "Signed out on every phone", "renamed" => "Name corrected" }.freeze
  NOTE_MAX = 500

  belongs_to :user
  belongs_to :staff, class_name: "User"

  validates :action, inclusion: { in: ACTIONS }
  validates :note, length: { maximum: NOTE_MAX }
end
