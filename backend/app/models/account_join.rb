# One time staff joined a student's two accounts (Admin::OldAccounts). first: the one with the lessons and credit, which
# stays; second: the empty one, which gives it its email and sign-in and is closed. ended_by: who pressed "Move" or "Stop".
# Once it is over, only `first` changes, when that account is itself joined to another. One that was stopped is deleted after 1 year (Retention, docs/data-retention.md: "Security
# log"). One that moved stays with the closed account: it says where that one's lessons are (into).
class AccountJoin < ApplicationRecord
  # The student has this long to type the code; a new code can be asked for all that time.
  OPEN_FOR = 7.days

  belongs_to :first, class_name: "User"
  belongs_to :second, class_name: "User"
  belongs_to :started_by, class_name: "User"
  belongs_to :ended_by, class_name: "User", optional: true

  scope :open, -> { where(moved_at: nil, stopped_at: nil, created_at: OPEN_FOR.ago..) }

  scope :moved, -> { where.not(moved_at: nil) }
  # Those whose first account a sign-in can still find. Once its own person closed it, they may start again (Q54), also
  # with the old sign-in.
  scope :pointing, -> { moved.where(first: User.where(closed_at: nil).or(User.where.not(switched_off_at: nil))) }

  # The account a closed one was joined to, or nil: also when that one can't be used any more either, or its email was
  # changed since (email_changed).
  def self.into(user) = moved.where(second: user, stopped_at: nil).order(:moved_at).last&.first&.then { _1 unless Identity::Access.refused?(_1) }

  # The account's email was changed, by staff (Admin::EmailChanges) or by a parent (Identity::ParentTakesOver). A code
  # typed before moves nothing any more, and a finished join no longer tells the old sign-in how the account opens.
  def self.email_changed(user, by:, now:)
    self.open.where(first: user).or(self.open.where(second: user)).update_all(stopped_at: now, ended_by_id: by.id)
    moved.where(first: user, stopped_at: nil).update_all(stopped_at: now)
  end

  # The one a signed-in person has a code to type for.
  def self.waiting_for(user) = user && self.open.where(second: user, code_ok_at: nil).order(:created_at).last
end
