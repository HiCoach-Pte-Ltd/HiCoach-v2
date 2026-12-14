# A coach asked HiCoach to look at a review about them (spec, "Find a coach, 14 Dec 2026"; Reviews::Report),
# with a reason if they gave one. Open until staff hide the review ("hidden") or leave it ("left"); one open
# report for each review (a partial unique index). The admin panel's reported list is piece 5b's.
class ReviewReport < ApplicationRecord
  REASON_MAX = 300
  OUTCOMES = %w[hidden left].freeze

  belongs_to :review
  belongs_to :reporter, class_name: "User"
  belongs_to :handled_by, class_name: "User", optional: true

  scope :open, -> { where(handled_at: nil) }

  validates :reason, length: { maximum: REASON_MAX }, allow_nil: true
  validates :outcome, inclusion: { in: OUTCOMES }, allow_nil: true
end
