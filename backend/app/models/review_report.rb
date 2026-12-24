# Someone asked HiCoach to look at a review (Reviews::Report): the coach it is about, or a student or parent who
# read it, with a reason if they gave one. Open until staff hide the review ("hidden") or leave it ("left"); one
# open report for each person and review (a partial unique index). The admin panel's reported list is piece 5b's.
class ReviewReport < ApplicationRecord
  REASON_MAX = 300
  OUTCOMES = %w[hidden left].freeze

  belongs_to :review
  belongs_to :reporter, class_name: "User"
  belongs_to :handled_by, class_name: "User", optional: true

  scope :open, -> { where(handled_at: nil) }
  # One report for each review waiting, or for each time staff dealt with it (Reviews::Hide and Leave close all of a
  # review's reports at one moment): its oldest. together has the rest.
  scope :one_a_review, -> do
    where(id: ReviewReport.select("DISTINCT ON (review_id, handled_at) id").order(:review_id, :handled_at, :created_at, :id))
  end

  validates :reason, length: { maximum: REASON_MAX }, allow_nil: true
  validates :outcome, inclusion: { in: OUTCOMES }, allow_nil: true

  # { report => every report dealt with together with it, itself included, oldest first }, read at once.
  def self.together(reports)
    all = where(review_id: reports.map(&:review_id)).includes(reporter: :coach_profile).order(:created_at, :id).group_by { [ _1.review_id, _1.handled_at ] }
    reports.index_with { all.fetch([ _1.review_id, _1.handled_at ]) }
  end
end
