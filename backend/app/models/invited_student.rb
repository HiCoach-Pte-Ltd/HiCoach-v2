# Someone a coach is inviting to their booking page by WhatsApp (spec, "Lesson links and Invite: answers
# of 7 Dec 2026"). Kept on the server so "Sent" shows on any of the coach's devices; cleared 90 days
# after being added (InvitedStudent.clear_old!), or when they join the coach's Students (CoachStudent).
class InvitedStudent < ApplicationRecord
  KEPT_FOR = 90.days

  belongs_to :coach_profile

  validates :name, presence: true, length: { maximum: 80 }
  # Digits with an optional leading +, as typed: "+65 9123 4567" is kept as "+6591234567".
  validates :mobile, format: { with: /\A\+?\d{8,15}\z/ }

  # Spaces, hyphens and brackets go; an 8-digit Singapore number gets +65, so WhatsApp can open it.
  before_validation do
    self.mobile = mobile.to_s.gsub(/[\s\-()]/, "")
    self.mobile = "+65#{mobile}" if mobile.match?(/\A\d{8}\z/)
  end

  scope :current, ->(now) { where("created_at > ?", now - KEPT_FOR) }

  def self.clear_old!(now:)
    where("created_at <= ?", now - KEPT_FOR).delete_all
  end
end
