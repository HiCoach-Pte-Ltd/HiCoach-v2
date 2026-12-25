# One time HiCoach was closed for a short while: why, what was shut, by whom, from when until when (Paused).
# started_by is empty only when bin/rails v1:empty deleted that login with everything else.
class Pause < ApplicationRecord
  REASON_MAX = 500

  belongs_to :started_by, class_name: "User", optional: true
  belongs_to :ended_by, class_name: "User", optional: true

  scope :standing, -> { where(ended_at: nil) }

  # Emails let in that no account has, and nobody on staff: a typing mistake, or somebody who joins with it later.
  def emails_without_account
    let_in_emails - User.where(closed_at: nil).where("LOWER(email) IN (?)", let_in_emails).pluck(:email).map(&:downcase) -
      StaffMember.active.where(email: let_in_emails).pluck(:email)
  end
end
