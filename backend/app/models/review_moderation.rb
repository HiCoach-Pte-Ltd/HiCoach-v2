# One time staff hid a review ("hidden", with the reason) or showed it again ("shown"): who and when
# (Reviews::Hide, Reviews::Show). The review keeps only the hiding in force; this keeps them all.
class ReviewModeration < ApplicationRecord
  ACTIONS = %w[hidden shown].freeze

  belongs_to :review
  belongs_to :staff, class_name: "User"

  validates :action, inclusion: { in: ACTIONS }
end
