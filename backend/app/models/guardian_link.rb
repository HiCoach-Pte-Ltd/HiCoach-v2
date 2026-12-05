class GuardianLink < ApplicationRecord
  belongs_to :parent, class_name: "User", inverse_of: :guardian_links
  belongs_to :learner

  validates :learner_id, uniqueness: { scope: :parent_id }
end
