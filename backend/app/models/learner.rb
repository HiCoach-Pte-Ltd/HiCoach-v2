class Learner < ApplicationRecord
  belongs_to :user, optional: true
  has_many :guardian_links, dependent: :destroy
  has_many :coach_students, dependent: :destroy

  validates :name, presence: true
end
