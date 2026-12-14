# One time staff hid a review ("hidden", with the reason) or showed it again ("shown"): who and when
# (Reviews::Hide, Reviews::Show). The review keeps only the hiding in force; this keeps them all. It is
# kept by author and coach too, so it outlives the review: deleted, review_id goes empty, and a review the
# author writes again for that coach is tied back to it (Reviews::Write).
class ReviewModeration < ApplicationRecord
  ACTIONS = %w[hidden shown].freeze

  belongs_to :review, optional: true
  belongs_to :author, class_name: "User"
  belongs_to :coach_profile
  belongs_to :staff, class_name: "User"

  validates :action, inclusion: { in: ACTIONS }

  # The last hiding or showing again of this author's review of this coach, whichever review it was on.
  def self.latest(author_id:, coach_profile_id:)
    where(author_id: author_id, coach_profile_id: coach_profile_id).order(created_at: :desc, id: :desc).first
  end
end
