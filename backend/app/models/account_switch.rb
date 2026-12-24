# Each time HiCoach staff switched a whole account off, or on again (Admin::AccountSwitches), or
# removed a coach (Admin::CoachRemovals), corrected a name (Admin::Names), or signed somebody out on every phone: who, when
# and why. The state itself is users.switched_off_at (Identity::Access); these rows are never changed. An account the
# v1 import wrote switched off has no row here.
class AccountSwitch < ApplicationRecord
  ACTIONS = %w[switched_off switched_on removed renamed signed_out].freeze
  WORDS = { "switched_off" => "Switched off", "switched_on" => "Switched on again", "removed" => "Removed",
            "renamed" => "Name corrected", "signed_out" => "Signed out on every phone" }.freeze
  NOTE_MAX = 500

  belongs_to :user
  belongs_to :staff, class_name: "User"

  validates :action, inclusion: { in: ACTIONS }
  validates :note, length: { maximum: NOTE_MAX }
end
