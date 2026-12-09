class GuardianLink < ApplicationRecord
  belongs_to :parent, class_name: "User", inverse_of: :guardian_links
  belongs_to :learner
  # The parent whose "Add another parent" link this parent joined through (ParentLinks); nil for a
  # parent who added the child themself.
  belongs_to :invited_by, class_name: "User", optional: true

  validates :learner_id, uniqueness: { scope: :parent_id }
end
