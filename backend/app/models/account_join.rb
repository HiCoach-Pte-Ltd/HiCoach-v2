# One time staff joined a student's two accounts (Admin::OldAccounts). first: the one with the lessons and credit, which
# stays; second: the empty one, which gives it its email and sign-in and is closed. ended_by: who pressed "Move" or "Stop".
# Never changed once it is over; deleted after 1 year (Retention, docs/data-retention.md: "Security log").
class AccountJoin < ApplicationRecord
  # The student has this long to type the code; a new code can be asked for all that time.
  OPEN_FOR = 7.days

  belongs_to :first, class_name: "User"
  belongs_to :second, class_name: "User"
  belongs_to :started_by, class_name: "User"
  belongs_to :ended_by, class_name: "User", optional: true

  scope :open, -> { where(moved_at: nil, stopped_at: nil, created_at: OPEN_FOR.ago..) }

  # The one a signed-in person has a code to type for.
  def self.waiting_for(user) = user && self.open.where(second: user, code_ok_at: nil).order(:created_at).last
end
