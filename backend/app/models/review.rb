# A review of a coach (spec, "Find a coach, 14 Dec 2026"; slice 11, piece 4): 1 to 5 stars and, if the
# author wants, up to 600 characters of words. The author is the login who pays (Reviews::Allowed), and
# has one review for each coach (a unique index), which they change or delete (Reviews::Write,
# Reviews::Delete). updated_at is the date it was last changed. hidden_*: the hiding staff put on it and
# haven't lifted (Reviews::Hide, Reviews::Show; piece 5); moderations keeps every hiding and showing again.
# anonymous: the author is shown to nobody but staff (Reviews::Shown, Reviews::Write).
# Its reports go with it when it is deleted (the foreign key cascades); its moderations stay, by author and
# coach, so a hiding outlives the review (ReviewModeration, Reviews::Write).
class Review < ApplicationRecord
  STARS = (1..5)
  WORDS_MAX = 600

  belongs_to :coach_profile
  belongs_to :author, class_name: "User"
  belongs_to :hidden_by, class_name: "User", optional: true
  has_many :reports, class_name: "ReviewReport"
  has_many :moderations, class_name: "ReviewModeration"

  # The reviews other people see and the rating counts: not hidden by staff, and not by an author whose
  # account is switched off (Identity::Access). Either takes effect at the next page read. An author
  # who closed their own account leaves theirs, shown without the name (Reviews::Shown).
  scope :shown, -> { where(hidden_at: nil).where.not(author_id: Identity::Access.reviews_hidden.select(:id)) }

  validates :stars, inclusion: { in: STARS }
  validates :words, length: { maximum: WORDS_MAX }, allow_nil: true

  def hidden? = hidden_at.present?
end
