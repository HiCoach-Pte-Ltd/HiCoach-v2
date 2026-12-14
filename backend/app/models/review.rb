# A review of a coach (spec, "Find a coach, 14 Dec 2026"; slice 11, piece 4): 1 to 5 stars and, if the
# author wants, up to 600 characters of words. The author is the login who pays (Reviews::Allowed), and
# has one review for each coach (a unique index), which they change or delete (Reviews::Write,
# Reviews::Delete). updated_at is the date it was last changed. hidden_*: staff hid it (piece 5).
class Review < ApplicationRecord
  STARS = (1..5)
  WORDS_MAX = 600

  belongs_to :coach_profile
  belongs_to :author, class_name: "User"
  belongs_to :hidden_by, class_name: "User", optional: true

  validates :stars, inclusion: { in: STARS }
  validates :words, length: { maximum: WORDS_MAX }, allow_nil: true
end
