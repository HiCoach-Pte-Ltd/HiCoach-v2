class Sport < ApplicationRecord
  has_many :coach_sports, dependent: :destroy

  validates :name, presence: true, uniqueness: { case_sensitive: false }
end
