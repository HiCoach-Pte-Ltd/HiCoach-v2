# One time HiCoach was closed for a short while: why, what was shut, by whom, from when until when (Paused).
# started_by is empty only when bin/rails v1:empty deleted that login with everything else.
class Pause < ApplicationRecord
  REASON_MAX = 500

  belongs_to :started_by, class_name: "User", optional: true
  belongs_to :ended_by, class_name: "User", optional: true

  scope :standing, -> { where(ended_at: nil) }
end
