class Learner < ApplicationRecord
  belongs_to :user, optional: true
  has_many :guardian_links, dependent: :destroy
  has_many :coach_students, dependent: :destroy
  has_many :student_notes, dependent: :destroy
  has_many :student_holidays, dependent: :destroy

  validates :name, presence: true
  # A child's birth year (Children); empty for adults and for children added before it was asked.
  validates :birth_year, numericality: { only_integer: true, greater_than: 1900 }, allow_nil: true
end
